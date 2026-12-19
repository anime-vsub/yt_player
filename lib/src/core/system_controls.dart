import 'dart:async';
import 'dart:io' show Directory, File, Platform, Process;

import 'package:device_screen_brightness/device_screen_brightness.dart';
import 'package:flutter/foundation.dart';
import 'package:volume_controller/volume_controller.dart';

/// App-wide gateway to OS volume and screen brightness.
///
/// Gestures and shortcuts change the real device values through
/// [VolumeController] and [DeviceScreenBrightness]. When a native backend is
/// unavailable (headless test hosts, virtual machines, denied permissions) the
/// optimistic local value stays usable and callers fall back to player volume
/// or software dimming.
class SystemControls extends ChangeNotifier {
  SystemControls({
    Future<double> Function()? readVolume,
    Future<void> Function(double volume)? writeVolume,
    Future<bool> Function()? readMuted,
    Future<void> Function(bool muted)? writeMuted,
    Future<int> Function()? readBrightness,
    Future<void> Function(int value)? writeBrightness,
    Future<BrightnessCapabilities> Function()? readBrightnessCapabilities,
    Future<bool> Function()? checkBrightnessPermission,
    Future<void> Function()? askBrightnessPermission,
    bool observeVolume = true,
  })  : _getVolume = readVolume,
        _setVolume = writeVolume,
        _isMuted = readMuted,
        _setMute = writeMuted,
        _getBrightness = readBrightness,
        _setBrightness = writeBrightness,
        _getBrightnessCapabilities = readBrightnessCapabilities,
        _hasBrightnessPermission = checkBrightnessPermission,
        _requestBrightnessPermission = askBrightnessPermission,
        _listenSystemVolume = observeVolume;

  /// Shared instance used by the player screen and overlay.
  static final SystemControls instance = SystemControls();

  final Future<double> Function()? _getVolume;
  final Future<void> Function(double volume)? _setVolume;
  final Future<bool> Function()? _isMuted;
  final Future<void> Function(bool muted)? _setMute;
  final Future<int> Function()? _getBrightness;
  final Future<void> Function(int value)? _setBrightness;
  final Future<BrightnessCapabilities> Function()? _getBrightnessCapabilities;
  final Future<bool> Function()? _hasBrightnessPermission;
  final Future<void> Function()? _requestBrightnessPermission;
  final bool _listenSystemVolume;

  bool get _usesCustomVolume => _getVolume != null || _setVolume != null;
  bool get _usesCustomBrightness =>
      _getBrightness != null || _setBrightness != null;

  double _volume = 1.0;
  double _brightness = 1.0;
  bool _muted = false;
  bool _volumeAvailable = true;
  bool _brightnessAvailable = true;
  bool _brightnessNeedsPermission = false;
  bool _brightnessPermissionRequested = false;
  _LinuxLogindBrightness? _logindBrightness;
  bool _useLogindBrightness = false;
  int? _pendingLogindPercent;
  bool _logindWriting = false;
  double _lastNonZeroVolume = 1.0;
  StreamSubscription<double>? _volumeSubscription;
  Future<void>? _initFuture;
  bool _disposed = false;

  /// System output volume, `0.0`–`1.0`.
  double get volume => _volume;

  /// System screen brightness, `0.0`–`1.0`.
  double get brightness => _brightness;

  /// Whether the system output is currently muted.
  bool get muted => _muted;

  /// False once the native volume backend is known to be unavailable.
  bool get volumeAvailable => _volumeAvailable;

  /// False when brightness cannot be written system-wide (unsupported
  /// backlight, permission denied). Callers may dim their own surface instead.
  bool get brightnessAvailable => _brightnessAvailable;

  /// Reads the current system values once and starts observing external
  /// volume changes. Safe to call repeatedly.
  Future<void> init() => _initFuture ??= _init();

  Future<void> _init() async {
    try {
      if (!_usesCustomVolume) {
        // We draw our own gesture HUD; avoid stacking the OS volume panel.
        VolumeController.instance.showSystemUI = false;
      }
      final readVolume =
          _getVolume ?? VolumeController.instance.getVolume;
      final value = await readVolume();
      _volume = value.clamp(0.0, 1.0);
      if (_volume > 0.001) _lastNonZeroVolume = _volume;
      _volumeAvailable = true;
      try {
        final readMuted = _isMuted ?? VolumeController.instance.isMuted;
        _muted = await readMuted();
      } catch (_) {
        // Mute probing is optional on some desktop backends.
      }
      if (_listenSystemVolume && !_usesCustomVolume) {
        try {
          _volumeSubscription = VolumeController.instance.addListener(
            (value) {
              final next = value.clamp(0.0, 1.0);
              if ((next - _volume).abs() < 0.0005 && (next > 0 || !_muted)) {
                return;
              }
              _volume = next;
              if (next > 0.001) {
                _lastNonZeroVolume = next;
                _muted = false;
              }
              _notify();
            },
            fetchInitialVolume: false,
          );
        } catch (_) {
          // Listening is a convenience; setting volume still works.
        }
      }
    } catch (_) {
      _volumeAvailable = false;
    }
    await _initBrightness();
    _notify();
  }

