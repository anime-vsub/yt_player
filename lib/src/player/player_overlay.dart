import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart'
    show
        PointerPanZoomStartEvent,
        PointerPanZoomUpdateEvent,
        PointerPanZoomEndEvent;
import 'package:material_ui/material_ui.dart';

import '../core/caption_style.dart';
import '../../l10n/gen/app_localizations.dart';
import '../core/player_l10n.dart';
import '../core/player_theme.dart';
import '../core/system_controls.dart';
import '../models/media_metadata.dart';
import '../core/player_helpers.dart';
import '../models/player_models.dart';
import 'playback_engine.dart';
import 'player_controller.dart';
import 'player_segments.dart';
import 'player_zoom.dart';

/// Web-style breakpoints for the player chrome. Mobile/tablet environments
/// switch to the compact layout up to the 1024px tablet boundary (plus short
/// landscape phones), while desktop environments keep the full control bar
/// until the player is genuinely phone/tablet sized (~768px) so half-screen
/// desktop windows do not collapse into mobile chrome.
bool isCompactPlayerLayout(Size size) {
  if (_isMobileOrTabletEnvironment) {
    return size.width <= 1024 || size.height <= 520;
  }
  return size.width <= 768;
}

/// Mobile/tablet environments use touch-first sheets and layout conventions;
/// desktop environments only adopt them on small (~11-inch-or-less) player
/// surfaces so resized desktop windows fullscreen still use desktop menus.
bool get _isMobileOrTabletEnvironment {
  final platform = defaultTargetPlatform;
  return platform == TargetPlatform.android || platform == TargetPlatform.iOS;
}

/// Single control surface used by every playback engine.
///
/// Visibility, gestures and the bottom bar live here; the screen only owns the
/// engine and the episode drawer. Auto-hide is suspended while a menu is open or
/// the pointer hovers the player, so nothing disappears mid-click on desktop.
class PlayerOverlay extends StatefulWidget {
  const PlayerOverlay({
    super.key,
    required this.detail,
    required this.groupIndex,
    required this.episodeIndex,
    this.episode,
    required this.state,
    required this.drawerOpen,
    required this.onToggleDrawer,
    required this.onTogglePlay,
    required this.onSeek,
    required this.onSeekBy,
    required this.onSetVolume,
    required this.onSetRate,
    required this.onOffsetChanged,
    required this.onToggleDub,
    required this.onSelectQuality,
    required this.onSelectSubtitle,
    required this.onToggleSubtitles,
    this.autoplayEnabled = true,
    this.onToggleAutoplay,
    required this.onSelectEpisode,
    required this.onSelectSource,
    required this.onBack,
    required this.isFullscreen,
    required this.onToggleFullscreen,
    this.systemControls,
    this.captionStyles,
    this.showBackButton = true,
    this.selectedSourceUrl,
    this.videoZoom = kMinPlayerZoom,
    this.onVideoZoomChanged,
    this.labels,
    this.actions = const [],
    this.cinemaMode = false,
    this.onToggleCinemaMode,
  });

  final PlayerMediaDetail detail;
  final int groupIndex;
  final int episodeIndex;

  /// Explicit playing episode when the selected season list no longer contains
  /// it (season browsing while the current episode keeps playing).
  final PlayerEpisode? episode;
  final PlayerStateView state;
  final bool drawerOpen;
  final VoidCallback onToggleDrawer;
  final Future<void> Function() onTogglePlay;
  final Future<void> Function(Duration position) onSeek;
  final Future<void> Function(Duration delta) onSeekBy;
  final Future<void> Function(double volume) onSetVolume;
  final Future<void> Function(double rate) onSetRate;
  final Future<void> Function(int offsetMs) onOffsetChanged;
  final Future<void> Function(bool enabled) onToggleDub;
  final Future<void> Function(String formatId) onSelectQuality;
  final Future<void> Function(String? trackId) onSelectSubtitle;
  final Future<void> Function() onToggleSubtitles;

  /// Whether reaching the end of an episode advances to the next one.
  final bool autoplayEnabled;
  final VoidCallback? onToggleAutoplay;
  final void Function(PlayerEpisode episode, int groupIndex) onSelectEpisode;
  final Future<void> Function(PlayerSource source) onSelectSource;
  final VoidCallback onBack;
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;

  /// Overridable OS volume/brightness gateway (tests inject a fake).
  final SystemControls? systemControls;

  /// Persisted subtitle appearance store. Tests can inject an in-memory one.
  final CaptionStyleStore? captionStyles;

  /// Inline detail players draw their own persistent back button, so the
  /// overlay can omit its duplicate while windowed.
  final bool showBackButton;

  /// URL of the source currently playing, used to mark it in the source list.
  final String? selectedSourceUrl;

  /// Current video zoom factor applied to the stage by the screen.
  final double videoZoom;

  /// Called while pinching to scale the video surface. The screen clamps and
  /// applies it; `null` keeps the overlay usable standalone in tests.
  final ValueChanged<double>? onVideoZoomChanged;

  /// Optional host label overrides for source/group rows.
  final PlayerLabelBuilders? labels;

  /// Extra host actions rendered in fullscreen above the progress bar.
  final List<PlayerOverlayAction> actions;

  /// Whether cinematic ambient lighting is enabled.
  final bool cinemaMode;

  /// Called when the viewer toggles cinema mode in settings.
  final VoidCallback? onToggleCinemaMode;

  @override
  State<PlayerOverlay> createState() => _PlayerOverlayState();
}

class _PlayerOverlayState extends State<PlayerOverlay> {
  static const _autoHide = Duration(seconds: 3);

  Timer? _hideTimer;
  bool _visible = true;
  bool _scrubbing = false;
  bool _timelineHovered = false;
  bool _compactLayout = false;
  double _scrubPosition = 0;
  double? _holdRate;
  bool _rateBeforeHold = false;
  double _rateBeforeHoldValue = 1.0;
  bool _settingsOpen = false;
  _SettingsPage _settingsPage = _SettingsPage.root;
  bool _pageForward = false;

  // Gesture HUD
  _Hud? _hud;
  Timer? _hudTimer;
  _VerticalDragKind? _verticalKind;
  double? _verticalStartValue;
  late SystemControls _systems;
  late CaptionStyleStore _captionStyles;

  // Center play/pause tap feedback (desktop YouTube-style).
  IconData? _feedbackIcon;
  int _feedbackSeq = 0;
  Timer? _feedbackTimer;

  // Skip prompts the viewer already skipped or dismissed this episode.
  final Set<String> _dismissedSkipSegments = <String>{};

  // Pinch-to-zoom (YouTube mobile style): raw pointer tracking keeps the
  // existing one-finger gestures untouched until a second finger arrives.
  final Map<int, Offset> _pointers = <int, Offset>{};
  bool _pinching = false;
  double? _pinchStartDistance;
  double _pinchStartZoom = kMinPlayerZoom;
  double? _pinchLastReported;
  double? _panZoomStartZoom;
  double? _panZoomLastReported;
  bool _suppressTap = false;
  Timer? _suppressTapTimer;

  PlayerEpisode? get _episode =>
      widget.episode ??
      widget.detail.episodeAt(widget.groupIndex, widget.episodeIndex);

  @override
  void initState() {
    super.initState();
    _systems = widget.systemControls ?? SystemControls.instance;
    _systems.addListener(_onSystemChanged);
    _captionStyles = widget.captionStyles ?? CaptionStyleStore();
    _captionStyles.addListener(_onCaptionStyleChanged);
    unawaited(_systems.init());
    _scheduleHide();
  }

