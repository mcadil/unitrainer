import 'dart:convert';
import 'dart:io';

import 'package:unitrainer_app/bridge/engine_ffi.dart';
import 'package:unitrainer_app/data/sample_routes.dart';
import 'package:unitrainer_app/features/sync/sync_screen.dart';
import 'package:unitrainer_app/models/ride_models.dart';
import 'package:flutter_test/flutter_test.dart';

String _resolveLibraryPath() {
  final path = UniTrainerEngine.resolveDesktopDevLibraryPath();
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
  late UniTrainerEngine engine;

  setUp(() {
    engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
  });

  tearDown(() {
    engine.dispose();
  });

  test('resolves expected FFI library names for Windows, macOS, and Linux', () {
    expect(
      UniTrainerEngine.platformLibraryFileName(
        isWindows: true,
        isMacOS: false,
      ),
      'unitrainer_ffi.dll',
    );
    expect(
      UniTrainerEngine.platformLibraryFileName(
        isWindows: false,
        isMacOS: true,
      ),
      'libunitrainer_ffi.dylib',
    );
    expect(
      UniTrainerEngine.platformLibraryFileName(
        isWindows: false,
        isMacOS: false,
      ),
      'libunitrainer_ffi.so',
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

    final local = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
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
    final tempDir = Directory.systemTemp.createTempSync('unitrainer_bundle_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final sep = Platform.pathSeparator;
    final fakeExe = '${tempDir.path}${sep}unitrainer_app.exe';
    final winDll = File('${tempDir.path}${sep}unitrainer_ffi.dll')
      ..writeAsStringSync('stub');
    expect(
      UniTrainerEngine.resolveBundledDesktopLibraryPath(
        executablePath: fakeExe,
        isWindows: true,
        isMacOS: false,
        isLinux: false,
      ),
      winDll.path,
    );

    final linuxSo =
        File('${tempDir.path}${sep}lib${sep}libunitrainer_ffi.so')
          ..createSync(recursive: true)
          ..writeAsStringSync('stub');
    expect(
      UniTrainerEngine.resolveBundledDesktopLibraryPath(
        executablePath: '${tempDir.path}${sep}unitrainer_app',
        isWindows: false,
        isMacOS: false,
        isLinux: true,
      ),
      linuxSo.path,
    );

    expect(
      UniTrainerEngine.resolveBundledDesktopLibraryPath(
        executablePath: '${tempDir.path}${sep}missing${sep}app',
        isWindows: true,
        isMacOS: false,
        isLinux: false,
      ),
      isNull,
    );
  });

  test(
    'ingests live BLE notifications, steps live hardware, handles FTMS control handshake and PowerMatch',
    () {
      const ftmsService = '00001826-0000-1000-8000-00805f9b34fb';
      const ftmsControlPoint = '00002ad9-0000-1000-8000-00805f9b34fb';
      const indoorBikeData = '00002ad2-0000-1000-8000-00805f9b34fb';
      const heartRate = '00002a37-0000-1000-8000-00805f9b34fb';
      const now = 20000;

      // 0x2AD2: speed (30.00 km/h) + cadence (90.0 rpm) + power (245 W) + HR (140 bpm).
      final ibdSum = engine.ingestBleNotification(
        characteristicUuid: indoorBikeData,
        bytes: [
          0x44, 0x02, // flags: bit 2 | bit 6 | bit 9
          0xB8, 0x0B, // 3000 -> 30.00 km/h
          0xB4, 0x00, // 180 -> 90.0 rpm
          0xF5, 0x00, // 245 W
          140, // HR 140 bpm
        ],
        nowMs: now,
      );
      expect(ibdSum.kind, 'ftms_indoor_bike_data');
      expect(ibdSum.powerWatts, 245.0);
      expect(ibdSum.cadenceRpm, 90.0);
      expect(ibdSum.heartRateBpm, 140);

      // Dedicated HRS 0x2A37 (156 bpm) overrides embedded FTMS HR.
      final hrSum = engine.ingestBleNotification(
        characteristicUuid: heartRate,
        bytes: [0x00, 156],
        nowMs: now,
      );
      expect(hrSum.heartRateBpm, 156);

      final tick = engine.stepLiveHardware(dtSeconds: 1.0, nowMs: now);
      expect(tick.sample.powerWatts, closeTo(245.0, 1e-6));
      expect(tick.sample.cadenceRpm, 90.0);
      expect(tick.sample.heartRateBpm, 156);

      // First outbound write is FTMS Request Control (0x00).
      final w1 = engine.pollOutboundGattWrites(nowMs: now);
      expect(w1.length, 1);
      expect(w1.first.serviceUuid, ftmsService);
      expect(w1.first.characteristicUuid, ftmsControlPoint);
      expect(w1.first.bytes, [0x00]);
      expect(w1.first.withResponse, isTrue);

      // Failed write rolls back so 0x00 is retried.
      expect(w1.first.writeId, greaterThan(0));
      engine.reportGattWriteResult(
        characteristicUuid: ftmsControlPoint,
        ok: false,
        error: 'busy',
        writeId: w1.first.writeId,
      );
      final retry = engine.pollOutboundGattWrites(nowMs: now + 100);
      expect(retry.length, 1);
      expect(retry.first.bytes, [0x00]);
      expect(retry.first.writeId, greaterThan(w1.first.writeId));

      // Stale callback from w1 must be ignored and must not roll back retry.
      engine.reportGattWriteResult(
        characteristicUuid: ftmsControlPoint,
        ok: false,
        error: 'stale',
        writeId: w1.first.writeId,
      );
      expect(engine.pollOutboundGattWrites(nowMs: now + 120), isEmpty);

      // Indication [0x80, 0x00, 0x01] arriving before OS write callback settles op -> queues 0x11 SIM.
      final ind = engine.ingestBleNotification(
        characteristicUuid: ftmsControlPoint,
        bytes: [0x80, 0x00, 0x01],
        nowMs: now + 150,
      );
      expect(ind.ftmsHasControl, isTrue);

      final w2 = engine.pollOutboundGattWrites(nowMs: now + 200);
      expect(w2.length, 1);
      expect(w2.first.bytes.first, 0x11);

      // Late failure for retry must not roll back w2.
      engine.reportGattWriteResult(
        characteristicUuid: ftmsControlPoint,
        ok: false,
        error: 'late',
        writeId: retry.first.writeId,
      );
      expect(engine.pollOutboundGattWrites(nowMs: now + 210), isEmpty);

      // Trainer CPS notification routed via fromTrainer=true still updates power.
      final trainerCps = engine.ingestBleNotification(
        characteristicUuid: '2a63',
        bytes: [0x00, 0x00, 0x2C, 0x01], // 300 W
        nowMs: now + 250,
        fromTrainer: true,
      );
      expect(trainerCps.powerWatts, 300.0);
      final afterCps = engine.stepLiveHardware(dtSeconds: 1.0, nowMs: now + 250);
      expect(afterCps.sample.powerWatts, closeTo(300.0, 1e-6));

      // PowerMatch toggle is preserved across resetSession().
      engine.setPowerMatchEnabled(true);
      engine.resetSession();
      final debug = engine.getDebugInfo();
      expect(
        debug.recentEvents.any((e) => e.contains('power match: ON')),
        isTrue,
      );
    },
  );
}
