import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'bridge/engine_ffi.dart';
import 'data/sample_routes.dart';
import 'features/debug/debug_overlay.dart';
import 'features/ride_hud/ride_screen.dart';
import 'features/routes/routes_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/sync/sync_screen.dart';
import 'features/workouts/workouts_screen.dart';
import 'hardware/ble_hardware_controller.dart';
import 'hardware/ble_permissions.dart';
import 'hardware/ble_transport.dart';
import 'hardware/ble_uuids.dart';
import 'l10n/l10n.dart';
import 'models/ride_models.dart';
import 'storage/ride_file_exporter.dart';
import 'storage/settings_store.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const UniTrainerApp());
}

/// Root Flutter application wiring the 5 core views to a single
/// [UniTrainerEngine] backed by `libunitrainer_ffi`.
class UniTrainerApp extends StatefulWidget {
  const UniTrainerApp({
    super.key,
    this.engine,
    this.libraryPath,
    this.locale,
    this.wakelock,
    this.bleTransport,
    this.blePermissions,
    this.settingsStore,
    this.rideFileExporter,
  });

  /// Optional pre-opened engine injected by tests.
  final UniTrainerEngine? engine;

  /// Optional override path for the native FFI shared library.
  final String? libraryPath;

  /// Optional initial locale override (defaults to system locale, falling back to English).
  final Locale? locale;

  /// Optional wake-lock controller injected by tests.
  final RideWakelock? wakelock;

  /// Optional BLE transport injected by tests.
  final BleHardwareTransport? bleTransport;

  /// Optional BLE permissions coordinator injected by tests.
  final BlePermissionsCoordinator? blePermissions;

  /// Optional JSON settings persistence backend injected by tests.
  final SettingsStore? settingsStore;

  /// Optional `.fit`/`.gpx` local exporter & share backend injected by tests.
  final RideFileExporter? rideFileExporter;

  @override
  State<UniTrainerApp> createState() => _UniTrainerAppState();
}

class _UniTrainerAppState extends State<UniTrainerApp> {
  late final UniTrainerEngine _engine;
  late final bool _ownsEngine;
  late final RideWakelock _wakelock;
  late final BleHardwareController _bleController;
  late final SettingsStore _settingsStore;
  late final RideFileExporter _rideFileExporter;

  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final Stopwatch _tickStopwatch = Stopwatch();
  Timer? _simTimer;
  Timer? _saveDebounce;
  bool _hasLocalSettingsEdits = false;
  bool _settingsDirty = false;
  int _selectedIndex = 0;
  Locale? _localeOverride;

  RiderProfileModel _profile = const RiderProfileModel();
  BikeTypePreset _bikeType = BikeTypePreset.road;
  RidingPositionPreset _ridingPosition = RidingPositionPreset.hoods;
  SensorConnectionConfig _sensorConfig = const SensorConnectionConfig();
  List<RememberedBleDevice> _rememberedBleDevices = const [];
  String? _trainerProfileId;
  QuirkOverridesInput? _trainerOverrides;
  List<WorkoutCatalogEntry> _workouts = const [];
  LoadedRouteInfo? _activeRoute;
  String? _activeRouteName;
  String? _activeRouteGpxXml;
  String? _activeWorkoutName;
  bool _isRampTestActive = false;

  TickSnapshot? _latestTick;
  TrainerCommandView? _lastTrainerCommand;
  final Queue<double> _recentPowerSamples = Queue<double>();
  final Queue<double> _recentCoreTemps = Queue<double>();

  bool _isRunning = false;
  bool _isPaused = false;
  double _simulatorPowerWatts = 220.0;
  int _currentGear = 12;
  int _sampleCount = 0;
  int _lapCount = 1;
  SmoothnessPreset _smoothnessPreset = SmoothnessPreset.natural;
  double _uphillDifficulty = 1.0;
  double _downhillDifficulty = 0.5;
  FanModeOption _fanMode = FanModeOption.cooling;
  bool _showRawOverlay = true;
  bool _showDebugOverlay = false;
  EngineDebugSnapshotModel? _debugSnapshot;
  List<DeviceQuirkProfileModel> _quirkProfiles = const [];
  String _sessionName = 'UniTrainer Ride';
  String _engineVersion = '?';

  bool _lastUseLiveBle = false;
  bool _lastAutoReconnect = true;
  bool _hadLivePowerMeter = false;