  @override
  void didUpdateWidget(covariant PlayerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final systems = widget.systemControls ?? SystemControls.instance;
    if (systems != _systems) {
      _systems.removeListener(_onSystemChanged);
      _systems = systems;
      _systems.addListener(_onSystemChanged);
      unawaited(_systems.init());
    }
    if (oldWidget.captionStyles != widget.captionStyles) {
      _captionStyles.removeListener(_onCaptionStyleChanged);
      _captionStyles = widget.captionStyles ?? CaptionStyleStore();
      _captionStyles.addListener(_onCaptionStyleChanged);
    }
    if (oldWidget.episodeIndex != widget.episodeIndex ||
        oldWidget.episode != widget.episode) {
      _dismissedSkipSegments.clear();
      _suppressTapTimer?.cancel();
      _pointers.clear();
      _pinching = false;
      _pinchStartDistance = null;
      _pinchLastReported = null;
      _panZoomStartZoom = null;
      _panZoomLastReported = null;
      _suppressTap = false;
      setState(() {
        _visible = true;
        _timelineHovered = false;
        _settingsOpen = false;
        _settingsPage = _SettingsPage.root;
        _hud = null;
      });
      _scheduleHide();
    } else if (oldWidget.state.playing != widget.state.playing) {
      if (_compactLayout && !widget.state.playing) {
        // Compact paused: keep controls up until the user taps to dismiss.
        _hideTimer?.cancel();
        _visible = true;
      } else {
        _scheduleHide();
      }
    }
    if (oldWidget.state.subtitleError != widget.state.subtitleError &&
        widget.state.subtitleError != null) {
      final message = widget.state.subtitleError!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(message)));
      });
    }
  }

  @override
  void dispose() {
    _systems.removeListener(_onSystemChanged);
    _captionStyles.removeListener(_onCaptionStyleChanged);
    _hideTimer?.cancel();
    _feedbackTimer?.cancel();
    _hudTimer?.cancel();
    _suppressTapTimer?.cancel();
    super.dispose();
  }

  void _onSystemChanged() {
    if (mounted) setState(() {});
  }

  void _onCaptionStyleChanged() {
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    // Wide surfaces always auto-hide after 3s, even paused. Compact layouts
    // only auto-hide while playing; when paused the viewer dismisses controls.
    if (_settingsOpen || (_compactLayout && !widget.state.playing)) return;
    _hideTimer = Timer(_autoHide, () {
      if (!mounted || _scrubbing || _settingsOpen || widget.drawerOpen) {
        return;
      }
      setState(() {
        _visible = false;
        _timelineHovered = false;
        _hud = null;
      });
    });
  }

  void _toggle() {
    if (_pinching || _suppressTap) return;
    if (_settingsOpen) {
      setState(() {
        _settingsOpen = false;
        _settingsPage = _SettingsPage.root;
      });
      _scheduleHide();
      return;
    }
    if (!_compactLayout) {
      // Desktop YouTube: clicking anywhere on the video toggles playback and
      // flashes a play/pause icon in the center.
      _togglePlayWithFeedback(revealControls: true);
      return;
    }
    setState(() => _visible = !_visible);
    if (_visible) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _togglePlayWithFeedback({bool revealControls = false}) {
    final nextIcon = widget.state.playing
        ? Icons.pause_rounded
        : Icons.play_arrow_rounded;
    widget.onTogglePlay();
    _showTapFeedback(nextIcon, revealControls: revealControls);
  }

  void _showTapFeedback(IconData icon, {bool revealControls = false}) {
    _feedbackTimer?.cancel();
    setState(() {
      _feedbackIcon = icon;
      _feedbackSeq++;
      if (revealControls) _visible = true;
    });
    if (revealControls) _scheduleHide();
    _feedbackTimer = Timer(const Duration(milliseconds: 1100), () {
      if (!mounted) return;
      setState(() => _feedbackIcon = null);
    });
  }

  void _toggleSettings() {
    setState(() {
      if (_settingsOpen) {
        _settingsOpen = false;
        _settingsPage = _SettingsPage.root;
      } else {
        _settingsOpen = true;
        _settingsPage = _SettingsPage.root;
      }
    });
    _scheduleHide();
  }

  void _closeSettings() {
    setState(() {
      _settingsOpen = false;
      _settingsPage = _SettingsPage.root;
      _pageForward = false;
    });
    _scheduleHide();
  }

  void _openSourceSettings() {
    setState(() {
      _settingsOpen = true;
      _settingsPage = _SettingsPage.sources;
      _pageForward = true;
    });
    _scheduleHide();
  }

  void _goToSettingsPage(_SettingsPage page) {
    if (page == _settingsPage) return;
    setState(() {
      _pageForward = page.depth > _settingsPage.depth;
      _settingsPage = page;
    });
    _scheduleHide();
  }

  SkipSegment? get _activeSkipSegment {
    if (_settingsOpen) return null;
    final position = widget.state.position;
    for (final segment in widget.state.skipSegments) {
      if (segment.contains(position) &&
          !_dismissedSkipSegments.contains(segment.id)) {
        return segment;
      }
    }
    return null;
  }

  void _skipSegment(SkipSegment segment) {
    setState(() => _dismissedSkipSegments.add(segment.id));
    unawaited(widget.onSeek(segment.end));
    _scheduleHide();
  }

  void _dismissSkipSegment(SkipSegment segment) {
    setState(() => _dismissedSkipSegments.add(segment.id));
  }

  @override
  Widget build(BuildContext context) {
    // Measure the player box, not the window: inline detail playback is a
    // 16:9 box in a much larger desktop window.
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 1280,
          constraints.hasBoundedHeight ? constraints.maxHeight : 720,
        );
        final compact = isCompactPlayerLayout(box);
        if (compact != _compactLayout) {
          _compactLayout = compact;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scheduleHide();
          });
        }
        final base = MediaQuery.of(context);
        final local = base.copyWith(
          size: box,
          padding: widget.isFullscreen ? base.padding : EdgeInsets.zero,
          viewPadding: widget.isFullscreen ? base.viewPadding : EdgeInsets.zero,
          viewInsets: widget.isFullscreen ? base.viewInsets : EdgeInsets.zero,
        );
        return MediaQuery(
          data: local,
          child: Builder(builder: _buildOverlay),
        );
      },
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final state = widget.state;
    final visible = _visible;
    final screen = MediaQuery.sizeOf(context);
    final insets = MediaQuery.paddingOf(context);
    final compact = isCompactPlayerLayout(screen);
    final mobileEnvironment = _isMobileOrTabletEnvironment;
    // A fullscreen side sheet requires both a compact player surface and a
    // mobile/tablet environment; desktop fullscreen keeps its desktop menu.
    final panelPlacement = widget.isFullscreen && compact && mobileEnvironment
        ? _PanelPlacement.sideSheet
        : compact
        ? _PanelPlacement.bottomSheet
        : _PanelPlacement.floating;
    final systemVolume = _systems.volumeAvailable;
    final displayVolume = systemVolume ? _systems.volume : state.volume;
    final displayMuted = systemVolume ? _systems.muted : state.volume == 0;
    final skipSegment = _activeSkipSegment;
    // Bottom bar height follows its actual responsive layout (safe area is
    // added separately) so the skip pill hugs the controls on mobile instead
    // of sitting on a hard-coded bottom offset.
    final controlScale = widget.isFullscreen ? 1.15 : 1.0;
    final heatmapScale = math.min(controlScale, 1.15);
    final hasHeatmap =
        state.heatmap.isNotEmpty && state.duration.inMilliseconds > 0;
    final heatmapActive = _scrubbing || _timelineHovered;
    final heatmapHeight = !hasHeatmap
        ? 0.0
        : compact
        ? (heatmapActive ? 32.0 * heatmapScale : 0.0)
        : 32.0 * heatmapScale;
    final bottomBarPadding = widget.isFullscreen
        ? (compact ? 18.0 : 16.0)
        : (compact ? 2.0 : 8.0);
    final bottomBarHeight =
        bottomBarPadding +
        40.0 * controlScale +
        heatmapHeight +
        20.0 * controlScale +
        (compact ? 0.0 : 2.0);
    final skipPromptBottom = visible
        ? insets.bottom + bottomBarHeight + (compact ? 8.0 : 10.0)
        : insets.bottom + (compact ? 14.0 : 18.0);

    return MouseRegion(
      onHover: (_) {
        if (!_visible) {
          setState(() => _visible = true);
          _scheduleHide();
        }
      },
      onExit: (_) {
        _scheduleHide();
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: _handlePointerUp,
        onPointerCancel: _handlePointerCancel,
        onPointerPanZoomStart: _handlePanZoomStart,
        onPointerPanZoomUpdate: _handlePanZoomUpdate,
        onPointerPanZoomEnd: _handlePanZoomEnd,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _toggle,
          onDoubleTapDown: (details) =>
              _handleDoubleTap(details.localPosition, context),
          onLongPressStart: (_) => _startHold(),
          onLongPressEnd: (_) => _endHold(),
          onHorizontalDragStart: (details) => _startScrub(context),
          onHorizontalDragUpdate: (details) =>
              _updateScrub(details.delta.dx, context),
          onHorizontalDragEnd: (_) => _endScrub(),
          onVerticalDragStart: (details) => _startVertical(details, context),
          onVerticalDragUpdate: (details) =>
              _updateVertical(details.delta.dy, context),
          onVerticalDragEnd: (_) => _endVertical(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!_systems.brightnessAvailable && _systems.brightness < 1.0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(
                        alpha: (1 - _systems.brightness) * 0.9,
                      ),
                    ),
                  ),
                ),
              IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(
                  opacity: visible ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: _Chrome(
                    detail: widget.detail,
                    groupIndex: widget.groupIndex,
                    episodeIndex: widget.episodeIndex,
                    state: state,
                    episode: _episode,
                    selectedSourceUrl: widget.selectedSourceUrl,
                    onBack: widget.onBack,
                    showBackButton: widget.showBackButton,
                    onTogglePlay: () => _togglePlayWithFeedback(),
                    onSeekBy: widget.onSeekBy,
                    onSeek: widget.onSeek,
                    volume: displayVolume,
                    muted: displayMuted,
                    onToggleMute: _toggleMute,
                    onOffsetChanged: widget.onOffsetChanged,
                    onToggleDub: widget.onToggleDub,
                    onToggleSubtitles: () async {
                      await widget.onToggleSubtitles();
                      _scheduleHide();
                    },
                    autoplayEnabled: widget.autoplayEnabled,
                    onToggleAutoplay: () {
                      widget.onToggleAutoplay?.call();
                      _scheduleHide();
                    },
                    onOpenSettings: _toggleSettings,
                    onOpenSourceSettings: _openSourceSettings,
                    settingsOpen: _settingsOpen,
                    onSelectEpisode: widget.onSelectEpisode,
                    onSelectSource: widget.onSelectSource,
                    onOpenDrawer: widget.onToggleDrawer,
                    isFullscreen: widget.isFullscreen,
                    onToggleFullscreen: widget.onToggleFullscreen,
                    onInteraction: _scheduleHide,
                    scrubbing: _scrubbing,
                    scrubPosition: _scrubPosition,
                    timelineHovered: _timelineHovered,
                    onTimelineHoverChanged: (hovered) {
                      if (_timelineHovered == hovered) return;
                      setState(() => _timelineHovered = hovered);
                    },
                    onScrubStart: () => setState(() => _scrubbing = true),
                    onScrubUpdate: (value) =>
                        setState(() => _scrubPosition = value),
                    onScrubEnd: () => setState(() => _scrubbing = false),
                    actions: widget.actions,
                  ),
                ),
              ),
              _Captions(
                state: state,
                position: _scrubbing
                    ? state.duration * _scrubPosition
                    : state.position,
                visible: visible,
                style: _captionStyles.style,
                isFullscreen: widget.isFullscreen,
              ),
              if (skipSegment != null)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  right: (compact ? 10 : 16) + insets.right,
                  bottom: skipPromptBottom,
                  child: _SkipPrompt(
                    key: ValueKey('player-skip-prompt-${skipSegment.id}'),
                    segment: skipSegment,
                    compact: compact,
                    onSkip: () => _skipSegment(skipSegment),
                    onDismiss: () => _dismissSkipSegment(skipSegment),
                  ),
                ),
              _SettingsSheetHost(
                open: _settingsOpen,
                placement: panelPlacement,
                onClose: _closeSettings,
                child: _SettingsPanel(
                  placement: panelPlacement,
                  page: _settingsPage,
                  forward: _pageForward,
                  state: state,
                  episode: _episode,
                  labels: widget.labels,
                  selectedSourceUrl: widget.selectedSourceUrl,
                  captionStyle: _captionStyles.style,
                  onPage: _goToSettingsPage,
                  onClose: _closeSettings,
                  onCaptionStyleChanged: (style) {
                    unawaited(_captionStyles.setStyle(style));
                  },
                  onSelectQuality: (formatId) async {
                    await widget.onSelectQuality(formatId);
                    _closeSettings();
                  },
                  onSetRate: (rate) async {
                    await widget.onSetRate(rate);
                    _closeSettings();
                  },
                  onSelectSubtitle: (trackId) async {
                    await widget.onSelectSubtitle(trackId);
                    _closeSettings();
                  },
                  onSelectSource: (source) async {
                    await widget.onSelectSource(source);
                    _closeSettings();
                  },
                  onToggleDub: widget.onToggleDub,
                  onOffsetChanged: widget.onOffsetChanged,
                  cinemaMode: widget.cinemaMode,
                  onToggleCinemaMode: widget.onToggleCinemaMode,
                  onInteraction: _scheduleHide,
                ),
              ),
              if (_feedbackIcon != null)
                IgnorePointer(
                  child: Center(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(_feedbackSeq),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 1100),
                      curve: Curves.linear,
                      builder: (context, t, child) {
                        // Pop in quickly, hold fully visible, then fade out late.
                        final pop = Curves.easeOutCubic.transform(
                          (t / 0.16).clamp(0.0, 1.0),
                        );
                        final fade = Curves.easeOutCubic.transform(
                          ((t - 0.55) / 0.45).clamp(0.0, 1.0),
                        );
                        return Opacity(
                          opacity: (1 - fade).clamp(0.0, 1.0),
                          child: Transform.scale(
                            scale: 0.85 + 0.25 * pop,
                            child: child,
                          ),
                        );
                      },
                      child: Container(
                        key: const ValueKey('player-tap-feedback'),
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _feedbackIcon,
                          size: 44,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              if (_hud != null)
                IgnorePointer(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: _HudBubble(hud: _hud!),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── gestures ──────────────────────────────────────────────────────────────

  bool get _pinchEnabled {
    if (_settingsOpen || widget.drawerOpen) return false;
    final state = widget.state;
    if (state.error != null) return false;
    return state.engine == PlaybackEngine.native ||
        state.engine == PlaybackEngine.youtube;
  }

  double? _pinchDistance() {
    if (_pointers.length < 2) return null;
    final points = _pointers.values.take(2).toList(growable: false);
    return (points[0] - points[1]).distance;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_pinchEnabled) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) {
      _beginPinch();
    } else if (_pointers.length > 2 && _pinching) {
      _rebasePinch();
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    if (!_pinching) return;
    if (!_pinchEnabled) {
      _finishPinch();
      return;
    }
    final distance = _pinchDistance();
    final startDistance = _pinchStartDistance;
    if (distance == null || startDistance == null || startDistance <= 0) {
      return;
    }
    final next = resolvePlayerZoom(_pinchStartZoom * distance / startDistance);
    final last = _pinchLastReported;
    if (last != null && (next - last).abs() < 0.005) return;
    _pinchLastReported = next;
    widget.onVideoZoomChanged?.call(next);
    _updateZoomHud(next);
  }

  void _handlePointerUp(PointerUpEvent event) => _removePointer(event.pointer);

  void _handlePointerCancel(PointerCancelEvent event) =>
      _removePointer(event.pointer);

  void _removePointer(int pointer) {
    final existed = _pointers.remove(pointer) != null;
    if (!existed) return;
    if (_pinching) {
      if (_pointers.length >= 2) {
        _rebasePinch();
      } else {
        _finishPinch();
      }
      return;
    }
    if (_suppressTap && _pointers.isEmpty) {
      _armTapSuppressionRelease();
    }
  }

  void _beginPinch() {
    final distance = _pinchDistance();
    if (distance == null || distance <= 0) return;
    _pinching = true;
    _pinchStartDistance = distance;
    _pinchStartZoom = widget.videoZoom
        .clamp(kMinPlayerZoom, kMaxPlayerZoom)
        .toDouble();
    _pinchLastReported = null;
    _cancelSingleFingerInteraction();
    _updateZoomHud(_pinchStartZoom);
  }

  void _rebasePinch() {
    final distance = _pinchDistance();
    if (distance == null || distance <= 0) return;
    _pinchStartDistance = distance;
    _pinchStartZoom = widget.videoZoom
        .clamp(kMinPlayerZoom, kMaxPlayerZoom)
        .toDouble();
    _pinchLastReported = null;
  }

  void _finishPinch() {
    _pinching = false;
    _pinchStartDistance = null;
    _pinchLastReported = null;
    if (mounted) setState(() {});
    _startHudDismissTimer();
    if (_pointers.isEmpty) _armTapSuppressionRelease();
  }

  void _handlePanZoomStart(PointerPanZoomStartEvent event) {
    if (!_pinchEnabled) return;
    _panZoomStartZoom = widget.videoZoom
        .clamp(kMinPlayerZoom, kMaxPlayerZoom)
        .toDouble();
    _panZoomLastReported = null;
    _cancelSingleFingerInteraction();
    _updateZoomHud(_panZoomStartZoom!);
  }

  void _handlePanZoomUpdate(PointerPanZoomUpdateEvent event) {
    final start = _panZoomStartZoom;
    if (start == null || !_pinchEnabled) return;
    final next = resolvePlayerZoom(start * event.scale);
    final last = _panZoomLastReported;
    if (last != null && (next - last).abs() < 0.005) return;
    _panZoomLastReported = next;
    widget.onVideoZoomChanged?.call(next);
    _updateZoomHud(next);
  }

  void _handlePanZoomEnd(PointerPanZoomEndEvent event) {
    if (_panZoomStartZoom == null) return;
    _panZoomStartZoom = null;
    _panZoomLastReported = null;
    if (mounted) setState(() {});
    _startHudDismissTimer();
    _armTapSuppressionRelease();
  }

  void _cancelSingleFingerInteraction() {
    _verticalKind = null;
    _verticalStartValue = null;
    if (_scrubbing) {
      _scrubbing = false;
      _scrubPosition = 0;
    }
    if (_holdRate != null) {
      _holdRate = null;
      _hudTimer?.cancel();
      unawaited(widget.onSetRate(_rateBeforeHoldValue));
      if (_rateBeforeHold) _scheduleHide();
    }
    _suppressTap = true;
    _suppressTapTimer?.cancel();
    _hudTimer?.cancel();
  }

  void _armTapSuppressionRelease() {
    _suppressTapTimer?.cancel();
    _suppressTapTimer = Timer(const Duration(milliseconds: 120), () {
      _suppressTap = false;
    });
  }

  void _updateZoomHud(double zoom) {
    _hudTimer?.cancel();
    _hud = _Hud(
      label: formatPlayerZoom(zoom),
      icon: zoom > kMinPlayerZoom + 0.01
          ? Icons.zoom_in_rounded
          : Icons.zoom_out_rounded,
    );
    if (mounted) setState(() {});
  }

  void _startHudDismissTimer() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 700), () {
      if (!mounted || _holdRate != null || _pinching) return;
      setState(() => _hud = null);
    });
  }

  void _handleDoubleTap(Offset local, BuildContext context) {
    if (_pinching || _suppressTap) return;
    if (widget.videoZoom > kMinPlayerZoom + 0.02) {
      widget.onVideoZoomChanged?.call(kMinPlayerZoom);
      _showHud(formatPlayerZoom(kMinPlayerZoom), Icons.zoom_out_rounded);
      return;
    }
    final width = MediaQuery.sizeOf(context).width;
    if (local.dx < width * 0.35) {
      widget.onSeekBy(const Duration(seconds: -10));
      _showHud('-10s', Icons.replay_10_rounded);
    } else if (local.dx > width * 0.65) {
      widget.onSeekBy(const Duration(seconds: 10));
      _showHud('+10s', Icons.forward_10_rounded);
    } else {
      _togglePlayWithFeedback(revealControls: true);
    }
  }

  Future<void> _startHold() async {
    if (_holdRate != null || _pinching || _suppressTap) return;
    _rateBeforeHold = widget.state.playing;
    _rateBeforeHoldValue = widget.state.rate;
    _holdRate = 2.0;
    _showHud('2×', Icons.fast_forward_rounded);
    await widget.onSetRate(2.0);
  }

  Future<void> _endHold() async {
    if (_holdRate == null) return;
    _holdRate = null;
    _hudTimer?.cancel();
    await widget.onSetRate(_rateBeforeHoldValue);
    _hud = null;
    if (mounted) setState(() {});
    if (_rateBeforeHold) _scheduleHide();
  }

  void _startScrub(BuildContext context) {
    if (!_visible || _pinching) return;
    setState(() {
      _scrubbing = true;
      _scrubPosition = widget.state.progress;
    });
  }

  void _updateScrub(double dx, BuildContext context) {
    if (!_scrubbing || _pinching) return;
    final width = MediaQuery.sizeOf(context).width;
    final duration = widget.state.duration;
    final next = (_scrubPosition + dx / math.max(width, 1)).clamp(0.0, 1.0);
    setState(() => _scrubPosition = next);
    final target = duration * next;
    _hud = _Hud(label: formatDuration(target), icon: Icons.fast_rewind_rounded);
    if (mounted) setState(() {});
  }

  Future<void> _endScrub() async {
    if (!_scrubbing) return;
    final duration = widget.state.duration;
    setState(() => _scrubbing = false);
    _hud = null;
    await widget.onSeek(duration * _scrubPosition);
    _scheduleHide();
  }

  void _startVertical(DragStartDetails details, BuildContext context) {
    if (_pinching) return;
    final width = MediaQuery.sizeOf(context).width;
    // YouTube mobile: left half adjusts brightness, right half adjusts volume.
    final onLeft = details.localPosition.dx < width / 2;
    _verticalKind = onLeft
        ? _VerticalDragKind.brightness
        : _VerticalDragKind.volume;
    final baseVolume = _systems.volumeAvailable
        ? _systems.volume
        : widget.state.volume;
    _verticalStartValue = onLeft ? _systems.brightness : baseVolume;
  }

  Future<void> _toggleMute() async {
    if (_systems.volumeAvailable) {
      final ok = await _systems.toggleMute();
      if (ok) return;
    }
    if (!mounted) return;
    await widget.onSetVolume(widget.state.volume > 0 ? 0 : 1);
  }

  Future<void> _setGestureVolume(double value) async {
    if (_systems.volumeAvailable) {
      final ok = await _systems.setVolume(value);
      if (ok || !mounted) return;
    }
    await widget.onSetVolume(value);
  }

  void _updateVertical(double dy, BuildContext context) {
    final start = _verticalStartValue;
    final kind = _verticalKind;
    if (start == null || kind == null) return;
    final height = MediaQuery.sizeOf(context).height;
    final next = (start - dy / math.max(height, 1)).clamp(0.0, 1.0);
    _verticalStartValue = next;
    final l10n = context.playerL10n;
    switch (kind) {
      case _VerticalDragKind.brightness:
        unawaited(_systems.setBrightness(next));
        _hud = _Hud(
          label: l10n.playerBrightness,
          icon: next < 0.34
              ? Icons.brightness_low_rounded
              : next < 0.67
              ? Icons.brightness_medium_rounded
              : Icons.brightness_high_rounded,
          level: next,
        );
      case _VerticalDragKind.volume:
        unawaited(_setGestureVolume(next));
        _hud = _Hud(
          label: l10n.playerVolume,
          icon: Icons.volume_up_rounded,
          level: next,
          volume: next,
        );
    }
    if (mounted) setState(() {});
  }

  void _endVertical() {
    _verticalKind = null;
    _verticalStartValue = null;
    _hud = null;
    if (mounted) setState(() {});
  }

  void _showHud(String label, IconData icon) {
    _hud = _Hud(label: label, icon: icon);
    if (mounted) setState(() {});
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 700), () {
      // Hold-to-2x keeps its badge visible until the pointer is released.
      if (!mounted || _holdRate != null) return;
      setState(() => _hud = null);
    });
  }
}

