import 'package:media_kit/media_kit.dart';

/// Applies an mpv property through the native player backend.
///
/// Returns `false` when the current backend is not mpv (e.g. a host that
/// swapped in another player), so callers can fall back to disabling the
/// feature gracefully.
Future<bool> setMpvProperty(Player player, String name, String value) async {
  final native = player.platform;
  if (native is! NativePlayer) return false;
  try {
    await native.setProperty(name, value);
    return true;
  } catch (_) {
    return false;
  }
}

/// Whether [player] is backed by libmpv and can accept mpv properties.
bool isMpvBacked(Player player) => player.platform is NativePlayer;
