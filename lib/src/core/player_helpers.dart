import 'dart:ui' show lerpDouble;

/// `93_000` -> `"1:33"`, `3_725_000` -> `"1:02:05"`.
String formatDuration(Duration duration) {
  final total = duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

/// Offset label: `+150 ms`, `-2.4 s`.
String formatOffset(int offsetMs) {
  if (offsetMs == 0) return '0 ms';
  final sign = offsetMs > 0 ? '+' : '-';
  final abs = offsetMs.abs();
  if (abs >= 1000) {
    final seconds = abs / 1000;
    return '$sign${seconds.toStringAsFixed(seconds >= 10 ? 0 : 1)} s';
  }
  return '$sign$abs ms';
}

/// Clamped linear interpolation used by the player's volume/swipe HUD.
double clampLerp(double a, double b, double t) =>
    lerpDouble(a, b, t.clamp(0, 1))!;

/// Requests a smaller blogger/googleusercontent poster without breaking other
/// hosts. Generic and optional for hosts that do not need it.
String? sizedPoster(String? url, {int width = 400}) {
  if (url == null || url.isEmpty) return null;
  final parsed = Uri.tryParse(url);
  if (parsed == null) return url;
  if (!parsed.host.contains('blogger') &&
      !parsed.host.contains('googleusercontent')) {
    return url;
  }
  final segments = parsed.pathSegments.toList();
  if (segments.isEmpty) return url;
  final last = segments.last;
  if (!last.contains('=')) return url;
  segments[segments.length - 1] = last.replaceAll(
    RegExp(r'=s\d+(-c)?$|=w\d+(-h\d+)?(-c)?$'),
    '',
  );
  final rebuilt = parsed.replace(pathSegments: [...segments, 'w$width']);
  return rebuilt.toString();
}
