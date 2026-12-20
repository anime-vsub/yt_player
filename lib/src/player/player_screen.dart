import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/caption_style.dart';
import '../../l10n/gen/app_localizations.dart';
import '../core/player_l10n.dart';
import '../core/player_helpers.dart';
import '../core/player_error_view.dart';
import '../core/player_theme.dart';
import '../models/player_progress.dart';
import '../models/player_models.dart';
import '../core/player_core.dart';
import '../core/system_controls.dart';

import 'ambient_light.dart';
import 'browser_fullscreen.dart';
import 'playback_engine.dart';
import 'player_controller.dart';
import 'player_overlay.dart';
import 'player_zoom.dart';
import 'youtube_view.dart';

/// The screen that owns playback for one episode of one series.
///
/// Layout is a single dark stage: video fills the viewport, the custom overlay
/// floats on top, and the episode drawer slides in from the right. Everything
/// the viewer can press lives in the overlay so mobile and desktop share one
/// control surface.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.detail,
    required this.groupIndex,
    required this.episodeIndex,
    this.startAtMs = 0,
    this.embedded = false,
    this.onEpisodeChanged,
    this.ambient,
    this.services,
    this.progress,
    this.captionStyles,
    this.theme,
    this.systemControls,
    this.onProgressSaved,
  });

  final PlayerMediaDetail detail;
  final int groupIndex;
  final int episodeIndex;
  final int startAtMs;

  /// Rendered inline in the detail page instead of as its own route.
  final bool embedded;

  /// Keeps the detail page's episode grid in sync with playback/auto-next.
  final void Function(int groupIndex, int episodeIndex)? onEpisodeChanged;

  /// Shared ambient-light state owned by the detail page so its hero glow and
  /// the in-player edge glow animate from the same sampled frame colors. When
  /// null (standalone route) the screen creates and disposes its own.
  final AmbientLightController? ambient;

  /// Rust-backed resolver/ambient callbacks; defaults to this package's core.
  final PlayerServices? services;

  /// Resume/watch-state persistence. Defaults to in-memory storage.
  final PlayerProgressDelegate? progress;

  /// Subtitle appearance store. Defaults to an in-memory store.
  final CaptionStyleStore? captionStyles;

  /// Optional color tokens (otherwise read from [PlayerConfigScope] / dark).
  final PlayerTheme? theme;

  /// Optional OS volume/brightness gateway (tests inject a fake).
  final SystemControls? systemControls;

  /// Host notification after a checkpoint is written (e.g. refresh lists).
  final void Function(PlayerProgress progress, bool force)? onProgressSaved;

  @override
  State<PlayerScreen> createState() => PlayerScreenState();
}

class PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  static const _windowChannel = MethodChannel(
    'com.alexmercerind/media_kit_video',
  );

  late final SystemControls _systems;
  final OverlayPortalController _fullscreenPortal = OverlayPortalController();
  late final PlayerProgressDelegate _progress;
  late final CaptionStyleStore _captionStyles;
  late final PlayerServices _services;
  late final AmbientLightController _ambient;
  late final bool _ownsAmbient;
  late PlayerController _controller;
  late int _groupIndex;
  late int _episodeIndex;

  StreamSubscription<Object?>? _completedSub;
  bool _drawerOpen = false;
  bool _fullscreen = false;
  bool _autoplayEnabled = true;
  bool _missingEpisode = false;
  bool _loadStarted = false;
  bool _disposing = false;
  String? _resolveError;
  YtPlayerLocalizations _l10n = lookupYtPlayerLocalizations(const Locale('en'));
  double _videoZoom = kMinPlayerZoom;

  PlayerEpisode? get _episode =>
      widget.detail.episodeAt(_groupIndex, _episodeIndex);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _groupIndex = widget.detail.groups.isEmpty
        ? 0
        : widget.groupIndex.clamp(0, widget.detail.groups.length - 1);
    _episodeIndex = widget.episodeIndex;
    _services = resolvePlayerServices(widget.services);
    _progress = widget.progress ?? MemoryPlayerProgressDelegate();
    _autoplayEnabled = _progress.autoplayEnabled;
    _captionStyles = widget.captionStyles ?? CaptionStyleStore();
    _systems = widget.systemControls ?? SystemControls.instance;
    _ownsAmbient = widget.ambient == null;
    _ambient =
        widget.ambient ??
        AmbientLightController(
          analyzer:
              _services.ambientAnalyzer ??
              (rgba, width, height) async => const <int>[],
          frameEncoder: _services.ambientFrameEncoder,
        );
    _controller = PlayerController(
      onPositionChanged: _persistProgress,
      mediaResolver: _services.mediaResolver,
      subtitleFetcher: _services.subtitleFetcher,
      l10n: _l10n,
    )..addListener(_onControllerChanged);
    unawaited(_systems.init());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _l10n = context.playerL10n;
    _controller.l10n = _l10n;
    unawaited(
      _ambient.preparePoster(
        widget.detail.card.poster ?? widget.detail.backdrop,
      ),
    );
    if (!_loadStarted) {
      _loadStarted = true;
      _loadCurrent(startAtMs: widget.startAtMs);
    }
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    if (_fullscreen) {
      if (widget.embedded) _fullscreenPortal.hide();
      unawaited(_applyFullscreen(false));
    }
    _completedSub?.cancel();
    _persistProgress(
      _controller.state.position,
      _controller.state.duration,
      force: true,
    );
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    _ambient.stopCapture();
    if (_ownsAmbient) _ambient.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _persistProgress(
        _controller.state.position,
        _controller.state.duration,
        force: true,
      );
    }
  }

  void _onControllerChanged() {
    _syncAmbientCapture();
    if (mounted) {
      final state = _controller.state;
      if (_videoZoom != kMinPlayerZoom &&
          (state.error != null || state.engine == PlaybackEngine.external)) {
        _videoZoom = kMinPlayerZoom;
      }
      setState(() {});
    }
  }

  void _setVideoZoom(double zoom) {
    final next = resolvePlayerZoom(zoom);
    if (!mounted || next == _videoZoom) return;
    setState(() => _videoZoom = next);
  }

  /// Samples frames only while the native surface is actually playing; pausing
  /// cancels the timer and keeps the last palette glowing.
  void _syncAmbientCapture() {
    final state = _controller.state;
    final want =
        state.engine == PlaybackEngine.native &&
        state.playing &&
        !state.buffering &&
        state.error == null &&
        _controller.videoController != null;
    if (want) {
      _ambient.startCapture(_controller.captureFrame);
    } else {
      _ambient.stopCapture();
    }
  }

  Future<void> _loadCurrent({int startAtMs = 0}) async {
    final episode = _episode;
    if (episode == null) {
      setState(() {
        _missingEpisode = true;
        _resolveError = null;
      });
      return;
    }

    setState(() {
      _missingEpisode = false;
      _resolveError = null;
    });

    final storedOffset = _progress.offsetFor(
      widget.detail.card.id,
      episode.index,
    );

    // The site's `a<offset>=` hints are usually right, but a viewer-tuned
    // offset always wins.
    var source = episode.sources.first;
    if (storedOffset != 0 && source.dub != null) {
      final dub = source.dub!;
      source = PlayerSource(
        kind: source.kind,
        url: source.url,
        videoId: source.videoId,
        referer: source.referer,
        userAgent: source.userAgent,
        headers: source.headers,
        dub: PlayerDubTrack(
          url: dub.url,
          offsetMs: storedOffset,
          mime: dub.mime,
          muteVideo: dub.muteVideo,
        ),
        dubFallbackUrl: source.dubFallbackUrl,
        hint: source.hint,
        subtitles: source.subtitles,
        storyboard: source.storyboard,
        chapters: source.chapters,
        heatmap: source.heatmap,
      );
    }

    await _controller.load(source, startAtMs: startAtMs);
    if (!mounted) return;

    _completedSub?.cancel();
    _completedSub = _controller.videoClock?.completedStream.listen((done) {
      if (done) _autoNext();
    });
  }

  void _persistProgress(
    Duration position,
    Duration duration, {
    bool force = false,
  }) {
    final episode = _episode;
    if (episode == null) return;
    if (!force && position.inMilliseconds < 5_000) return;

    final progress = PlayerProgress(
      seriesId: widget.detail.card.id,
      seriesTitle: widget.detail.card.title,
      poster: widget.detail.card.poster,
      episodeIndex: episode.index,
      episodeLabel: episode.label,
      groupIndex: _groupIndex,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      updatedAt: DateTime.now(),
      offsetMs: _controller.state.offsetMs,
      dubEnabled: _controller.state.dubActive,
    );
    unawaited(_progress.saveProgress(progress, force: force));
    // Only a forced write (episode change, exit, backgrounding) needs to refresh
    // the "continue watching" row; the 3 s heartbeat would rebuild it needlessly.
    if (force && mounted && !_disposing) {
      widget.onProgressSaved?.call(progress, force);
    }
  }

  void _autoNext() {
    if (!_autoplayEnabled) return;
    final next = widget.detail.nextEpisode(_groupIndex, _episodeIndex);
    if (next == null) return;
    _selectEpisode(next, groupIndex: _groupIndex);
  }

  void _toggleAutoplay() {
    final next = !_autoplayEnabled;
    setState(() => _autoplayEnabled = next);
    unawaited(_progress.saveAutoplayEnabled(next));
  }

  /// Public entry point for the detail page's episode buttons and title action.
  Future<void> playEpisode(
    PlayerEpisode episode, {
    int? groupIndex,
    int startAtMs = 0,
  }) => _selectEpisode(episode, groupIndex: groupIndex, startAtMs: startAtMs);

  Future<void> _selectEpisode(
    PlayerEpisode episode, {
    int? groupIndex,
    int startAtMs = 0,
  }) async {
    if (groupIndex != null && groupIndex != _groupIndex) {
      setState(() {
        _groupIndex = groupIndex;
        _episodeIndex = episode.index;
        _videoZoom = kMinPlayerZoom;
      });
    } else {
      setState(() {
        _episodeIndex = episode.index;
        _videoZoom = kMinPlayerZoom;
      });
    }
    widget.onEpisodeChanged?.call(_groupIndex, _episodeIndex);
    await _loadCurrent(startAtMs: startAtMs);
    // Keep the resume point (or zero for a fresh episode) instead of clobbering
    // it with an unconditional zero write.
    _persistProgress(
      _controller.state.position,
      _controller.state.duration,
      force: true,
    );
  }

  Future<void> _switchSource(PlayerSource source) async {
    final episode = _episode;
    if (episode == null) return;
    if (_videoZoom != kMinPlayerZoom) {
      setState(() => _videoZoom = kMinPlayerZoom);
    }
    await _controller.load(
      source,
      startAtMs: _controller.state.position.inMilliseconds,
    );
  }

  Future<void> _saveOffset(int offsetMs) async {
    final episode = _episode;
    if (episode == null) return;
    await _progress.saveOffset(widget.detail.card.id, episode.index, offsetMs);
    await _controller.setDubOffset(offsetMs);
  }

  Future<void> _adjustVolume(double delta) async {
    final target =
        ((_systems.volumeAvailable
                    ? _systems.volume
                    : _controller.state.volume) +
                delta)
            .clamp(0.0, 1.0);
    final ok = _systems.volumeAvailable
        ? await _systems.setVolume(target)
        : false;
    if (ok) return;
    if (!mounted) return;
    await _controller.setVolume(target);
  }

  Future<void> _toggleMute() async {
    if (_systems.volumeAvailable) {
      final ok = await _systems.toggleMute();
      if (ok) return;
    }
    if (!mounted) return;
    await _controller.setVolume(_controller.state.volume > 0 ? 0 : 1);
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() {
      _fullscreen = next;
      _videoZoom = kMinPlayerZoom;
    });
    if (widget.embedded) {
      if (next) {
        _fullscreenPortal.show();
      } else {
        _fullscreenPortal.hide();
      }
    }
    await _applyFullscreen(next);
  }

  Future<void> _applyFullscreen(bool value) async {
    if (kIsWeb) {
      await setBrowserFullscreen(value);
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      try {
        await _windowChannel.invokeMethod<void>(
          value ? 'Utils.EnterNativeFullscreen' : 'Utils.ExitNativeFullscreen',
        );
      } on MissingPluginException {
        // No native video view (e.g. widget tests or external fallback).
      } on PlatformException {
        // The window manager refused the request; playback stays windowed.
      }
      return;
    }
    if (value) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
  }

  @override
  Widget build(BuildContext context) {
    final watchedThrough = _progress.watchedThrough(widget.detail.card.id);
    if (!widget.embedded) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: _buildSurface(
          context,
          fullscreen: _fullscreen,
          watchedThrough: watchedThrough,
        ),
      );
    }
    return OverlayPortal(
      controller: _fullscreenPortal,
      overlayChildBuilder: (overlayContext) => _buildSurface(
        overlayContext,
        fullscreen: true,
        watchedThrough: watchedThrough,
      ),
      child: _fullscreen
          ? const ColoredBox(color: Colors.black)
          : _buildSurface(
              context,
              fullscreen: false,
              watchedThrough: watchedThrough,
            ),
    );
  }

  Widget _buildSurface(
    BuildContext context, {
    required bool fullscreen,
    required int watchedThrough,
  }) {
    final state = _controller.state;
    final episode = _episode;
    final source = _controller.source;
    final base = MediaQuery.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final box = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : base.size.width,
          constraints.hasBoundedHeight
              ? constraints.maxHeight
              : base.size.height,
        );
        final local = base.copyWith(
          size: box,
          padding: fullscreen ? base.padding : EdgeInsets.zero,
          viewPadding: fullscreen ? base.viewPadding : EdgeInsets.zero,
          viewInsets: fullscreen ? base.viewInsets : EdgeInsets.zero,
        );
        final errorText = _missingEpisode
            ? _l10n.playerErrorEpisodeUnavailable
            : _resolveError;
        return MediaQuery(
          data: local,
          child: PlayerConfigScope(
            theme: widget.theme ?? context.playerTheme,
            child: Material(
              color: Colors.black,
              child: CallbackShortcuts(
                bindings: _shortcuts(),
                child: Focus(
                  autofocus: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Stage(
                        controller: _controller,
                        state: state,
                        episode: episode,
                        videoZoom: _videoZoom,
                        onRetry: _controller.retry,
                        onOpenExternal: () => _openExternal(source?.url),
                      ),
                      if (errorText != null)
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final compactStage = constraints.maxHeight < 320;
                            void retry() => _loadCurrent(
                              startAtMs:
                                  _controller.state.position.inMilliseconds,
                            );
                            if (compactStage) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: SingleChildScrollView(
                                    child: PlayerErrorView(
                                      error: errorText,
                                      compact: true,
                                      onRetry: retry,
                                    ),
                                  ),
                                ),
                              );
                            }
                            return Center(
                              child: PlayerErrorView(
                                error: errorText,
                                onRetry: retry,
                              ),
                            );
                          },
                        ),
                      PlayerOverlay(
                        detail: widget.detail,
                        groupIndex: _groupIndex,
                        episodeIndex: _episodeIndex,
                        state: state,
                        selectedSourceUrl: _controller.source?.url,
                        drawerOpen: _drawerOpen,
                        showBackButton: !fullscreen,
                        onToggleDrawer: () =>
                            setState(() => _drawerOpen = !_drawerOpen),
                        onTogglePlay: _controller.togglePlay,
                        onSeek: _controller.seek,
                        onSeekBy: _controller.seekBy,
                        onSetVolume: _controller.setVolume,
                        onSetRate: _controller.setRate,
                        onOffsetChanged: _saveOffset,
                        onToggleDub: _controller.toggleDub,
                        onSelectQuality: _controller.setQuality,
                        onSelectSubtitle: _controller.setSubtitle,
                        onToggleSubtitles: _controller.toggleSubtitles,
                        autoplayEnabled: _autoplayEnabled,
                        onToggleAutoplay: _toggleAutoplay,
                        onSelectEpisode: (episode, group) =>
                            _selectEpisode(episode, groupIndex: group),
                        onSelectSource: _switchSource,
                        onBack: () {
                          if (widget.embedded && fullscreen) {
                            _toggleFullscreen();
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        },
                        isFullscreen: _fullscreen,
                        onToggleFullscreen: _toggleFullscreen,
                        captionStyles: _captionStyles,
                        videoZoom: _videoZoom,
                        onVideoZoomChanged: _setVideoZoom,
                      ),
                      _EpisodeDrawer(
                        open: _drawerOpen,
                        detail: widget.detail,
                        groupIndex: _groupIndex,
                        episodeIndex: _episodeIndex,
                        watchedThrough: watchedThrough,
                        onClose: () => setState(() => _drawerOpen = false),
                        onSelect: (episode, group) {
                          setState(() => _drawerOpen = false);
                          _selectEpisode(episode, groupIndex: group);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() => {
    const SingleActivator(LogicalKeyboardKey.space): _controller.togglePlay,
    const SingleActivator(LogicalKeyboardKey.keyK): _controller.togglePlay,
    const SingleActivator(LogicalKeyboardKey.keyJ): () =>
        _controller.seekBy(const Duration(seconds: -10)),
    const SingleActivator(LogicalKeyboardKey.keyL): () =>
        _controller.seekBy(const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
        _controller.seekBy(const Duration(seconds: -5)),
    const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
        _controller.seekBy(const Duration(seconds: 5)),
    const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
        _adjustVolume(0.05),
    const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
        _adjustVolume(-0.05),
    const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
    const SingleActivator(LogicalKeyboardKey.keyN): () {
      final next = widget.detail.nextEpisode(_groupIndex, _episodeIndex);
      if (next != null) _selectEpisode(next);
    },
    const SingleActivator(LogicalKeyboardKey.keyC): () {
      _controller.toggleSubtitles();
    },
    const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
    const SingleActivator(LogicalKeyboardKey.escape): () {
      if (_fullscreen) {
        _toggleFullscreen();
      } else if (_drawerOpen) {
        setState(() => _drawerOpen = false);
      } else {
        Navigator.of(context).maybePop();
      }
    },
  };

  Future<void> _openExternal(String? url) async {
    if (url == null) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(_l10n.playerCopiedSourceLink)));
  }
}

/// The video surface: native player for stream sources, YouTube iframe for
/// YouTube ids, and an explicit fallback card for everything else.
class _Stage extends StatelessWidget {
  const _Stage({
    required this.controller,
    required this.state,
    required this.episode,
    required this.videoZoom,
    required this.onRetry,
    required this.onOpenExternal,
  });

  final PlayerController controller;
  final PlayerStateView state;
  final PlayerEpisode? episode;
  final double videoZoom;
  final Future<void> Function() onRetry;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    if (state.engine == PlaybackEngine.youtube && state.youtubeId != null) {
      return PlayerZoomSurface(
        zoom: videoZoom,
        child: YoutubeStage(
          videoId: state.youtubeId!,
          webController: controller.youtubeController,
        ),
      );
    }

    if (state.engine == PlaybackEngine.external) {
      return _ExternalStage(url: state.externalUrl, onCopy: onOpenExternal);
    }

    if (state.error != null) {
      final error = state.error!;
      return LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 320;
          if (compact) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SingleChildScrollView(
                  child: PlayerErrorView(
                    error: error,
                    compact: true,
                    onRetry: onRetry,
                  ),
                ),
              ),
            );
          }
          return Center(
            child: PlayerErrorView(error: error, onRetry: onRetry),
          );
        },
      );
    }

    // Null only for the first frame after mounting, before `_ensureVideo` has
    // created the engine; showing black for one frame is cheaper than eagerly
    // spawning an mpv instance for episodes that never use it.
    final video = controller.videoController;
    if (video == null) return const ColoredBox(color: Colors.black);

    return PlayerZoomSurface(
      zoom: videoZoom,
      child: Video(
        controller: video,
        controls: NoVideoControls,
        fill: Colors.black,
      ),
    );
  }
}

