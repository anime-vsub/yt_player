import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// How the cinematic ambient light behind the player is rendered.
enum AmbientLightMode {
  /// Default, closest to YouTube: a heavily blurred miniature of the current
  /// frame (or poster) scaled up behind the player and crossfaded over time.
  youtube,

  /// Lightweight 5-color regional palette glow (blobs + soft card shadows).
  palette,

  /// Disables ambient lighting altogether.
  off,
}

/// Five glow colors extracted from a video frame (or poster fallback).
///
/// The Rust core (`yt_player_core::ambient`) computes them on a worker thread;
/// this is the immutable value the Flutter widgets animate between.
@immutable
class AmbientPalette {
  const AmbientPalette({
    required this.left,
    required this.right,
    required this.bottom,
    required this.top,
    required this.primary,
  });

  /// `[left, right, bottom, top, primary]` order produced by Rust.
  factory AmbientPalette.fromRgbValues(List<int> values) {
    if (values.length < 5) return fallback;
    Color parse(int value) => Color(0xFF000000 | (value & 0xFFFFFF));
    return AmbientPalette(
      left: parse(values[0]),
      right: parse(values[1]),
      bottom: parse(values[2]),
      top: parse(values[3]),
      primary: parse(values[4]),
    );
  }

  static const AmbientPalette fallback = AmbientPalette(
    left: Color(0xFF2A3A5C),
    right: Color(0xFF4A2B44),
    bottom: Color(0xFF1E3448),
    top: Color(0xFF2D2948),
    primary: Color(0xFF3B4560),
  );

  final Color left;
  final Color right;
  final Color bottom;
  final Color top;
  final Color primary;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AmbientPalette &&
          other.left == left &&
          other.right == right &&
          other.bottom == bottom &&
          other.top == top &&
          other.primary == primary;

  @override
  int get hashCode => Object.hash(left, right, bottom, top, primary);
}

/// A tiny blurred frame encoded as PNG by Rust, ready for `Image.memory`.
@immutable
class AmbientFrame {
  const AmbientFrame({
    required this.pngBytes,
    required this.width,
    required this.height,
  });

  final Uint8List pngBytes;
  final int width;
  final int height;
}

/// Both renderings produced from one sampled frame.
@immutable
class AmbientSnapshot {
  const AmbientSnapshot({required this.palette, this.frame});

  final AmbientPalette palette;
  final AmbientFrame? frame;
}

/// Runs the Rust palette analyzer over a small RGBA frame buffer.
typedef AmbientAnalyzer = Future<List<int>> Function(
  Uint8List rgba,
  int width,
  int height,
);

/// Returns the blurred PNG of a small RGBA frame from Rust.
typedef AmbientFrameEncoder = Future<Uint8List?> Function(
  Uint8List rgba,
  int width,
  int height,
);

/// Decodes encoded frame bytes into a full snapshot. Injectable so tests can
/// bypass the engine image codec while exercising controller plumbing.
typedef AmbientFrameDecoder = Future<AmbientSnapshot?> Function(
  Uint8List bytes,
);

/// Grabs one encoded frame from the current player.
typedef AmbientFrameCapture = Future<Uint8List?> Function();

/// Keeps the current ambient palette + blurred frame in sync with the video.
///
/// Frames are decoded off the UI thread by the engine, downscaled to 48×27
/// before a single `toByteData` copy, then shipped to Rust. Sampling is slow
/// (every 2.4 s) because ambient lighting is meant to fade gently, not follow
/// fast cuts frame-by-frame.
class AmbientLightController extends ChangeNotifier {
  AmbientLightController({
    required AmbientAnalyzer analyzer,
    AmbientFrameEncoder? frameEncoder,
    AmbientFrameDecoder? frameDecoder,
    AmbientPalette? initialPalette,
    AmbientFrame? initialFrame,
    this.sampleInterval = const Duration(milliseconds: 2400),
  }) : _analyzer = analyzer, // ignore: prefer_initializing_formals
       _frameEncoder = frameEncoder, // ignore: prefer_initializing_formals
       _frameDecoder = frameDecoder, // ignore: prefer_initializing_formals
       _palette = initialPalette,
       _frame = initialFrame;

  final AmbientAnalyzer _analyzer;
  final AmbientFrameEncoder? _frameEncoder;
  final AmbientFrameDecoder? _frameDecoder;
  final Duration sampleInterval;

  AmbientPalette? _palette;
  AmbientPalette? get palette => _palette;

  AmbientFrame? _frame;
  AmbientFrame? get frame => _frame;

  bool _hasLiveFrame = false;
  bool _disposed = false;
  String? _posterUrl;
  int _posterRequest = 0;

  Timer? _timer;
  AmbientFrameCapture? _capture;
  bool _capturing = false;
  bool _sampling = false;

