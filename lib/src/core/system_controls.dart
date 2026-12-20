import 'dart:async';

import 'package:flutter/foundation.dart';

import 'system_brightness.dart';
import 'system_controls_backend_platform.dart';

/// App-wide gateway to OS volume and screen brightness.
///
/// Gestures and shortcuts change the real device values through the platform
/// backend (`volume_controller` / `device_screen_brightness` on native, logind
/// on Linux). When a backend is unavailable (web, headless test hosts, virtual
/// machines, denied permissions) the optimistic local value stays usable and
/// callers fall back to player volume or software dimming.
class SystemControls extends ChangeNotifier {
  SystemControls({
    Future<double> Function()? readVolume,
    Future<void> Function(double volume)? writeVolume,
    Future<bool> Function()? readMuted,
    Future<void> Function(bool muted)? writeMuted,
    Future<int> Function()? readBrightness,
    Future<void> Function(int value)? writeBrightness,
    Future<SystemBrightnessCapabilities> Function()? readBrightnessCapabilities,
    Future<bool> Function()? checkBrightnessPermission,
    Future<void> Function()? askBrightnessPermission,
    bool observeVolume = true,
    this._backend,
  }) : _getVolume = readVolume,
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
  final Future<SystemBrightnessCapabilities> Function()?
  _getBrightnessCapabilities;
  final Future<bool> Function()? _hasBrightnessPermission;
  final Future<void> Function()? _requestBrightnessPermission;
  final bool _listenSystemVolume;
  final SystemControlsBackend? _backend;

  SystemControlsBackend get _platform =>
      _backend ?? defaultSystemControlsBackend;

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
  bool _useFallbackBrightness = false;
  int? _pendingFallbackPercent;
  bool _fallbackWriting = false;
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
    final backend = _platform;
    try {
      if (!_usesCustomVolume) {
        await backend.prepareVolume();
      }
      final readVolume = _getVolume ?? backend.readVolume;
      final value = await readVolume();
      _volume = value.clamp(0.0, 1.0);
      if (_volume > 0.001) _lastNonZeroVolume = _volume;
      _volumeAvailable = true;
      try {
        final readMuted = _isMuted ?? backend.readMuted;
        _muted = await readMuted();
      } catch (_) {
        // Mute probing is optional on some desktop backends.
      }
      if (_listenSystemVolume && !_usesCustomVolume) {
        try {
          _volumeSubscription = backend.listenVolume((value) {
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
          });
        } catch (_) {
          // Listening is a convenience; setting volume still works.
        }
      }
    } catch (_) {
      _volumeAvailable = false;
    }
    await _initBrightness(backend);
    _notify();
  }

  Future<void> _initBrightness(SystemControlsBackend backend) async {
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
      final readCapabilities =
          _getBrightnessCapabilities ?? backend.readBrightnessCapabilities;
      final capabilities = await readCapabilities();
      _brightnessNeedsPermission = capabilities.requiresWriteSettingsPermission;
      if (capabilities.isWritable) {
        final value = await backend.readBrightness();
        _brightness = (value / 100).clamp(0.0, 1.0);
        _brightnessAvailable = true;
        return;
      }
    } catch (_) {
      // Fall through to the Linux logind backend when available.
    }

    // The sysfs backlight is often read-only for regular users even though
    // logind grants active sessions permission through D-Bus.
    try {
      if (await backend.initBrightnessFallback()) {
        _useFallbackBrightness = true;
        _brightnessAvailable = true;
        final value =
            await backend.readBrightnessFallback() ??
            await _readPluginBrightness(backend);
        if (value != null) _brightness = (value / 100).clamp(0.0, 1.0);
        return;
      }
    } catch (_) {
      // No fallback available; brightness stays software-only.
    }
    _brightnessAvailable = false;
  }

  Future<int?> _readPluginBrightness(SystemControlsBackend backend) async {
    try {
      return await backend.readBrightness();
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
      final backend = _platform;
      final writeVolume = _setVolume ?? backend.writeVolume;
      if (wasMuted && next > 0) {
        final writeMute = _setMute ?? backend.writeMuted;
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
      final backend = _platform;
      final writeMute = _setMute ?? backend.writeMuted;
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
      final backend = _platform;
      if (_brightnessNeedsPermission) {
        final checkPermission =
            _hasBrightnessPermission ?? backend.checkBrightnessPermission;
        var granted = await checkPermission();
        if (!granted && !_brightnessPermissionRequested) {
          _brightnessPermissionRequested = true;
          final requestPermission =
              _requestBrightnessPermission ??
              backend.requestBrightnessPermission;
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
      if (_useFallbackBrightness) {
        return await _queueFallbackBrightness(backend, (next * 100).round());
      }
      final writeBrightness =
          _setBrightness ?? (int value) => backend.writeBrightness(value);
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

  Future<bool> _queueFallbackBrightness(
    SystemControlsBackend backend,
    int percent,
  ) async {
    _pendingFallbackPercent = percent.clamp(0, 100);
    if (_fallbackWriting) return true;
    _fallbackWriting = true;
    try {
      while (_pendingFallbackPercent != null) {
        final target = _pendingFallbackPercent!;
        _pendingFallbackPercent = null;
        final ok = await backend.writeBrightnessFallback(target);
        if (!ok) throw StateError('System brightness fallback failed');
      }
      _brightnessAvailable = true;
      _notify();
      return true;
    } catch (_) {
      _pendingFallbackPercent = null;
      _brightnessAvailable = false;
      _notify();
      return false;
    } finally {
      _fallbackWriting = false;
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
