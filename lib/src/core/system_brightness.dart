import 'package:flutter/foundation.dart';

/// Reliability of system brightness writes reported by the active backend.
enum SystemBrightnessWriteSupport {
  /// Writes are implemented and verifiable on the current backend.
  supported,

  /// The platform exposes an API, but hardware or OS policy may reject writes.
  bestEffort,

  /// No writable brightness backend is currently available.
  unsupported,
}

/// Feature set reported by the platform brightness backend.
///
/// This mirrors the part of `device_screen_brightness` that the player needs
/// without importing that plugin on platforms it does not support (notably
/// web). Hosts may inject a custom value through `SystemControls`.
@immutable
class SystemBrightnessCapabilities {
  const SystemBrightnessCapabilities({
    this.canRead = false,
    this.canWrite = false,
    this.canObserve = false,
    this.writeSupport = SystemBrightnessWriteSupport.unsupported,
    this.requiresWriteSettingsPermission = false,
    this.backend = 'unsupported',
  });

  final bool canRead;
  final bool canWrite;
  final bool canObserve;
  final SystemBrightnessWriteSupport writeSupport;

  /// Android requires the `WRITE_SETTINGS` special access for global writes.
  final bool requiresWriteSettingsPermission;

  /// Human-readable name of the native backend, useful in diagnostics.
  final String backend;

  bool get isWritable =>
      canRead && writeSupport != SystemBrightnessWriteSupport.unsupported;
}