enum _VerticalDragKind { brightness, volume }

class _Hud {
  const _Hud({
    required this.label,
    required this.icon,
    this.level,
    this.volume,
  });
  final String label;
  final IconData icon;

  /// Non-null for brightness/volume gestures: a small progress bar replaces
  /// the percentage text, matching YouTube's mobile gesture HUD.
  final double? level;

  /// When set, renders the YouTube-style speaker glyph at this level instead
  /// of [icon].
  final double? volume;
}

class _HudBubble extends StatelessWidget {
  const _HudBubble({required this.hud});

  final _Hud hud;

  @override
  Widget build(BuildContext context) {
    final level = hud.level;
    return Semantics(
      label: level == null
          ? hud.label
          : '${hud.label} ${(level * 100).round()}%',
      child: Container(
        margin: const EdgeInsets.only(top: 72),
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: context.playerTheme.glassTint,
          borderRadius: BorderRadius.circular(context.playerTheme.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hud.volume != null)
              _YoutubeVolumeIcon(volume: hud.volume!, muted: false, size: 20)
            else
              Icon(hud.icon, size: 20, color: Colors.white),
            const SizedBox(width: 10),
            if (level == null)
              Text(
                hud.label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  shadows: [Shadow(color: Colors.black, blurRadius: 3)],
                ),
              )
            else
              SizedBox(
                width: 104,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: level.clamp(0.0, 1.0),
                    minHeight: 4,
                    backgroundColor: Colors.white.withValues(alpha: 0.28),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Renders the active caption cue(s) above the controls, YouTube-style.
class _Captions extends StatelessWidget {
  const _Captions({
    required this.state,
    required this.position,
    required this.visible,
    required this.style,
    this.isFullscreen = false,
  });

  final PlayerStateView state;
  final Duration position;
  final bool visible;
  final CaptionStyle style;
  final bool isFullscreen;

  @override
  Widget build(BuildContext context) {
    if (state.cues.isEmpty || state.subtitleTrackId == null) {
      return const SizedBox.shrink();
    }
    final active = <String>[];
    for (final cue in state.cues) {
      if (cue.contains(position)) active.add(cue.text);
    }
    if (active.isEmpty) return const SizedBox.shrink();

    final compact = isCompactPlayerLayout(MediaQuery.sizeOf(context));
    final baseSize = compact ? 16.0 : 20.0;
    final fontSize = baseSize * style.fontSizeScale;
    final bottomPadding = visible
        ? (compact
              ? (isFullscreen ? 124.0 : 106.0)
              : (isFullscreen ? 130.0 : 114.0))
        : 26.0;
    return IgnorePointer(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 48,
          0,
          compact ? 16 : 48,
          bottomPadding,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            key: const ValueKey('player-caption-window'),
            padding: EdgeInsets.all(style.windowOpacity > 0 ? 3 : 0),
            decoration: BoxDecoration(
              color: style.windowColor.withValues(
                alpha: style.windowOpacity.clamp(0.0, 1.0),
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: style.backgroundColor.withValues(
                  alpha: style.backgroundOpacity.clamp(0.0, 1.0),
                ),
                borderRadius: BorderRadius.circular(4),
              ),
              child: _CaptionText(
                text: active.join('\n'),
                style: style,
                fontSize: fontSize,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the cue with the chosen font, color and edge treatment. `outline`
/// layers a stroked copy behind the fill because Flutter cannot paint both a
/// foreground stroke and a fill from one `Text` widget.
class _CaptionText extends StatelessWidget {
  const _CaptionText({
    required this.text,
    required this.style,
    required this.fontSize,
  });

  final String text;
  final CaptionStyle style;
  final double fontSize;

  TextStyle _baseStyle({
    Color? color,
    Paint? foreground,
    List<Shadow>? shadows,
  }) => TextStyle(
    fontFamily: style.fontFamily,
    fontFamilyFallback: style.fontFamilyFallback,
    fontFeatures: style.fontFeatures,
    fontSize: fontSize,
    height: 1.32,
    fontWeight: FontWeight.w500,
    color: color,
    foreground: foreground,
    shadows: shadows,
  );

  @override
  Widget build(BuildContext context) {
    final shadows = switch (style.edge) {
      CaptionEdge.none || CaptionEdge.outline => null,
      CaptionEdge.dropShadow => const [
        Shadow(color: Colors.black, blurRadius: 2, offset: Offset(0, 1)),
      ],
      CaptionEdge.raised => [
        Shadow(
          color: Colors.black.withValues(alpha: 0.9),
          blurRadius: 1,
          offset: const Offset(0, 2),
        ),
        Shadow(
          color: Colors.white.withValues(alpha: 0.45),
          blurRadius: 1,
          offset: const Offset(0, -1),
        ),
      ],
      CaptionEdge.depressed => [
        Shadow(
          color: Colors.black.withValues(alpha: 0.9),
          blurRadius: 1,
          offset: const Offset(0, -2),
        ),
        Shadow(
          color: Colors.white.withValues(alpha: 0.45),
          blurRadius: 1,
          offset: const Offset(0, 1),
        ),
      ],
    };
    final fill = _baseStyle(color: style.textColor, shadows: shadows);
    if (style.edge != CaptionEdge.outline) {
      return Text(text, textAlign: TextAlign.center, style: fill);
    }
    final stroke = _baseStyle(
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, fontSize * 0.14)
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black,
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        Text(text, textAlign: TextAlign.center, style: stroke),
        Text(text, textAlign: TextAlign.center, style: fill),
      ],
    );
  }
}

class _Chrome extends StatelessWidget {
  const _Chrome({
    required this.detail,
    required this.groupIndex,
    required this.episodeIndex,
    required this.state,
    required this.episode,
    required this.selectedSourceUrl,
    required this.onBack,
    required this.showBackButton,
    required this.onTogglePlay,
    required this.onSeekBy,
    required this.onSeek,
    required this.volume,
    required this.muted,
    required this.onToggleMute,
    required this.onOffsetChanged,
    required this.onToggleDub,
    required this.onToggleSubtitles,
    required this.autoplayEnabled,
    required this.onToggleAutoplay,
    required this.onOpenSettings,
    required this.onOpenSourceSettings,
    required this.settingsOpen,
    required this.onSelectEpisode,
    required this.onSelectSource,
    required this.onOpenDrawer,
    required this.isFullscreen,
    required this.onToggleFullscreen,
    required this.onInteraction,
    required this.scrubbing,
    required this.scrubPosition,
    required this.timelineHovered,
    required this.onTimelineHoverChanged,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    this.actions = const [],
  });

  /// Both real engines expose a clock; only the external fallback has no
  /// transport at all.
  bool get _transportAvailable => state.engine != PlaybackEngine.external;

  final PlayerMediaDetail detail;
  final int groupIndex;
  final int episodeIndex;
  final PlayerStateView state;
  final PlayerEpisode? episode;
  final String? selectedSourceUrl;
  final VoidCallback onBack;
  final bool showBackButton;
  final VoidCallback onTogglePlay;
  final Future<void> Function(Duration delta) onSeekBy;
  final Future<void> Function(Duration position) onSeek;
  final double volume;
  final bool muted;
  final Future<void> Function() onToggleMute;
  final Future<void> Function(int offsetMs) onOffsetChanged;
  final Future<void> Function(bool enabled) onToggleDub;
  final Future<void> Function() onToggleSubtitles;
  final bool autoplayEnabled;
  final VoidCallback onToggleAutoplay;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSourceSettings;
  final bool settingsOpen;
  final void Function(PlayerEpisode episode, int groupIndex) onSelectEpisode;
  final Future<void> Function(PlayerSource source) onSelectSource;
  final VoidCallback onOpenDrawer;
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onInteraction;
  final bool scrubbing;
  final double scrubPosition;
  final bool timelineHovered;
  final ValueChanged<bool> onTimelineHoverChanged;
  final VoidCallback onScrubStart;
  final ValueChanged<double> onScrubUpdate;
  final VoidCallback onScrubEnd;
  final List<PlayerOverlayAction> actions;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactPlayerLayout(MediaQuery.sizeOf(context));
    // YouTube enlarges its control chrome in fullscreen ("big mode"); keep the
    // measured windowed sizes and bump them slightly when fullscreen.
    final scale = isFullscreen ? 1.15 : 1.0;
    final group = groupIndex < detail.groups.length
        ? detail.groups[groupIndex]
        : null;

    final subtitlesActive =
        state.subtitleTrackId != null || state.subtitleLoading;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (compact)
          const IgnorePointer(
            child: DecoratedBox(
              key: ValueKey('player-chrome-scrim'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.0, 0.28, 0.62, 1.0],
                  colors: [
                    Color(0xB8000000),
                    Color(0x00000000),
                    Color(0x00000000),
                    Color(0xC2000000),
                  ],
                ),
              ),
              child: SizedBox.expand(),
            ),
          ),
        SafeArea(
          child: Column(
            children: [
              _TopBar(
                title: detail.card.title,
                subtitle: [
                  if (episode != null) episode!.label,
                  if (group != null) group.displayNameSync,
                ].join(' • '),
                onBack: onBack,
                showBackButton: showBackButton,
                compact: compact,
                isFullscreen: isFullscreen,
                scale: scale,
                onOpenDrawer: onOpenDrawer,
                autoplayEnabled: autoplayEnabled,
                onToggleAutoplay: onToggleAutoplay,
                hasSubtitles: state.subtitles.isNotEmpty,
                subtitlesActive: subtitlesActive,
                onToggleSubtitles: onToggleSubtitles,
                settingsOpen: settingsOpen,
                onOpenSettings: onOpenSettings,
              ),
              const Spacer(),
              if (_transportAvailable &&
                  (state.buffering || (!scrubbing && compact)))
                _CenterControls(
                  playing: state.playing,
                  buffering: state.buffering,
                  showButtons: compact,
                  onTogglePlay: onTogglePlay,
                  onSeekBy: onSeekBy,
                  compact: compact,
                  scale: scale,
                ),
              const Spacer(),
              if (isFullscreen && actions.isNotEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 8 : 16,
                    0,
                    compact ? 8 : 16,
                    6,
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(
                      key: const ValueKey('player-fullscreen-actions'),
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: _FullscreenActionGroup(
                        actions: actions,
                        scale: scale,
                        onPressed: (action) {
                          onInteraction();
                          action.onPressed();
                        },
                      ),
                    ),
                  ),
                ),
              _BottomBar(
                state: state,
                episode: episode,
                group: group,
                compact: compact,
                scale: scale,
                scrubbing: scrubbing,
                scrubPosition: scrubPosition,
                timelineHovered: timelineHovered,
                onTimelineHoverChanged: onTimelineHoverChanged,
                onScrubStart: onScrubStart,
                onScrubUpdate: onScrubUpdate,
                onScrubEnd: onScrubEnd,
                onTogglePlay: onTogglePlay,
                onSeek: onSeek,
                volume: volume,
                muted: muted,
                onToggleMute: onToggleMute,
                onOffsetChanged: onOffsetChanged,
                onToggleDub: onToggleDub,
                onToggleSubtitles: onToggleSubtitles,
                autoplayEnabled: autoplayEnabled,
                onToggleAutoplay: onToggleAutoplay,
                onOpenSettings: onOpenSettings,
                onOpenSourceSettings: onOpenSourceSettings,
                settingsOpen: settingsOpen,
                onSelectSource: onSelectSource,
                onOpenDrawer: onOpenDrawer,
                isFullscreen: isFullscreen,
                onToggleFullscreen: onToggleFullscreen,
                onInteraction: onInteraction,
                onSelectEpisode: onSelectEpisode,
                groupIndex: groupIndex,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.onBack,
    required this.showBackButton,
    required this.compact,
    required this.isFullscreen,
    required this.scale,
    required this.onOpenDrawer,
    required this.autoplayEnabled,
    required this.onToggleAutoplay,
    required this.hasSubtitles,
    required this.subtitlesActive,
    required this.onToggleSubtitles,
    required this.settingsOpen,
    required this.onOpenSettings,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;
  final bool showBackButton;
  final bool compact;
  final bool isFullscreen;
  final double scale;
  final VoidCallback onOpenDrawer;
  final bool autoplayEnabled;
  final VoidCallback onToggleAutoplay;
  final bool hasSubtitles;
  final bool subtitlesActive;
  final Future<void> Function() onToggleSubtitles;
  final bool settingsOpen;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final titleScale = math.min(scale, 1.25);
    final showLeading = showBackButton && !isFullscreen;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 4 : 12 * titleScale,
        4 * scale,
        compact ? 4 : 12 * titleScale,
        0,
      ),
      child: Row(
        children: [
          // The back/chevron button is flexed inside the header text block so
          // long titles truncate alongside it instead of pushing actions out.
          Expanded(
            child: Row(
              children: [
                if (showLeading) ...[
                  _GlassIconButton(
                    key: const ValueKey('player-header-back'),
                    onPressed: onBack,
                    icon: compact
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.arrow_back_rounded,
                    size: 24 * titleScale,
                    tooltip: context.playerL10n.actionBack,
                    plain: compact,
                  ),
                  SizedBox(width: compact ? 2 : 6),
                ] else
                  SizedBox(width: compact ? 2 : 8),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: 6 * titleScale,
                      left: compact ? 4 : 8 * titleScale,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16 * titleScale,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            shadows: const [
                              Shadow(color: Colors.black, blurRadius: 3),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5 * titleScale,
                            color: Colors.white70,
                            shadows: const [
                              Shadow(color: Colors.black, blurRadius: 3),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (compact) ...[
            _AutoplaySwitch(
              value: autoplayEnabled,
              onChanged: onToggleAutoplay,
              tooltip: autoplayEnabled
                  ? context.playerL10n.playerAutoplayOnTooltip
                  : context.playerL10n.playerAutoplayOffTooltip,
            ),
            if (hasSubtitles)
              _GlassIconButton(
                key: const ValueKey('player-top-subtitles'),
                onPressed: () => unawaited(onToggleSubtitles()),
                icon: subtitlesActive
                    ? Icons.closed_caption_rounded
                    : Icons.closed_caption_off_outlined,
                size: 22 * titleScale,
                tooltip: subtitlesActive
                    ? context.playerL10n.playerSubtitlesOnTooltip
                    : context.playerL10n.playerSubtitlesOffTooltip,
                plain: true,
              ),
            _GlassIconButton(
              key: const ValueKey('player-top-settings'),
              onPressed: onOpenSettings,
              icon: settingsOpen
                  ? Icons.settings_rounded
                  : Icons.settings_outlined,
              size: 22 * titleScale,
              tooltip: context.playerL10n.playerSettingsTooltip,
              plain: true,
            ),
            const SizedBox(width: 2),
          ],
          _GlassIconButton(
            onPressed: onOpenDrawer,
            icon: Icons.playlist_play_outlined,
            size: 24 * titleScale,
            tooltip: context.playerL10n.playerEpisodesTooltip,
            plain: compact,
          ),
        ],
      ),
    );
  }
}

/// Round translucent glass button used on the top chrome, matching YouTube's
/// modern floating player controls.
class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.size,
    required this.tooltip,
    this.plain = false,
  });

  final VoidCallback onPressed;
  final IconData icon;
  final double size;
  final String tooltip;

  /// Compact top-bar controls render as bare icons so adjacent buttons read
  /// as a spaced icon row instead of touching translucent discs.
  final bool plain;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: size, color: Colors.white),
      color: Colors.white,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      style: IconButton.styleFrom(
        backgroundColor: plain
            ? Colors.transparent
            : context.playerTheme.glassTint,
        foregroundColor: Colors.white,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        shape: const CircleBorder(),
        hoverColor: context.playerTheme.tonalHover,
        highlightColor: context.playerTheme.tonalHover,
        splashFactory: plain ? NoSplash.splashFactory : null,
      ),
    );
  }
}

/// Material [AnimatedIcon] that morphs between play and pause instead of
/// swapping two static glyphs.
class _AnimatedPlayPauseIcon extends StatelessWidget {
  const _AnimatedPlayPauseIcon({required this.playing, required this.size});

  /// `true` renders the pause glyph (video is playing), `false` the play glyph.
  final bool playing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final target = playing ? 1.0 : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: target, end: target),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => AnimatedIcon(
        icon: AnimatedIcons.play_pause,
        progress: AlwaysStoppedAnimation<double>(value),
        size: size,
        color: Colors.white,
      ),
    );
  }
}

class _CenterControls extends StatelessWidget {
  const _CenterControls({
    required this.playing,
    required this.buffering,
    required this.showButtons,
    required this.onTogglePlay,
    required this.onSeekBy,
    required this.compact,
    required this.scale,
  });

