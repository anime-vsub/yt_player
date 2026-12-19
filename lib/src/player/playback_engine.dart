import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// How the current stream is being presented.
enum PlaybackEngine {
  /// `media_kit` native player (MP4/HLS or an extracted audio+video pair).
  native,

  /// YouTube IFrame inside a WebView; the Dart side talks to it over JS.
  youtube,

  /// Nothing could be embedded; the UI shows an external-link fallback.
  external,
}

/// One side of the dual-track setup: the video element and the dub audio.
///
/// Both engines (native and YouTube) implement this so [`DubSyncEngine`] does
/// not care which one is running.
abstract interface class MediaClock {
  Duration get position;
  Duration get duration;
  bool get isPlaying;
  bool get isBuffering;
  double get rate;

  Stream<Duration> get positionStream;
  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;
  Stream<Duration> get durationStream;
  Stream<bool> get completedStream;
  Stream<String> get errorStream;

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

/// `media_kit` implementation. The same class serves the video element and the
/// dub audio element; only the constructor arguments differ.
class MediaKitClock implements MediaClock {
  MediaKitClock(this._player);

  factory MediaKitClock.create() => MediaKitClock(Player());

  final Player _player;

  Player get player => _player;

  @override
  Duration get position => _player.state.position;

  @override
  Duration get duration => _player.state.duration;

  @override
  bool get isPlaying => _player.state.playing;

  @override
  bool get isBuffering => _player.state.buffering;

  @override
  double get rate => _player.state.rate;

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  /// How far ahead of the playhead mpv has buffered (`demuxer-cache-time`).
  Stream<Duration> get bufferStream => _player.stream.buffer;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<bool> get bufferingStream => _player.stream.buffering;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> dispose() => _player.dispose();
}

/// Drift budget after which the dub audio is hard-seeked back in line.
const kDubDriftThresholdMs = 250;

/// How often the drift is sampled. The plan asks for 300–500 ms; 400 ms keeps
/// correction work cheap while staying under the perceptual threshold.
const kDubDriftCheckInterval = Duration(milliseconds: 400);

/// Keeps a separate dub audio track glued to the video element.
///
/// The engine is deliberately engine-agnostic: it is handed a video
/// [`MediaClock`] and an audio [`MediaClock`], so it works the same for
/// `media_kit` video and for the YouTube JS bridge once that bridge implements
/// `MediaClock`.
class DubSyncEngine {
  DubSyncEngine({
    required MediaClock video,
    required MediaClock audio,
    required int offsetMs,
    this.duckVolume = 0.15,
    // Named parameters cannot start with `_`, so the fields are assigned in the
    // initializer list and the lint cannot see it.
  })  : _video = video, // ignore: prefer_initializing_formals
        _audio = audio, // ignore: prefer_initializing_formals
        _offsetMs = offsetMs; // ignore: prefer_initializing_formals


  final MediaClock _video;
  final MediaClock _audio;
  final double duckVolume;

  Timer? _driftTimer;
  final List<StreamSubscription<Object?>> _subs = [];
  bool _disposed = false;
  bool _enabled = false;
  int _offsetMs;
  bool _videoMuted = false;
  double _savedVideoVolume = 1.0;
  int _lastDriftMs = 0;

  bool get enabled => _enabled;
  int get offsetMs => _offsetMs;

  /// Last measured `audio - video` difference, for the debug HUD.
  int get lastDriftMs => _lastDriftMs;

  /// Starts mirroring. Must be called after the first user gesture on Android
  /// and Desktop so the audio element is allowed to play.
  Future<void> attach({int startAtMs = 0}) async {
    if (_disposed) return;
    _enabled = true;

    _subs.addAll([
      _video.playingStream.listen((playing) {
        if (!_enabled) return;
        if (playing) {
          _audio.play();
        } else {
          _audio.pause();
        }
      }),
      _video.bufferingStream.listen((buffering) {
        if (!_enabled) return;
        if (buffering) {
          _audio.pause();
        } else if (_video.isPlaying) {
          _audio.play();
          _correct(force: true);
        }
      }),
      _video.durationStream.listen((_) => _correct(force: true)),
    ]);

    await _mirror(startAtMs);
    _startDriftTimer();
  }

  /// Seek both elements together; the dub is positioned *behind* the video by
  /// `offsetMs` because the dub usually starts before the video's intro.
  Future<void> seek(Duration videoPosition) async {
    final target = _audioTarget(videoPosition);
    await _video.seek(videoPosition);
    await _audio.seek(target);
    _lastDriftMs = 0;
  }

  Future<void> setRate(double rate) async {
    await _video.setRate(rate);
    await _audio.setRate(rate);
    _lastDriftMs = 0;
  }

  Future<void> setOffsetMs(int offsetMs, {Duration? at}) async {
    _offsetMs = offsetMs;
    final anchor = at ?? _video.position;
    await _audio.seek(_audioTarget(anchor));
    _lastDriftMs = 0;
  }

  /// Re-seeks only the dub track after the video stream was reopened (for
  /// example when the viewer picks another quality tier).
  Future<void> syncAudio(Duration videoPosition) async {
    await _audio.seek(_audioTarget(videoPosition));
    _lastDriftMs = 0;
  }

  /// Mutes the original track, optionally leaving a little background audio so
  /// the viewer keeps the soundtrack/effects.
  Future<void> muteVideo({bool duck = false}) async {
    if (_videoMuted) return;
    _videoMuted = true;
    _savedVideoVolume = 1.0;
    await _video.setVolume(duck ? duckVolume : 0.0);
  }

  Future<void> unmuteVideo() async {
    if (!_videoMuted) return;
    _videoMuted = false;
    await _video.setVolume(_savedVideoVolume);
  }

  Future<void> detach() async {
    _enabled = false;
    _driftTimer?.cancel();
    _driftTimer = null;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    await _audio.pause();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await detach();
  }

  Duration _audioTarget(Duration videoPosition) {
    final ms = videoPosition.inMilliseconds - _offsetMs;
    return Duration(milliseconds: math.max(0, ms));
  }

  Future<void> _mirror(int startAtMs) async {
    final position = Duration(milliseconds: math.max(0, startAtMs));
    await _audio.seek(_audioTarget(position));
    await _audio.setRate(_video.rate);
    if (_video.isPlaying) {
      await _audio.play();
    }
  }

  void _startDriftTimer() {
    _driftTimer?.cancel();
    _driftTimer = Timer.periodic(kDubDriftCheckInterval, (_) => _correct());
  }

  /// Measures the audio/video difference and hard-seeks when it exceeds the
  /// budget. Runs on a timer and on buffering/play events.
  void _correct({bool force = false}) {
    if (!_enabled || _disposed) return;
    if (!_video.isPlaying || _video.isBuffering) return;
    final want = _audioTarget(_video.position).inMilliseconds;
    final have = _audio.position.inMilliseconds;
    final drift = have - want;
    _lastDriftMs = drift;

    if (force || drift.abs() > kDubDriftThresholdMs) {
      _audio.seek(Duration(milliseconds: math.max(0, want)));
      if (_audio.rate != _video.rate) {
        _audio.setRate(_video.rate);
      }
      debugPrint('dub drift corrected: ${drift}ms');
    }
  }
}
