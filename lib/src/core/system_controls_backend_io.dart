import 'dart:async';
import 'dart:io' show Directory, File, Platform, Process;

import 'package:device_screen_brightness/device_screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

import 'system_brightness.dart';
import 'system_controls_backend.dart';

/// Native backend for desktop and mobile.
SystemControlsBackend createSystemControlsBackend() =>
    NativeSystemControlsBackend();

class NativeSystemControlsBackend extends SystemControlsBackend {
  NativeSystemControlsBackend();

  @override
  Future<void> prepareVolume() async {
    // We draw our own gesture HUD; avoid stacking the OS volume panel.
    VolumeController.instance.showSystemUI = false;
  }

  @override
  Future<double> readVolume() => VolumeController.instance.getVolume();

  @override
  Future<void> writeVolume(double volume) =>
      VolumeController.instance.setVolume(volume);

  @override
  Future<bool> readMuted() => VolumeController.instance.isMuted();

  @override
  Future<void> writeMuted(bool muted) =>
      VolumeController.instance.setMute(muted);

  @override
  StreamSubscription<double>? listenVolume(
    void Function(double volume) onData,
  ) => VolumeController.instance.addListener(onData, fetchInitialVolume: false);

  @override
  Future<SystemBrightnessCapabilities> readBrightnessCapabilities() async {
    final capabilities = await DeviceScreenBrightness.getCapabilities();
    return SystemBrightnessCapabilities(
      canRead: capabilities.canRead,
      canWrite: capabilities.canWrite,
      canObserve: capabilities.canObserve,
      writeSupport: switch (capabilities.writeSupport) {
        BrightnessWriteSupport.supported =>
          SystemBrightnessWriteSupport.supported,
        BrightnessWriteSupport.bestEffort =>
          SystemBrightnessWriteSupport.bestEffort,
        BrightnessWriteSupport.unsupported =>
          SystemBrightnessWriteSupport.unsupported,
      },
      requiresWriteSettingsPermission:
          capabilities.requiresWriteSettingsPermission,
      backend: capabilities.backend,
    );
  }

  @override
  Future<int> readBrightness() =>
      DeviceScreenBrightness.getBrightness(mode: BrightnessMode.system);

  @override
  Future<void> writeBrightness(int value) async {
    await DeviceScreenBrightness.setBrightness(
      value,
      mode: BrightnessMode.system,
    );
  }

  @override
  Future<bool> checkBrightnessPermission() =>
      DeviceScreenBrightness.hasPermission();

  @override
  Future<void> requestBrightnessPermission() =>
      DeviceScreenBrightness.requestPermission();

  _LinuxLogindBrightness? _fallback;

  @override
  Future<bool> initBrightnessFallback() async {
    if (!Platform.isLinux) return false;
    _fallback ??= await _LinuxLogindBrightness.detect();
    return _fallback != null;
  }

  @override
  Future<int?> readBrightnessFallback() async {
    final fallback = _fallback;
    if (fallback == null) return null;
    return fallback.readPercent();
  }

  @override
  Future<bool> writeBrightnessFallback(int percent) async {
    final fallback = _fallback;
    if (fallback == null) return false;
    return fallback.setPercent(percent);
  }
}

/// Linux fallback that changes the backlight through logind's D-Bus session
/// API, which works for active local sessions even when `/sys/class/backlight`
/// is root-owned and read-only for the user.
class _LinuxLogindBrightness {
  _LinuxLogindBrightness({required this.device, required this.maxBrightness});

  final String device;
  final int maxBrightness;
  String? _sessionPath;

  static Future<_LinuxLogindBrightness?> detect() async {
    if (!Platform.isLinux) return null;
    try {
      final dir = Directory('/sys/class/backlight');
      if (!await dir.exists()) return null;
      final paths = <String>[];
      await for (final entity in dir.list()) {
        if (entity is Directory) paths.add(entity.path);
      }
      paths.sort();
      for (final path in paths) {
        try {
          final maxText = await File('$path/max_brightness').readAsString();
          final max = int.tryParse(maxText.trim()) ?? 0;
          if (max <= 0) continue;
          await File('$path/brightness').readAsString();
          return _LinuxLogindBrightness(
            device: path.split('/').last,
            maxBrightness: max,
          );
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<int?> readPercent() async {
    try {
      final text = await File('/sys/class/backlight/$device/brightness')
          .readAsString();
      final current = int.tryParse(text.trim());
      if (current == null) return null;
      return (current * 100 / maxBrightness).round().clamp(0, 100);
    } catch (_) {
      return null;
    }
  }

  Future<String> _resolveSessionPath() async {
    final cached = _sessionPath;
    if (cached != null) return cached;
    var id = Platform.environment['XDG_SESSION_ID'];
    if (id == null || id.isEmpty) {
      try {
        final result = await Process.run('loginctl', const [
          'show-session',
          'auto',
          '-p',
          'Id',
          '--value',
        ]);
        if (result.exitCode == 0) id = (result.stdout as String).trim();
      } catch (_) {
        // Keep auto when the session cannot be discovered.
      }
    }
    final encoded = id == null || id.isEmpty
        ? 'auto'
        : '_${id.codeUnits.map((c) => c.toRadixString(16).padLeft(2, '0')).join()}';
    final path = '/org/freedesktop/login1/session/$encoded';
    _sessionPath = path;
    return path;
  }

  Future<bool> setPercent(int percent) async {
    final raw = (percent.clamp(0, 100) * maxBrightness / 100).round();
    final sessionPath = await _resolveSessionPath();
    try {
      final result = await Process.run('busctl', [
        'call',
        'org.freedesktop.login1',
        sessionPath,
        'org.freedesktop.login1.Session',
        'SetBrightness',
        'ssu',
        'backlight',
        device,
        '$raw',
      ]);
      if (result.exitCode == 0) return true;
    } catch (_) {
      // Try gdbus below.
    }
    try {
      final result = await Process.run('gdbus', [
        'call',
        '--system',
        '--dest',
        'org.freedesktop.login1',
        '--object-path',
        sessionPath,
        '--method',
        'org.freedesktop.login1.Session.SetBrightness',
        "'backlight'",
        "'${device.replaceAll("'", '')}'",
        '$raw',
      ]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
