import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../models/ride_models.dart';

// C-ABI function signatures exported by `rust/crates/app-ffi/src/lib.rs`.
typedef _UniTrainerVersionC = ffi.Pointer<Utf8> Function();
typedef _UniTrainerVersionDart = ffi.Pointer<Utf8> Function();

typedef _UniTrainerEngineCreateC = ffi.Pointer<ffi.Void> Function();
typedef _UniTrainerEngineCreateDart = ffi.Pointer<ffi.Void> Function();

typedef _UniTrainerEngineDestroyC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _UniTrainerEngineDestroyDart = void Function(ffi.Pointer<ffi.Void>);

typedef _UniTrainerExecuteJsonC = ffi.Pointer<Utf8> Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<Utf8>,
);
typedef _UniTrainerExecuteJsonDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<Utf8>,
);

typedef _UniTrainerExportFitC = ffi.Pointer<ffi.Uint8> Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Size>,
);
typedef _UniTrainerExportFitDart = ffi.Pointer<ffi.Uint8> Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Size>,
);

typedef _UniTrainerExportGpxC = ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Void>);
typedef _UniTrainerExportGpxDart = ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Void>);

typedef _UniTrainerFreeStringC = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _UniTrainerFreeStringDart = void Function(ffi.Pointer<Utf8>);

typedef _UniTrainerFreeBytesC = ffi.Void Function(ffi.Pointer<ffi.Uint8>, ffi.Size);
typedef _UniTrainerFreeBytesDart = void Function(ffi.Pointer<ffi.Uint8>, int);

/// Exception thrown when the Rust FFI engine rejects a command or fails to load.
class EngineFfiException implements Exception {
  EngineFfiException(this.message);
  final String message;

  @override
  String toString() => 'EngineFfiException: $message';
}

/// Safe `dart:ffi` wrapper around `libunitrainer_ffi`.
///
/// Every native string and byte buffer returned by Rust is copied into Dart
/// memory and immediately released inside a `try/finally` block using the
/// matching `unitrainer_free_string` / `unitrainer_free_bytes` function.
class UniTrainerEngine {
  UniTrainerEngine._(this._lib)
      : _version = _lib.lookupFunction<_UniTrainerVersionC, _UniTrainerVersionDart>(
          'unitrainer_version',
        ),
        _create =
            _lib.lookupFunction<_UniTrainerEngineCreateC, _UniTrainerEngineCreateDart>(
          'unitrainer_engine_create',
        ),
        _destroy =
            _lib.lookupFunction<_UniTrainerEngineDestroyC, _UniTrainerEngineDestroyDart>(
          'unitrainer_engine_destroy',
        ),
        _executeJson =
            _lib.lookupFunction<_UniTrainerExecuteJsonC, _UniTrainerExecuteJsonDart>(
          'unitrainer_execute_json',
        ),
        _exportFit =
            _lib.lookupFunction<_UniTrainerExportFitC, _UniTrainerExportFitDart>(
          'unitrainer_export_fit',
        ),
        _exportGpx =
            _lib.lookupFunction<_UniTrainerExportGpxC, _UniTrainerExportGpxDart>(
          'unitrainer_export_gpx',
        ),
        _freeString =
            _lib.lookupFunction<_UniTrainerFreeStringC, _UniTrainerFreeStringDart>(
          'unitrainer_free_string',
        ),
        _freeBytes =
            _lib.lookupFunction<_UniTrainerFreeBytesC, _UniTrainerFreeBytesDart>(
          'unitrainer_free_bytes',
        ) {
    final handle = _create();
    if (handle == ffi.nullptr) {
      throw EngineFfiException('unitrainer_engine_create returned null');
    }
    _handle = handle;
  }

  /// Opens the native library (using [libraryPath] override when provided) and
  /// allocates a fresh Rust `SessionEngine` handle.
  factory UniTrainerEngine.open({String? libraryPath}) {
    final lib = _loadDynamicLibrary(libraryPath);
    return UniTrainerEngine._(lib);
  }

