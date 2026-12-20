import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide SubtitleTrack;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:webview_all/webview_all.dart';

import '../core/player_core.dart';
import '../models/media_metadata.dart';
import 'mpv_property.dart';
import '../models/player_models.dart';
import '../../l10n/gen/app_localizations.dart';
import 'playback_engine.dart';
import 'player_segments.dart';
import 'subtitle_cues.dart';
import 'youtube_clock.dart';
import 'youtube_policy.dart';

/// Everything the player UI needs, independent of which engine is running.
class PlayerStateView {
  const PlayerStateView({
    this.engine = PlaybackEngine.native,
    this.playing = false,
    this.buffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.volume = 1.0,
    this.rate = 1.0,
    this.error,
    this.dubActive = false,
    this.dubLoading = false,
    this.dubError,
    this.offsetMs = 0,
    this.driftMs = 0,
    this.completed = false,
    this.externalUrl,
    this.youtubeId,
    this.formats = const [],
    this.selectedFormatId,
    this.subtitles = const [],
    this.subtitleTrackId,
    this.subtitleLoading = false,
    this.subtitleError,
    this.cues = const [],
    this.storyboard,
    this.chapters = const [],
    this.heatmap = const [],
    this.skipSegments = const [],
  });

  final PlaybackEngine engine;
  final bool playing;
  final bool buffering;
  final Duration position;
  final Duration duration;

  /// Absolute end of the buffered range; always >= [position] when meaningful.
  final Duration buffered;
  final double volume;
  final double rate;
  final String? error;
  final bool dubActive;
  final bool dubLoading;
  final String? dubError;
  final int offsetMs;
  final int driftMs;
  final bool completed;
  final String? externalUrl;
  final String? youtubeId;

  /// Quality tiers reported by the extractor, best first. Empty for streams
  /// that were not resolved through `yt-dlp`.
  final List<MediaFormat> formats;
  final String? selectedFormatId;

  /// Caption tracks available for this video.
  final List<SubtitleTrack> subtitles;
  final String? subtitleTrackId;
  final bool subtitleLoading;
  final String? subtitleError;
  final List<SubtitleCue> cues;
  final Storyboard? storyboard;

  /// Buckets of YouTube's "most replayed" heatmap.
  final List<HeatmapPoint> heatmap;
  final List<Chapter> chapters;

  /// Intro/outro ranges drawn blue on the scrubber.
  final List<SkipSegment> skipSegments;

