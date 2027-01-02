import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:unitrainer_app/bridge/engine_ffi.dart';
import 'package:unitrainer_app/data/sample_routes.dart';
import 'package:unitrainer_app/features/sync/sync_screen.dart';
import 'package:unitrainer_app/hardware/ble_uuids.dart';
import 'package:unitrainer_app/models/ride_models.dart';
import 'package:unitrainer_app/storage/ride_file_exporter.dart';
import 'package:unitrainer_app/storage/settings_store.dart';

String _resolveLibraryPath() {
  final path = UniTrainerEngine.resolveDesktopDevLibraryPath();
  if (path == null || !File(path).existsSync()) {
    throw StateError('Run "cargo build -p app-ffi" in ../rust first.');
  }
  return path;
}

void main() {
  test('FileSettingsStore round-trips settings atomically and ignores corrupt JSON', () async {
    final tempDir = Directory.systemTemp.createTempSync('unitrainer_settings_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final store = FileSettingsStore(directoryProvider: () async => tempDir);
    expect(await store.load(), isNull);

    const original = PersistedAppSettings(
      riderProfile: RiderProfileModel(
        riderMassKg: 82.5,
        bikeMassKg: 9.5,
        ftpWatts: 295.0,
        maxHeartRateBpm: 184,
        rollingResistanceCrr: 0.0065,
        dragAreaCdaM2: 0.35,
        wheelCircumferenceM: 2.2,
      ),
      bikeType: BikeTypePreset.gravel,
      ridingPosition: RidingPositionPreset.drops,
      localeCode: 'cs',
      smoothnessPreset: SmoothnessPreset.silk,
      uphillDifficulty: 0.85,
      downhillDifficulty: 0.4,
      fanMode: FanModeOption.heatAcclimation,
      powerMatchEnabled: true,
      autoReconnectBle: false,
      trainerProfileId: 'tacx-legacy-fec',
      trainerOverrides: QuirkOverridesInput(
        minCommandPeriodMs: 650,
        ergResponseLagSeconds: 2.5,
        gradeScaleBias: 1.1,
        supportsNegativeGrade: false,
      ),
      rememberedBleDevices: [
        RememberedBleDevice(
          deviceId: 'trainer-1',
          name: 'Wahoo KICKR CORE',
          roles: {BleDeviceRole.smartTrainer},
          serviceUuids: [BleUuids.ftmsService],
        ),
      ],
    );

    await store.save(original);
    await Future.wait([store.save(original), store.save(original)]);
    final loaded = await store.load();
    expect(loaded, isNotNull);
    expect(loaded!.version, 1);
    expect(loaded.riderProfile.riderMassKg, 82.5);
    expect(loaded.riderProfile.bikeMassKg, 9.5);
    expect(loaded.riderProfile.ftpWatts, 295.0);
    expect(loaded.bikeType, BikeTypePreset.gravel);
    expect(loaded.ridingPosition, RidingPositionPreset.drops);
    expect(loaded.localeCode, 'cs');
    expect(loaded.smoothnessPreset, SmoothnessPreset.silk);
    expect(loaded.uphillDifficulty, closeTo(0.85, 1e-6));
    expect(loaded.fanMode, FanModeOption.heatAcclimation);
    expect(loaded.powerMatchEnabled, isTrue);
    expect(loaded.autoReconnectBle, isFalse);
    expect(loaded.trainerProfileId, 'tacx-legacy-fec');
    expect(loaded.trainerOverrides?.minCommandPeriodMs, 650);
    expect(loaded.rememberedBleDevices.single.name, 'Wahoo KICKR CORE');

    // Corrupt JSON syntax must degrade cleanly to null rather than crashing.
    final file = File('${tempDir.path}${Platform.pathSeparator}unitrainer_settings.json');
    await file.writeAsString('{broken json');
    expect(await store.load(), isNull);

    // Unsupported future schema version must return null.
    await file.writeAsString('{"version": 99, "power_match_enabled": true}');
    expect(await store.load(), isNull);

    // Wrong field types, non-finite/out-of-range numbers, null UUID entries,
    // and empty IDs must fall back safely without throwing TypeError.
    await file.writeAsString('''
{
  "version": 1,
  "rider_profile": {"rider_mass_kg": 999, "bike_mass_kg": 1, "ftp_watts": "bad"},
  "uphill_difficulty": 5.0,
  "downhill_difficulty": -2.0,
  "power_match_enabled": "true",
  "auto_reconnect_ble": "false",
  "trainer_profile_id": "   ",
  "remembered_ble_devices": [
    {"device_id": "  ", "name": "Ignored"},
    {"device_id": "hr-1", "name": 123, "roles": "hr", "service_uuids": [null, "", "180d"]}
  ]
}
''');
    final sanitized = await store.load();
    expect(sanitized, isNotNull);
    expect(sanitized!.riderProfile.riderMassKg, 150.0);
    expect(sanitized.riderProfile.bikeMassKg, 5.0);
    expect(sanitized.riderProfile.ftpWatts, 250.0);
    expect(sanitized.uphillDifficulty, 1.5);
    expect(sanitized.downhillDifficulty, 0.0);
    expect(sanitized.powerMatchEnabled, isFalse);
    expect(sanitized.autoReconnectBle, isTrue);
    expect(sanitized.trainerProfileId, isNull);
    expect(sanitized.rememberedBleDevices.single.deviceId, 'hr-1');
    expect(sanitized.rememberedBleDevices.single.name, '');
    expect(sanitized.rememberedBleDevices.single.serviceUuids, ['180d']);
  });

  test('LocalRideFileExporter sanitizes filenames, handles collisions, writes valid FIT & GPX, and invokes share', () async {
    final tempDir = Directory.systemTemp.createTempSync('unitrainer_export_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    addTearDown(engine.dispose);
    engine.loadGpxRoute(
      name: 'Ještěd / Ridge *2027*',
      gpxXml: buildSampleNoisyMountainGpx(),
      preset: SmoothnessPreset.natural,
    );
    for (var i = 0; i < 5; i++) {
      engine.stepSimulated(riderPowerWatts: 220.0, dtSeconds: 1.0);
    }
    final fitBytes = engine.exportFit()!;
    final gpxXml = engine.exportGpx()!;

    final shared = <(String, String?)>[];
    var shareResult = true;
    final exporter = LocalRideFileExporter(
      directoryProvider: () async => tempDir,
      onShare: (path, subject, _) async {
        shared.add((path, subject));
        return shareResult;
      },
      clockUtc: () => DateTime.utc(2027, 1, 2, 15, 4, 5),
    );

    final fitFile = await exporter.saveFit(
      sessionName: 'Ještěd / Ridge *2027*?!',
      bytes: fitBytes,
    );
    expect(fitFile.fileName, 'Je_t_d_Ridge_2027_20270102_150405.fit');
    final diskFit = await File(fitFile.filePath).readAsBytes();
    expect(validateFitBinary(Uint8List.fromList(diskFit)), isTrue);

    // Same-second collision must append _1 rather than overwriting.
    final fitCollision = await exporter.saveFit(
      sessionName: 'Ještěd / Ridge *2027*?!',
      bytes: fitBytes,
    );
    expect(fitCollision.fileName, 'Je_t_d_Ridge_2027_20270102_150405_1.fit');

    // Overlong slug must truncate to at most 48 characters.
    expect(LocalRideFileExporter.sanitizeSlug('A' * 80).length, 48);

    final gpxFile = await exporter.saveGpx(
      sessionName: '   ',
      gpxXml: gpxXml,
    );
    expect(gpxFile.fileName, 'unitrainer_ride_20270102_150405.gpx');
    expect(await File(gpxFile.filePath).readAsString(), contains('<power>'));

    expect(await exporter.shareFile(fitFile, subject: 'UniTrainer FIT'), isTrue);
    expect(shared.single.$1, fitFile.filePath);
    expect(shared.single.$2, 'UniTrainer FIT');

    shareResult = false;
    expect(await exporter.shareFile(fitFile, subject: 'Canceled'), isFalse);
  });
}
