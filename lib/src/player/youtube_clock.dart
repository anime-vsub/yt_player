import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'playback_engine.dart';

/// Localized error wording injected by the player; the clock itself stays free
/// of UI strings so it can be reused and tested without a BuildContext.
class YoutubeStrings {
  const YoutubeStrings({
    this.initFailed = 'Could not start the YouTube player.',
    this.rejected,
  });

  final String initFailed;
  final String Function(Object? code)? rejected;

  String rejectedText(Object? code) =>
      rejected?.call(code) ?? 'YouTube refused to play (code $code).';
}

/// [MediaClock] over the YouTube IFrame API inside a WebView.
///
/// The page is a thin wrapper: it loads the official IFrame API, creates the
/// player with `controls=0`, and posts its state back to Dart every 250 ms
/// through a JavaScript channel. Dart owns all UI, so the same overlay works
/// here and on the native engine, and [`DubSyncEngine`] can treat this as just
/// another video clock.
class YoutubeClock implements MediaClock {
  YoutubeClock({
    required this.videoId,
    this.initialMuted = false,
    this.strings = const YoutubeStrings(),
  });

  /// Must match the channel name used by [_wrapperHtml].
  static const jsChannel = 'AniDubYoutube';

  final String videoId;
  final bool initialMuted;
  final YoutubeStrings strings;

  final _position = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _errors = StreamController<String>.broadcast();

  WebViewController? _controller;

  Duration _positionValue = Duration.zero;
  Duration _durationValue = Duration.zero;
  bool _playingValue = false;
  bool _bufferingValue = true;
  double _rateValue = 1.0;
  double _volumeValue = 1.0;
  bool _ready = false;
  bool _disposed = false;
  final _readyCompleter = Completer<void>();

  @override
  Duration get position => _positionValue;

  @override
  Duration get duration => _durationValue;

  @override
  bool get isPlaying => _playingValue;

  @override
  bool get isBuffering => _bufferingValue;

  @override
  double get rate => _rateValue;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<bool> get bufferingStream => _buffering.stream;

  @override
  Stream<Duration> get durationStream => _duration.stream;

  @override
  Stream<bool> get completedStream => _completed.stream;

  @override
  Stream<String> get errorStream => _errors.stream;

  /// Resolves when the IFrame API reports the player is ready.
  Future<void> get ready => _readyCompleter.future;

  /// The WebView the stage renders.
  WebViewController? get webController => _controller;

