import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'bridge/engine_ffi.dart';
import 'data/sample_routes.dart';
import 'features/debug/debug_overlay.dart';
import 'features/ride_hud/ride_screen.dart';
import 'features/routes/routes_screen.dart';
import 'features/sync/sync_screen.dart';
import 'features/workouts/workouts_screen.dart';
import 'models/ride_models.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const CyklotrenazerApp());
}

/// Root Flutter application wiring the 4 core views to a single
/// [CyklotrenazerEngine] backed by `libcyklotrenazer_ffi`.
class CyklotrenazerApp extends StatefulWidget {
  const CyklotrenazerApp({
    super.key,
    this.engine,
    this.libraryPath,
  });

  /// Optional pre-opened engine injected by tests.
  final CyklotrenazerEngine? engine;

  /// Optional override path for the native FFI shared library.
  final String? libraryPath;

  @override
  State<CyklotrenazerApp> createState() => _CyklotrenazerAppState();
}

class _CyklotrenazerAppState extends State<CyklotrenazerApp> {
  late final CyklotrenazerEngine _engine;
  late final bool _ownsEngine;

  Timer? _simTimer;
  int _selectedIndex = 0;

  RiderProfileModel _profile = const RiderProfileModel();
  List<WorkoutCatalogEntry> _workouts = const [];
  LoadedRouteInfo? _activeRoute;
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
  String _sessionName = 'Cyklotrenazer Ride';
  String _engineVersion = '?';

  @override
  void initState() {
    super.initState();
    if (widget.engine != null) {
      _engine = widget.engine!;
      _ownsEngine = false;
    } else {
      _engine = CyklotrenazerEngine.open(libraryPath: widget.libraryPath);
      _ownsEngine = true;
    }
    _engineVersion = _engine.version;
    _refreshCatalogAndStatus();
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    if (_ownsEngine) {
      _engine.dispose();
    }
    super.dispose();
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

  void _selectSimulatedTrainerProfile(DeviceQuirkProfileModel profile) {
    _engine.connectTrainer(DiscoveredTrainerInput.fromProfile(profile));
    _refreshDebugSnapshotIfVisible(force: true);
  }

  void _stepSimulation(double dtSeconds) {
    if (!mounted) return;
    try {
      final snap = _engine.stepSimulated(
        riderPowerWatts: _simulatorPowerWatts,
        dtSeconds: dtSeconds,
      );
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
      if (mounted) {
        setState(() {
          _isRunning = false;
          _isPaused = false;
        });
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Engine error: ${err.message}')),
        );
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
    _simTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        _simTimer?.cancel();
        return;
      }
      _stepSimulation(1.0);
    });
  }

  void _togglePlayPause() {
    if (!_isRunning) {
      _engine.setPaused(false);
      _startTimer();
      setState(() {
        _isRunning = true;
        _isPaused = false;
      });
    } else if (!_isPaused) {
      _simTimer?.cancel();
      _engine.setPaused(true);
      setState(() => _isPaused = true);
    } else {
      _engine.setPaused(false);
      _startTimer();
      setState(() => _isPaused = false);
    }
    _refreshDebugSnapshotIfVisible();
  }

  void _stopReset() {
    _simTimer?.cancel();
    _engine.resetSession();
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
    _engine.markLap(label: 'Lap ${_lapCount + 1}');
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
      _smoothnessPreset = preset;
      _sessionName = route.name;
    });
    _refreshDebugSnapshotIfVisible();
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

  void _applyFtpResult(double newFtpWatts) {
    final updated = _profile.copyWith(ftpWatts: newFtpWatts);
    _engine.setRiderProfile(updated);
    setState(() {
      _profile = updated;
      _workouts = _engine.listWorkouts();
    });
    _refreshDebugSnapshotIfVisible();
  }

  Uint8List? _exportFit() => _engine.exportFit();
  String? _exportGpx() => _engine.exportGpx();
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
    const destinations = [
      (icon: Icons.speed_outlined, selected: Icons.speed, label: 'Ride'),
      (
        icon: Icons.fitness_center_outlined,
        selected: Icons.fitness_center,
        label: 'Workouts',
      ),
      (icon: Icons.terrain_outlined, selected: Icons.terrain, label: 'Routes'),
      (icon: Icons.sync_outlined, selected: Icons.sync, label: 'Sync'),
    ];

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
        onTogglePlayPause: _togglePlayPause,
        onStepOneSecond: () => _stepSimulation(1.0),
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
        onPresetChanged: (p) {
          _engine.setShaperPreset(p);
          setState(() => _smoothnessPreset = p);
          _refreshDebugSnapshotIfVisible();
        },
        onDifficultyChanged: (up, down) {
          _engine.setDifficulty(uphill: up, downhill: down);
          setState(() {
            _uphillDifficulty = up;
            _downhillDifficulty = down;
          });
          _refreshDebugSnapshotIfVisible();
        },
        onFanModeChanged: (mode) {
          _engine.setFanMode(mode);
          setState(() => _fanMode = mode);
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
        onGetSummary: _getSummary,
        onSeedSampleTelemetry: _seedSampleTelemetry,
      ),
    ];

    return MaterialApp(
      title: 'Cyklotrenazer',
      debugShowCheckedModeBanner: false,
      theme: buildCyklotrenazerTheme(),
      home: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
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
                  const Flexible(
                    child: Text(
                      'Cyklotrenazer',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              actions: [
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
                          const Text(
                            'Debug',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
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
                ),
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
