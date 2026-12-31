import 'dart:convert';
import 'dart:io';

import 'package:cyklotrenazer_app/bridge/engine_ffi.dart';
import 'package:cyklotrenazer_app/data/sample_routes.dart';
import 'package:cyklotrenazer_app/features/sync/sync_screen.dart';
import 'package:cyklotrenazer_app/models/ride_models.dart';
import 'package:flutter_test/flutter_test.dart';

String _resolveLibraryPath() {
  final path = CyklotrenazerEngine.resolveDesktopDevLibraryPath();
  expect(
    path,
    isNotNull,
    reason: 'Run "cargo build -p app-ffi" in ../rust first.',
  );
  expect(
    File(path!).existsSync(),
    isTrue,
    reason: 'Expected compiled Rust FFI library at $path',
  );
  return path;
}

void main() {
  late CyklotrenazerEngine engine;

  setUp(() {
    engine = CyklotrenazerEngine.open(libraryPath: _resolveLibraryPath());
  });

  tearDown(() {
    engine.dispose();
  });

  test('resolves expected FFI library names for Windows, macOS, and Linux', () {
    expect(
      CyklotrenazerEngine.platformLibraryFileName(
        isWindows: true,
        isMacOS: false,
      ),
      'cyklotrenazer_ffi.dll',
    );
    expect(
      CyklotrenazerEngine.platformLibraryFileName(
        isWindows: false,
        isMacOS: true,
      ),
      'libcyklotrenazer_ffi.dylib',
    );
    expect(
      CyklotrenazerEngine.platformLibraryFileName(
        isWindows: false,
        isMacOS: false,
      ),
      'libcyklotrenazer_ffi.so',
    );
  });

  test('reports non-empty Rust crate version and 10 built-in workouts', () {
    expect(engine.version, isNotEmpty);
    final workouts = engine.listWorkouts();
    expect(workouts.length, 10);
    expect(workouts.any((w) => w.protocol == 'RampTest'), isTrue);
    expect(workouts.any((w) => w.protocol == 'Ftp20Min'), isTrue);
  });

  test('rejects unknown enums and huge dt via FFI error envelope and guards dispose', () {
    expect(
      () => engine.executeCommand({'cmd': 'set_shaper_preset', 'preset': 'ultra'}),
      throwsA(isA<EngineFfiException>()),
    );
    expect(
      () => engine.executeCommand({
        'cmd': 'step_simulated',
        'rider_power_watts': 200.0,
        'dt_seconds': 999.0,
      }),
      throwsA(isA<EngineFfiException>()),
    );

    final local = CyklotrenazerEngine.open(libraryPath: _resolveLibraryPath());
    local.dispose();
    local.dispose(); // idempotent
    expect(() => local.version, throwsA(isA<EngineFfiException>()));
    expect(local.getStatus, throwsA(isA<EngineFfiException>()));
  });

  test('conditions noisy GPX climb with smoothed grade and detected climbs', () {
    final route = engine.loadGpxRoute(
      name: 'Jested Ridge',
      gpxXml: buildSampleNoisyMountainGpx(),
      preset: SmoothnessPreset.natural,
    );
    expect(route.totalDistanceMeters, greaterThan(4000));
    expect(route.points, isNotEmpty);
    expect(route.climbs, isNotEmpty);
    expect(
      route.maxSmoothedGradePercent,
      lessThan(route.maxRawGradePercent * 0.6),
    );
  });

  test('steps simulation, updates telemetry, shifts gears, and switches presets', () {
    engine.loadGpxRoute(
      name: 'Sim Route',
      gpxXml: buildSampleNoisyMountainGpx(),
      preset: SmoothnessPreset.natural,
    );
    engine.addWattagePacer(name: '200W Bot', powerWatts: 200.0);

    final startGear = engine.getStatus().currentGear;
    expect(engine.shiftUp(), startGear + 1);
    expect(engine.shiftDown(), startGear);
    engine.setShaperPreset(SmoothnessPreset.silk);
    engine.setFanMode(FanModeOption.heatAcclimation);

    TickSnapshot? last;
    for (var i = 0; i < 30; i++) {
      last = engine.stepSimulated(riderPowerWatts: 260.0, dtSeconds: 1.0);
    }
    expect(last, isNotNull);
    expect(last!.sample.powerWatts, greaterThan(100));
    expect(last.sample.speedMps, greaterThan(1.0));
    expect(last.sample.distanceMeters, greaterThan(20.0));
    expect(last.sample.heartRateBpm, isNotNull);
    expect(last.sample.coreTempCelsius, greaterThan(37.0));
    expect(last.partnerGaps.length, 1);
  });

  test('runs Ramp Test and triggers failure to emit valid FTP estimate', () {
    engine.loadWorkout('Ramp FTP Test');
    for (var i = 0; i < 700; i++) {
      engine.stepSimulated(riderPowerWatts: 280.0, dtSeconds: 1.0);
    }
    engine.triggerRampFailure();
    final after = engine.stepSimulated(riderPowerWatts: 120.0, dtSeconds: 1.0);
    expect(after.powerTestResult, isNotNull);
    expect(after.powerTestResult!.protocol, 'RampTest');
    expect(after.powerTestResult!.estimatedFtpWatts, greaterThan(150.0));
    expect(after.activeSegmentLabel, contains('Cooldown'));
  });

  test('20-Min FTP Test switches between ERG and SIM modes', () {
    engine.loadWorkout('Allen & Coggan 20-Min FTP Test');
    var sawErg = false;
    var sawSim = false;
    for (var i = 0; i < 2000; i++) {
      final raw = engine.executeCommand({
        'cmd': 'tick',
        'input': {
          'dt_seconds': 1.0,
          'rider_power_watts': 260.0,
          'cadence_rpm': 90.0,
          'heart_rate_bpm': 165,
          'core_temp_celsius': 38.0,
          'skin_temp_celsius': 34.0,
          'heat_strain_index': 4.5,
        },
      }) as Map<String, dynamic>;
      final snap = TickSnapshot.fromJson(raw);
      final cmd = snap.trainerCommand;
      if (cmd != null) {
        if (cmd.isErg) {
          sawErg = true;
        } else {
          sawSim = true;
        }
      }
      if (sawErg && sawSim) break;
    }
    expect(sawErg, isTrue);
    expect(sawSim, isTrue);
  });

  test('estimates custom workout and validates FIT CRC-16 and GPX rules', () {
    final custom = const CustomWorkoutDefinition(
      name: 'FFI Custom',
      description: 'Test builder workout',
      blocks: [
        CustomWorkoutBlock(
          type: CustomBlockType.warmupRamp,
          durationSeconds: 300,
          startPowerValue: 0.45,
          endPowerValue: 0.75,
        ),
        CustomWorkoutBlock(
          type: CustomBlockType.steady,
          durationSeconds: 600,
          startPowerValue: 0.90,
          endPowerValue: 0.90,
        ),
      ],
    );
    final est = engine.estimateWorkout(custom);
    expect(est.totalDurationSeconds, 900);
    expect(est.estimatedTss, greaterThan(0));
    engine.loadCustomWorkout(custom);

    // Without a loaded GPX route, GPX export must return null (no Null Island).
    for (var i = 0; i < 10; i++) {
      engine.stepSimulated(riderPowerWatts: 230.0, dtSeconds: 1.0);
    }
    expect(engine.exportGpx(), isNull);

    // Load a real GPX route and record samples -> both FIT (CRC valid) and GPX succeed.
    engine.loadGpxRoute(
      name: 'Export Hill',
      gpxXml: buildSampleNoisyMountainGpx(),
      preset: SmoothnessPreset.natural,
    );
    for (var i = 0; i < 10; i++) {
      engine.stepSimulated(riderPowerWatts: 230.0, dtSeconds: 1.0);
    }

    final fit = engine.exportFit();
    expect(fit, isNotNull);
    expect(fit![0], 14);
    expect(ascii.decode(fit.sublist(8, 12)), '.FIT');
    expect(validateFitBinary(fit), isTrue);

    // Flipping a data byte must fail CRC-16 validation.
    final corrupted = fit.sublist(0);
    corrupted[20] ^= 0xFF;
    expect(validateFitBinary(corrupted), isFalse);

    final gpx = engine.exportGpx();
    expect(gpx, isNotNull);
    expect(gpx!, contains('<gpx'));
    expect(gpx, contains('<power>'));
    expect(gpx, isNot(contains('<gpxtpx:power>')));
  });

  test(
    'lists quirk profiles, resolves every profile uniquely, applies overrides, and emits debug info',
    () {
      final profiles = engine.listQuirkProfiles();
      expect(profiles.length, 13);
      final ids = profiles.map((p) => p.id).toSet();
      expect(ids, contains('tacx-neo-2t'));
      expect(ids, contains('wahoo-kickr-legacy'));
      expect(ids, contains('classic-fluid-virtual-power'));

      for (final profile in profiles) {
        final info = engine.connectTrainer(
          DiscoveredTrainerInput.fromProfile(profile),
        );
        expect(
          info.matchedProfileId,
          profile.id,
          reason:
              'Profile ${profile.id} (${profile.modelName}) did not resolve back to itself',
        );
      }

      // Connect Tacx Vortex (FE-C) and apply custom timing/grade overrides.
      final vortex = profiles.firstWhere((p) => p.id == 'tacx-legacy-fec');
      final connected = engine.connectTrainer(
        DiscoveredTrainerInput.fromProfile(vortex),
      );
      expect(connected.activeProtocol, 'TacxFec');

      final overridden = engine.setTrainerOverrides(
        const QuirkOverridesInput(
          minCommandPeriodMs: 750,
          gradeScaleBias: 1.15,
        ),
      );
      expect(overridden.minCommandPeriodMs, 750);
      expect(overridden.gradeScaleBias, closeTo(1.15, 1e-9));

      engine.loadGpxRoute(
        name: 'Debug Climb',
        gpxXml: buildSampleNoisyMountainGpx(),
        preset: SmoothnessPreset.natural,
      );
      engine.stepSimulated(riderPowerWatts: 240.0, dtSeconds: 1.0);

      final debug = engine.getDebugInfo();
      expect(debug.connector.activeProtocol, 'TacxFec');
      expect(debug.connector.matchedProfileId, 'tacx-legacy-fec');
      expect(debug.sampleCount, 1);
      expect(debug.activeMode, 'SIM');
      expect(debug.recentEvents.any((e) => e.contains('Debug Climb')), isTrue);
      expect(debug.recentEvents.any((e) => e.contains('overrides')), isTrue);
    },
  );

  test('resolves bundled desktop FFI library relative to executable', () {
    final tempDir = Directory.systemTemp.createTempSync('cyklo_bundle_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final sep = Platform.pathSeparator;
    final fakeExe = '${tempDir.path}${sep}cyklotrenazer_app.exe';
    final winDll = File('${tempDir.path}${sep}cyklotrenazer_ffi.dll')
      ..writeAsStringSync('stub');
    expect(
      CyklotrenazerEngine.resolveBundledDesktopLibraryPath(
        executablePath: fakeExe,
        isWindows: true,
        isMacOS: false,
        isLinux: false,
      ),
      winDll.path,
    );

    final linuxSo =
        File('${tempDir.path}${sep}lib${sep}libcyklotrenazer_ffi.so')
          ..createSync(recursive: true)
          ..writeAsStringSync('stub');
    expect(
      CyklotrenazerEngine.resolveBundledDesktopLibraryPath(
        executablePath: '${tempDir.path}${sep}cyklotrenazer_app',
        isWindows: false,
        isMacOS: false,
        isLinux: true,
      ),
      linuxSo.path,
    );

    expect(
      CyklotrenazerEngine.resolveBundledDesktopLibraryPath(
        executablePath: '${tempDir.path}${sep}missing${sep}app',
        isWindows: true,
        isMacOS: false,
        isLinux: false,
      ),
      isNull,
    );
  });
}