  final bool playing;
  final bool buffering;
  final bool showButtons;
  final VoidCallback onTogglePlay;
  final Future<void> Function(Duration delta) onSeekBy;
  final bool compact;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final iconSize = (compact ? 54.0 : 66.0) * scale;
    final sideSize = (compact ? 42.0 : 48.0) * scale;
    final spinner = SizedBox(
      width: iconSize,
      height: iconSize,
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: CircularProgressIndicator(
          strokeWidth: 2.6,
          valueColor: AlwaysStoppedAnimation(Colors.white),
        ),
      ),
    );
    if (!showButtons) {
      return buffering ? spinner : const SizedBox.shrink();
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CircleButton(
          icon: Icons.replay_10_rounded,
          size: sideSize,
          onTap: () => onSeekBy(const Duration(seconds: -10)),
        ),
        SizedBox(width: 26 * scale),
        buffering
            ? spinner
            : SizedBox(
                width: iconSize,
                height: iconSize,
                child: IconButton.filled(
                  onPressed: onTogglePlay,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.42),
                    foregroundColor: Colors.white,
                  ),
                  iconSize: iconSize * 0.5,
                  icon: _AnimatedPlayPauseIcon(
                    playing: playing,
                    size: iconSize * 0.5,
                  ),
                ),
              ),
        SizedBox(width: 26 * scale),
        _CircleButton(
          icon: Icons.forward_10_rounded,
          size: sideSize,
          onTap: () => onSeekBy(const Duration(seconds: 10)),
        ),
      ],
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    this.size = 44,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      onTap: onTap,
      radius: size * 0.7,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.36),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: size * 0.46, color: Colors.white),
      ),
    );
  }
}

/// Small icon button used by the YouTube-style bottom bar.
///
/// Measured from YouTube's desktop player: regular buttons are 48x40, play and
/// volume are 40x40, and every icon is 24px.
/// iOS-style pill switch whose white thumb carries a play glyph, used for the
/// autoplay control on both mobile (top bar) and desktop (bottom bar).
class _AutoplaySwitch extends StatelessWidget {
  const _AutoplaySwitch({
    required this.value,
    required this.onChanged,
    required this.tooltip,
    this.icon = Icons.play_arrow_rounded,
    this.switchKey = const ValueKey('player-autoplay-switch'),
    this.trackKeyPrefix = 'player-autoplay-track',
    this.thumbKey = const ValueKey('player-autoplay-thumb'),
  });

  final bool value;
  final VoidCallback onChanged;
  final String tooltip;
  final IconData icon;
  final Key switchKey;
  final String trackKeyPrefix;
  final Key thumbKey;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: value,
        label: tooltip,
        child: GestureDetector(
          key: switchKey,
          behavior: HitTestBehavior.opaque,
          onTap: onChanged,
          child: SizedBox(
            width: 40,
            height: 36,
            child: Center(
              child: AnimatedContainer(
                key: ValueKey('$trackKeyPrefix-${value ? 'on' : 'off'}'),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: 36,
                height: 20,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: value
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: value
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    key: thumbKey,
                    width: 16,
                    height: 16,
                    decoration: const BoxDecoration(
                      color: Color(0xFF0F0F0F),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 11, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SkipPrompt extends StatelessWidget {
  const _SkipPrompt({
    super.key,
    required this.segment,
    required this.compact,
    required this.onSkip,
    required this.onDismiss,
  });

  final SkipSegment segment;
  final bool compact;
  final VoidCallback onSkip;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = context.playerL10n;
    final title = segment.kind == SkipSegmentKind.intro
        ? l10n.playerSkipIntro
        : l10n.playerSkipOutro;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(context.playerTheme.pillRadius),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              key: const ValueKey('player-skip-prompt'),
              height: compact ? 44 : 46,
              padding: EdgeInsets.only(
                left: compact ? 12 : 14,
                right: compact ? 2 : 4,
              ),
              decoration: BoxDecoration(
                color: context.playerTheme.glassTint,
                borderRadius: BorderRadius.circular(
                  context.playerTheme.pillRadius,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.skip_next_rounded,
                    size: compact ? 18 : 20,
                    color: context.playerTheme.skipSegmentColor,
                  ),
                  SizedBox(width: compact ? 8 : 10),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: compact ? 11.5 : 12,
                          height: 1.15,
                          fontWeight: FontWeight.w500,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        l10n.playerSkipPrompt,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: compact ? 13.5 : 14.5,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(width: compact ? 10 : 12),
                  FilledButton(
                    key: const ValueKey('player-skip-action'),
                    onPressed: onSkip,
                    style: FilledButton.styleFrom(
                      backgroundColor: context.playerTheme.skipSegmentColor,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 12 : 14,
                      ),
                      minimumSize: Size(0, compact ? 30 : 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const StadiumBorder(),
                      visualDensity: VisualDensity.compact,
                      textStyle: TextStyle(
                        fontSize: compact ? 13.5 : 14,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                      ),
                    ),
                    child: Text(l10n.playerSkipAction),
                  ),
                  SizedBox(width: compact ? 2 : 4),
                  IconButton(
                    key: const ValueKey('player-skip-dismiss'),
                    onPressed: onDismiss,
                    tooltip: l10n.playerSkipDismiss,
                    icon: Icon(Icons.close_rounded, size: compact ? 16 : 17),
                    color: Colors.white70,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 30,
                      height: 30,
                    ),
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Speaker glyph traced from YouTube's player artwork: a solid speaker with
/// a small inner ripple at low volume and a matching outer ripple at normal
/// volume, plus the crossed-out mute shape.
class _YoutubeVolumeIcon extends StatelessWidget {
  const _YoutubeVolumeIcon({
    super.key,
    required this.volume,
    required this.muted,
    this.size = 24,
  });

  final double volume;
  final bool muted;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _YoutubeVolumePainter(volume: volume, muted: muted),
      ),
    );
  }
}

class _YoutubeVolumePainter extends CustomPainter {
  const _YoutubeVolumePainter({required this.volume, required this.muted});

  final double volume;
  final bool muted;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final scale = math.min(size.width, size.height) / 24.0;
    canvas.save();
    canvas.translate(
      (size.width - 24 * scale) / 2,
      (size.height - 24 * scale) / 2,
    );
    canvas.scale(scale);

    if (muted || volume <= 0.001) {
      canvas.drawPath(_mutePath(), paint);
      canvas.restore();
      return;
    }

    canvas.drawPath(_speakerPath(), paint);
    // YouTube switches from one ripple to two around half volume.
    canvas.drawPath(_smallRipplePath(), paint);
    if (volume >= 0.5) {
      canvas.drawPath(_bigRipplePath(), paint);
    }
    canvas.restore();
  }

  Path _speakerPath() => Path()
    ..moveTo(2, 15)
    ..lineTo(6, 15)
    ..lineTo(11, 20)
    ..lineTo(11, 4)
    ..lineTo(6, 9)
    ..lineTo(2, 9)
    ..close();

  Path _smallRipplePath() => Path()
    ..moveTo(13, 8)
    ..lineTo(13, 16)
    ..cubicTo(14.48, 15.32, 15.5, 13.77, 15.5, 12)
    ..cubicTo(15.5, 10.26, 14.48, 8.74, 13, 8)
    ..close();

  Path _bigRipplePath() => Path()
    ..moveTo(13, 5.29)
    ..cubicTo(15.89, 6.15, 18, 8.83, 18, 12)
    ..cubicTo(18, 15.17, 15.89, 17.85, 13, 18.71)
    ..lineTo(13, 20.77)
    ..cubicTo(17.01, 19.86, 20, 16.28, 20, 12)
    ..cubicTo(20, 7.72, 17.01, 4.14, 13, 3.23)
    ..lineTo(13, 5.29)
    ..close();

  Path _mutePath() {
    final path = Path();
    // Speaker body cut by the diagonal slash.
    path
      ..moveTo(3.25, 2.98)
      ..lineTo(1.98, 4.24)
      ..lineTo(6.70, 8.97)
      ..lineTo(1.98, 8.97)
      ..lineTo(1.98, 14.97)
      ..lineTo(5.98, 14.97)
      ..lineTo(10.98, 19.97)
      ..lineTo(10.98, 13.24)
      ..lineTo(15.23, 17.49)
      ..cubicTo(14.56, 18.01, 13.81, 18.42, 12.98, 18.67)
      ..lineTo(12.98, 20.73)
      ..cubicTo(14.36, 20.42, 15.61, 19.78, 16.67, 18.92)
      ..lineTo(18.71, 20.97)
      ..lineTo(19.98, 19.70)
      ..lineTo(10.98, 10.70)
      ..lineTo(3.26, 2.98)
      ..close();
    // Right-side slashed ripple fragments.
    path
      ..moveTo(15.48, 11.98)
      ..cubicTo(15.48, 10.21, 14.46, 8.69, 12.98, 7.95)
      ..lineTo(12.98, 10.16)
      ..lineTo(15.43, 12.61)
      ..cubicTo(15.46, 12.41, 15.48, 12.20, 15.48, 11.98)
      ..close()
      ..moveTo(17.98, 11.98)
      ..cubicTo(17.98, 12.92, 17.78, 13.80, 17.44, 14.62)
      ..lineTo(18.95, 16.13)
      ..cubicTo(19.61, 14.89, 19.98, 13.48, 19.98, 11.98)
      ..cubicTo(19.98, 7.70, 16.99, 4.12, 12.98, 3.22)
      ..lineTo(12.98, 5.27)
      ..cubicTo(15.87, 6.13, 17.98, 8.81, 17.98, 11.98)
      ..close()
      ..moveTo(10.97, 3.97)
      ..lineTo(8.88, 6.05)
      ..lineTo(10.97, 8.14)
      ..lineTo(10.97, 3.98)
      ..close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _YoutubeVolumePainter oldDelegate) =>
      oldDelegate.volume != volume || oldDelegate.muted != muted;
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    this.icon,
    this.iconWidget,
    this.playing,
    required this.onPressed,
    this.tooltip,
    this.width = 48,
    this.scale = 1.0,
  }) : assert(icon != null || iconWidget != null || playing != null);

  final IconData? icon;

  /// Custom glyph shown instead of [icon] (for example the YouTube-style
  /// volume speaker whose wave count follows the current volume).
  final Widget? iconWidget;

  /// When non-null, renders an animated play/pause icon instead of [icon].
  final bool? playing;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double width;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final boxWidth = width * scale;
    final boxHeight = 40 * scale;
    final Widget childIcon = playing != null
        ? _AnimatedPlayPauseIcon(playing: playing!, size: 24 * scale)
        : iconWidget ?? Icon(icon, size: 24 * scale, color: Colors.white);
    return SizedBox(
      width: boxWidth,
      height: boxHeight,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: childIcon,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(
          width: boxWidth,
          height: boxHeight,
        ),
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.zero,
          shape: const CircleBorder(),
          foregroundColor: Colors.white,
          hoverColor: context.playerTheme.tonalBackground,
          highlightColor: context.playerTheme.tonalHover,
        ),
      ),
    );
  }
}