  Future<void> _initBrightness() async {
    if (_usesCustomBrightness) {
      _brightnessAvailable = true;
      final readBrightness = _getBrightness;
      if (readBrightness != null) {
        try {
          final value = await readBrightness();
          _brightness = (value / 100).clamp(0.0, 1.0);
        } catch (_) {
          _brightnessAvailable = false;
        }
      }
      return;
    }

    try {
      final readCapabilities = _getBrightnessCapabilities ??
          DeviceScreenBrightness.getCapabilities;
      final capabilities = await readCapabilities();
      _brightnessNeedsPermission = capabilities.requiresWriteSettingsPermission;
      final pluginWritable = capabilities.canRead &&
          capabilities.writeSupport != BrightnessWriteSupport.unsupported;
      if (pluginWritable) {
        final value = await DeviceScreenBrightness.getBrightness(
          mode: BrightnessMode.system,
        );
        _brightness = (value / 100).clamp(0.0, 1.0);
        _brightnessAvailable = true;
        return;
      }
    } catch (_) {
      // Fall through to the Linux logind backend when available.
    }

    // The sysfs backlight is often read-only for regular users even though
    // logind grants active sessions permission through D-Bus.
    if (Platform.isLinux) {
      final fallback = await _LinuxLogindBrightness.detect();
      if (fallback != null) {
        _logindBrightness = fallback;
        _useLogindBrightness = true;
        _brightnessAvailable = true;
        final value = await fallback.readPercent() ??
            await _readPluginBrightness();
        if (value != null) _brightness = (value / 100).clamp(0.0, 1.0);
        return;
      }
    }
    _brightnessAvailable = false;
  }

  Future<int?> _readPluginBrightness() async {
    try {
      return await DeviceScreenBrightness.getBrightness(
        mode: BrightnessMode.system,
      );
    } catch (_) {
      return null;
    }
  }

  /// Sets the system output volume to [value] (`0.0`–`1.0`).
  Future<bool> setVolume(double value) async {
    final next = value.clamp(0.0, 1.0);
    final wasMuted = _muted;
    _volume = next;
    if (next > 0.001) {
      _lastNonZeroVolume = next;
      _muted = false;
    }
    _notify();
    try {
      final writeVolume =
          _setVolume ?? VolumeController.instance.setVolume;
      if (wasMuted && next > 0) {
        final writeMute = _setMute ?? VolumeController.instance.setMute;
        await writeMute(false);
      }
      await writeVolume(next);
      _volumeAvailable = true;
      _notify();
      return true;
    } catch (_) {
      _volumeAvailable = false;
      _notify();
      return false;
    }
  }

  /// Adjusts system volume by [delta], clamped to `0.0`–`1.0`.
  Future<bool> adjustVolume(double delta) => setVolume(_volume + delta);

  /// Toggles system mute. Unmuting a zero-volume output restores the last
  /// audible level instead of staying silent.
  Future<bool> toggleMute() async {
    if (!_muted && _volume <= 0.001) {
      return setVolume(_lastNonZeroVolume);
    }
    final next = !_muted;
    _muted = next;
    _notify();
    try {
      final writeMute = _setMute ?? VolumeController.instance.setMute;
      await writeMute(next);
      _volumeAvailable = true;
      _notify();
      return true;
    } catch (_) {
      _muted = !next;
      _volumeAvailable = false;
      _notify();
      return false;
    }
  }

  /// Sets the system screen brightness to [value] (`0.0`–`1.0`).
  ///
  /// On Android the first write requests the `WRITE_SETTINGS` special access.
  Future<bool> setBrightness(double value) async {
    final next = value.clamp(0.0, 1.0);
    _brightness = next;
    _notify();
    try {
      if (_brightnessNeedsPermission) {
        final checkPermission = _hasBrightnessPermission ??
            DeviceScreenBrightness.hasPermission;
        var granted = await checkPermission();
        if (!granted && !_brightnessPermissionRequested) {
          _brightnessPermissionRequested = true;
          final requestPermission = _requestBrightnessPermission ??
              DeviceScreenBrightness.requestPermission;
          await requestPermission();
          granted = await checkPermission();
        }
        if (!granted) {
          _brightnessAvailable = false;
          _notify();
          return false;
        }
        _brightnessNeedsPermission = false;
      }
      if (_useLogindBrightness) {
        return await _queueLogindBrightness((next * 100).round());
      }
      final writeBrightness = _setBrightness ??
          (int value) async {
            await DeviceScreenBrightness.setBrightness(
              value,
              mode: BrightnessMode.system,
            );
          };
      await writeBrightness((next * 100).round());
      _brightnessAvailable = true;
      _notify();
      return true;
    } catch (_) {
      _brightnessAvailable = false;
      _notify();
      return false;
    }
  }

  Future<bool> _queueLogindBrightness(int percent) async {
    _pendingLogindPercent = percent.clamp(0, 100);
    if (_logindWriting) return true;
    final fallback = _logindBrightness;
    if (fallback == null) return false;
    _logindWriting = true;
    try {
      while (_pendingLogindPercent != null) {
        final target = _pendingLogindPercent!;
        _pendingLogindPercent = null;
        final ok = await fallback.setPercent(target);
        if (!ok) throw StateError('logind SetBrightness failed');
      }
      _brightnessAvailable = true;
      _notify();
      return true;
    } catch (_) {
      _pendingLogindPercent = null;
      _brightnessAvailable = false;
      _notify();
      return false;
    } finally {
      _logindWriting = false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final subscription = _volumeSubscription;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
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
      final text =
          await File('/sys/class/backlight/$device/brightness').readAsString();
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
        final result = await Process.run(
          'loginctl',
          const ['show-session', 'auto', '-p', 'Id', '--value'],
        );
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