  bool get _useLiveBle => _bleController.hasLiveOrReconnectingHardware;

  @override
  void initState() {
    super.initState();
    _localeOverride = widget.locale;
    _wakelock = widget.wakelock ?? RideWakelock();
    _settingsStore = widget.settingsStore ?? FileSettingsStore();
    _rideFileExporter = widget.rideFileExporter ?? LocalRideFileExporter();
    if (widget.engine != null) {
      _engine = widget.engine!;
      _ownsEngine = false;
    } else {
      _engine = UniTrainerEngine.open(libraryPath: widget.libraryPath);
      _ownsEngine = true;
    }
    _engineVersion = _engine.version;
    _bleController = BleHardwareController(
      engine: _engine,
      transport: widget.bleTransport ?? const UniversalBleTransport(),
      permissions: widget.blePermissions,
    );
    _lastAutoReconnect = _bleController.autoReconnect;
    _bleController.addListener(_onBleControllerChanged);
    _refreshCatalogAndStatus();
    Future.microtask(() async {
      if (!mounted) return;
      await _loadPersistedSettings();
      if (mounted && !_engine.isDisposed) {
        await _bleController.initialize();
      }
    });
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    _saveDebounce?.cancel();
    if (_settingsDirty) {
      _settingsDirty = false;
      unawaited(_settingsStore.save(_buildPersistedSettings()));
    }
    _tickStopwatch.stop();
    _bleController.removeListener(_onBleControllerChanged);
    _bleController.dispose();
    unawaited(_wakelock.setEnabled(false));
    if (_ownsEngine) {
      _engine.dispose();
    }
    super.dispose();
  }

  List<RememberedBleDevice> _rememberedDevicesFromConnected() =>
      _bleController.connectedDevices
          .map(
            (d) => RememberedBleDevice(
              deviceId: d.deviceId,
              name: d.name,
              roles: d.roles,
              serviceUuids:
                  d.services.map((s) => s.uuid).toList(growable: false),
            ),
          )
          .toList(growable: false);

  bool _sameRememberedDevice(RememberedBleDevice a, RememberedBleDevice b) {
    if (a.deviceId != b.deviceId ||
        a.name != b.name ||
        a.roles.length != b.roles.length ||
        !a.roles.containsAll(b.roles)) {
      return false;
    }
    final aUuids = a.serviceUuids.toSet();
    final bUuids = b.serviceUuids.toSet();
    return aUuids.length == bUuids.length && aUuids.containsAll(bUuids);
  }

  /// Upserts [incoming] BLE devices by lowercase device ID, preserving
  /// offline remembered devices up to a cap of 16 entries.
  bool _mergeRememberedBleDevices(Iterable<RememberedBleDevice> incoming) {
    final merged = List<RememberedBleDevice>.of(_rememberedBleDevices);
    final indexByKey = <String, int>{
      for (var i = 0; i < merged.length; i++)
        merged[i].deviceId.toLowerCase(): i,
    };
    var changed = false;
    for (final dev in incoming) {
      if (dev.deviceId.isEmpty) continue;
      final key = dev.deviceId.toLowerCase();
      final existingIndex = indexByKey[key];
      if (existingIndex != null) {
        if (!_sameRememberedDevice(merged[existingIndex], dev)) {
          merged[existingIndex] = dev;
          changed = true;
        }
      } else {
        indexByKey[key] = merged.length;
        merged.add(dev);
        changed = true;
      }
    }
    if (merged.length > 16) {
      merged.removeRange(0, merged.length - 16);
      changed = true;
    }
    if (changed) {
      _rememberedBleDevices = List<RememberedBleDevice>.unmodifiable(merged);
    }
    return changed;
  }

  PersistedAppSettings _buildPersistedSettings() {
    _mergeRememberedBleDevices(_rememberedDevicesFromConnected());
    return PersistedAppSettings(
      riderProfile: _profile,
      bikeType: _bikeType,
      ridingPosition: _ridingPosition,
      localeCode: _localeOverride?.languageCode,
      smoothnessPreset: _smoothnessPreset,
      uphillDifficulty: _uphillDifficulty,
      downhillDifficulty: _downhillDifficulty,
      fanMode: _fanMode,
      powerMatchEnabled: _sensorConfig.powerMatchEnabled,
      autoReconnectBle: _bleController.autoReconnect,
      trainerProfileId: _trainerProfileId,
      trainerOverrides: _trainerOverrides,
      rememberedBleDevices: _rememberedBleDevices,
    );
  }

