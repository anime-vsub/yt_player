import 'dart:async';

import 'system_brightness.dart';

/// Platform-specific primitives used by [SystemControls].
///
/// The native implementation talks to `volume_controller`,
/// `device_screen_brightness` and (on Linux) logind. The web implementation is
/// a no-op so the package compiles and runs in browsers; callers then fall back
/// to player volume and software dimming.
abstract class SystemControlsBackend {
  const SystemControlsBackend();

  Future<void> prepareVolume();

  Future<double> readVolume();

  Future<void> writeVolume(double volume);

  Future<bool> readMuted();

  Future<void> writeMuted(bool muted);

  StreamSubscription<double>? listenVolume(void Function(double volume) onData);

  Future<SystemBrightnessCapabilities> readBrightnessCapabilities();

  Future<int> readBrightness();

  Future<void> writeBrightness(int value);

  Future<bool> checkBrightnessPermission();

  Future<void> requestBrightnessPermission();

  /// Detects the Linux logind fallback and makes it the brightness backend.
  Future<bool> initBrightnessFallback();

  /// Reads the brightness through the fallback, if one is active.
  Future<int?> readBrightnessFallback();

  /// Writes the brightness through the fallback, if one is active.
  Future<bool> writeBrightnessFallback(int percent);
}