/// Translucent capsule that groups adjacent player controls the way modern
/// YouTube's glass pill buttons do.
class _PillGroup extends StatelessWidget {
  const _PillGroup({required this.children, required this.scale});

  final List<Widget> children;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40 * scale,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.playerTheme.glassTint,
          borderRadius: BorderRadius.circular(context.playerTheme.pillRadius),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4 * scale),
          child: Row(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}

class _FullscreenActionGroup extends StatelessWidget {
  const _FullscreenActionGroup({
    required this.actions,
    required this.scale,
    required this.onPressed,
  });

  final List<PlayerOverlayAction> actions;
  final double scale;
  final ValueChanged<PlayerOverlayAction> onPressed;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(context.playerTheme.pillRadius);
    return SizedBox(
      height: 40 * scale,
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.playerTheme.glassTint,
              borderRadius: radius,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4 * scale),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final action in actions)
                    _FullscreenActionButton(
                      action: action,
                      scale: scale,
                      onTap: () => onPressed(action),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FullscreenActionButton extends StatelessWidget {
  const _FullscreenActionButton({
    required this.action,
    required this.scale,
    required this.onTap,
  });

  final PlayerOverlayAction action;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = action.active
        ? context.playerTheme.progressColor
        : Colors.white;
    final size = 36 * scale;
    return Tooltip(
      message: action.label,
      child: Semantics(
        button: true,
        label: action.label,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            hoverColor: context.playerTheme.tonalHover,
            highlightColor: context.playerTheme.tonalHover,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(action.icon, size: 21 * scale, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.state,
    required this.episode,
    required this.group,
    required this.compact,
    required this.scale,
    required this.scrubbing,
    required this.scrubPosition,
    required this.timelineHovered,
    required this.onTimelineHoverChanged,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    required this.onTogglePlay,
    required this.onSeek,
    required this.volume,
    required this.muted,
    required this.onToggleMute,
    required this.onOffsetChanged,
    required this.onToggleDub,
    required this.onToggleSubtitles,
    required this.autoplayEnabled,
    required this.onToggleAutoplay,
    required this.onOpenSettings,
    required this.onOpenSourceSettings,
    required this.settingsOpen,
    required this.onSelectSource,
    required this.onOpenDrawer,
    required this.isFullscreen,
    required this.onToggleFullscreen,
    required this.onInteraction,
    required this.onSelectEpisode,
    required this.groupIndex,
  });

  final PlayerStateView state;
  final PlayerEpisode? episode;
  final PlayerGroup? group;
  final bool compact;
  final double scale;
  final bool scrubbing;
  final double scrubPosition;
  final bool timelineHovered;
  final ValueChanged<bool> onTimelineHoverChanged;
  final VoidCallback onScrubStart;
  final ValueChanged<double> onScrubUpdate;
  final VoidCallback onScrubEnd;
  final VoidCallback onTogglePlay;
  final Future<void> Function(Duration position) onSeek;
  final double volume;
  final bool muted;
  final Future<void> Function() onToggleMute;
  final Future<void> Function(int offsetMs) onOffsetChanged;
  final Future<void> Function(bool enabled) onToggleDub;
  final Future<void> Function() onToggleSubtitles;
  final bool autoplayEnabled;
  final VoidCallback onToggleAutoplay;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSourceSettings;
  final bool settingsOpen;
  final Future<void> Function(PlayerSource source) onSelectSource;
  final VoidCallback onOpenDrawer;
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onInteraction;
  final void Function(PlayerEpisode episode, int groupIndex) onSelectEpisode;
  final int groupIndex;

  Duration get _shownPosition =>
      scrubbing ? state.duration * scrubPosition : state.position;

  Widget _heatmapSlot(bool active, {bool collapseWhenHidden = false}) {
    if (state.heatmap.isEmpty || state.duration.inMilliseconds <= 0) {
      return const SizedBox.shrink();
    }
    final height = 32.0 * math.min<double>(scale, 1.15);
    return AnimatedContainer(
      key: const ValueKey('player-replay-heatmap-slot'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      height: collapseWhenHidden && !active ? 0.0 : height,
      child: IgnorePointer(
        child: AnimatedOpacity(
          key: const ValueKey('player-replay-heatmap-fade'),
          opacity: active ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedSlide(
            offset: active ? Offset.zero : const Offset(0, 0.14),
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: SizedBox.expand(
              key: const ValueKey('player-replay-heatmap'),
              child: CustomPaint(
                painter: _HeatmapPainter(
                  buckets: state.heatmap,
                  durationMs: state.duration.inMilliseconds,
                  progress: (scrubbing ? scrubPosition : state.progress).clamp(
                    0.0,
                    1.0,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasDub = episode?.sources.any((s) => s.hasDub) ?? false;
    final hasSubtitles = state.subtitles.isNotEmpty;
    final subtitlesActive =
        state.subtitleTrackId != null || state.subtitleLoading;
    final timeLabel = TextStyle(
      fontSize: (compact ? 12.5 : 15.0) * scale,
      fontWeight: FontWeight.w500,
      color: Colors.white.withValues(alpha: 0.92),
      fontFeatures: const [FontFeature.tabularFigures()],
      shadows: const [Shadow(color: Colors.black, blurRadius: 2)],
    );
    final barWidth = compact ? 40.0 : 48.0;
    final heatmapActive = scrubbing || timelineHovered;
    final bottomPadding = isFullscreen
        ? (compact ? 18.0 : 16.0)
        : (compact ? 2.0 : 8.0);
    final timePill = Container(
      height: 40 * scale,
      padding: EdgeInsets.symmetric(horizontal: 10 * scale),
      decoration: BoxDecoration(
        color: context.playerTheme.glassTint,
        borderRadius: BorderRadius.circular(context.playerTheme.pillRadius),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          '${formatDuration(_shownPosition)} / ${formatDuration(state.duration)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: timeLabel,
        ),
      ),
    );
    final fullscreenButton = _BarButton(
      icon: isFullscreen
          ? Icons.fullscreen_exit_outlined
          : Icons.fullscreen_outlined,
      width: barWidth,
      scale: scale,
      onPressed: () {
        onToggleFullscreen();
        onInteraction();
      },
      tooltip: isFullscreen
          ? context.playerL10n.playerExitFullscreenTooltip
          : context.playerL10n.playerFullscreenTooltip,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 6 : 12,
        0,
        compact ? 4 : 12,
        bottomPadding,
      ),
      child: Column(
        key: const ValueKey('player-bottom-bar'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (compact) ...[
            // Mobile/tablet web layout: only the timestamp and fullscreen
            // remain in the bottom row; transport lives in the center.
            Row(
              key: const ValueKey('player-compact-controls'),
              children: [
                timePill,
                const Spacer(),
                _PillGroup(scale: scale, children: [fullscreenButton]),
              ],
            ),
            _heatmapSlot(heatmapActive, collapseWhenHidden: true),
            _SeekBar(
              state: state,
              scale: scale,
              scrubbing: scrubbing,
              scrubPosition: scrubPosition,
              chapters: state.chapters,
              storyboard: state.storyboard,
              onTimelineHoverChanged: onTimelineHoverChanged,
              onScrubStart: onScrubStart,
              onScrubUpdate: onScrubUpdate,
              onScrubEnd: onScrubEnd,
              onSeek: onSeek,
            ),
          ] else ...[
            _heatmapSlot(heatmapActive),
            _SeekBar(
              state: state,
              scale: scale,
              scrubbing: scrubbing,
              scrubPosition: scrubPosition,
              chapters: state.chapters,
              storyboard: state.storyboard,
              onTimelineHoverChanged: onTimelineHoverChanged,
              onScrubStart: onScrubStart,
              onScrubUpdate: onScrubUpdate,
              onScrubEnd: onScrubEnd,
              onSeek: onSeek,
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                _PillGroup(
                  scale: scale,
                  children: [
                    _BarButton(
                      playing: state.playing,
                      width: 40,
                      scale: scale,
                      onPressed: () {
                        onTogglePlay();
                        onInteraction();
                      },
                      tooltip: context.playerL10n.playerPlayPauseTooltip,
                    ),
                    _BarButton(
                      iconWidget: _YoutubeVolumeIcon(
                        key: ValueKey(
                          'player-volume-icon-${muted || volume <= 0.001
                              ? 'muted'
                              : volume < 0.5
                              ? 'low'
                              : 'high'}',
                        ),
                        volume: volume,
                        muted: muted,
                        size: 24 * scale,
                      ),
                      width: 40,
                      scale: scale,
                      onPressed: () async {
                        await onToggleMute();
                        onInteraction();
                      },
                      tooltip: context.playerL10n.playerMuteTooltip,
                    ),
                  ],
                ),
                SizedBox(width: compact ? 6 : 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: timePill,
                  ),
                ),
                _PillGroup(
                  scale: scale,
                  children: [
                    if (hasDub)
                      _DubControls(
                        state: state,
                        onToggleDub: onToggleDub,
                        onOffsetChanged: onOffsetChanged,
                        onInteraction: onInteraction,
                        compact: compact,
                        scale: scale,
                      ),
                    if (!compact)
                      _AutoplaySwitch(
                        value: autoplayEnabled,
                        onChanged: () {
                          onToggleAutoplay();
                          onInteraction();
                        },
                        tooltip: autoplayEnabled
                            ? context.playerL10n.playerAutoplayOnTooltip
                            : context.playerL10n.playerAutoplayOffTooltip,
                      ),
                    if (hasSubtitles)
                      _BarButton(
                        icon: subtitlesActive
                            ? Icons.closed_caption_rounded
                            : Icons.closed_caption_off_outlined,
                        width: barWidth,
                        scale: scale,
                        onPressed: () async {
                          await onToggleSubtitles();
                          onInteraction();
                        },
                        tooltip: subtitlesActive
                            ? context.playerL10n.playerSubtitlesOnTooltip
                            : context.playerL10n.playerSubtitlesOffTooltip,
                      ),
                    _BarButton(
                      icon: settingsOpen
                          ? Icons.settings_rounded
                          : Icons.settings_outlined,
                      width: barWidth,
                      scale: scale,
                      onPressed: () {
                        onOpenSettings();
                        onInteraction();
                      },
                      tooltip: context.playerL10n.playerSettingsTooltip,
                    ),
                    if (!compact && group != null && group!.episodes.length > 1)
                      _BarButton(
                        icon: Icons.playlist_play_outlined,
                        width: barWidth,
                        scale: scale,
                        onPressed: () {
                          onOpenDrawer();
                          onInteraction();
                        },
                        tooltip: context.playerL10n.playerEpisodesTooltip,
                      ),
                    if ((episode?.sources.length ?? 0) > 1)
                      _BarButton(
                        icon: Icons.dns_outlined,
                        width: barWidth,
                        scale: scale,
                        onPressed: () {
                          onOpenSourceSettings();
                          onInteraction();
                        },
                        tooltip: context.playerL10n.playerSourceTooltip,
                      ),
                    fullscreenButton,
                  ],
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Custom YouTube-style scrubber with hover preview (storyboard thumbnail,
/// timestamp, chapter title) and chapter marks.
class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.state,
    required this.scale,
    required this.scrubbing,
    required this.scrubPosition,
    required this.chapters,
    required this.storyboard,
    required this.onTimelineHoverChanged,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    required this.onSeek,
  });

  final PlayerStateView state;
  final double scale;
  final bool scrubbing;
  final double scrubPosition;
  final List<Chapter> chapters;
  final Storyboard? storyboard;
  final ValueChanged<bool> onTimelineHoverChanged;
  final VoidCallback onScrubStart;
  final ValueChanged<double> onScrubUpdate;
  final VoidCallback onScrubEnd;
  final Future<void> Function(Duration position) onSeek;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _hoverFraction;
  bool _expandedPreview = false;
  double _verticalDragDistance = 0;
  double? _verticalStartFraction;
  double _expandedFraction = 0;

  bool get _hasPreviewData {
    final board = widget.storyboard;
    return board != null && board.fragments.isNotEmpty;
  }

  double _fractionAt(Offset local, double width) =>
      (local.dx / math.max(width, 1)).clamp(0.0, 1.0);

  double? _fractionAtGlobal(Offset global) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final local = box.globalToLocal(global);
    return (local.dx / math.max(box.size.width, 1)).clamp(0.0, 1.0);
  }

  void _onPreviewVerticalStart(DragStartDetails details) {
    if (!_hasPreviewData) return;
    _verticalDragDistance = 0;
    _verticalStartFraction =
        _fractionAtGlobal(details.globalPosition) ?? widget.state.progress;
  }

  void _onPreviewVerticalUpdate(DragUpdateDetails details) {
    if (!_hasPreviewData) return;
    _verticalDragDistance += details.delta.dy;
    if (!_expandedPreview && _verticalDragDistance < -28) {
      final fraction = _verticalStartFraction ?? widget.state.progress;
      _expandedFraction = fraction;
      widget.onScrubStart();
      widget.onScrubUpdate(fraction);
      widget.onTimelineHoverChanged(true);
      setState(() {
        _expandedPreview = true;
        _hoverFraction = fraction;
      });
    }
    if (!_expandedPreview) return;
    final fraction = _fractionAtGlobal(details.globalPosition);
    if (fraction == null) return;
    _expandedFraction = fraction;
    widget.onScrubUpdate(fraction);
    setState(() => _hoverFraction = fraction);
  }

  void _onPreviewVerticalEnd(DragEndDetails details) {
    if (!_expandedPreview) {
      _verticalDragDistance = 0;
      _verticalStartFraction = null;
      return;
    }
    final fraction = _expandedFraction.clamp(0.0, 1.0);
    _verticalDragDistance = 0;
    _verticalStartFraction = null;
    widget.onScrubEnd();
    widget.onTimelineHoverChanged(false);
    setState(() {
      _expandedPreview = false;
      _hoverFraction = null;
    });
    widget.onSeek(widget.state.duration * fraction);
  }

  void _onPreviewVerticalCancel() {
    _verticalDragDistance = 0;
    _verticalStartFraction = null;
    if (_expandedPreview) {
      widget.onScrubEnd();
      widget.onTimelineHoverChanged(false);
      setState(() {
        _expandedPreview = false;
        _hoverFraction = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final duration = widget.state.duration;
        final progress = widget.scrubbing
            ? widget.scrubPosition.clamp(0.0, 1.0)
            : widget.state.progress.clamp(0.0, 1.0);
        final bufferedFraction = duration.inMilliseconds > 0
            ? (widget.state.buffered.inMilliseconds / duration.inMilliseconds)
                  .clamp(0.0, 1.0)
            : 0.0;
        final expanded = _expandedPreview && _hasPreviewData;
        final previewFraction = expanded
            ? _hoverFraction ?? widget.scrubPosition.clamp(0.0, 1.0)
            : widget.scrubbing
            ? widget.scrubPosition.clamp(0.0, 1.0)
            : _hoverFraction;
        final previewPosition = duration * (previewFraction ?? progress);
        final showKnob = _hoverFraction != null || widget.scrubbing || expanded;
        final scale = widget.scale;
        // YouTube storyboard preview is ~240x136 at desktop player widths.
        final previewWidth =
            (width < 420 ? 176.0 : 240.0) * math.min(scale, 1.15);
        final tooltipLeft = previewFraction == null
            ? 0.0
            : (previewFraction * width - previewWidth / 2)
                  .clamp(0.0, math.max(0.0, width - previewWidth))
                  .toDouble();
        // YouTube: 4px visible progress track, 12px scrubber that grows to 20px
        // (scale 1.67) on hover/scrub, inside a 16px hover hit area.
        final hitHeight = 20.0 * scale;
        final trackHeight = 4.0 * math.min(scale, 1.15);
        final trackTop = (hitHeight - trackHeight) / 2;
        final maxKnob = 20.0 * math.min(scale, 1.2);
        final knob = (showKnob ? 20.0 : 12.0) * math.min(scale, 1.2);
        final knobTop = (hitHeight - maxKnob) / 2;
        final previewLift = hitHeight + 6.0;
        // Box is always maxKnob-sized so the inner circle grows from its center.
        final knobLeft = (width * progress - maxKnob / 2)
            .clamp(0.0, math.max(0.0, width - maxKnob))
            .toDouble();

        return MouseRegion(
          key: const ValueKey('player-seek-bar'),
          cursor: SystemMouseCursors.click,
          onHover: (event) {
            if (widget.scrubbing || expanded) return;
            final next = _fractionAt(event.localPosition, width);
            if (_hoverFraction == null) {
              widget.onTimelineHoverChanged(true);
            }
            if (_hoverFraction != next) {
              setState(() => _hoverFraction = next);
            }
          },
          onExit: (_) {
            if (!widget.scrubbing && !expanded && _hoverFraction != null) {
              widget.onTimelineHoverChanged(false);
              setState(() => _hoverFraction = null);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final fraction = _fractionAt(details.localPosition, width);
              widget.onSeek(duration * fraction);
              if (!widget.scrubbing && !expanded) {
                setState(() => _hoverFraction = fraction);
              }
            },
            onHorizontalDragStart: (details) {
              final fraction = _fractionAt(details.localPosition, width);
              widget.onScrubStart();
              widget.onScrubUpdate(fraction);
              setState(() {
                _hoverFraction = fraction;
                _expandedFraction = fraction;
              });
            },
            onHorizontalDragUpdate: (details) {
              final fraction = _fractionAt(details.localPosition, width);
              widget.onScrubUpdate(fraction);
              _expandedFraction = fraction;
              setState(() => _hoverFraction = fraction);
            },
            onHorizontalDragEnd: (_) {
              final fraction = widget.scrubPosition.clamp(0.0, 1.0);
              widget.onScrubEnd();
              if (expanded) {
                widget.onTimelineHoverChanged(false);
                setState(() {
                  _expandedPreview = false;
                  _hoverFraction = null;
                });
              }
              widget.onSeek(duration * fraction);
            },
            onHorizontalDragCancel: () {
              widget.onScrubEnd();
              widget.onTimelineHoverChanged(false);
              setState(() {
                _expandedPreview = false;
                _hoverFraction = null;
              });
            },
            onVerticalDragStart: _hasPreviewData
                ? _onPreviewVerticalStart
                : null,
            onVerticalDragUpdate: _hasPreviewData
                ? _onPreviewVerticalUpdate
                : null,
            onVerticalDragEnd: _hasPreviewData ? _onPreviewVerticalEnd : null,
            onVerticalDragCancel: _hasPreviewData
                ? _onPreviewVerticalCancel
                : null,
            child: SizedBox(
              width: width,
              height: hitHeight,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: trackTop,
                    height: trackHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(trackHeight / 2),
                      ),
                    ),
                  ),
                  if (bufferedFraction > progress)
                    Positioned(
                      left: width * progress,
                      top: trackTop,
                      width: width * (bufferedFraction - progress),
                      height: trackHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(trackHeight / 2),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    top: trackTop,
                    width: width * progress,
                    height: trackHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.playerTheme.progressColor,
                        borderRadius: BorderRadius.circular(trackHeight / 2),
                      ),
                    ),
                  ),
                  if (duration.inMilliseconds > 0)
                    for (final (index, segment)
                        in widget.state.skipSegments.indexed)
                      if (segment.end > segment.start)
                        Positioned(
                          left:
                              width *
                              (segment.start.inMilliseconds /
                                      duration.inMilliseconds)
                                  .clamp(0.0, 1.0),
                          top: trackTop,
                          width: math.max(
                            2.0,
                            width *
                                ((segment.end.inMilliseconds -
                                            segment.start.inMilliseconds) /
                                        duration.inMilliseconds)
                                    .clamp(0.0, 1.0),
                          ),
                          height: trackHeight,
                          child: DecoratedBox(
                            key: ValueKey(
                              'player-skip-segment-${segment.kind.name}-$index',
                            ),
                            decoration: BoxDecoration(
                              color: context.playerTheme.skipSegmentColor,
                              borderRadius: BorderRadius.circular(
                                trackHeight / 2,
                              ),
                            ),
                          ),
                        ),
                  for (final chapter in widget.chapters)
                    if (duration.inMilliseconds > 0 &&
                        chapter.startMs > 0 &&
                        chapter.startMs < duration.inMilliseconds)
                      Positioned(
                        left:
                            width *
                                (chapter.startMs / duration.inMilliseconds) -
                            1,
                        top: trackTop - 1,
                        child: Container(
                          width: 2,
                          height: trackHeight + 2,
                          color: Colors.black.withValues(alpha: 0.55),
                        ),
                      ),
                  Positioned(
                    left: knobLeft,
                    top: knobTop,
                    width: maxKnob,
                    height: maxKnob,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        curve: Curves.easeOut,
                        width: knob,
                        height: knob,
                        decoration: BoxDecoration(
                          color: context.playerTheme.progressColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                  if (previewFraction != null && !expanded)
                    Positioned(
                      left: tooltipLeft,
                      bottom: previewLift,
                      child: IgnorePointer(
                        child: _PreviewCard(
                          position: previewPosition,
                          storyboard: widget.storyboard,
                          chapters: widget.chapters,
                          previewWidth: previewWidth,
                        ),
                      ),
                    ),
                  if (expanded)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: previewLift,
                      child: IgnorePointer(
                        child: _PreviewFilmstrip(
                          position: previewPosition,
                          duration: duration,
                          storyboard: widget.storyboard!,
                          chapters: widget.chapters,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Draws YouTube's "most replayed" heatmap as translucent spikes above the
/// scrubber, brightening the portion that has already been watched.
class _HeatmapPainter extends CustomPainter {
  const _HeatmapPainter({
    required this.buckets,
    required this.durationMs,
    required this.progress,
  });

  final List<HeatmapPoint> buckets;
  final int durationMs;
  final double progress;

  Path _wavePath(Size size, double baseY, double maxHeight) {
    final points = <Offset>[];
    for (final bucket in buckets) {
      final start = bucket.startMs;
      final end = bucket.endMs;
      if (end <= start || bucket.value <= 0.01) continue;
      final center = (((start + end) / 2) / durationMs).clamp(0.0, 1.0);
      // Ease the curve so low buckets stay visible but peaks stand out.
      final normalized = math.pow(bucket.value.clamp(0.0, 1.0), 0.8);
      final height = math.max(1.5, maxHeight * normalized.toDouble());
      points.add(Offset(center * size.width, baseY - height));
    }
    if (points.isEmpty) return Path();
    if (points.first.dx > 0) {
      points.insert(0, Offset(0, points.first.dy));
    }
    if (points.last.dx < size.width) {
      points.add(Offset(size.width, points.last.dy));
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = i == 0 ? points[i] : points[i - 1];
      final p1 = points[i];
      final p2 = points[i + 1];
      final p3 = i + 2 < points.length ? points[i + 2] : points[i + 1];
      // Catmull-Rom spline converted to cubic Bezier segments.
      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6,
        (p1.dy + (p2.dy - p0.dy) / 6).clamp(0.0, baseY),
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6,
        (p2.dy - (p3.dy - p1.dy) / 6).clamp(0.0, baseY),
      );
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    path
      ..lineTo(size.width, baseY)
      ..lineTo(0, baseY)
      ..close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (durationMs <= 0 || buckets.isEmpty || size.width <= 0) return;
    final baseY = size.height;
    final maxHeight = size.height;
    final playedWidth = size.width * progress.clamp(0.0, 1.0);
    final path = _wavePath(size, baseY, maxHeight);
    if (path.getBounds().isEmpty) return;

    void paintWave(double topAlpha, double midAlpha) {
      final paintObj = Paint()
        ..style = PaintingStyle.fill
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: topAlpha),
            Colors.white.withValues(alpha: midAlpha),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Offset.zero & size);
      canvas.drawPath(path, paintObj);
    }

    paintWave(0.62, 0.18);
    if (playedWidth > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, playedWidth, size.height));
      paintWave(0.95, 0.36);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.durationMs != durationMs ||
      oldDelegate.buckets != buckets;
}

/// Full-width storyboard strip shown after swiping the seek bar upward.
/// Displays frames across the whole video and highlights the current pick.
class _PreviewFilmstrip extends StatelessWidget {
  const _PreviewFilmstrip({
    required this.position,
    required this.duration,
    required this.storyboard,
    required this.chapters,
  });

  final Duration position;
  final Duration duration;
  final Storyboard storyboard;
  final List<Chapter> chapters;

  Chapter? get _chapter {
    Chapter? current;
    final ms = position.inMilliseconds;
    for (final chapter in chapters) {
      if (chapter.startMs <= ms) {
        current = chapter;
      } else {
        break;
      }
    }
    return current;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.playerL10n;
    final durationMs = math.max(duration.inMilliseconds, 1);
    final fraction = (position.inMilliseconds / durationMs).clamp(0.0, 1.0);
    final chapter = _chapter;
    return LayoutBuilder(
      builder: (context, constraints) {
        final tileCount = constraints.maxWidth < 420 ? 5 : 7;
        final selectedIndex = (fraction * (tileCount - 1)).round().clamp(
          0,
          tileCount - 1,
        );
        final theme = context.playerTheme;
        return Container(
          key: const ValueKey('player-seek-preview-strip'),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: BoxDecoration(
            color: const Color(0xE6141414),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x99000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatDuration(position),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 16 / 14,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (chapter != null && chapter.title.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        chapter.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < tileCount; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: AnimatedContainer(
                          key: ValueKey('player-seek-preview-tile-$i'),
                          duration: const Duration(milliseconds: 120),
                          curve: Curves.easeOut,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: i == selectedIndex
                                  ? theme.progressColor
                                  : Colors.white.withValues(alpha: 0.12),
                              width: i == selectedIndex ? 2 : 1,
                            ),
                            boxShadow: i == selectedIndex
                                ? [
                                    BoxShadow(
                                      color: theme.progressColor.withValues(
                                        alpha: 0.35,
                                      ),
                                      blurRadius: 10,
                                    ),
                                  ]
                                : null,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _StoryboardTile(
                            storyboard: storyboard,
                            position: Duration(
                              milliseconds: (durationMs * i / (tileCount - 1))
                                  .round(),
                            ),
                            width: 160,
                            height: 90,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                l10n.playerSeekPreviewHint,
                style: const TextStyle(fontSize: 10.5, color: Colors.white54),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.position,
    required this.storyboard,
    required this.chapters,
    required this.previewWidth,
  });

  final Duration position;
  final Storyboard? storyboard;
  final List<Chapter> chapters;
  final double previewWidth;

  Chapter? get _chapter {
    Chapter? current;
    final ms = position.inMilliseconds;
    for (final chapter in chapters) {
      if (chapter.startMs <= ms) {
        current = chapter;
      } else {
        break;
      }
    }
    return current;
  }

  @override
  Widget build(BuildContext context) {
    final board = storyboard;
    final hasFrame = board != null && board.fragments.isNotEmpty;
    final height = previewWidth * 9 / 16;
    final chapter = _chapter;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasFrame) ...[
          Container(
            key: const ValueKey('player-seek-preview-thumb'),
            width: previewWidth,
            height: height,
            decoration: BoxDecoration(
              color: const Color(0xFF1F1F1F),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: _StoryboardTile(
              storyboard: board,
              position: position,
              width: previewWidth,
              height: height,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Container(
          constraints: BoxConstraints(maxWidth: previewWidth + 24),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: context.playerTheme.glassTint,
            borderRadius: BorderRadius.circular(context.playerTheme.pillRadius),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                formatDuration(position),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 16 / 14,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                  shadows: [Shadow(color: Colors.black, blurRadius: 3)],
                ),
              ),
              if (chapter != null && chapter.title.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  chapter.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 16 / 13,
                    color: Colors.white70,
                    shadows: [Shadow(color: Colors.black, blurRadius: 3)],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Draws one tile out of a YouTube storyboard sprite sheet.
class _StoryboardTile extends StatelessWidget {
  const _StoryboardTile({
    required this.storyboard,
    required this.position,
    required this.width,
    required this.height,
  });

  final Storyboard storyboard;
  final Duration position;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final interval = storyboard.intervalMs;
    final rows = storyboard.rows;
    final columns = storyboard.columns;
    final fragments = storyboard.fragments;
    if (interval <= 0 || rows <= 0 || columns <= 0 || fragments.isEmpty) {
      return const ColoredBox(color: Color(0xFF1F1F1F));
    }

    final perFragment = rows * columns;
    final maxIndex = fragments.length * perFragment - 1;
    var index = position.inMilliseconds ~/ interval;
    if (index > maxIndex) index = maxIndex;
    final fragmentIndex = index ~/ perFragment;
    final tileIndex = index % perFragment;
    final column = tileIndex % columns;
    final row = tileIndex ~/ columns;
    final fragment = fragments[fragmentIndex];

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        const Positioned.fill(
          child: ColoredBox(
            color: Color(0xFF1F1F1F),
            child: Center(
              child: Icon(Icons.movie_outlined, color: Colors.white38),
            ),
          ),
        ),
        Positioned(
          left: -column * width,
          top: -row * height,
          width: width * columns,
          height: height * rows,
          child: Image.network(
            fragment,
            fit: BoxFit.fill,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
              if (wasSynchronouslyLoaded) return child;
              return AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 140),
                child: child,
              );
            },
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

class _DubControls extends StatelessWidget {
  const _DubControls({
    required this.state,
    required this.onToggleDub,
    required this.onOffsetChanged,
    required this.onInteraction,
    required this.compact,
    required this.scale,
  });

  final PlayerStateView state;
  final Future<void> Function(bool enabled) onToggleDub;
  final Future<void> Function(int offsetMs) onOffsetChanged;
  final VoidCallback onInteraction;
  final bool compact;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final active = state.dubActive;
    if (compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _BarButton(
            icon: active
                ? Icons.record_voice_over_rounded
                : Icons.record_voice_over_outlined,
            width: 40,
            scale: scale,
            onPressed: () async {
              await onToggleDub(!active);
              onInteraction();
            },
            tooltip: active
                ? context.playerL10n.playerDubOnTooltip
                : context.playerL10n.playerDubOffTooltip,
          ),
          _BarButton(
            icon: Icons.tune_outlined,
            width: 40,
            scale: scale,
            onPressed: () => _showOffsetSheet(context),
            tooltip: context.playerL10n.playerDubOffsetTooltip,
          ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton.icon(
          style: TextButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: const StadiumBorder(),
            overlayColor: context.playerTheme.tonalBackground,
          ),
          onPressed: () async {
            await onToggleDub(!active);
            onInteraction();
          },
          icon: Icon(
            active
                ? Icons.record_voice_over_rounded
                : Icons.record_voice_over_outlined,
            size: 20,
            color: Colors.white,
          ),
          label: Text(
            active
                ? context.playerL10n.playerDubActive
                : context.playerL10n.playerAudioOriginal,
            style: const TextStyle(fontSize: 14, color: Colors.white),
          ),
        ),
        _BarButton(
          icon: Icons.tune_outlined,
          scale: scale,
          onPressed: () => _showOffsetSheet(context),
          tooltip: context.playerL10n.playerDubOffsetTooltip,
        ),
      ],
    );
  }

  Future<void> _showOffsetSheet(BuildContext context) async {
    var offset = state.offsetMs;
    final l10n = context.playerL10n;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 6, 22, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.playerDubOffsetTitle,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.playerDubOffsetHelp,
                style: TextStyle(
                  fontSize: 13,
                  color: context.playerTheme.textMuted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    onPressed: () => setSheetState(() => offset -= 50),
                    icon: const Icon(Icons.remove),
                  ),
                  Expanded(
                    child: Slider(
                      value: offset.clamp(-5000, 5000).toDouble(),
                      min: -5000,
                      max: 5000,
                      divisions: 200,
                      label: formatOffset(offset),
                      onChanged: (value) =>
                          setSheetState(() => offset = value.round()),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: () => setSheetState(() => offset += 50),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              Center(
                child: Text(
                  formatOffset(offset),
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: context.playerTheme.errorAccent,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    await onOffsetChanged(offset);
                    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                    onInteraction();
                  },
                  child: Text(l10n.actionSave),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── settings panel ──────────────────────────────────────────────────────────

/// How the player settings menu is presented for the current surface: a
/// floating card on desktop windowed play, a bottom sheet on compact windowed
/// surfaces, and a side sheet once the player is fullscreen.
enum _PanelPlacement { floating, bottomSheet, sideSheet }

class _SettingsSheetHost extends StatelessWidget {
  const _SettingsSheetHost({
    required this.open,
    required this.placement,
    required this.onClose,
    required this.child,
  });

  final bool open;
  final _PanelPlacement placement;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (placement == _PanelPlacement.floating) {
      final insets = MediaQuery.paddingOf(context);
      return Positioned(
        right: 12 + insets.right,
        bottom: 88 + insets.bottom,
        child: IgnorePointer(
          ignoring: !open,
          child: AnimatedOpacity(
            opacity: open ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: AnimatedScale(
              scale: open ? 1 : 0.92,
              alignment: Alignment.bottomRight,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: child,
            ),
          ),
        ),
      );
    }

    final screen = MediaQuery.sizeOf(context);
    final isBottom = placement == _PanelPlacement.bottomSheet;
    final barrier = Positioned.fill(
      child: AnimatedOpacity(
        opacity: open ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onClose,
          child: ColoredBox(
            key: const ValueKey('player-settings-barrier'),
            color: Colors.black.withValues(alpha: 0.46),
          ),
        ),
      ),
    );
    final panel = isBottom
        ? Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: screen.width > 600 ? 16 : 0),
              child: AnimatedSlide(
                offset: open ? Offset.zero : const Offset(0, 1),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: open ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: child,
                ),
              ),
            ),
          )
        : Align(
            alignment: Alignment.centerRight,
            child: AnimatedSlide(
              offset: open ? Offset.zero : const Offset(1, 0),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: open ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                child: child,
              ),
            ),
          );

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !open,
        child: ExcludeSemantics(
          excluding: !open,
          child: Stack(children: [barrier, panel]),
        ),
      ),
    );
  }
}

enum _SettingsPage {
  root(0),
  quality(1),
  speed(1),
  subtitles(1),
  sources(1),
  dubOffset(1),
  subtitleOptions(2),
  captionSize(3),
  captionFamily(3),
  captionColor(3),
  captionFontOpacity(3),
  captionBackgroundColor(3),
  captionBackgroundOpacity(3),
  captionWindowColor(3),
  captionWindowOpacity(3),
  captionEdge(3);

  const _SettingsPage(this.depth);
  final int depth;

  _SettingsPage get parent => switch (this) {
    root => root,
    quality || speed || subtitles || sources || dubOffset => root,
    subtitleOptions => subtitles,
    captionSize ||
    captionFamily ||
    captionColor ||
    captionFontOpacity ||
    captionBackgroundColor ||
    captionBackgroundOpacity ||
    captionWindowColor ||
    captionWindowOpacity ||
    captionEdge => subtitleOptions,
  };
}

class _SheetGrabber extends StatelessWidget {
  const _SheetGrabber();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Center(
        child: Container(
          key: const ValueKey('player-settings-sheet-handle'),
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.38),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({
    required this.placement,
    required this.page,
    required this.forward,
    required this.state,
    required this.episode,
    this.labels,
    required this.selectedSourceUrl,
    required this.captionStyle,
    required this.onPage,
    required this.onClose,
    required this.onCaptionStyleChanged,
    required this.onSelectQuality,
    required this.onSetRate,
    required this.onSelectSubtitle,
    required this.onSelectSource,
    required this.onToggleDub,
    required this.onOffsetChanged,
    this.cinemaMode = false,
    this.onToggleCinemaMode,
    required this.onInteraction,
  });

  final _PanelPlacement placement;
  final _SettingsPage page;
  final bool forward;
  final PlayerStateView state;
  final PlayerEpisode? episode;
  final PlayerLabelBuilders? labels;
  final String? selectedSourceUrl;
  final CaptionStyle captionStyle;
  final ValueChanged<_SettingsPage> onPage;
  final VoidCallback onClose;
  final ValueChanged<CaptionStyle> onCaptionStyleChanged;
  final Future<void> Function(String formatId) onSelectQuality;
  final Future<void> Function(double rate) onSetRate;
  final Future<void> Function(String? trackId) onSelectSubtitle;
  final Future<void> Function(PlayerSource source) onSelectSource;
  final Future<void> Function(bool enabled) onToggleDub;
  final Future<void> Function(int offsetMs) onOffsetChanged;
  final bool cinemaMode;
  final VoidCallback? onToggleCinemaMode;
  final VoidCallback onInteraction;

  List<PlayerSource> get _sources => episode?.sources ?? const [];
  bool get _hasDub => _sources.any((source) => source.hasDub);

  String _sourceTitle(PlayerSource source, int index) {
    final custom = labels?.source?.call(source, index);
    if (custom != null) return custom;
    final hasName = source.name?.trim().isNotEmpty ?? false;
    final base = hasName
        ? source.displayName
        : '${source.kindLabel} #${index + 1}';
    final meta = source.metaLabel;
    return meta.isEmpty ? base : '$base · $meta';
  }

  String _sourceLabel() {
    final sources = _sources;
    if (sources.isEmpty) return '';
    final index = selectedSourceUrl == null
        ? 0
        : sources.indexWhere((source) => source.url == selectedSourceUrl);
    if (index < 0) return '${sources.length}';
    return _sourceTitle(sources[index], index);
  }

  static const _speeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const _pageDuration = Duration(milliseconds: 220);

  String _selectedSubtitleLabel(YtPlayerLocalizations l10n) {
    if (state.subtitleLoading) return l10n.playerLoading;
    final id = state.subtitleTrackId;
    if (id == null) return l10n.playerOff;
    for (final track in state.subtitles) {
      if (track.id == id) return track.label;
    }
    return l10n.playerOff;
  }

  String _speedLabel(YtPlayerLocalizations l10n, double rate) {
    if (rate == 1.0) return l10n.playerNormalSpeed;
    final text = rate.toStringAsFixed(2);
    return '${text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}×';
  }

  String _fontLabel(YtPlayerLocalizations l10n, CaptionFont font) =>
      switch (font) {
        CaptionFont.sans => l10n.playerCaptionFontSans,
        CaptionFont.monoSerif => l10n.playerCaptionFontMonoSerif,
        CaptionFont.serif => l10n.playerCaptionFontSerif,
        CaptionFont.monoSans => l10n.playerCaptionFontMono,
        CaptionFont.casual => l10n.playerCaptionFontCasual,
        CaptionFont.smallCaps => l10n.playerCaptionFontSmallCaps,
      };

  String _colorLabel(YtPlayerLocalizations l10n, int value) => switch (value) {
    0xFFFFFF00 || 0xFFFFEB3B => l10n.playerCaptionColorYellow,
    0xFF00FF00 || 0xFF69F0AE => l10n.playerCaptionColorGreen,
    0xFF00FFFF || 0xFF40C4FF => l10n.playerCaptionColorCyan,
    0xFF0000FF || 0xFF448AFF => l10n.playerCaptionColorBlue,
    0xFFFF00FF || 0xFFE040FB => l10n.playerCaptionColorMagenta,
    0xFFFF0000 || 0xFFFF5252 => l10n.playerCaptionColorRed,
    0xFF000000 => l10n.playerCaptionColorBlack,
    _ => l10n.playerCaptionColorWhite,
  };

  String _edgeLabel(YtPlayerLocalizations l10n, CaptionEdge edge) =>
      switch (edge) {
        CaptionEdge.none => l10n.playerCaptionEdgeNone,
        CaptionEdge.dropShadow => l10n.playerCaptionEdgeShadow,
        CaptionEdge.raised => l10n.playerCaptionEdgeRaised,
        CaptionEdge.depressed => l10n.playerCaptionEdgeDepressed,
        CaptionEdge.outline => l10n.playerCaptionEdgeOutline,
      };

  Widget _pageTransition(Widget child, Animation<double> animation) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(forward ? 0.14 : -0.14, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.playerL10n;
    final screen = MediaQuery.sizeOf(context);
    final insets = MediaQuery.paddingOf(context);
    final compact = isCompactPlayerLayout(screen);
    final isSheet = placement != _PanelPlacement.floating;

    late final double width;
    double? maxHeight;
    var fillHeight = false;
    late final BorderRadius radius;
    switch (placement) {
      case _PanelPlacement.floating:
        width = 300;
        final availableHeight = screen.height - insets.vertical - 104;
        maxHeight = math.max(
          160.0,
          math.min(screen.height * 0.62, availableHeight),
        );
        radius = BorderRadius.circular(20);
      case _PanelPlacement.bottomSheet:
        width = math.min(screen.width, 560.0);
        maxHeight = math.max(
          200.0,
          math.min(screen.height * 0.78, screen.height - insets.top - 24),
        );
        radius = screen.width > 600
            ? BorderRadius.circular(22)
            : const BorderRadius.vertical(top: Radius.circular(22));
      case _PanelPlacement.sideSheet:
        width = math.min(
          400.0,
          math.max(300.0, screen.width * (compact ? 0.82 : 0.4)),
        );
        fillHeight = true;
        radius = const BorderRadius.horizontal(left: Radius.circular(20));
    }

    Widget content = Column(
      mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (placement == _PanelPlacement.bottomSheet) const _SheetGrabber(),
        _header(compact, l10n),
        const Divider(height: 1, thickness: 1, color: Colors.white10),
        Flexible(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: _pageDuration,
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.topCenter,
                children: [...previousChildren, ?currentChild],
              ),
              transitionBuilder: _pageTransition,
              child: KeyedSubtree(
                key: ValueKey(page),
                child: _body(l10n, compact),
              ),
            ),
          ),
        ),
      ],
    );
    if (placement == _PanelPlacement.sideSheet) {
      content = SafeArea(
        top: true,
        bottom: true,
        left: false,
        right: true,
        child: content,
      );
    } else if (placement == _PanelPlacement.bottomSheet) {
      content = SafeArea(top: false, left: false, right: false, child: content);
    }

    return Material(
      color: Colors.transparent,
      child: KeyedSubtree(
        key: ValueKey('player-settings-${placement.name}'),
        child: Container(
          key: const ValueKey('player-settings-panel'),
          width: width,
          height: fillHeight ? double.infinity : null,
          constraints: fillHeight
              ? null
              : BoxConstraints(maxHeight: maxHeight!),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x4D000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: isSheet ? 20 : 24,
              sigmaY: isSheet ? 20 : 24,
              tileMode: TileMode.decal,
            ),
            child: ColoredBox(
              color: context.playerTheme.frostMenuTint,
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(bool compact, YtPlayerLocalizations l10n) {
    final (title, canBack) = switch (page) {
      _SettingsPage.root => (l10n.playerSettingsTitle, false),
      _SettingsPage.quality => (l10n.playerQualityTitle, true),
      _SettingsPage.speed => (l10n.playerSpeedTitle, true),
      _SettingsPage.subtitles => (l10n.playerSubtitlesTitle, true),
      _SettingsPage.sources => (l10n.playerSourceTooltip, true),
      _SettingsPage.dubOffset => (l10n.playerDubOffsetTitle, true),
      _SettingsPage.subtitleOptions => (l10n.playerCaptionStyleTitle, true),
      _SettingsPage.captionSize => (l10n.playerCaptionFontSize, true),
      _SettingsPage.captionFamily => (l10n.playerCaptionFontFamily, true),
      _SettingsPage.captionColor => (l10n.playerCaptionTextColor, true),
      _SettingsPage.captionFontOpacity => (l10n.playerCaptionFontOpacity, true),
      _SettingsPage.captionBackgroundColor => (
        l10n.playerCaptionBackgroundColor,
        true,
      ),
      _SettingsPage.captionBackgroundOpacity => (
        l10n.playerCaptionBackgroundOpacity,
        true,
      ),
      _SettingsPage.captionWindowColor => (l10n.playerCaptionWindowColor, true),
      _SettingsPage.captionWindowOpacity => (
        l10n.playerCaptionWindowOpacity,
        true,
      ),
      _SettingsPage.captionEdge => (l10n.playerCaptionEdgeStyle, true),
    };
    final headerHeight = compact ? 52.0 : 46.0;
    final leadingWidth = compact ? 48.0 : 38.0;
    final buttonSize = compact ? 48.0 : 36.0;
    return SizedBox(
      height: headerHeight,
      child: Row(
        children: [
          SizedBox(
            width: leadingWidth,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: canBack
                  ? IconButton(
                      key: const ValueKey('back'),
                      onPressed: () => onPage(page.parent),
                      icon: Icon(
                        Icons.arrow_back_outlined,
                        size: compact ? 22 : 20,
                        color: Colors.white,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: BoxConstraints(
                        minWidth: buttonSize,
                        minHeight: buttonSize,
                      ),
                      visualDensity: compact
                          ? VisualDensity.standard
                          : VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.10),
                        shape: const CircleBorder(),
                      ),
                      tooltip: l10n.actionBack,
                    )
                  : const SizedBox(key: ValueKey('root')),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previousChildren, ?currentChild],
              ),
              transitionBuilder: _pageTransition,
              child: Text(
                title,
                key: ValueKey(page),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 16.5 : 15.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: Icon(
              Icons.close_outlined,
              size: compact ? 22 : 19,
              color: Colors.white,
            ),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: buttonSize,
              minHeight: buttonSize,
            ),
            visualDensity: compact
                ? VisualDensity.standard
                : VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.10),
              shape: const CircleBorder(),
            ),
            tooltip: l10n.actionClose,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _colorPage({
    required int current,
    required ValueChanged<int> onPicked,
    required YtPlayerLocalizations l10n,
  }) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    children: [
      for (final value in CaptionStyle.colorPresets)
        _MenuRow(
          checked: current == value,
          title: _colorLabel(l10n, value),
          swatch: Color(value),
          onTap: () => onPicked(value),
        ),
    ],
  );

  Widget _opacityPage({
    required double current,
    required ValueChanged<double> onPicked,
  }) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    children: [
      for (final opacity in CaptionStyle.opacityPresets)
        _MenuRow(
          checked: (current - opacity).abs() < 0.001,
          title: '${(opacity * 100).round()}%',
          onTap: () => onPicked(opacity),
        ),
    ],
  );

  Widget _body(YtPlayerLocalizations l10n, bool compact) {
    return switch (page) {
      _SettingsPage.root => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          if (state.formats.isNotEmpty)
            _MenuRow(
              icon: Icons.high_quality_outlined,
              title: l10n.playerQualityTitle,
              trailing: state.selectedFormat?.label ?? l10n.playerAuto,
              showChevron: true,
              onTap: () => onPage(_SettingsPage.quality),
            ),
          _MenuRow(
            icon: Icons.speed_outlined,
            title: l10n.playerSpeedTitle,
            trailing: _speedLabel(l10n, state.rate),
            showChevron: true,
            onTap: () => onPage(_SettingsPage.speed),
          ),
          if (state.subtitles.isNotEmpty ||
              state.subtitleLoading ||
              state.subtitleTrackId != null)
            _MenuRow(
              icon: Icons.closed_caption_outlined,
              title: l10n.playerSubtitlesTitle,
              trailing: _selectedSubtitleLabel(l10n),
              showChevron: true,
              onTap: () => onPage(_SettingsPage.subtitles),
            ),
          if (onToggleCinemaMode != null)
            _MenuRow(
              icon: Icons.theaters_outlined,
              title: l10n.playerCinemaMode,
              trailingWidget: _AutoplaySwitch(
                value: cinemaMode,
                onChanged: () => onToggleCinemaMode?.call(),
                tooltip: l10n.playerCinemaMode,
                icon: Icons.movie_outlined,
                switchKey: const ValueKey('player-cinema-switch'),
                trackKeyPrefix: 'player-cinema-track',
                thumbKey: const ValueKey('player-cinema-thumb'),
              ),
              onTap: () => onToggleCinemaMode?.call(),
            ),
          if (_sources.length > 1)
            _MenuRow(
              icon: Icons.dns_outlined,
              title: l10n.playerSourceTooltip,
              trailing: _sourceLabel(),
              showChevron: true,
              onTap: () => onPage(_SettingsPage.sources),
            ),
          if (_hasDub && compact) ...[
            _MenuRow(
              icon: state.dubActive
                  ? Icons.record_voice_over_rounded
                  : Icons.record_voice_over_outlined,
              title: l10n.playerDubActive,
              trailingWidget: Switch.adaptive(
                value: state.dubActive,
                activeTrackColor: Colors.white,
                activeThumbColor: const Color(0xFF0F0F0F),
                onChanged: (value) => unawaited(onToggleDub(value)),
              ),
              onTap: () => unawaited(onToggleDub(!state.dubActive)),
            ),
            _MenuRow(
              icon: Icons.tune_outlined,
              title: l10n.playerDubOffsetTooltip,
              trailing: formatOffset(state.offsetMs),
              showChevron: true,
              onTap: () => onPage(_SettingsPage.dubOffset),
            ),
          ],
        ],
      ),
      _SettingsPage.quality => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          for (final (index, format) in state.formats.indexed)
            _MenuRow(
              checked: format.formatId == state.selectedFormatId,
              title: format.label,
              trailing: index == 0 ? l10n.playerHighest : null,
              onTap: () => onSelectQuality(format.formatId),
            ),
        ],
      ),
      _SettingsPage.speed => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          for (final speed in _speeds)
            _MenuRow(
              checked: (state.rate - speed).abs() < 0.01,
              title: _speedLabel(l10n, speed),
              onTap: () => onSetRate(speed),
            ),
        ],
      ),
      _SettingsPage.subtitles => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          _MenuRow(
            checked: state.subtitleTrackId == null && !state.subtitleLoading,
            title: l10n.playerOff,
            onTap: () => onSelectSubtitle(null),
          ),
          if (state.subtitleLoading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    l10n.playerLoadingSubtitles,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          for (final track in state.subtitles)
            _MenuRow(
              checked: track.id == state.subtitleTrackId,
              title: track.label,
              onTap: () => onSelectSubtitle(track.id),
            ),
          const Divider(height: 9, thickness: 1, color: Colors.white10),
          _MenuRow(
            icon: Icons.tune_outlined,
            title: l10n.playerSubtitlesOptions,
            trailing: l10n.playerCaptionStyleTitle,
            showChevron: true,
            onTap: () => onPage(_SettingsPage.subtitleOptions),
          ),
        ],
      ),
      _SettingsPage.sources => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          for (final (index, source) in _sources.indexed)
            _MenuRow(
              checked: selectedSourceUrl != null
                  ? source.url == selectedSourceUrl
                  : index == 0,
              title: _sourceTitle(source, index),
              trailing: source.hasDub ? l10n.playerDubActive : null,
              onTap: () => onSelectSource(source),
            ),
        ],
      ),
      _SettingsPage.dubOffset => _DubOffsetPage(
        initialOffsetMs: state.offsetMs,
        onSave: (offset) async {
          await onOffsetChanged(offset);
          onClose();
        },
      ),
      _SettingsPage.subtitleOptions => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          _MenuRow(
            icon: Icons.format_size_outlined,
            title: l10n.playerCaptionFontSize,
            trailing: '${captionStyle.fontSizePercent}%',
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionSize),
          ),
          _MenuRow(
            icon: Icons.text_fields_outlined,
            title: l10n.playerCaptionFontFamily,
            trailing: _fontLabel(l10n, captionStyle.font),
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionFamily),
          ),
          _MenuRow(
            icon: Icons.palette_outlined,
            title: l10n.playerCaptionTextColor,
            trailing: _colorLabel(l10n, captionStyle.colorValue),
            swatch: Color(captionStyle.colorValue),
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionColor),
          ),
          _MenuRow(
            icon: Icons.opacity_outlined,
            title: l10n.playerCaptionFontOpacity,
            trailing: '${(captionStyle.fontOpacity * 100).round()}%',
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionFontOpacity),
          ),
          _MenuRow(
            icon: Icons.format_color_fill_outlined,
            title: l10n.playerCaptionBackgroundColor,
            trailing: _colorLabel(l10n, captionStyle.backgroundColorValue),
            swatch: captionStyle.backgroundColor,
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionBackgroundColor),
          ),
          _MenuRow(
            icon: Icons.opacity_outlined,
            title: l10n.playerCaptionBackgroundOpacity,
            trailing: '${(captionStyle.backgroundOpacity * 100).round()}%',
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionBackgroundOpacity),
          ),
          _MenuRow(
            icon: Icons.crop_square_outlined,
            title: l10n.playerCaptionWindowColor,
            trailing: _colorLabel(l10n, captionStyle.windowColorValue),
            swatch: captionStyle.windowColor,
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionWindowColor),
          ),
          _MenuRow(
            icon: Icons.opacity_outlined,
            title: l10n.playerCaptionWindowOpacity,
            trailing: '${(captionStyle.windowOpacity * 100).round()}%',
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionWindowOpacity),
          ),
          _MenuRow(
            icon: Icons.auto_awesome_outlined,
            title: l10n.playerCaptionEdgeStyle,
            trailing: _edgeLabel(l10n, captionStyle.edge),
            showChevron: true,
            onTap: () => onPage(_SettingsPage.captionEdge),
          ),
          const Divider(height: 9, thickness: 1, color: Colors.white10),
          _MenuRow(
            icon: Icons.restart_alt_outlined,
            title: l10n.playerCaptionReset,
            onTap: () => onCaptionStyleChanged(const CaptionStyle()),
          ),
        ],
      ),
      _SettingsPage.captionSize => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          for (final size in CaptionStyle.sizePresets)
            _MenuRow(
              checked: captionStyle.fontSizePercent == size,
              title: '$size%',
              onTap: () => onCaptionStyleChanged(
                captionStyle.copyWith(fontSizePercent: size),
              ),
            ),
        ],
      ),
      _SettingsPage.captionFamily => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          for (final font in CaptionFont.values)
            _MenuRow(
              checked: captionStyle.font == font,
              title: _fontLabel(l10n, font),
              onTap: () =>
                  onCaptionStyleChanged(captionStyle.copyWith(font: font)),
            ),
        ],
      ),
      _SettingsPage.captionColor => _colorPage(
        current: captionStyle.colorValue,
        onPicked: (value) =>
            onCaptionStyleChanged(captionStyle.copyWith(colorValue: value)),
        l10n: l10n,
      ),
      _SettingsPage.captionFontOpacity => _opacityPage(
        current: captionStyle.fontOpacity,
        onPicked: (value) =>
            onCaptionStyleChanged(captionStyle.copyWith(fontOpacity: value)),
      ),
      _SettingsPage.captionBackgroundColor => _colorPage(
        current: captionStyle.backgroundColorValue,
        onPicked: (value) => onCaptionStyleChanged(
          captionStyle.copyWith(backgroundColorValue: value),
        ),
        l10n: l10n,
      ),
      _SettingsPage.captionBackgroundOpacity => _opacityPage(
        current: captionStyle.backgroundOpacity,
        onPicked: (value) => onCaptionStyleChanged(
          captionStyle.copyWith(backgroundOpacity: value),
        ),
      ),
      _SettingsPage.captionWindowColor => _colorPage(
        current: captionStyle.windowColorValue,
        onPicked: (value) => onCaptionStyleChanged(
          captionStyle.copyWith(windowColorValue: value),
        ),
        l10n: l10n,
      ),
      _SettingsPage.captionWindowOpacity => _opacityPage(
        current: captionStyle.windowOpacity,
        onPicked: (value) =>
            onCaptionStyleChanged(captionStyle.copyWith(windowOpacity: value)),
      ),
      _SettingsPage.captionEdge => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          for (final edge in CaptionEdge.values)
            _MenuRow(
              checked: captionStyle.edge == edge,
              title: _edgeLabel(l10n, edge),
              onTap: () =>
                  onCaptionStyleChanged(captionStyle.copyWith(edge: edge)),
            ),
        ],
      ),
    };
  }
}