  void _scheduleSettingsSave() {
    _hasLocalSettingsEdits = true;
    _settingsDirty = true;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || !_settingsDirty) return;
      _settingsDirty = false;
      unawaited(_settingsStore.save(_buildPersistedSettings()));
    });
  }

  Future<void> _loadPersistedSettings() async {
    PersistedAppSettings? loaded;
    try {
      loaded = await _settingsStore.load();
    } catch (_) {
      return;
    }
    if (loaded == null || !mounted || _engine.isDisposed || _hasLocalSettingsEdits) {
      return;
    }

    try {
      _engine.setRiderProfile(loaded.riderProfile);
      _engine.setShaperPreset(loaded.smoothnessPreset);
      _engine.setDifficulty(
        uphill: loaded.uphillDifficulty,
        downhill: loaded.downhillDifficulty,
      );
      _engine.setFanMode(loaded.fanMode);
      _engine.setPowerMatchEnabled(loaded.powerMatchEnabled);
      if (loaded.trainerProfileId != null) {
        final match = _quirkProfiles
            .where((p) => p.id == loaded!.trainerProfileId)
            .firstOrNull;
        if (match != null) {
          _engine.connectTrainer(
            DiscoveredTrainerInput.fromProfile(match),
            overrides: loaded.trainerOverrides,
          );
        } else if (loaded.trainerOverrides != null) {
          _engine.setTrainerOverrides(loaded.trainerOverrides!);
        }
      } else if (loaded.trainerOverrides != null) {
        _engine.setTrainerOverrides(loaded.trainerOverrides!);
      }
    } on EngineFfiException {
      // Keep running with valid defaults if persisted values fail validation.
    }

    if (!mounted || _engine.isDisposed || _hasLocalSettingsEdits) return;
    _mergeRememberedBleDevices(loaded.rememberedBleDevices);
    _lastAutoReconnect = loaded.autoReconnectBle;
    _bleController.setAutoReconnect(loaded.autoReconnectBle);
    final updatedWorkouts = _engine.listWorkouts();
    final debugSnapshot = _engine.getDebugInfo();
    setState(() {
      _profile = loaded!.riderProfile;
      _bikeType = loaded.bikeType;
      _ridingPosition = loaded.ridingPosition;
      if (widget.locale == null && loaded.localeCode != null) {
        _localeOverride = Locale(loaded.localeCode!);
      }
      _smoothnessPreset = loaded.smoothnessPreset;
      _uphillDifficulty = loaded.uphillDifficulty;
      _downhillDifficulty = loaded.downhillDifficulty;
      _fanMode = loaded.fanMode;
      _trainerProfileId = loaded.trainerProfileId;
      _trainerOverrides = loaded.trainerOverrides;
      _sensorConfig = _sensorConfig.copyWith(
        powerMatchEnabled: loaded.powerMatchEnabled,
      );
      _workouts = updatedWorkouts;
      _debugSnapshot = debugSnapshot;
    });
  }

  void _onBleControllerChanged() {
    if (!mounted || _engine.isDisposed) return;
    final liveNow = _useLiveBle;
    final liveChanged = liveNow != _lastUseLiveBle;
    _lastUseLiveBle = liveNow;

    if (_bleController.autoReconnect != _lastAutoReconnect) {
      _lastAutoReconnect = _bleController.autoReconnect;
      _scheduleSettingsSave();
    }
    if (_mergeRememberedBleDevices(_rememberedDevicesFromConnected())) {
      _scheduleSettingsSave();
    }

    final livePm = _bleController.firstConnectedForRole(BleDeviceRole.powerMeter);
    final hadLivePm = _hadLivePowerMeter;
    _hadLivePowerMeter = livePm != null;
    var resetPowerMatch = false;
    if (hadLivePm &&
        livePm == null &&
        !_sensorConfig.externalPowerMeterConnected &&
        _sensorConfig.powerMatchEnabled) {
      try {
        _engine.setPowerMatchEnabled(false);
        resetPowerMatch = true;
      } on EngineFfiException catch (err) {
        _showEngineError(err);
      }
    }

    if (_showDebugOverlay || _selectedIndex == 4 || liveChanged || resetPowerMatch) {
      try {
        final snap = _engine.getDebugInfo();
        setState(() {
          _debugSnapshot = snap;
          if (resetPowerMatch) {
            _sensorConfig = _sensorConfig.copyWith(powerMatchEnabled: false);
          }
        });
      } on EngineFfiException catch (err) {
        _showEngineError(err);
      }
    }
  }

  void _refreshCatalogAndStatus() {
    final status = _engine.getStatus();
    final workouts = _engine.listWorkouts();
    final quirkProfiles = _engine.listQuirkProfiles();
    final debugSnapshot = _engine.getDebugInfo();
    setState(() {
      _sessionName = status.sessionName;
      _currentGear = status.currentGear;
      _sampleCount = status.sampleCount;
      _lapCount = status.lapCount;
      _isPaused = status.paused;
      _profile = _profile.copyWith(ftpWatts: status.ftpWatts);
      _workouts = workouts;
      _quirkProfiles = quirkProfiles;
      _debugSnapshot = debugSnapshot;
    });
  }

  void _refreshDebugSnapshotIfVisible({bool force = false}) {
    if (!mounted || (!force && !_showDebugOverlay)) return;
    final snap = _engine.getDebugInfo();
    setState(() => _debugSnapshot = snap);
  }

  void _toggleDebugOverlay(bool value) {
    final snap = value ? _engine.getDebugInfo() : _debugSnapshot;
    setState(() {
      _showDebugOverlay = value;
      _debugSnapshot = snap;
    });
  }

  void _showEngineError(EngineFfiException err) {
    final ctx = _messengerKey.currentContext;
    final l10n = ctx != null
        ? Localizations.of<AppLocalizations>(ctx, AppLocalizations)
        : null;
    final msg = l10n != null
        ? l10n.engineError(err.message)
        : 'Engine error: ${err.message}';
    _messengerKey.currentState?.showSnackBar(SnackBar(content: Text(msg)));
  }

  void _selectSimulatedTrainerProfile(DeviceQuirkProfileModel profile) {
    try {
      _engine.connectTrainer(DiscoveredTrainerInput.fromProfile(profile));
      _trainerProfileId = profile.id;
      _trainerOverrides = null;
      _scheduleSettingsSave();
      _refreshDebugSnapshotIfVisible(force: true);
    } on EngineFfiException catch (err) {
      _showEngineError(err);
    }
  }

  void _stepSimulation(double dtSeconds) {
    if (!mounted) return;
    try {
      final TickSnapshot snap;
      if (_useLiveBle) {
        snap = _engine.stepLiveHardware(dtSeconds: dtSeconds);
        unawaited(_bleController.flushOutboundWrites());
      } else {
        snap = _engine.stepSimulated(
          riderPowerWatts: _simulatorPowerWatts,
          dtSeconds: dtSeconds,
        );
      }
      final status = _engine.getStatus();
      final debugSnapshot = _showDebugOverlay ? _engine.getDebugInfo() : null;
      if (!_isPaused) {
        _recentPowerSamples.addLast(snap.sample.powerWatts);
        while (_recentPowerSamples.length > 3) {
          _recentPowerSamples.removeFirst();
        }
        final coreC = snap.sample.coreTempCelsius;
        if (coreC != null) {
          _recentCoreTemps.addLast(coreC);
          while (_recentCoreTemps.length > 15) {
            _recentCoreTemps.removeFirst();
          }
        }
      }
      setState(() {
        _latestTick = snap;
        if (snap.trainerCommand != null) {
          _lastTrainerCommand = snap.trainerCommand;
        }
        _currentGear = status.currentGear;
        _sampleCount = status.sampleCount;
        _lapCount = status.lapCount;
        if (debugSnapshot != null) {
          _debugSnapshot = debugSnapshot;
        }
        if (snap.powerTestResult != null && _isRampTestActive) {
          _isRampTestActive = false;
        }
      });
    } on EngineFfiException catch (err) {
      _simTimer?.cancel();
      _tickStopwatch.stop();
      unawaited(_wakelock.setEnabled(false));
      if (mounted) {
        setState(() {
          _isRunning = false;
          _isPaused = false;
        });
        _showEngineError(err);
      }
    }
  }

  double get _power3sWatts {
    if (_recentPowerSamples.isEmpty) return 0;
    final sum = _recentPowerSamples.fold<double>(0, (acc, v) => acc + v);
    return sum / _recentPowerSamples.length;
  }

  double get _coreTempTrendC {
    if (_recentCoreTemps.length < 2) return 0;
    return _recentCoreTemps.last - _recentCoreTemps.first;
  }

  void _startTimer() {
    _simTimer?.cancel();
    _tickStopwatch
      ..reset()
      ..start();
    _simTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        _simTimer?.cancel();
        _tickStopwatch.stop();
        return;
      }
      final elapsedUs = _tickStopwatch.elapsedMicroseconds;
      _tickStopwatch.reset();
      final dt = _useLiveBle ? (elapsedUs / 1e6).clamp(0.1, 5.0) : 1.0;
      _stepSimulation(dt);
    });
  }

  void _togglePlayPause() {
    if (!_isRunning) {
      _engine.setPaused(false);
      _startTimer();
      unawaited(_wakelock.setEnabled(true));
      setState(() {
        _isRunning = true;
        _isPaused = false;
      });
    } else if (!_isPaused) {
      _simTimer?.cancel();
      _tickStopwatch.stop();
      _engine.setPaused(true);
      unawaited(_wakelock.setEnabled(false));
      setState(() => _isPaused = true);
    } else {
      _engine.setPaused(false);
      _startTimer();
      unawaited(_wakelock.setEnabled(true));
      setState(() => _isPaused = false);
    }
    _refreshDebugSnapshotIfVisible();
  }

  void _stopReset() {
    _simTimer?.cancel();
    _tickStopwatch.stop();
    _engine.resetSession();
    unawaited(_wakelock.setEnabled(false));
    _recentPowerSamples.clear();
    _recentCoreTemps.clear();
    final status = _engine.getStatus();
    setState(() {
      _isRunning = false;
      _isPaused = false;
      _latestTick = null;
      _lastTrainerCommand = null;
      _activeWorkoutName = null;
      _isRampTestActive = false;
      _sampleCount = status.sampleCount;
      _lapCount = status.lapCount;
      _currentGear = status.currentGear;
      _sessionName = status.sessionName;
    });
    _refreshDebugSnapshotIfVisible();
  }

  void _markLap() {
    final ctx = _messengerKey.currentContext;
    final l10n = ctx != null
        ? Localizations.of<AppLocalizations>(ctx, AppLocalizations)
        : null;
    final label =
        l10n != null ? l10n.lapLabel(_lapCount + 1) : 'Lap ${_lapCount + 1}';
    _engine.markLap(label: label);
    final status = _engine.getStatus();
    setState(() => _lapCount = status.lapCount);
    _refreshDebugSnapshotIfVisible();
  }

  void _loadGpxRoute(String name, String gpxXml, SmoothnessPreset preset) {
    final route = _engine.loadGpxRoute(
      name: name,
      gpxXml: gpxXml,
      preset: preset,
    );
    _engine.setShaperPreset(preset);
    setState(() {
      _activeRoute = route;
      _activeRouteName = route.name;
      _activeRouteGpxXml = gpxXml;
      _smoothnessPreset = preset;
      _sessionName = route.name;
    });
    _refreshDebugSnapshotIfVisible();
  }

  void _onSmoothnessPresetChanged(
    SmoothnessPreset preset, {
    bool reconditionRoute = false,
  }) {
    try {
      if (reconditionRoute && _activeRouteGpxXml != null) {
        _loadGpxRoute(_activeRouteName ?? 'Route', _activeRouteGpxXml!, preset);
        _scheduleSettingsSave();
        return;
      }
      _engine.setShaperPreset(preset);
      setState(() => _smoothnessPreset = preset);
      _scheduleSettingsSave();
      _refreshDebugSnapshotIfVisible();
    } on EngineFfiException catch (err) {
      _showEngineError(err);
    }
  }

  void _quickLoadSampleRoute() {
    _loadGpxRoute(
      'Jested Ridge Switchbacks',
      buildSampleNoisyMountainGpx(),
      _smoothnessPreset,
    );
  }

  void _startWorkoutByName(String name) {
    _engine.setPaused(false);
    _engine.loadWorkout(name);
    if (_isRunning) {
      _startTimer();
      unawaited(_wakelock.setEnabled(true));
    }
    setState(() {
      _isPaused = false;
      _activeWorkoutName = name;
      _sessionName = name;
      _lastTrainerCommand = null;
      _isRampTestActive = name.toLowerCase().contains('ramp');
      _selectedIndex = 0;
    });
    _stepSimulation(1.0);
  }

  void _startCustomWorkout(CustomWorkoutDefinition workout) {
    _engine.setPaused(false);
    _engine.loadCustomWorkout(workout);
    if (_isRunning) {
      _startTimer();
      unawaited(_wakelock.setEnabled(true));
    }
    setState(() {
      _isPaused = false;
      _activeWorkoutName = workout.name;
      _sessionName = workout.name;
      _lastTrainerCommand = null;
      _isRampTestActive = false;
      _selectedIndex = 0;
    });
    _stepSimulation(1.0);
  }

  void _updateRiderProfile(RiderProfileModel updated) {
    final ftpChanged = (updated.ftpWatts - _profile.ftpWatts).abs() > 0.01;
    try {
      _engine.setRiderProfile(updated);
      setState(() {
        _profile = updated;
        if (ftpChanged) {
          _workouts = _engine.listWorkouts();
        }
      });
      _scheduleSettingsSave();
      _refreshDebugSnapshotIfVisible();
    } on EngineFfiException catch (err) {
      _showEngineError(err);
    }
  }

  void _onBikeTypeChanged(BikeTypePreset type) {
    setState(() => _bikeType = type);
    _updateRiderProfile(
      _profile.copyWith(
        bikeMassKg: type.defaultBikeMassKg,
        rollingResistanceCrr: type.defaultCrr,
        wheelCircumferenceM: type.defaultWheelCircumferenceM,
        dragAreaCdaM2: _ridingPosition.effectiveCdaM2(type),
      ),
    );
  }

  void _onRidingPositionChanged(RidingPositionPreset position) {
    setState(() => _ridingPosition = position);
    _updateRiderProfile(
      _profile.copyWith(
        dragAreaCdaM2: position.effectiveCdaM2(_bikeType),
      ),
    );
  }

  void _applyTrainerOverrides(QuirkOverridesInput overrides) {
    try {
      _engine.setTrainerOverrides(overrides);
      _trainerOverrides = overrides;
      _scheduleSettingsSave();
      _refreshDebugSnapshotIfVisible(force: true);
    } on EngineFfiException catch (err) {
      _showEngineError(err);
    }
  }

  void _resetTrainerOverrides() {
    try {
      _engine.setTrainerOverrides(const QuirkOverridesInput());
      _trainerOverrides = null;
      _scheduleSettingsSave();
      _refreshDebugSnapshotIfVisible(force: true);
    } on EngineFfiException catch (err) {
      _showEngineError(err);
    }
  }

  void _applyFtpResult(double newFtpWatts) {
    _updateRiderProfile(_profile.copyWith(ftpWatts: newFtpWatts));
  }

  Uint8List? _exportFit() => _engine.exportFit();
  String? _exportGpx() => _engine.exportGpx();

  Future<ExportedRideFile?> _saveFitFile() async {
    if (_engine.isDisposed) return null;
    final bytes = _engine.exportFit();
    if (bytes == null) return null;
    return _rideFileExporter.saveFit(
      sessionName: _sessionName,
      bytes: bytes,
    );
  }

  Future<ExportedRideFile?> _saveGpxFile() async {
    if (_engine.isDisposed) return null;
    final xml = _engine.exportGpx();
    if (xml == null) return null;
    return _rideFileExporter.saveGpx(
      sessionName: _sessionName,
      gpxXml: xml,
    );
  }

  Future<ExportedRideFile?> _shareFitFile({Rect? sharePositionOrigin}) async {
    final saved = await _saveFitFile();
    if (saved == null || !mounted) return saved;
    final shared = await _rideFileExporter.shareFile(
      saved,
      subject: _sessionName,
      sharePositionOrigin: sharePositionOrigin,
    );
    return saved.withShareDismissed(!shared);
  }

  Future<ExportedRideFile?> _shareGpxFile({Rect? sharePositionOrigin}) async {
    final saved = await _saveGpxFile();
    if (saved == null || !mounted) return saved;
    final shared = await _rideFileExporter.shareFile(
      saved,
      subject: _sessionName,
      sharePositionOrigin: sharePositionOrigin,
    );
    return saved.withShareDismissed(!shared);
  }

  SessionSummaryModel? _getSummary() {
    if (_sampleCount == 0) return null;
    return _engine.getSummary();
  }

  void _seedSampleTelemetry() {
    if (_activeRoute == null) {
      _quickLoadSampleRoute();
    }
    _engine.setPaused(false);
    setState(() => _isPaused = false);
    for (var i = 0; i < 10; i++) {
      _stepSimulation(1.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      RideScreen(
        sessionName: _sessionName,
        ftpWatts: _profile.ftpWatts,
        latestTick: _latestTick,
        lastTrainerCommand: _lastTrainerCommand,
        power3sWatts: _power3sWatts,
        coreTempTrendC: _coreTempTrendC,
        isRunning: _isRunning,
        isPaused: _isPaused,
        simulatorPowerWatts: _simulatorPowerWatts,
        currentGear: _currentGear,
        smoothnessPreset: _smoothnessPreset,
        uphillDifficulty: _uphillDifficulty,
        downhillDifficulty: _downhillDifficulty,
        fanMode: _fanMode,
        showRawOverlay: _showRawOverlay,
        activeRoute: _activeRoute,
        activeWorkoutName: _activeWorkoutName,
        isRampTestActive: _isRampTestActive,
        lapCount: _lapCount,
        isLiveBleMode: _useLiveBle,
        onTogglePlayPause: _togglePlayPause,
        onStepOneSecond: () {
          _tickStopwatch.reset();
          _stepSimulation(1.0);
        },
        onStopReset: _stopReset,
        onMarkLap: _markLap,
        onSimulatorPowerChanged: (w) => setState(() => _simulatorPowerWatts = w),
        onShiftUp: () {
          setState(() => _currentGear = _engine.shiftUp());
          _refreshDebugSnapshotIfVisible();
        },
        onShiftDown: () {
          setState(() => _currentGear = _engine.shiftDown());
          _refreshDebugSnapshotIfVisible();
        },
        onPresetChanged: (p) => _onSmoothnessPresetChanged(p),
        onDifficultyChanged: (up, down) {
          _engine.setDifficulty(uphill: up, downhill: down);
          setState(() {
            _uphillDifficulty = up;
            _downhillDifficulty = down;
          });
          _scheduleSettingsSave();
          _refreshDebugSnapshotIfVisible();
        },
        onFanModeChanged: (mode) {
          _engine.setFanMode(mode);
          setState(() => _fanMode = mode);
          _scheduleSettingsSave();
          _refreshDebugSnapshotIfVisible();
        },
        onToggleRawOverlay: (val) => setState(() => _showRawOverlay = val),
        onTriggerRampFailure: () {
          _engine.triggerRampFailure();
          _stepSimulation(1.0);
        },
        onApplyFtpResult: _applyFtpResult,
        onQuickLoadSampleRoute: _quickLoadSampleRoute,
      ),
      WorkoutsScreen(
        ftpWatts: _profile.ftpWatts,
        catalog: _workouts,
        estimateWorkout: _engine.estimateWorkout,
        onStartWorkoutByName: _startWorkoutByName,
        onStartCustomWorkout: _startCustomWorkout,
      ),
      RoutesScreen(
        activeRoute: _activeRoute,
        riderMassKg: _profile.riderMassKg,
        smoothnessPreset: _smoothnessPreset,
        onLoadGpxRoute: _loadGpxRoute,
        onReconditionPreset: (p) =>
            _onSmoothnessPresetChanged(p, reconditionRoute: true),
        onAddPacer: (name, watts) {
          _engine.addWattagePacer(name: name, powerWatts: watts);
          _refreshDebugSnapshotIfVisible();
        },
        onClearPacers: () {
          _engine.clearPartners();
          _refreshDebugSnapshotIfVisible();
        },
      ),
      SyncScreen(
        sampleCount: _sampleCount,
        onExportFit: _exportFit,
        onExportGpx: _exportGpx,
        onSaveFit: _saveFitFile,
        onSaveGpx: _saveGpxFile,
        onShareFit: _shareFitFile,
        onShareGpx: _shareGpxFile,
        onGetSummary: _getSummary,
        onSeedSampleTelemetry: _seedSampleTelemetry,
      ),
      SettingsScreen(
        profile: _profile,
        bikeType: _bikeType,
        ridingPosition: _ridingPosition,
        quirkProfiles: _quirkProfiles,
        connectorInfo: _debugSnapshot?.connector,
        sensorConfig: _sensorConfig,
        bleController: _bleController,
        onProfileChanged: _updateRiderProfile,
        onBikeTypeChanged: _onBikeTypeChanged,
        onRidingPositionChanged: _onRidingPositionChanged,
        onConnectTrainerProfile: _selectSimulatedTrainerProfile,
        onApplyTrainerOverrides: _applyTrainerOverrides,
        onResetTrainerOverrides: _resetTrainerOverrides,
        onSensorConfigChanged: (cfg) {
          final pmChanged =
              cfg.powerMatchEnabled != _sensorConfig.powerMatchEnabled;
          if (pmChanged) {
            try {
              _engine.setPowerMatchEnabled(cfg.powerMatchEnabled);
              _refreshDebugSnapshotIfVisible();
            } on EngineFfiException catch (err) {
              _showEngineError(err);
              return;
            }
          }
          setState(() => _sensorConfig = cfg);
          if (pmChanged) {
            _scheduleSettingsSave();
          }
        },
      ),
    ];

    return MaterialApp(
      scaffoldMessengerKey: _messengerKey,
      onGenerateTitle: (context) => context.l10n.appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildUniTrainerTheme(),
      locale: _localeOverride,
      localizationsDelegates: unitrainerLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: LayoutBuilder(
        builder: (context, constraints) {
          final l10n = context.l10n;
          final currentLangCode =
              Localizations.localeOf(context).languageCode.toLowerCase();
          final isWide = constraints.maxWidth >= 760;
          final showVersionInAppBar = constraints.maxWidth >= 480;

          final destinations = [
            (
              icon: Icons.speed_outlined,
              selected: Icons.speed,
              label: l10n.navRide,
            ),
            (
              icon: Icons.fitness_center_outlined,
              selected: Icons.fitness_center,
              label: l10n.navWorkouts,
            ),
            (
              icon: Icons.terrain_outlined,
              selected: Icons.terrain,
              label: l10n.navRoutes,
            ),
            (
              icon: Icons.sync_outlined,
              selected: Icons.sync,
              label: l10n.navSync,
            ),
            (
              icon: Icons.settings_outlined,
              selected: Icons.settings,
              label: l10n.navSettings,
            ),
          ];

          final content = isWide
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: _selectedIndex,
                      labelType: NavigationRailLabelType.all,
                      onDestinationSelected: (i) =>
                          setState(() => _selectedIndex = i),
                      destinations: destinations
                          .map(
                            (d) => NavigationRailDestination(
                              icon: Icon(d.icon),
                              selectedIcon: Icon(d.selected),
                              label: Text(d.label),
                            ),
                          )
                          .toList(),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: pages[_selectedIndex]),
                  ],
                )
              : pages[_selectedIndex];

          return Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  const Icon(Icons.pedal_bike, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.appTitle,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              actions: [
                PopupMenuButton<Locale>(
                  key: const Key('language_selector_btn'),
                  tooltip: l10n.languageTooltip,
                  initialValue: Locale(currentLangCode == 'cs' ? 'cs' : 'en'),
                  onSelected: (locale) {
                    setState(() => _localeOverride = locale);
                    _scheduleSettingsSave();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<Locale>(
                      key: const Key('lang_option_en'),
                      value: const Locale('en'),
                      child: Text(l10n.languageEnglish),
                    ),
                    PopupMenuItem<Locale>(
                      key: const Key('lang_option_cs'),
                      value: const Locale('cs'),
                      child: Text(l10n.languageCzech),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.language,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          currentLangCode == 'cs' ? 'CS' : 'EN',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                MergeSemantics(
                  child: InkWell(
                    onTap: () => _toggleDebugOverlay(!_showDebugOverlay),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            key: const Key('debug_overlay_checkbox'),
                            value: _showDebugOverlay,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (val) =>
                                _toggleDebugOverlay(val ?? false),
                          ),
                          Text(
                            l10n.appBarDebug,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (showVersionInAppBar)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, right: 12),
                    child: Center(
                      child: Text(
                        'FFI v$_engineVersion',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
            body: Stack(
              children: [
                content,
                if (_showDebugOverlay && _debugSnapshot != null)
                  DebugOverlay(
                    snapshot: _debugSnapshot!,
                    quirkProfiles: _quirkProfiles,
                    onSelectTrainerProfile: _selectSimulatedTrainerProfile,
                    onClose: () => _toggleDebugOverlay(false),
                  ),
              ],
            ),
            bottomNavigationBar: isWide
                ? null
                : NavigationBar(
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: (i) =>
                        setState(() => _selectedIndex = i),
                    destinations: destinations
                        .map(
                          (d) => NavigationDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.selected),
                            label: d.label,
                          ),
                        )
                        .toList(),
                  ),
          );
        },
      ),
    );
  }
}
