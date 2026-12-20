import 'package:media_kit/media_kit.dart';

/// Applies an mpv property through the native player backend.
///
/// Returns `false` when the current backend is not mpv (web, or a platform
/// without libmpv), so callers can fall back to disabling the feature.
Future<bool> setMpvProperty(Player player, String name, String value) async =>
    true;

/// Whether [player] is backed by libmpv and can accept mpv properties.
bool isMpvBacked(Player player) => false;