  /// Seeds the glow from the series poster before the first video frame.
  ///
  /// Ignored once real playback has produced a frame so returning from the
  /// player never snaps the lighting back to the poster.
  Future<void> preparePoster(String? url) async {
    if (_disposed || url == null || url.isEmpty || url == _posterUrl) return;
    _posterUrl = url;
    final request = ++_posterRequest;
    final bytes = await _fetchBytes(url);
    if (_disposed || request != _posterRequest || bytes == null) return;
    final snapshot = await _decodeFrame(bytes);
    if (_disposed ||
        request != _posterRequest ||
        snapshot == null ||
        _hasLiveFrame) {
      return;
    }
    _applySnapshot(snapshot, live: false);
  }

  /// Analyzes a single encoded frame (JPEG/PNG) and updates both renderings.
  Future<void> submitFrameBytes(Uint8List bytes) async {
    if (_disposed || bytes.isEmpty) return;
    final snapshot = await _decodeFrame(bytes);
    if (_disposed || snapshot == null) return;
    _applySnapshot(snapshot, live: true);
  }

  Future<AmbientSnapshot?> _decodeFrame(Uint8List bytes) {
    final custom = _frameDecoder;
    if (custom != null) return custom(bytes);
    return decodeAmbientSnapshot(
      bytes,
      analyzer: _analyzer,
      frameEncoder: _frameEncoder,
    );
  }

  /// Starts periodic frame sampling while the native player is playing.
  ///
  /// Calling it again while already running swaps the capture callback without
  /// stacking timers (episode switches and quality changes).
  void startCapture(AmbientFrameCapture capture) {
    if (_disposed) return;
    _capture = capture;
    if (_capturing) return;
    _capturing = true;
    unawaited(_sampleOnce());
    _timer = Timer.periodic(sampleInterval, (_) => unawaited(_sampleOnce()));
  }

  /// Stops the timer, keeping the last frame/colors on screen while paused.
  void stopCapture() {
    _timer?.cancel();
    _timer = null;
    _capturing = false;
    _capture = null;
  }

  Future<void> _sampleOnce() async {
    if (_disposed || _sampling || !_capturing) return;
    final capture = _capture;
    if (capture == null) return;
    _sampling = true;
    try {
      final bytes = await capture();
      if (bytes != null && bytes.isNotEmpty && _capturing) {
        await submitFrameBytes(bytes);
      }
    } catch (_) {
      // A failed screenshot (seek race, output resize) just keeps the last
      // lighting; the next tick tries again.
    } finally {
      _sampling = false;
    }
  }

  void _applySnapshot(AmbientSnapshot snapshot, {required bool live}) {
    final nextFrame = snapshot.frame ?? _frame;
    final changed =
        _palette != snapshot.palette || !identical(_frame, nextFrame);
    _palette = snapshot.palette;
    _frame = nextFrame;
    if (live && snapshot.frame != null) _hasLiveFrame = true;
    if (changed) notifyListeners();
  }

  Future<Uint8List?> _fetchBytes(String url) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      // Browsers reject forbidden request headers (including User-Agent) in
      // fetch/XHR, so only set the UA on native targets.
      if (!kIsWeb) {
        request.headers['User-Agent'] =
            'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like '
            'Gecko) Chrome/130.0 Safari/537.36';
      }
      request.headers['Accept'] = 'image/*';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 8),
      )) {
        builder.add(chunk);
        if (builder.length > 8 * 1024 * 1024) return null;
      }
      return builder.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stopCapture();
    super.dispose();
  }
}

const int _ambientSampleWidth = 48;
const int _ambientSampleHeight = 27;