  /// Builds the controller the stage widget renders. Call once per episode.
  WebViewController createController() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF000000))
      ..addJavaScriptChannel(jsChannel, onMessageReceived: _onMessage)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            // Backstop: a blocked iframe_api script must not hang the player.
            Timer(const Duration(seconds: 10), () {
              if (!_ready && !_disposed) {
                _errors.add(strings.initFailed);
              }
            });
          },
          onWebResourceError: (error) {
            if (!_disposed) _errors.add(error.description);
          },
        ),
      )
      ..loadHtmlString(_wrapperHtml(videoId, initialMuted));
    _controller = controller;
    return controller;
  }

  void _onMessage(JavaScriptMessage message) {
    if (_disposed) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(message.message);
    } catch (_) {
      return;
    }
    if (decoded is! Map<String, Object?>) return;

    switch (decoded['type']) {
      case 'ready':
        _ready = true;
        if (!_readyCompleter.isCompleted) _readyCompleter.complete();
        _eval('aniDubPlayer.setVolume(${(_volumeValue * 100).round()});');
      case 'state':
        _applyState(decoded);
      case 'error':
        final code = decoded['code'];
        _errors.add(strings.rejectedText(code));
    }
  }

  void _applyState(Map<String, Object?> state) {
    final positionMs = (state['time'] as num?)?.toDouble() ?? 0;
    final durationMs = (state['duration'] as num?)?.toDouble() ?? 0;
    final playerState = (state['state'] as num?)?.toInt() ?? -1;

    _positionValue = Duration(milliseconds: (positionMs * 1000).round());
    _durationValue = Duration(milliseconds: (durationMs * 1000).round());

    final playing = playerState == 1;
    // IFrame codes: -1 unstarted, 3 buffering, 0 ended.
    final buffering = playerState == 3 || playerState == -1;

    if (playing != _playingValue) {
      _playingValue = playing;
      _playing.add(playing);
    }
    if (buffering != _bufferingValue) {
      _bufferingValue = buffering;
      _buffering.add(buffering);
    }
    _position.add(_positionValue);
    _duration.add(_durationValue);
    if (playerState == 0) _completed.add(true);
  }

  @override
  Future<void> play() async {
    await _eval('aniDubPlayer.playVideo();');
  }

  @override
  Future<void> pause() async {
    await _eval('aniDubPlayer.pauseVideo();');
  }

  @override
  Future<void> seek(Duration position) async {
    final seconds = (position.inMilliseconds / 1000).toStringAsFixed(3);
    await _eval('aniDubPlayer.seekTo($seconds, true);');
    _positionValue = position;
    _position.add(position);
  }

  @override
  Future<void> setRate(double rate) async {
    _rateValue = rate;
    await _eval('aniDubPlayer.setPlaybackRate($rate);');
  }

  @override
  Future<void> setVolume(double volume) async {
    _volumeValue = volume;
    _eval('aniDubPlayer.setVolume(${(volume * 100).round().clamp(0, 100)});');
  }

  Future<void> _eval(String js) async {
    final controller = _controller;
    if (controller == null || _disposed) return;
    try {
      await controller.runJavaScript(js);
    } catch (error) {
      debugPrint('youtube js failed: $error');
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _eval('if (window.aniDubPlayer) { aniDubPlayer.destroy(); }');
    _controller = null;
    await _position.close();
    await _playing.close();
    await _buffering.close();
    await _duration.close();
    await _completed.close();
    await _errors.close();
  }

  /// The wrapper page. Kept as one string so the Dart↔JS contract is readable
  /// in a single place.
  static String _wrapperHtml(String videoId, bool muted) {
    final id = jsonEncode(videoId);
    final mute = muted ? 'true' : 'false';
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<style>
  html, body { margin:0; padding:0; background:#000; height:100%; overflow:hidden; }
  #player, iframe { width:100%; height:100%; border:0; }
</style>
</head>
<body>
<div id="player"></div>
<script>
  var aniDubPlayer = null;
  var aniDubTick = null;
  var aniDubTag = '$jsChannel';

  function send(payload) {
    try {
      if (window[aniDubTag] && window[aniDubTag].postMessage) {
        window[aniDubTag].postMessage(JSON.stringify(payload));
      }
    } catch (e) {}
  }

  function snapshot(type) {
    if (!aniDubPlayer || !aniDubPlayer.getCurrentTime) return;
    send({
      type: type,
      time: aniDubPlayer.getCurrentTime(),
      duration: aniDubPlayer.getDuration(),
      state: aniDubPlayer.getPlayerState()
    });
  }

  var apiTag = document.createElement('script');
  apiTag.src = 'https://www.youtube.com/iframe_api';
  document.head.appendChild(apiTag);

  window.onYouTubeIframeAPIReady = function () {
    aniDubPlayer = new YT.Player('player', {
      videoId: $id,
      playerVars: {
        autoplay: 1,
        controls: 0,
        rel: 0,
        modestbranding: 1,
        playsinline: 1,
        disablekb: 1,
        fs: 0,
        iv_load_policy: 3
      },
      events: {
        onReady: function (event) {
          if ($mute) event.target.mute();
          event.target.playVideo();
          send({ type: 'ready' });
          aniDubTick = setInterval(function () { snapshot('state'); }, 250);
        },
        onStateChange: function (event) {
          send({
            type: 'state',
            time: aniDubPlayer.getCurrentTime ? aniDubPlayer.getCurrentTime() : 0,
            duration: aniDubPlayer.getDuration ? aniDubPlayer.getDuration() : 0,
            state: event.data
          });
        },
        onError: function (event) {
          send({ type: 'error', code: event.data });
        }
      }
    });
  };
</script>
</body>
</html>
''';
  }
}
