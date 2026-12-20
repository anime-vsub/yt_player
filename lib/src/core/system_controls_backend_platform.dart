import 'system_controls_backend.dart';
import 'system_controls_backend_stub.dart'
    if (dart.library.io) 'system_controls_backend_io.dart'
    as impl;

export 'system_controls_backend.dart';

/// Backend selected for the current build target.
SystemControlsBackend get defaultSystemControlsBackend =>
    impl.createSystemControlsBackend();
