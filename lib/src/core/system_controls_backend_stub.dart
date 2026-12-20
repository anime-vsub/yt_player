import 'dart:async';

import 'system_brightness.dart';
import 'system_controls_backend.dart';

/// Creates the platform backend for the current target.
SystemControlsBackend createSystemControlsBackend() =>
    const UnsupportedSystemControlsBackend();

/// Fallback used on web (and anywhere no native plugin is available).
///
/// Everything reports unavailable so [SystemControls] keeps its optimistic
/// local values and callers fall back to player volume/software dimming.
class UnsupportedSystemControlsBackend extends SystemControlsBackend {
  const UnsupportedSystemControlsBackend();

  @override
  Future<void> prepareVolume() async {}

  @override
  Future<double> readVolume() async {
    throw UnsupportedError('System volume is not available on this platform.');
  }

  @override
  Future<void> writeVolume(double volume) async {
    throw UnsupportedError('System volume is not available on this platform.');
  }

  @override
  Future<bool> readMuted() async => false;

  @override
  Future<void> writeMuted(bool muted) async {
    throw UnsupportedError('System mute is not available on this platform.');
  }

  @override
  StreamSubscription<double>? listenVolume(
    void Function(double volume) onData,
  ) => null;

  @override
  Future<SystemBrightnessCapabilities> readBrightnessCapabilities() async =>
      const SystemBrightnessCapabilities();

  @override
  Future<int> readBrightness() async {
    throw UnsupportedError(
      'System brightness is not available on this platform.',
    );
  }

  @override
  Future<void> writeBrightness(int value) async {
    throw UnsupportedError(
      'System brightness is not available on this platform.',
    );
  }

  @override
  Future<bool> checkBrightnessPermission() async => false;

  @override
  Future<void> requestBrightnessPermission() async {}

  @override
  Future<bool> initBrightnessFallback() async => false;

  @override
  Future<int?> readBrightnessFallback() async => null;

  @override
  Future<bool> writeBrightnessFallback(int percent) async => false;
}