  final ffi.DynamicLibrary _lib;
  final _UniTrainerVersionDart _version;
  final _UniTrainerEngineCreateDart _create;
  final _UniTrainerEngineDestroyDart _destroy;
  final _UniTrainerExecuteJsonDart _executeJson;
  final _UniTrainerExportFitDart _exportFit;
  final _UniTrainerExportGpxDart _exportGpx;
  final _UniTrainerFreeStringDart _freeString;
  final _UniTrainerFreeBytesDart _freeBytes;

  ffi.Pointer<ffi.Void> _handle = ffi.nullptr;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// Returns the expected dynamic library file name for the target OS.
  static String platformLibraryFileName({
    required bool isWindows,
    required bool isMacOS,
  }) {
    if (isWindows) {
      return 'unitrainer_ffi.dll';
    }
    if (isMacOS) {
      return 'libunitrainer_ffi.dylib';
    }
    return 'libunitrainer_ffi.so';
  }

  /// Resolves an explicit override, `UNITRAINER_FFI_LIB`, or a local Cargo
  /// workspace build (`debug` then `release`) on desktop platforms.
  static String? resolveDesktopDevLibraryPath({String? overridePath}) {
    if (overridePath != null && overridePath.isNotEmpty) {
      return overridePath;
    }
    final envOverride = Platform.environment['UNITRAINER_FFI_LIB'];
    if (envOverride != null && envOverride.isNotEmpty) {
      return envOverride;
    }
    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
      return null;
    }