class _ExternalStage extends StatelessWidget {
  const _ExternalStage({required this.url, required this.onCopy});

  final String? url;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.open_in_browser_rounded,
              size: 44,
              color: context.playerTheme.textMuted,
            ),
            const SizedBox(height: 16),
            Text(
              context.playerL10n.externalOnlyTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              url ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: context.playerTheme.textMuted,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onCopy,
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(context.playerL10n.actionCopyLink),
            ),
          ],
        ),
      ),
    );
  }
}

/// Right-hand YouTube-style playlist panel listing every group and episode.
class _EpisodeDrawer extends StatelessWidget {
  const _EpisodeDrawer({
    required this.open,
    required this.detail,
    required this.groupIndex,
    required this.episodeIndex,
    required this.watchedThrough,
    required this.onClose,
    required this.onSelect,
  });

  final bool open;
  final PlayerMediaDetail detail;
  final int groupIndex;
  final int episodeIndex;
  final int watchedThrough;
  final VoidCallback onClose;
  final void Function(PlayerEpisode episode, int groupIndex) onSelect;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = isCompactPlayerLayout(size);
    final panelWidth = compact ? math.min(size.width * 0.92, 380.0) : 388.0;
    final group = detail.groups[groupIndex];
    final cover = sizedPoster(
      detail.backdrop ?? detail.card.poster,
      width: 240,
    );
    final title = (detail.card.titleVn?.isNotEmpty ?? false)
        ? detail.card.titleVn!
        : detail.card.title;
    final total = group.episodes.length;
    final currentNumber =
        group.episodes.indexWhere((e) => e.index == episodeIndex) + 1;
    final l10n = context.playerL10n;
    final palette = context.playerTheme;