  double get progress {
    if (duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  MediaFormat? get selectedFormat {
    for (final format in formats) {
      if (format.formatId == selectedFormatId) return format;
    }
    return formats.isEmpty ? null : formats.first;
  }

  PlayerStateView copyWith({
    PlaybackEngine? engine,
    bool? playing,
    bool? buffering,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    double? volume,
    double? rate,
    String? error,
    bool clearError = false,
    bool? dubActive,
    bool? dubLoading,
    String? dubError,
    bool clearDubError = false,
    int? offsetMs,
    int? driftMs,
    bool? completed,
    String? externalUrl,
    String? youtubeId,
    List<MediaFormat>? formats,
    String? selectedFormatId,
    bool clearSelectedFormat = false,
    List<SubtitleTrack>? subtitles,
    String? subtitleTrackId,
    bool clearSubtitleTrack = false,
    bool? subtitleLoading,
    String? subtitleError,
    bool clearSubtitleError = false,
    List<SubtitleCue>? cues,
    Storyboard? storyboard,
    bool clearStoryboard = false,
    List<Chapter>? chapters,
    List<HeatmapPoint>? heatmap,
    List<SkipSegment>? skipSegments,
  }) => PlayerStateView(
    engine: engine ?? this.engine,
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    buffered: buffered ?? this.buffered,
    volume: volume ?? this.volume,
    rate: rate ?? this.rate,
    error: clearError ? null : error ?? this.error,
    dubActive: dubActive ?? this.dubActive,
    dubLoading: dubLoading ?? this.dubLoading,
    dubError: clearDubError ? null : dubError ?? this.dubError,
    offsetMs: offsetMs ?? this.offsetMs,
    driftMs: driftMs ?? this.driftMs,
    completed: completed ?? this.completed,
    externalUrl: externalUrl ?? this.externalUrl,
    youtubeId: youtubeId ?? this.youtubeId,
    formats: formats ?? this.formats,
    selectedFormatId: clearSelectedFormat
        ? null
        : selectedFormatId ?? this.selectedFormatId,
    subtitles: subtitles ?? this.subtitles,
    subtitleTrackId: clearSubtitleTrack
        ? null
        : subtitleTrackId ?? this.subtitleTrackId,
    subtitleLoading: subtitleLoading ?? this.subtitleLoading,
    subtitleError: clearSubtitleError
        ? null
        : subtitleError ?? this.subtitleError,
    cues: cues ?? this.cues,
    storyboard: clearStoryboard ? null : storyboard ?? this.storyboard,
    chapters: chapters ?? this.chapters,
    heatmap: heatmap ?? this.heatmap,
    skipSegments: skipSegments ?? this.skipSegments,
  );
}

/// Owns whichever engine is driving the video, the optional dub audio player and
/// the sync engine between them.
///
/// Both engines implement [MediaClock], so everything above this class — the
/// overlay, the dub sync, the progress persistence — is engine-agnostic. Only
/// [load] decides which clock to build:
///
/// * `direct` / `hls` → `media_kit` ([MediaKitClock]);
/// * `youtube` → IFrame bridge ([YoutubeClock]), with the dub still played by
///   `media_kit` (YouTube cannot carry a second audio track);
/// * `embed` → nothing, the UI offers an external link.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.onPositionChanged,
    this.mediaResolver,
    this.subtitleFetcher,
    YtPlayerLocalizations? l10n,
  }) : _l10n = l10n ?? lookupYtPlayerLocalizations(const Locale('en'));

  YtPlayerLocalizations _l10n;
  set l10n(YtPlayerLocalizations value) => _l10n = value;

  String _apiErrorText(String code, String fallback) => switch (code) {
    'network' => _l10n.apiErrorNetwork,
    'timeout' => _l10n.apiErrorTimeout,
    'rate_limited' => _l10n.apiErrorRateLimited,
    'http_status' => _l10n.apiErrorHttp,
    'parse' => _l10n.apiErrorParse,
    'no_stream' => _l10n.apiErrorNoStream,
    'unsupported' => _l10n.apiErrorUnsupported,
    'not_found' => _l10n.apiErrorNotFound,
    'internal' => _l10n.apiErrorInternal,
    'missing_helper' => _l10n.apiErrorMissingHelper,
    'unknown_source' => _l10n.apiErrorUnknownSource(
      fallback.contains('`') ? fallback.split('`').skip(1).first : fallback,
    ),
    _ => fallback.isNotEmpty ? fallback : _l10n.apiErrorUnknown,
  };

  /// Called at most every ~3 s so progress persistence never thrashes the disk.
  final void Function(Duration position, Duration duration) onPositionChanged;

  /// YouTube extractor, injected by the screen from the bridge-backed API.
  final MediaResolver? mediaResolver;

  /// Caption downloader, injected alongside [mediaResolver].
  final SubtitleFetcher? subtitleFetcher;

  MediaKitClock? _nativeVideo;
  VideoController? _videoController;
  YoutubeClock? _youtube;
  MediaKitClock? _audio;
  DubSyncEngine? _dub;
  final List<StreamSubscription<Object?>> _subs = [];
  final Map<String, List<SubtitleCue>> _subtitleCache = {};
  int _subtitleRequest = 0;

  PlayerStateView _state = const PlayerStateView();
  PlayerStateView get state => _state;

  PlayerSource? _source;
  PlayerSource? get source => _source;

  /// Last speed implied by the source's speed hints; used to detect segment
  /// changes without overriding a speed the user picked from the menu.
  double? _appliedHintRate;

  DateTime _lastPersist = DateTime.fromMillisecondsSinceEpoch(0);

  /// Video surface for the native engine; null until one is opened.
  VideoController? get videoController => _videoController;

  /// One encoded frame of the currently playing video, used by the ambient
  /// lighting sampler. Returns null while paused, buffering or unsupported
  /// (YouTube iframe playback falls back to the poster palette).
  Future<Uint8List?> captureFrame() async {
    final video = _nativeVideo;
    if (video == null ||
        _state.engine != PlaybackEngine.native ||
        !_state.playing ||
        _state.buffering ||
        _state.error != null) {
      return null;
    }
    try {
      return await video.player.screenshot(format: 'image/jpeg');
    } catch (_) {
      return null;
    }
  }

  /// Duration (ms) of synthetic demo metadata currently in [_state]. Cleared
  /// on load; used to regenerate the demo timeline when the real duration
  /// arrives or changes.
  int? _syntheticHeatmapMs;
  int? _syntheticSegmentsMs;

  /// WebView page for the YouTube engine; rebuilt for every episode.
  WebViewController? get youtubeController =>
      _state.engine == PlaybackEngine.youtube ? _youtube?.webController : null;

  /// Clock currently driving the video, whichever engine that is.
  MediaClock? get videoClock =>
      _state.engine == PlaybackEngine.youtube ? _youtube : _nativeVideo;

  Future<void> load(PlayerSource source, {int startAtMs = 0}) async {
    _source = source;
    _appliedHintRate = source.hint.rateAtMs(startAtMs);
    _subtitleCache.clear();
    _subtitleRequest++;
    _syntheticHeatmapMs = null;
    _syntheticSegmentsMs = null;
    final engine = _engineFor(source);
    await _teardownDub();
    _teardownVideo(engine);

    final directMetadata = source.kind != PlayerSourceKind.youtube;
    _state = _state.copyWith(
      engine: engine,
      clearError: true,
      completed: false,
      playing: false,
      buffering: engine != PlaybackEngine.external,
      externalUrl: engine == PlaybackEngine.external
          ? _externalUrlFor(source)
          : null,
      youtubeId: source.videoId,
      position: Duration(milliseconds: startAtMs),
      duration: Duration.zero,
      buffered: Duration.zero,
      formats: const [],
      clearSelectedFormat: true,
      subtitles: directMetadata ? (source.subtitles ?? const []) : const [],
      clearSubtitleTrack: true,
      subtitleLoading: false,
      clearSubtitleError: true,
      cues: const [],
      storyboard: directMetadata ? source.storyboard : null,
      clearStoryboard: !directMetadata || source.storyboard == null,
      chapters: directMetadata ? source.chapters : const [],
      heatmap: directMetadata ? source.heatmap : const [],
      skipSegments: const [],
    );
    notifyListeners();

    switch (engine) {
      case PlaybackEngine.native:
        await _loadNative(source, startAtMs);
      case PlaybackEngine.youtube:
        await _loadYoutube(source, startAtMs);
      case PlaybackEngine.external:
        break;
    }
  }

  /// Public engine-selection helper for hosts/tests that want to preview how
  /// a source will be played without starting playback.
  PlaybackEngine engineFor(PlayerSource source) => _engineFor(source);

  /// Which engine a source needs on this platform.
  PlaybackEngine _engineFor(PlayerSource source) => switch (source.kind) {
    PlayerSourceKind.direct || PlayerSourceKind.hls => PlaybackEngine.native,
    // Desktop plays YouTube through mpv/yt-dlp like a local file; mobile
    // and macOS use the iframe because libmpv there cannot resolve a watch
    // URL. Both are real players — there is no "open the browser" branch.
    PlayerSourceKind.youtube => switch (YoutubeEmbedPolicy.strategy) {
      YoutubeStrategy.native => PlaybackEngine.native,
      YoutubeStrategy.webview => PlaybackEngine.youtube,
      YoutubeStrategy.unsupported => PlaybackEngine.external,
    },
    PlayerSourceKind.embed => PlaybackEngine.external,
  };

  // ── native ────────────────────────────────────────────────────────────────

  Future<void> _loadNative(PlayerSource source, int startAtMs) async {
    // A YouTube source is resolved into plain stream urls first: mpv then opens
    // it like any other network stream and the ytdl Lua hook never runs, which
    // is what kept crashing the Linux build. Resolve before constructing the
    // native player so a failed lookup never spins up an engine.
    String? extraAudio;
    var media = _mediaFor(source);
    if (source.kind == PlayerSourceKind.youtube) {
      final resolve = mediaResolver;
      if (resolve == null) {
        _fail(_l10n.playerErrorYoutubeBridge);
        return;
      }
      final result = await resolve(_watchUrlFor(source));
      switch (result) {
        case PlayerOk(:final value):
          media = Media(value.videoUrl, httpHeaders: _resolvedHeaders);
          extraAudio = value.needsSeparateAudio ? value.audioUrl : null;
          _state = _state.copyWith(
            formats: value.formats,
            selectedFormatId: value.formatId,
            subtitles: value.subtitles,
            storyboard: value.storyboard,
            clearStoryboard: value.storyboard == null,
            chapters: value.chapters,
            heatmap: value.heatmap,
            duration:
                value.durationMs != null && _state.duration.inMilliseconds == 0
                ? Duration(milliseconds: value.durationMs!)
                : _state.duration,
          );
          _applyDemoMetadata(
            value.durationMs != null
                ? Duration(milliseconds: value.durationMs!)
                : _state.duration,
          );
          notifyListeners();
        case PlayerErr(:final error):
          _fail(_apiErrorText(error.code, error.message));
          return;
      }
    }

    final video = _nativeVideo ??= MediaKitClock.create();
    _videoController ??= VideoController(video.player);
    _listen(video);

    try {
      if (isMpvBacked(video.player)) {
        // libmpv bundles its helper scripts as Lua, and their LuaJIT
        // trampolines collide with Flutter's exported _Unwind_* symbols —
        // every script call after the first one crashes the process. Nothing
        // in this app needs them (YouTube is resolved out of process).
        await setMpvProperty(video.player, 'load-scripts', 'no');
        // `audio-file` attaches the second track while the video opens, using
        // mpv's own option path instead of the `audio-add` command, which
        // also crosses the Lua bridge.
        if (extraAudio != null) {
          await setMpvProperty(video.player, 'audio-file', extraAudio);
        }
      }
      await video.player.open(media);
      await video.setRate(source.hint.rateAtMs(startAtMs));
      if (startAtMs > 0) {
        await video.seek(Duration(milliseconds: startAtMs));
      }
    } catch (error) {
      _fail(_l10n.playerErrorOpenSource('$error'));
      return;
    }

    if (source.hasDub) await _attachDub(video, source);
    await video.play();
  }

  /// Headers the googlevideo CDN expects for a resolved YouTube stream.
  static const _browserHeaders = {
    'User-Agent':
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like '
        'Gecko) Chrome/130.0 Safari/537.36',
  };

  /// Browser media requests cannot carry forbidden headers, so web streams are
  /// opened with default headers and rely on URL signing instead.
  static Map<String, String> get _resolvedHeaders =>
      kIsWeb ? const <String, String>{} : _browserHeaders;

  // ── youtube ───────────────────────────────────────────────────────────────

  Future<void> _loadYoutube(PlayerSource source, int startAtMs) async {
    final clock = YoutubeClock(
      videoId: source.videoId ?? '',
      initialMuted: source.dub?.muteVideo ?? false,
      strings: YoutubeStrings(
        initFailed: _l10n.playerErrorYoutubeInit,
        rejected: (code) => _l10n.playerErrorYoutubeRejected('$code'),
      ),
    );
    _youtube = clock;
    _listen(clock);
    clock.createController();
    notifyListeners();

    // The dub side is a plain audio stream; it does not wait for the iframe.
    if (source.hasDub) _attachDubAsync(clock, source, startAtMs);
  }

  void _attachDubAsync(MediaClock video, PlayerSource source, int startAtMs) {
    unawaited(_attachDub(video, source, startAtMs: startAtMs));
  }

  // ── shared plumbing ──────────────────────────────────────────────────────

  /// Watch page for the external card: a YouTube source gets its own public
  /// link, everything else is played as given.
  String _externalUrlFor(PlayerSource source) {
    final id = source.videoId;
    if (source.kind == PlayerSourceKind.youtube &&
        id != null &&
        id.isNotEmpty) {
      return YoutubeEmbedPolicy.watchUrl(id);
    }
    return source.url;
  }

  String _watchUrlFor(PlayerSource source) {
    if (source.url.isNotEmpty) return source.url;
    return YoutubeEmbedPolicy.watchUrl(source.videoId ?? '');
  }

  Media _mediaFor(PlayerSource source) => Media(
    source.url,
    httpHeaders: {
      // Browsers reject forbidden request headers on media/fetch requests and
      // HTML video cannot apply them anyway, so web lets the browser decide.
      if (!kIsWeb && source.userAgent != null) 'User-Agent': source.userAgent!,
      if (!kIsWeb && source.referer != null) 'Referer': source.referer!,
      if (!kIsWeb)
        for (final header in source.headers) header.name: header.value,
    },
  );

  void _listen(MediaClock clock) {
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();

    _subs.addAll([
      if (clock is MediaKitClock)
        clock.bufferStream.listen((ahead) {
          final duration = _state.duration;
          var end = _state.position + ahead;
          if (end > duration) end = duration;
          _state = _state.copyWith(buffered: end);
          notifyListeners();
        }),
      clock.playingStream.listen((playing) {
        _state = _state.copyWith(playing: playing);
        notifyListeners();
      }),
      clock.bufferingStream.listen((buffering) {
        _state = _state.copyWith(buffering: buffering);
        notifyListeners();
      }),
      clock.durationStream.listen((duration) {
        _state = _state.copyWith(duration: duration);
        _applyDemoMetadata(duration);
        notifyListeners();
      }),
      clock.positionStream.listen((position) {
        _state = _state.copyWith(position: position);
        // Speed hints are declared per episode and may kick in mid-playback.
        // Only react when the hinted rate actually changes so a manual speed
        // selection is not overwritten on every position tick.
        final hint = _source?.hint;
        if (hint != null) {
          final wanted = hint.rateAtMs(position.inMilliseconds);
          final applied = _appliedHintRate;
          if (applied == null || (wanted - applied).abs() > 0.01) {
            _appliedHintRate = wanted;
            if ((wanted - _state.rate).abs() > 0.01) setRate(wanted);
          }
        }
        _maybePersist(position, _state.duration);
        notifyListeners();
      }),
      clock.completedStream.listen((completed) {
        _state = _state.copyWith(completed: completed);
        notifyListeners();
      }),
      clock.errorStream.listen((error) {
        _state = _state.copyWith(error: error);
        notifyListeners();
      }),
    ]);
  }

  /// Fills missing heatmap and skip ranges with deterministic demo data so
  /// the overlay can be previewed with the current sources. Real heatmap data
  /// from the resolver always wins; skip segments stay demo-only until a real
  /// provider is wired in.
  void _applyDemoMetadata(Duration duration) {
    final ms = duration.inMilliseconds;
    if (ms <= 0) return;
    final hadHeatmap = _state.heatmap.isNotEmpty;
    final hadSegments = _state.skipSegments.isNotEmpty;
    var heatmap = _state.heatmap;
    var skipSegments = _state.skipSegments;

    if (!hadHeatmap ||
        (_syntheticHeatmapMs != null && _syntheticHeatmapMs != ms)) {
      heatmap = demoHeatmap(duration);
      _syntheticHeatmapMs = heatmap.isEmpty ? null : ms;
    }
    if (!hadSegments ||
        (_syntheticSegmentsMs != null && _syntheticSegmentsMs != ms)) {
      skipSegments = demoSkipSegments(duration);
      _syntheticSegmentsMs = skipSegments.isEmpty ? null : ms;
    }

    if (!identical(heatmap, _state.heatmap) ||
        !identical(skipSegments, _state.skipSegments)) {
      _state = _state.copyWith(heatmap: heatmap, skipSegments: skipSegments);
    }
  }

  void _fail(String message) {
    _state = _state.copyWith(error: message, buffering: false);
    notifyListeners();
  }

  void _maybePersist(Duration position, Duration duration) {
    final now = DateTime.now();
    if (now.difference(_lastPersist) < const Duration(seconds: 3)) return;
    _lastPersist = now;
    onPositionChanged(position, duration);
  }

  // ── dub ──────────────────────────────────────────────────────────────────

  Future<void> _attachDub(
    MediaClock video,
    PlayerSource source, {
    int startAtMs = 0,
  }) async {
    final dub = source.dub;
    if (dub == null || dub.url.isEmpty) return;

    final audio = MediaKitClock.create();
    _audio = audio;
    final engine = DubSyncEngine(
      video: video,
      audio: audio,
      offsetMs: dub.offsetMs,
    );
    _dub = engine;

    _state = _state.copyWith(
      dubActive: true,
      dubLoading: true,
      offsetMs: dub.offsetMs,
      clearDubError: true,
    );
    notifyListeners();

    final ready = audio.durationStream
        .firstWhere((duration) => duration.inMilliseconds > 0)
        .timeout(const Duration(seconds: 15))
        .catchError((Object _) => Duration.zero);

    try {
      await audio.player.open(
        Media(
          dub.url,
          httpHeaders: {
            if (!kIsWeb && source.referer != null) 'Referer': source.referer!,
          },
        ),
      );
      await ready;
    } catch (error) {
      _state = _state.copyWith(
        dubLoading: false,
        dubActive: false,
        dubError: _l10n.playerErrorDub('$error'),
      );
      notifyListeners();
      return;
    }

    if (dub.muteVideo) await engine.muteVideo();
    await engine.attach(
      startAtMs: startAtMs > 0 ? startAtMs : video.position.inMilliseconds,
    );
    _state = _state.copyWith(dubLoading: false, dubActive: true);
    notifyListeners();
  }

  Future<void> _teardownDub() async {
    await _dub?.dispose();
    _dub = null;
    await _audio?.dispose();
    _audio = null;
    _state = _state.copyWith(dubActive: false, dubLoading: false, driftMs: 0);
  }

  void _teardownVideo(PlaybackEngine engine) {
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();

    // Keep the native player alive across episodes of the same engine so the
    // audio device and video output are not re-created on every switch.
    if (engine != PlaybackEngine.native &&
        _state.engine == PlaybackEngine.native) {
      unawaited(_nativeVideo?.pause() ?? Future<void>.value());
    }
    if (engine != PlaybackEngine.youtube) {
      final previous = _youtube;
      _youtube = null;
      unawaited(previous?.dispose() ?? Future<void>.value());
    }
  }

  // ── transport ────────────────────────────────────────────────────────────

  Future<void> play() async {
    await videoClock?.play();
  }

  Future<void> pause() async {
    await videoClock?.pause();
  }

  Future<void> togglePlay() => _state.playing ? pause() : play();

  Future<void> seek(Duration position) async {
    final clock = videoClock;
    if (clock == null) return;
    final max = _state.duration.inMilliseconds;
    final target = Duration(
      milliseconds: max > 0
          ? position.inMilliseconds.clamp(0, max)
          : position.inMilliseconds,
    );
    if (_dub != null) {
      await _dub!.seek(target);
    } else {
      await clock.seek(target);
    }
    _state = _state.copyWith(position: target);
    notifyListeners();
  }

  Future<void> seekBy(Duration delta) => seek(_state.position + delta);

  Future<void> setRate(double rate) async {
    _state = _state.copyWith(rate: rate);
    if (_dub != null) {
      await _dub!.setRate(rate);
    } else {
      await videoClock?.setRate(rate);
    }
    notifyListeners();
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    // The dub engine owns the video volume once it is attached (it may be
    // deliberately muted), so only the audio track follows the slider then.
    if (_dub == null) {
      await videoClock?.setVolume(clamped);
    }
    await _audio?.setVolume(clamped);
    _state = _state.copyWith(volume: clamped);
    notifyListeners();
  }

  Future<void> setDubOffset(int offsetMs) async {
    _state = _state.copyWith(offsetMs: offsetMs);
    await _dub?.setOffsetMs(offsetMs, at: _state.position);
    notifyListeners();
  }

  Future<void> toggleDub(bool enabled) async {
    final dub = _dub;
    if (dub == null) return;
    if (enabled) {
      await dub.attach(startAtMs: videoClock?.position.inMilliseconds ?? 0);
    } else {
      await dub.detach();
    }
    _state = _state.copyWith(dubActive: enabled);
    notifyListeners();
  }

  // ── quality + captions ───────────────────────────────────────────────────

  /// Switches the native player to another tier from the quality menu,
  /// preserving the current position, playback speed and dub sync.
  Future<void> setQuality(String formatId) async {
    if (_state.engine != PlaybackEngine.native) return;
    if (formatId == _state.selectedFormatId) return;
    MediaFormat? format;
    for (final candidate in _state.formats) {
      if (candidate.formatId == formatId) {
        format = candidate;
        break;
      }
    }
    final video = _nativeVideo;
    if (format == null || video == null) return;

    final wasPlaying = _state.playing;
    final position = _state.position;
    final rate = _state.rate;
    _state = _state.copyWith(
      selectedFormatId: format.formatId,
      buffering: true,
      buffered: Duration.zero,
    );
    notifyListeners();

    try {
      if (format.needsSeparateAudio) {
        final audio = format.audioUrl;
        if (audio != null && audio.isNotEmpty) {
          await setMpvProperty(video.player, 'audio-file', audio);
        }
      }
      // `Media.start` makes mpv seek when the new file is actually loaded;
      // calling `player.seek` right after `open` races the load and can be
      // dropped, leaving video and dub audio out of sync.
      await video.player.open(
        Media(
          format.videoUrl,
          httpHeaders: _resolvedHeaders,
          start: position > Duration.zero ? position : null,
        ),
        play: false,
      );
      await video.setRate(rate);
      if (_dub != null && _dub!.enabled) {
        await _dub!.syncAudio(position);
      }
      if (wasPlaying) await video.play();
    } catch (error) {
      _fail(_l10n.playerErrorQuality('$error'));
    }
  }

  /// Selects a caption track by id, or turns captions off with `null`.
  Future<void> setSubtitle(String? trackId) async {
    if (trackId == null) {
      _subtitleRequest++;
      _state = _state.copyWith(
        clearSubtitleTrack: true,
        cues: const [],
        subtitleLoading: false,
        clearSubtitleError: true,
      );
      notifyListeners();
      return;
    }

    SubtitleTrack? track;
    for (final candidate in _state.subtitles) {
      if (candidate.id == trackId) {
        track = candidate;
        break;
      }
    }
    if (track == null) return;

    final cached = _subtitleCache[trackId];
    if (cached != null) {
      _subtitleRequest++;
      _state = _state.copyWith(
        subtitleTrackId: trackId,
        cues: cached,
        subtitleLoading: false,
        clearSubtitleError: true,
      );
      notifyListeners();
      return;
    }

    final fetch = subtitleFetcher;
    final source = _source;
    if (fetch == null || source == null) {
      _state = _state.copyWith(
        clearSubtitleTrack: true,
        cues: const [],
        subtitleLoading: false,
        subtitleError: _l10n.playerErrorSubtitleBridge,
      );
      notifyListeners();
      return;
    }

    final request = ++_subtitleRequest;
    _state = _state.copyWith(
      subtitleTrackId: trackId,
      cues: const [],
      subtitleLoading: true,
      clearSubtitleError: true,
    );
    notifyListeners();

    final result = await fetch(
      _watchUrlFor(source),
      track.language,
      track.autoGenerated,
    );
    if (request != _subtitleRequest) return;

    switch (result) {
      case PlayerOk(:final value):
        final cues = parseSubtitleCues(value);
        _subtitleCache[trackId] = cues;
        _state = _state.copyWith(
          cues: cues,
          subtitleLoading: false,
          subtitleError: cues.isEmpty ? _l10n.playerErrorSubtitleEmpty : null,
          clearSubtitleError: cues.isNotEmpty,
        );
      case PlayerErr(:final error):
        _state = _state.copyWith(
          clearSubtitleTrack: true,
          cues: const [],
          subtitleLoading: false,
          subtitleError: _apiErrorText(error.code, error.message),
        );
    }
    notifyListeners();
  }

  /// CC button: turns captions off when on, otherwise picks the first track
  /// (Vietnamese is sorted first by the Rust extractor).
  Future<void> toggleSubtitles() async {
    if (_state.subtitleTrackId != null || _state.subtitleLoading) {
      await setSubtitle(null);
      return;
    }
    if (_state.subtitles.isEmpty) return;
    await setSubtitle(_state.subtitles.first.id);
  }

  /// Live drift between the dub and the video, for the debug HUD.
  int get dubDriftMs => _dub?.lastDriftMs ?? 0;

  /// Retry helper: reopens the same source at the current position.
  Future<void> retry() async {
    final source = _source;
    if (source == null) return;
    await load(source, startAtMs: _state.position.inMilliseconds);
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    _dub?.dispose();
    _audio?.dispose();
    _youtube?.dispose();
    _nativeVideo?.dispose();
    super.dispose();
  }
}

/// Small helper so the UI can show the drift HUD only in debug builds.
bool get showPlayerDebugHud => kDebugMode;