    final fileName = platformLibraryFileName(
      isWindows: Platform.isWindows,
      isMacOS: Platform.isMacOS,
    );
    final sep = Platform.pathSeparator;
    final candidates = [
      '..${sep}rust${sep}target${sep}debug$sep$fileName',
      '..${sep}rust${sep}target${sep}release$sep$fileName',
      'rust${sep}target${sep}debug$sep$fileName',
      'rust${sep}target${sep}release$sep$fileName',
    ];
    for (final candidate in candidates) {
      final file = File(candidate);
      if (file.existsSync()) {
        return file.absolute.path;
      }
    }
    return null;
  }

  /// Resolves the native library staged inside a packaged desktop release/debug
  /// bundle relative to [executablePath] (defaults to `Platform.resolvedExecutable`).
  ///
  /// Layout matches `tool/build.dart`:
  /// - Windows: `<exeDir>\unitrainer_ffi.dll`
  /// - Linux:   `<exeDir>/lib/libunitrainer_ffi.so`
  /// - macOS:   `<exeDir>/../Frameworks/libunitrainer_ffi.dylib`
  static String? resolveBundledDesktopLibraryPath({
    String? executablePath,
    bool? isWindows,
    bool? isMacOS,
    bool? isLinux,
  }) {
    final win = isWindows ?? Platform.isWindows;
    final mac = isMacOS ?? Platform.isMacOS;
    final lin = isLinux ?? Platform.isLinux;
    if (!win && !mac && !lin) {
      return null;
    }

    final exePath = executablePath ?? Platform.resolvedExecutable;
    if (exePath.isEmpty) {
      return null;
    }
    final lastSlash = exePath.lastIndexOf('/');
    final lastBackslash = exePath.lastIndexOf(r'\');
    final cut = lastSlash > lastBackslash ? lastSlash : lastBackslash;
    final exeDir = cut > 0
        ? exePath.substring(0, cut)
        : (cut == 0 ? exePath.substring(0, 1) : '.');
    final sep = Platform.pathSeparator;
    final String candidate;
    if (win) {
      candidate = '$exeDir${sep}unitrainer_ffi.dll';
    } else if (mac) {
      candidate =
          '$exeDir$sep..${sep}Frameworks${sep}libunitrainer_ffi.dylib';
    } else {
      candidate = '$exeDir${sep}lib${sep}libunitrainer_ffi.so';
    }
    return File(candidate).existsSync() ? candidate : null;
  }

  /// Resolves the shared library for all 5 Flutter target platforms.
  static ffi.DynamicLibrary _loadDynamicLibrary(String? overridePath) {
    if (overridePath != null && overridePath.isNotEmpty) {
      return ffi.DynamicLibrary.open(overridePath);
    }
    if (Platform.isIOS) {
      // Static library linked directly into the iOS runner binary.
      return ffi.DynamicLibrary.process();
    }
    final envOverride = Platform.environment['UNITRAINER_FFI_LIB'];
    if (envOverride != null && envOverride.isNotEmpty) {
      return ffi.DynamicLibrary.open(envOverride);
    }
    final bundled = resolveBundledDesktopLibraryPath();
    if (bundled != null) {
      return ffi.DynamicLibrary.open(bundled);
    }
    final resolved = resolveDesktopDevLibraryPath();
    if (resolved != null) {
      return ffi.DynamicLibrary.open(resolved);
    }
    return ffi.DynamicLibrary.open(
      platformLibraryFileName(
        isWindows: Platform.isWindows,
        isMacOS: Platform.isMacOS,
      ),
    );
  }

  void _ensureOpen() {
    if (_disposed || _handle == ffi.nullptr) {
      throw EngineFfiException('UniTrainerEngine handle has been disposed');
    }
  }

  /// Idempotently destroys the underlying Rust engine handle.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_handle != ffi.nullptr) {
      _destroy(_handle);
      _handle = ffi.nullptr;
    }
  }

  /// Reads the Rust FFI crate version string.
  String get version {
    _ensureOpen();
    final ptr = _version();
    if (ptr == ffi.nullptr) {
      throw EngineFfiException('unitrainer_version returned null');
    }
    try {
      return ptr.toDartString();
    } finally {
      _freeString(ptr);
    }
  }

  /// Executes a raw JSON command and unwraps the `{ ok, data, error }` envelope.
  dynamic executeCommand(Map<String, dynamic> command) {
    _ensureOpen();
    final encoded = jsonEncode(command);
    final cmdPtr = encoded.toNativeUtf8();
    ffi.Pointer<Utf8> respPtr = ffi.nullptr;
    try {
      respPtr = _executeJson(_handle, cmdPtr);
      if (respPtr == ffi.nullptr) {
        throw EngineFfiException('unitrainer_execute_json returned null');
      }
      final respText = respPtr.toDartString();
      final decodedRaw = jsonDecode(respText);
      if (decodedRaw is! Map<String, dynamic>) {
        throw EngineFfiException('unexpected non-object JSON response');
      }
      if (decodedRaw['ok'] != true) {
        throw EngineFfiException(
          decodedRaw['error'] as String? ?? 'unknown Rust engine error',
        );
      }
      return decodedRaw['data'];
    } finally {
      calloc.free(cmdPtr);
      if (respPtr != ffi.nullptr) {
        _freeString(respPtr);
      }
    }
  }

  EngineStatus getStatus() {
    final data = executeCommand({'cmd': 'get_status'}) as Map<String, dynamic>;
    return EngineStatus.fromJson(data);
  }

  List<WorkoutCatalogEntry> listWorkouts() {
    final data = executeCommand({'cmd': 'list_workouts'}) as List<dynamic>;
    return data
        .map((e) => WorkoutCatalogEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  void setRiderProfile(RiderProfileModel profile) {
    executeCommand({
      'cmd': 'set_rider_profile',
      'profile': profile.toRustJson(),
    });
  }

  LoadedRouteInfo loadGpxRoute({
    required String name,
    required String gpxXml,
    required SmoothnessPreset preset,
  }) {
    final data = executeCommand({
      'cmd': 'load_gpx_route',
      'name': name,
      'gpx_xml': gpxXml,
      'preset': preset.apiValue,
    }) as Map<String, dynamic>;
    return LoadedRouteInfo.fromJson(data, preset);
  }

  void loadWorkout(String name) {
    executeCommand({'cmd': 'load_workout', 'name': name});
  }

  void loadCustomWorkout(CustomWorkoutDefinition workout) {
    executeCommand({
      'cmd': 'load_custom_workout',
      'workout': workout.toRustJson(),
    });
  }

  WorkoutEstimate estimateWorkout(CustomWorkoutDefinition workout) {
    final data = executeCommand({
      'cmd': 'estimate_workout',
      'workout': workout.toRustJson(),
    }) as Map<String, dynamic>;
    return WorkoutEstimate.fromJson(data);
  }

  void addWattagePacer({required String name, required double powerWatts}) {
    executeCommand({
      'cmd': 'add_wattage_pacer',
      'name': name,
      'power_watts': powerWatts,
    });
  }

  void clearPartners() {
    executeCommand({'cmd': 'clear_partners'});
  }

  void setPaused(bool paused) {
    executeCommand({'cmd': 'set_paused', 'paused': paused});
  }

  void setDifficulty({required double uphill, required double downhill}) {
    executeCommand({
      'cmd': 'set_difficulty',
      'uphill': uphill,
      'downhill': downhill,
    });
  }

  void setShaperPreset(SmoothnessPreset preset) {
    executeCommand({'cmd': 'set_shaper_preset', 'preset': preset.apiValue});
  }

  void setFanMode(FanModeOption mode) {
    executeCommand({'cmd': 'set_fan_mode', 'mode': mode.apiValue});
  }

  int shiftUp() {
    final data = executeCommand({'cmd': 'shift_up'}) as Map<String, dynamic>;
    return (data['gear'] as num).toInt();
  }

  int shiftDown() {
    final data = executeCommand({'cmd': 'shift_down'}) as Map<String, dynamic>;
    return (data['gear'] as num).toInt();
  }

  void markLap({String? label}) {
    executeCommand({'cmd': 'mark_lap', 'label': label});
  }

  void resetSession() {
    executeCommand({'cmd': 'reset_session'});
  }

  void triggerRampFailure() {
    executeCommand({'cmd': 'trigger_ramp_failure'});
  }

  TickSnapshot stepSimulated({
    required double riderPowerWatts,
    required double dtSeconds,
  }) {
    final data = executeCommand({
      'cmd': 'step_simulated',
      'rider_power_watts': riderPowerWatts,
      'dt_seconds': dtSeconds,
    }) as Map<String, dynamic>;
    return TickSnapshot.fromJson(data);
  }

  SessionSummaryModel getSummary() {
    final data = executeCommand({'cmd': 'get_summary'}) as Map<String, dynamic>;
    return SessionSummaryModel.fromJson(data);
  }

  /// Fetches a live diagnostic snapshot of the connector, grade pipeline,
  /// telemetry, actuators, and recent engine events.
  EngineDebugSnapshotModel getDebugInfo() {
    final data =
        executeCommand({'cmd': 'get_debug_info'}) as Map<String, dynamic>;
    return EngineDebugSnapshotModel.fromJson(data);
  }

  /// Returns all built-in trainer quirk profiles registered in Rust.
  List<DeviceQuirkProfileModel> listQuirkProfiles() {
    final data = executeCommand({'cmd': 'list_quirk_profiles'}) as List<dynamic>;
    return data
        .map(
          (entry) =>
              DeviceQuirkProfileModel.fromJson(entry as Map<String, dynamic>),
        )
        .toList();
  }

  /// Negotiates a trainer protocol and quirk profile for [discovered],
  /// optionally applying user [overrides].
  ConnectorDebugInfoModel connectTrainer(
    DiscoveredTrainerInput discovered, {
    QuirkOverridesInput? overrides,
  }) {
    final data = executeCommand({
      'cmd': 'connect_trainer',
      'discovered': discovered.toRustJson(),
      'overrides': overrides?.toRustJson(),
    }) as Map<String, dynamic>;
    return ConnectorDebugInfoModel.fromJson(data);
  }

  /// Updates runtime quirk overrides on the active trainer connector.
  ConnectorDebugInfoModel setTrainerOverrides(QuirkOverridesInput overrides) {
    final data = executeCommand({
      'cmd': 'set_trainer_overrides',
      'overrides': overrides.toRustJson(),
    }) as Map<String, dynamic>;
    return ConnectorDebugInfoModel.fromJson(data);
  }

  /// Decodes a raw BLE notification frame inside Rust and updates live sensor
  /// state or the FTMS control-point state machine.
  BlePacketSummaryModel ingestBleNotification({
    required String characteristicUuid,
    required List<int> bytes,
    int? nowMs,
    bool fromTrainer = false,
  }) {
    final data = executeCommand({
      'cmd': 'ingest_ble_notification',
      'characteristic_uuid': characteristicUuid,
      'bytes': bytes,
      'now_ms': nowMs ?? DateTime.now().millisecondsSinceEpoch,
      'from_trainer': fromTrainer,
    }) as Map<String, dynamic>;
    return BlePacketSummaryModel.fromJson(data);
  }

  /// Advances the session using fused live BLE sensor streams.
  TickSnapshot stepLiveHardware({
    required double dtSeconds,
    int? nowMs,
  }) {
    final data = executeCommand({
      'cmd': 'step_live_hardware',
      'dt_seconds': dtSeconds,
      'now_ms': nowMs ?? DateTime.now().millisecondsSinceEpoch,
    }) as Map<String, dynamic>;
    return TickSnapshot.fromJson(data);
  }

  /// Polls encoded outbound GATT writes ready to dispatch over BLE.
  List<OutboundGattWriteModel> pollOutboundGattWrites({int? nowMs}) {
    final data = executeCommand({
      'cmd': 'poll_outbound_gatt_writes',
      'now_ms': nowMs ?? DateTime.now().millisecondsSinceEpoch,
    }) as List<dynamic>;
    return data
        .map((e) => OutboundGattWriteModel.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// Reports OS BLE write completion/failure so Rust can update counters or roll back FTMS.
  void reportGattWriteResult({
    required String characteristicUuid,
    required bool ok,
    String? error,
    int? writeId,
  }) {
    executeCommand({
      'cmd': 'report_gatt_write_result',
      'characteristic_uuid': characteristicUuid,
      'ok': ok,
      'error': error,
      'write_id': ?writeId,
    });
  }

  /// Enables or disables Rust anti-windup PowerMatch control during ERG mode.
  void setPowerMatchEnabled(bool enabled) {
    executeCommand({
      'cmd': 'set_power_match_enabled',
      'enabled': enabled,
    });
  }

  /// Exports the recorded ride as raw Garmin FIT 2.0 binary bytes.
  /// Returns `null` if no telemetry samples have been recorded yet.
  Uint8List? exportFit() {
    _ensureOpen();
    final lenPtr = calloc<ffi.Size>();
    ffi.Pointer<ffi.Uint8> dataPtr = ffi.nullptr;
    try {
      lenPtr.value = 0;
      dataPtr = _exportFit(_handle, lenPtr);
      final length = lenPtr.value;
      if (dataPtr == ffi.nullptr || length == 0) {
        return null;
      }
      // Copy immediately out of Rust-owned memory before freeing.
      return Uint8List.fromList(dataPtr.asTypedList(length));
    } finally {
      final length = lenPtr.value;
      if (dataPtr != ffi.nullptr) {
        _freeBytes(dataPtr, length);
      }
      calloc.free(lenPtr);
    }
  }

  /// Exports the recorded ride as a GPX 1.1 XML string.
  /// Returns `null` if no telemetry samples have been recorded yet.
  String? exportGpx() {
    _ensureOpen();
    final gpxPtr = _exportGpx(_handle);
    if (gpxPtr == ffi.nullptr) {
      return null;
    }
    try {
      return gpxPtr.toDartString();
    } finally {
      _freeString(gpxPtr);
    }
  }

  /// Reads the underlying `DynamicLibrary` handle (unused in normal app code).
  ffi.DynamicLibrary get nativeLibrary => _lib;
}