class _DubOffsetPage extends StatefulWidget {
  const _DubOffsetPage({required this.initialOffsetMs, required this.onSave});

  final int initialOffsetMs;
  final Future<void> Function(int offsetMs) onSave;

  @override
  State<_DubOffsetPage> createState() => _DubOffsetPageState();
}

class _DubOffsetPageState extends State<_DubOffsetPage> {
  late int _offset;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _offset = widget.initialOffsetMs;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.playerL10n;
    final compact = isCompactPlayerLayout(MediaQuery.sizeOf(context));
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, compact ? 12 : 10, 22, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.playerDubOffsetHelp,
            style: TextStyle(
              fontSize: 13,
              color: context.playerTheme.textMuted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton.filledTonal(
                onPressed: () => setState(() => _offset -= 50),
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: Slider(
                  value: _offset.clamp(-5000, 5000).toDouble(),
                  min: -5000,
                  max: 5000,
                  divisions: 200,
                  label: formatOffset(_offset),
                  onChanged: (value) => setState(() => _offset = value.round()),
                ),
              ),
              IconButton.filledTonal(
                onPressed: () => setState(() => _offset += 50),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          Center(
            child: Text(
              formatOffset(_offset),
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                color: context.playerTheme.errorAccent,
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving
                  ? null
                  : () async {
                      setState(() => _saving = true);
                      await widget.onSave(_offset);
                      if (mounted) setState(() => _saving = false);
                    },
              child: Text(l10n.actionSave),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.title,
    this.icon,
    this.trailing,
    this.trailingWidget,
    this.swatch,
    this.checked = false,
    this.showChevron = false,
    this.onTap,
  });

  final String title;
  final IconData? icon;
  final String? trailing;
  final Widget? trailingWidget;
  final Color? swatch;
  final bool checked;

  /// Only submenu rows get a chevron; selectable option rows show a checkmark.
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactPlayerLayout(MediaQuery.sizeOf(context));
    final leading = icon != null
        ? Icon(icon, size: compact ? 23 : 22, color: Colors.white)
        : SizedBox(
            width: 22,
            child: checked
                ? Icon(
                    Icons.check_circle_rounded,
                    size: compact ? 22 : 21,
                    color: Colors.white,
                  )
                : null,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: checked
            ? context.playerTheme.tonalBackground
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: context.playerTheme.hoverWash,
          highlightColor: context.playerTheme.tonalBackground,
          child: SizedBox(
            height: compact ? 52 : 48,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 12),
              child: Row(
                children: [
                  leading,
                  SizedBox(width: compact ? 14 : 16),
                  if (swatch != null) ...[
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: swatch,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 15.5 : 15,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFFEEEEEE),
                      ),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: compact ? 128 : 110,
                      ),
                      child: Text(
                        trailing!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: compact ? 14.5 : 14,
                          color: const Color(0xB3FFFFFF),
                        ),
                      ),
                    ),
                  ],
                  if (trailingWidget != null) ...[
                    const SizedBox(width: 8),
                    trailingWidget!,
                  ],
                  if (showChevron) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: compact ? 21 : 20,
                      color: Colors.white70,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