    final panel = GestureDetector(
      onTap: () {},
      child: Container(
        width: panelWidth,
        height: double.infinity,
        decoration: BoxDecoration(
          color: palette.drawerBackground,
          borderRadius: BorderRadius.circular(compact ? 0 : 12),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 32,
              offset: Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: SafeArea(
            left: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // YouTube playlist header: #212121 on a #0F0F0F body.
                Container(
                  color: palette.drawerHeader,
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                                color: palette.drawerText,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              currentNumber > 0
                                  ? l10n.drawerPlaylistProgress(
                                      currentNumber,
                                      total,
                                    )
                                  : l10n.drawerPlaylistTotal(total),
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.35,
                                color: palette.drawerTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: onClose,
                        tooltip: l10n.actionClose,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 24,
                          color: palette.drawerText,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 40,
                          height: 40,
                        ),
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: EdgeInsets.zero,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
                if (detail.groups.length > 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
                    child: SizedBox(
                      height: 32,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: detail.groups.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final selected = index == groupIndex;
                          final item = detail.groups[index];
                          return Material(
                            color: selected
                                ? palette.drawerActiveBackground
                                : palette.drawerChip,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => onSelect(item.episodes.first, index),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Center(
                                  child: Text(
                                    item.displayNameSync,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: selected
                                          ? palette.drawerActiveForeground
                                          : palette.drawerText,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.only(top: 4, bottom: 4),
                    itemCount: group.episodes.length,
                    itemBuilder: (context, index) {
                      final episode = group.episodes[index];
                      final active = episode.index == episodeIndex;
                      final playable = episode.sources.isNotEmpty;
                      final watched =
                          episode.index <= watchedThrough && !active;
                      final byline = (episode.title?.isNotEmpty ?? false)
                          ? episode.title!
                          : episode.sources.length > 1
                          ? l10n.drawerSourceCount(episode.sources.length)
                          : group.displayNameSync;
                      return _PlaylistRow(
                        episode: episode,
                        position: index,
                        active: active,
                        watched: watched,
                        playable: playable,
                        coverUrl: cover,
                        byline: byline,
                        onTap: playable
                            ? () => onSelect(episode, groupIndex)
                            : null,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Kept mounted so both opening and closing animate; when closed it is
    // ignored by hit-testing and semantics instead of being popped instantly.
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !open,
        child: ExcludeSemantics(
          excluding: !open,
          child: Stack(
            children: [
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: open ? 1 : 0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, _) {
                    if (t == 0) return const SizedBox.shrink();
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onClose,
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(
                            sigmaX: 16 * t,
                            sigmaY: 16 * t,
                          ),
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.42 * t),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: compact ? EdgeInsets.zero : const EdgeInsets.all(12),
                  child: AnimatedSlide(
                    offset: open ? Offset.zero : const Offset(1.25, 0),
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: panel,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row in the playlist panel: 24px index column, 100x56 cover, 14px title
/// and 12px byline, matching YouTube's measured playlist item metrics.
class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
    required this.episode,
    required this.position,
    required this.active,
    required this.watched,
    required this.playable,
    required this.coverUrl,
    required this.byline,
    required this.onTap,
  });

  final PlayerEpisode episode;
  final int position;
  final bool active;
  final bool watched;
  final bool playable;
  final String? coverUrl;
  final String byline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.playerTheme;
    final secondary = palette.drawerTextMuted;
    return Material(
      color: active ? palette.drawerSelectedRow : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.06),
        highlightColor: Colors.white.withValues(alpha: 0.06),
        splashColor: Colors.white.withValues(alpha: 0.06),
        child: Opacity(
          opacity: playable ? 1 : 0.38,
          child: Container(
            height: 74,
            padding: const EdgeInsets.fromLTRB(0, 8, 8, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  height: 62,
                  child: Center(
                    child: active
                        ? Icon(
                            Icons.play_arrow_rounded,
                            size: 14,
                            color: palette.drawerText,
                          )
                        : watched
                        ? Icon(Icons.check_rounded, size: 14, color: secondary)
                        : Text(
                            '${position + 1}',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: secondary,
                            ),
                          ),
                  ),
                ),
                SizedBox(
                  width: 100,
                  height: 56,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: (coverUrl == null || coverUrl!.isEmpty)
                            ? const _CoverPlaceholder()
                            : Image.network(
                                coverUrl!,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) =>
                                    const _CoverPlaceholder(),
                              ),
                      ),
                      if (active)
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.28),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.graphic_eq_rounded,
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      if (watched)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      if (!playable)
                        const Center(
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: 18,
                            color: Colors.white70,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          episode.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 20 / 15,
                            fontWeight: FontWeight.w500,
                            color: active ? Colors.white : palette.drawerText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          byline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 18 / 13,
                            color: secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    final palette = context.playerTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.drawerCoverPlaceholder,
            palette.drawerCoverPlaceholderDark,
          ],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          size: 20,
          color: palette.drawerCoverIcon,
        ),
      ),
    );
  }
}