/// Decodes [encoded] bytes, downsamples them and asks Rust for both the
/// 5-color palette and the blurred frame PNG. Returns null for corrupt images
/// or bridge failures.
Future<AmbientSnapshot?> decodeAmbientSnapshot(
  Uint8List encoded, {
  required AmbientAnalyzer analyzer,
  AmbientFrameEncoder? frameEncoder,
}) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(
      encoded,
      targetWidth: _ambientSampleWidth,
      targetHeight: _ambientSampleHeight,
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    final width = image.width;
    final height = image.height;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    final rgba = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final values = await analyzer(rgba, width, height);
    if (values.length < 5) return null;

    Uint8List? png;
    if (frameEncoder != null) {
      try {
        png = await frameEncoder(rgba, width, height);
      } catch (_) {
        png = null;
      }
    }
    return AmbientSnapshot(
      palette: AmbientPalette.fromRgbValues(values),
      frame: png == null || png.isEmpty
          ? null
          : AmbientFrame(pngBytes: png, width: width, height: height),
    );
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

/// Soft box shadows that paint the 5-color glow around the player card.
List<BoxShadow> ambientGlowShadows(
  AmbientPalette palette, {
  double intensity = 1.0,
}) {
  double alpha(double base) => (base * intensity).clamp(0.0, 1.0);
  return [
    BoxShadow(
      color: palette.primary.withValues(alpha: alpha(0.42)),
      blurRadius: 96,
      spreadRadius: 2,
    ),
    BoxShadow(
      color: palette.left.withValues(alpha: alpha(0.36)),
      blurRadius: 88,
      offset: const Offset(-30, 8),
    ),
    BoxShadow(
      color: palette.right.withValues(alpha: alpha(0.36)),
      blurRadius: 88,
      offset: const Offset(30, 8),
    ),
    BoxShadow(
      color: palette.bottom.withValues(alpha: alpha(0.38)),
      blurRadius: 92,
      offset: const Offset(0, 36),
    ),
    BoxShadow(
      color: palette.top.withValues(alpha: alpha(0.26)),
      blurRadius: 72,
      offset: const Offset(0, -22),
    ),
  ];
}

/// Animated cinematic light painted behind the inline player on the detail
/// hero. [mode] defaults to the YouTube-style blurred-frame backdrop; pass
/// [AmbientLightMode.palette] to use the lightweight 5-color glow instead.
class AmbientWash extends StatelessWidget {
  const AmbientWash({
    super.key,
    required this.controller,
    this.mode = AmbientLightMode.youtube,
    this.opacity = 1.0,
  });

  final AmbientLightController controller;
  final AmbientLightMode mode;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          if (opacity <= 0 || mode == AmbientLightMode.off) {
            return const SizedBox.shrink();
          }
          final palette = controller.palette;
          if (mode == AmbientLightMode.palette) {
            if (palette == null) return const SizedBox.shrink();
            return _PaletteWash(palette: palette, opacity: opacity);
          }

          final frame = controller.frame;
          if (frame != null) {
            return _FrameWash(frame: frame, opacity: opacity);
          }
          // No blurred frame yet (or the encoder failed): the 5-color palette
          // is the graceful fallback even in YouTube mode.
          if (palette == null) return const SizedBox.shrink();
          return _PaletteWash(palette: palette, opacity: opacity);
        },
      ),
    );
  }
}

/// YouTube-style backdrop: the tiny Rust-blurred frame scaled up behind the
/// player (never over it), crossfaded with the previous sample over 900 ms.
class _FrameWash extends StatelessWidget {
  const _FrameWash({required this.frame, required this.opacity});

  final AmbientFrame frame;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: (opacity * 0.78).clamp(0.0, 1.0),
          child: ClipRect(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 900),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, ?current],
              ),
              child: Transform.scale(
                key: ValueKey(frame),
                scale: 1.32,
                child: Image.memory(
                  frame.pngBytes,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
        // Soft vignette so the glow fades into the dark page like YouTube's
        // scrimmed cinematics layer instead of ending as a hard image edge.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.0, 0.48, 0.74, 1.0],
              colors: [
                Color(0x8008090D),
                Color(0x2208090D),
                Color(0x6608090D),
                Color(0xEE08090D),
              ],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.center,
              radius: 1.0,
              colors: [Color(0x00000000), Color(0x00000000), Color(0x9908090D)],
              stops: [0.0, 0.56, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lightweight 5-color radial blobs used by [AmbientLightMode.palette].
class _PaletteWash extends StatelessWidget {
  const _PaletteWash({required this.palette, required this.opacity});

  final AmbientPalette palette;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          const duration = Duration(milliseconds: 900);
          const curve = Curves.easeOutCubic;
          Widget blob({
            required Color color,
            required double left,
            required double top,
            required double size,
            required double peak,
          }) {
            return Positioned(
              left: left,
              top: top,
              width: size,
              height: size,
              child: AnimatedContainer(
                duration: duration,
                curve: curve,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      color.withValues(alpha: peak),
                      color.withValues(alpha: peak * 0.45),
                      color.withValues(alpha: 0),
                    ],
                    stops: const [0.0, 0.48, 1.0],
                  ),
                ),
              ),
            );
          }

          final side = (width * 0.72).clamp(280.0, 760.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              blob(
                color: palette.left,
                left: -width * 0.16,
                top: height * 0.15,
                size: side,
                peak: 0.44,
              ),
              blob(
                color: palette.right,
                left: width - side * 0.84,
                top: height * 0.12,
                size: side,
                peak: 0.42,
              ),
              blob(
                color: palette.bottom,
                left: (width - side) / 2,
                top: height - side * 0.58,
                size: side,
                peak: 0.46,
              ),
              blob(
                color: palette.primary,
                left: (width - side) / 2,
                top: -side * 0.42,
                size: side,
                peak: 0.24,
              ),
            ],
          );
        },
      ),
    );
  }
}
