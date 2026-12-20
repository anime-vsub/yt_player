import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Pure-Dart mirror of `yt_player_core::ambient` used on web (where Native
/// Assets cannot load the Rust library) and as a fallback if the bridge fails.
///
/// Kept close to the Rust implementation so a frame produces the same kind of
/// glow on every platform.
List<int> analyzeAmbientPalette(Uint8List rgba, int width, int height) {
  final w = width;
  final h = height;
  if (w <= 0 || h <= 0 || rgba.length < w * h * 4) return const <int>[];

  final all = _Accumulator();
  final left = _Accumulator();
  final right = _Accumulator();
  final top = _Accumulator();
  final bottom = _Accumulator();

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final alpha = rgba[i + 3];
      if (alpha < 16) continue;
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final weight = _pixelWeight(r, g, b);
      if (weight <= 0) continue;
      all.add(r, g, b, weight);
      final xPct = (x * 100) ~/ w;
      final yPct = (y * 100) ~/ h;
      if (xPct < 22) left.add(r, g, b, weight);
      if (xPct >= 78) right.add(r, g, b, weight);
      if (yPct < 18) top.add(r, g, b, weight);
      if (yPct >= 74) bottom.add(r, g, b, weight);
    }
  }

  const fallback = 0x1B2430;
  final primary = _normalize(all.colorOr(fallback));
  return [
    _normalize(left.colorOr(primary)),
    _normalize(right.colorOr(primary)),
    _normalize(bottom.colorOr(primary)),
    _normalize(top.colorOr(primary)),
    primary,
  ];
}

/// Blurs a tiny RGBA frame (two separable box passes) and encodes it as PNG.
Future<Uint8List?> blurAmbientFrame(
  Uint8List rgba,
  int width,
  int height,
) async {
  final w = width;
  final h = height;
  if (w <= 0 || h <= 0 || rgba.length < w * h * 4) return null;

  final pixels = List<List<double>>.generate(w * h, (index) {
    final i = index * 4;
    return [rgba[i].toDouble(), rgba[i + 1].toDouble(), rgba[i + 2].toDouble()];
  });
  final radius = math.max(2, math.min(w, h) ~/ 6);
  final first = _boxBlur(pixels, w, h, radius);
  final second = _boxBlur(first, w, h, radius);

  final out = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    final pixel = second[i];
    out[i * 4] = pixel[0].round().clamp(0, 255);
    out[i * 4 + 1] = pixel[1].round().clamp(0, 255);
    out[i * 4 + 2] = pixel[2].round().clamp(0, 255);
    out[i * 4 + 3] = 255;
  }

  ui.Image? image;
  try {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, (decoded) {
      if (!completer.isCompleted) completer.complete(decoded);
    });
    image = await completer.future.timeout(const Duration(seconds: 4));
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
  }
}

class _Accumulator {
  double r = 0;
  double g = 0;
  double b = 0;
  double weight = 0;

  void add(int red, int green, int blue, double pixelWeight) {
    r += red * pixelWeight;
    g += green * pixelWeight;
    b += blue * pixelWeight;
    weight += pixelWeight;
  }

  int colorOr(int fallback) {
    if (weight <= 1e-9) return fallback;
    return _pack(
      (r / weight).round().clamp(0, 255),
      (g / weight).round().clamp(0, 255),
      (b / weight).round().clamp(0, 255),
    );
  }
}

int _pack(int r, int g, int b) => (r << 16) | (g << 8) | b;

List<int> _unpack(int color) => [
  (color >> 16) & 0xFF,
  (color >> 8) & 0xFF,
  color & 0xFF,
];

int _normalize(int color) {
  final rgb = _unpack(color);
  final rf = rgb[0].toDouble();
  final gf = rgb[1].toDouble();
  final bf = rgb[2].toDouble();
  final luma = 0.2126 * rf + 0.7152 * gf + 0.0722 * bf;
  const saturationBoost = 1.28;
  var nr = luma + (rf - luma) * saturationBoost;
  var ng = luma + (gf - luma) * saturationBoost;
  var nb = luma + (bf - luma) * saturationBoost;

  final newLuma = 0.2126 * nr + 0.7152 * ng + 0.0722 * nb;
  final targetLuma = newLuma.clamp(58.0, 205.0);
  if (newLuma > 0.001) {
    final scale = targetLuma / newLuma;
    nr *= scale;
    ng *= scale;
    nb *= scale;
  } else {
    nr = 58;
    ng = 58;
    nb = 58;
  }
  return _pack(
    nr.round().clamp(0, 255),
    ng.round().clamp(0, 255),
    nb.round().clamp(0, 255),
  );
}

double _pixelWeight(int r, int g, int b) {
  final luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
  if (luma < 0.025) return 0;
  final max = math.max(r, math.max(g, b));
  final min = math.min(r, math.min(g, b));
  final saturation = (max - min) / 255.0;
  return 0.12 + saturation * 1.5 + luma * 0.45;
}

List<List<double>> _boxBlur(List<List<double>> src, int w, int h, int radius) {
  final tmp = List<List<double>>.generate(
    w * h,
    (_) => List<double>.filled(3, 0),
  );
  final out = List<List<double>>.generate(
    w * h,
    (_) => List<double>.filled(3, 0),
  );
  final r = radius;
  final maxX = w - 1;
  final maxY = h - 1;

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sr = 0.0;
      var sg = 0.0;
      var sb = 0.0;
      var n = 0.0;
      for (var dx = -r; dx <= r; dx++) {
        final sx = (x + dx).clamp(0, maxX);
        final p = src[y * w + sx];
        sr += p[0];
        sg += p[1];
        sb += p[2];
        n += 1;
      }
      tmp[y * w + x] = [sr / n, sg / n, sb / n];
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sr = 0.0;
      var sg = 0.0;
      var sb = 0.0;
      var n = 0.0;
      for (var dy = -r; dy <= r; dy++) {
        final sy = (y + dy).clamp(0, maxY);
        final p = tmp[sy * w + x];
        sr += p[0];
        sg += p[1];
        sb += p[2];
        n += 1;
      }
      out[y * w + x] = [sr / n, sg / n, sb / n];
    }
  }
  return out;
}
