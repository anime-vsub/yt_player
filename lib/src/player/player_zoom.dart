import 'package:material_ui/material_ui.dart';

/// Minimum video zoom (fit inside the player box).
const double kMinPlayerZoom = 1.0;

/// Maximum video zoom reached by a pinch-out gesture.
const double kMaxPlayerZoom = 2.5;

/// Formats the zoom level shown in the pinch HUD, e.g. `1.5×`.
String formatPlayerZoom(double zoom) {
  final clamped = zoom.clamp(kMinPlayerZoom, kMaxPlayerZoom).toDouble();
  return '${clamped.toStringAsFixed(1)}×';
}

/// Clamps a raw pinch scale and snaps values close to 1× back to the default
/// fit so pinching back in reliably restores the uncropped video.
double resolvePlayerZoom(double rawZoom) {
  if (!rawZoom.isFinite) return kMinPlayerZoom;
  if (rawZoom <= 1.03) return kMinPlayerZoom;
  return rawZoom.clamp(kMinPlayerZoom, kMaxPlayerZoom).toDouble();
}

/// Video surface wrapper that scales the picture around its center while
/// clipping to the player box, leaving captions and controls untouched.
class PlayerZoomSurface extends StatelessWidget {
  const PlayerZoomSurface({super.key, required this.zoom, required this.child});

  final double zoom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clamped = zoom.clamp(kMinPlayerZoom, kMaxPlayerZoom).toDouble();
    return ClipRect(
      child: Transform.scale(
        key: const ValueKey('player-zoom-surface'),
        scale: clamped,
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}
