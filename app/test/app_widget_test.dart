import 'dart:typed_data';

import 'package:unitrainer_app/bridge/engine_ffi.dart';
import 'package:unitrainer_app/features/workouts/workout_builder_screen.dart';
import 'package:unitrainer_app/hardware/ble_transport.dart';
import 'package:unitrainer_app/hardware/ble_uuids.dart';
import 'package:unitrainer_app/l10n/l10n.dart';
import 'package:unitrainer_app/main.dart';
import 'package:unitrainer_app/models/ride_models.dart';
import 'package:unitrainer_app/storage/ride_file_exporter.dart';
import 'package:unitrainer_app/storage/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_ble_transport.dart';

String _resolveLibraryPath() {
  final path = UniTrainerEngine.resolveDesktopDevLibraryPath();
  if (path == null) {
    throw StateError('Run "cargo build -p app-ffi" in ../rust first.');
  }
  return path;
}

FakeBleTransport _createFakeBle(WidgetTester tester) {
  final transport = FakeBleTransport();
  addTearDown(transport.dispose);
  return transport;
}

Future<void> _pumpAppAcrossAllTabs(
  WidgetTester tester, {
  required Size viewportSize,
  required bool useRail,
}) async {
  final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
  addTearDown(engine.dispose);
  final ble = _createFakeBle(tester);

  tester.view.physicalSize = viewportSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(UniTrainerApp(engine: engine, bleTransport: ble));
  await tester.pumpAndSettle();

  // Confirm pitch displays % grade unit (not degrees).
  expect(find.textContaining('Pitch 0.0%'), findsOneWidget);
  expect(find.text('POWER'), findsOneWidget);

  await tester.tap(find.byKey(const Key('ride_step_btn')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('shift_up_btn')));
  await tester.tap(find.byKey(const Key('shift_up_btn')));
  await tester.pumpAndSettle();
  expect(find.text('13 / 24'), findsOneWidget);

  // Switch preset to Silk on Ride HUD and verify it syncs into Routes tab.
  await tester.ensureVisible(find.text('Silk'));
  await tester.tap(find.text('Silk'));
  await tester.pumpAndSettle();

  // Check navigation widget matches viewport breakpoint.
  expect(find.byType(NavigationRail), useRail ? findsOneWidget : findsNothing);
  expect(find.byType(NavigationBar), useRail ? findsNothing : findsOneWidget);

  // Navigate to Routes tab and load sample noisy mountain GPX.
  await tester.tap(find.text('Routes'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('load_sample_gpx_btn')));
  await tester.tap(find.byKey(const Key('load_sample_gpx_btn')));
  await tester.pumpAndSettle();
  expect(find.textContaining('Silk Preset'), findsOneWidget);
  expect(find.textContaining('Detected Climbs'), findsOneWidget);

  // Navigate to Workouts tab, open Custom Interval Builder, add a block, and start.
  await tester.tap(find.text('Workouts'));
  await tester.pumpAndSettle();
  expect(find.text('Ramp FTP Test'), findsOneWidget);
  expect(find.text('Allen & Coggan 20-Min FTP Test'), findsOneWidget);

  await tester.ensureVisible(find.byKey(const Key('open_builder_btn')));
  await tester.tap(find.byKey(const Key('open_builder_btn')));
  await tester.pumpAndSettle();
  expect(find.text('Custom Interval Builder'), findsOneWidget);
  await tester.ensureVisible(find.byKey(const Key('add_block_steady')));
  await tester.tap(find.byKey(const Key('add_block_steady')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('builder_start_btn')));
  await tester.pumpAndSettle();

  expect(find.text('Custom Sweet Spot Builder'), findsWidgets);

  // Navigate to Sync tab and trigger both FIT (CRC-16) and GPX exports.
  await tester.tap(find.text('Sync'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('export_fit_btn')));
  await tester.pumpAndSettle();
  expect(find.text('FIT 2.0 Verification'), findsOneWidget);
  expect(find.textContaining('CRC-16: VALID'), findsOneWidget);

  await tester.tap(find.byKey(const Key('export_gpx_btn')));
  await tester.pumpAndSettle();
  expect(find.text('GPX 1.1 Verification'), findsOneWidget);
  expect(find.textContaining('<power>: yes'), findsOneWidget);

  // Navigate to Settings tab and verify all 4 cards render cleanly.
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('settings_rider_card')), findsOneWidget);
  expect(find.byKey(const Key('settings_ble_card')), findsOneWidget);
  expect(find.byKey(const Key('settings_trainer_card')), findsOneWidget);
  expect(find.byKey(const Key('settings_sensors_card')), findsOneWidget);

  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('navigates all screens cleanly on desktop viewport (1280x800)', (
    tester,
  ) async {
    await _pumpAppAcrossAllTabs(
      tester,
      viewportSize: const Size(1280, 800),
      useRail: true,
    );
  });

  testWidgets('navigates all screens cleanly on mobile viewport (390x844)', (
    tester,
  ) async {
    await _pumpAppAcrossAllTabs(
      tester,
      viewportSize: const Size(390, 844),
      useRail: false,
    );
  });

  testWidgets(
    'Custom Interval Builder toggles Repeat block using real ftpWatts and converts offPowerValue',
    (tester) async {
      final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
      addTearDown(engine.dispose);
      engine.setRiderProfile(const RiderProfileModel(ftpWatts: 300.0));

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: unitrainerLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WorkoutBuilderScreen(
            ftpWatts: 300.0,
            estimateWorkout: engine.estimateWorkout,
            onStartCustomWorkout: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default Repeat block (#2, index 1) has 90% on / 55% off.
      // At 300 W FTP: 90% -> 270 W, 55% -> 165 W (NOT 250 W hardcoded 225 W!).
      await tester.ensureVisible(find.byKey(const Key('toggle_units_1')));
      await tester.tap(find.byKey(const Key('toggle_units_1')));
      await tester.pumpAndSettle();

      expect(find.text('270 W'), findsOneWidget);
      expect(find.text('165 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> verifyDebugOverlay(
    WidgetTester tester, {
    required Size viewportSize,
  }) async {
    final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    addTearDown(engine.dispose);

    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      UniTrainerApp(engine: engine, bleTransport: _createFakeBle(tester)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('debug_info_overlay')), findsNothing);

    await tester.tap(find.byKey(const Key('debug_overlay_checkbox')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('debug_info_overlay')), findsOneWidget);
    expect(find.text('Trainer Connector'), findsOneWidget);
    expect(find.text('Grade Pipeline'), findsOneWidget);
    expect(find.text('Telemetry & Actuators'), findsOneWidget);
    expect(find.text('Recent Events'), findsOneWidget);

    // Switch simulated trainer profile to Tacx Vortex / FE-C.
    await tester.tap(find.byKey(const Key('debug_trainer_profile_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tacx Vortex / Bushido / Genius (FE-C)').last);
    await tester.pumpAndSettle();

    expect(find.text('TacxFec'), findsOneWidget);
    expect(find.text('tacx-legacy-fec'), findsOneWidget);

    await tester.tap(find.byKey(const Key('debug_overlay_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('debug_info_overlay')), findsNothing);

    expect(tester.takeException(), isNull);
  }

  testWidgets('debug overlay works cleanly on desktop viewport (1280x800)', (
    tester,
  ) async {
    await verifyDebugOverlay(tester, viewportSize: const Size(1280, 800));
  });

  testWidgets('debug overlay works cleanly on mobile viewport (390x844)', (
    tester,
  ) async {
    await verifyDebugOverlay(tester, viewportSize: const Size(390, 844));
  });

  Future<void> verifyCzechAndLiveSwitch(
    WidgetTester tester, {
    required Size viewportSize,
  }) async {
    final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    addTearDown(engine.dispose);

    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      UniTrainerApp(
        engine: engine,
        locale: const Locale('en'),
        bleTransport: _createFakeBle(tester),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('POWER'), findsOneWidget);
    expect(find.text('EN'), findsOneWidget);

    // Switch live to Czech via the AppBar language menu.
    await tester.tap(find.byKey(const Key('language_selector_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lang_option_cs')));
    await tester.pumpAndSettle();

    expect(find.text('CS'), findsOneWidget);
    expect(find.text('VÝKON'), findsOneWidget);
    expect(find.text('Ladění'), findsOneWidget);

    // Verify Debug Overlay in Czech.
    await tester.tap(find.byKey(const Key('debug_overlay_checkbox')));
    await tester.pumpAndSettle();
    expect(find.text('Ladicí informace'), findsOneWidget);
    expect(find.text('Konektor trenažéru'), findsOneWidget);
    await tester.tap(find.byKey(const Key('debug_overlay_close')));
    await tester.pumpAndSettle();

    // Navigate all Czech tabs to ensure no overflow on longer Czech strings.
    await tester.tap(find.text('Tréninky'));
    await tester.pumpAndSettle();
    expect(find.text('FTP výkonnostní testy'), findsOneWidget);

    await tester.tap(find.text('Trasy'));
    await tester.pumpAndSettle();
    expect(find.text('Virtuální wattový vodič'), findsOneWidget);

    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(find.text('Export a cloudová synchronizace'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('seed_samples_btn')));
    await tester.tap(find.byKey(const Key('seed_samples_btn')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('export_gpx_btn')));
    await tester.tap(find.byKey(const Key('export_gpx_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('<power>: ano'), findsOneWidget);
    expect(find.textContaining('true'), findsNothing);

    await tester.tap(find.text('Nastavení'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings_rider_card')), findsOneWidget);
    expect(find.text('Profil jezdce a kola'), findsOneWidget);

    expect(tester.takeException(), isNull);
  }

  testWidgets('Czech i18n and live EN/CS switch work cleanly on desktop (1280x800)', (
    tester,
  ) async {
    await verifyCzechAndLiveSwitch(tester, viewportSize: const Size(1280, 800));
  });

  testWidgets('Czech i18n and live EN/CS switch work cleanly on mobile (390x844)', (
    tester,
  ) async {
    await verifyCzechAndLiveSwitch(tester, viewportSize: const Size(390, 844));
  });

  Future<void> verifySettingsScreen(
    WidgetTester tester, {
    required Size viewportSize,
  }) async {
    final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    addTearDown(engine.dispose);

    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      UniTrainerApp(
        engine: engine,
        locale: const Locale('en'),
        bleTransport: _createFakeBle(tester),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    // Default total mass: 75.0 kg rider + 8.5 kg road bike = 83.5 kg.
    expect(find.byKey(const Key('settings_total_mass_chip')), findsOneWidget);
    expect(find.textContaining('83.5 kg'), findsOneWidget);

    // Selecting MTB updates bike weight (12.0 kg), total mass (87.0 kg), and Crr (0.0095).
    await tester.ensureVisible(find.byKey(const Key('bike_type_mtb')));
    await tester.tap(find.byKey(const Key('bike_type_mtb')));
    await tester.pumpAndSettle();
    expect(find.textContaining('87.0 kg'), findsOneWidget);
    expect(find.text('0.0095'), findsOneWidget);

    // Returning to Road aligns back to 83.5 kg (matches RiderProfileModel default).
    await tester.ensureVisible(find.byKey(const Key('bike_type_road')));
    await tester.tap(find.byKey(const Key('bike_type_road')));
    await tester.pumpAndSettle();
    expect(find.textContaining('83.5 kg'), findsOneWidget);

    // Select MTB again, then Aero position -> CdA = 0.23 + 0.08 = 0.31 m².
    await tester.ensureVisible(find.byKey(const Key('bike_type_mtb')));
    await tester.tap(find.byKey(const Key('bike_type_mtb')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('riding_pos_aero')));
    await tester.tap(find.byKey(const Key('riding_pos_aero')));
    await tester.pumpAndSettle();
    expect(find.textContaining('0.31 m²'), findsOneWidget);

    // Dragging FTP slider updates the Rust engine FTP value.
    await tester.ensureVisible(find.byKey(const Key('settings_ftp_slider')));
    await tester.drag(
      find.byKey(const Key('settings_ftp_slider')),
      const Offset(80, 0),
    );
    await tester.pumpAndSettle();
    expect(engine.getStatus().ftpWatts, isNot(250.0));

    // Unsaved trainer dropdown & negative-grade edit survive DebugOverlay refreshes.
    final initialNegGrade = engine.getDebugInfo().connector.supportsNegativeGrade;
    await tester.ensureVisible(find.byKey(const Key('settings_neg_grade_switch')));
    await tester.tap(find.byKey(const Key('settings_neg_grade_switch')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('settings_trainer_dropdown')));
    await tester.tap(find.byKey(const Key('settings_trainer_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.textContaining('Tacx Vortex / Bushido / Genius (FE-C)').last,
    );
    await tester.pumpAndSettle();
    // Toggle DebugOverlay open and closed to force a fresh connectorInfo reference,
    // then trigger an unrelated profile update.
    await tester.tap(find.byKey(const Key('debug_overlay_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('debug_overlay_close')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bike_type_gravel')));
    await tester.tap(find.byKey(const Key('bike_type_gravel')));
    await tester.pumpAndSettle();
    final unsavedNegSwitch = tester.widget<SwitchListTile>(
      find.byKey(const Key('settings_neg_grade_switch')),
    );
    expect(unsavedNegSwitch.value, !initialNegGrade);
    final unsavedDropdown = tester.widget<DropdownButton<String>>(
      find.byKey(const Key('settings_trainer_dropdown')),
    );
    expect(unsavedDropdown.value, 'tacx-legacy-fec');

    // Connect selected Tacx Vortex profile and verify Rust connector state.
    await tester.ensureVisible(find.byKey(const Key('settings_connect_trainer_btn')));
    await tester.tap(find.byKey(const Key('settings_connect_trainer_btn')));
    await tester.pumpAndSettle();

    final afterConnect = engine.getDebugInfo().connector;
    expect(afterConnect.activeProtocol, 'TacxFec');
    expect(afterConnect.matchedProfileId, 'tacx-legacy-fec');

    // Apply and reset custom quirk overrides via Rust FFI.
    final connNegGrade = afterConnect.supportsNegativeGrade;
    await tester.ensureVisible(find.byKey(const Key('settings_neg_grade_switch')));
    await tester.tap(find.byKey(const Key('settings_neg_grade_switch')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('settings_apply_overrides_btn')));
    await tester.tap(find.byKey(const Key('settings_apply_overrides_btn')));
    await tester.pumpAndSettle();
    expect(
      engine.getDebugInfo().connector.supportsNegativeGrade,
      !connNegGrade,
    );

    await tester.ensureVisible(find.byKey(const Key('settings_reset_overrides_btn')));
    await tester.tap(find.byKey(const Key('settings_reset_overrides_btn')));
    await tester.pumpAndSettle();
    expect(
      engine.getDebugInfo().connector.supportsNegativeGrade,
      connNegGrade,
    );

    // Enabling External PM reveals PowerMatch; disabling PM resets PowerMatch to false.
    expect(find.byKey(const Key('sensor_powermatch_switch')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('sensor_pm_switch')));
    await tester.tap(find.byKey(const Key('sensor_pm_switch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sensor_powermatch_switch')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('sensor_powermatch_switch')));
    await tester.tap(find.byKey(const Key('sensor_powermatch_switch')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byKey(const Key('sensor_powermatch_switch'))).value,
      isTrue,
    );
    expect(
      engine.getDebugInfo().recentEvents.any((e) => e.contains('power match: ON')),
      isTrue,
    );
    await tester.ensureVisible(find.byKey(const Key('sensor_pm_switch')));
    await tester.tap(find.byKey(const Key('sensor_pm_switch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sensor_powermatch_switch')), findsNothing);
    expect(
      engine.getDebugInfo().recentEvents.any((e) => e.contains('power match: OFF')),
      isTrue,
    );
    await tester.tap(find.byKey(const Key('sensor_pm_switch')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byKey(const Key('sensor_powermatch_switch'))).value,
      isFalse,
    );

    expect(tester.takeException(), isNull);
  }

  testWidgets('Settings screen syncs rider, bike, trainer, and sensors on desktop (1280x800)', (
    tester,
  ) async {
    await verifySettingsScreen(tester, viewportSize: const Size(1280, 800));
  });

  testWidgets('Settings screen syncs rider, bike, trainer, and sensors on mobile (390x844)', (
    tester,
  ) async {
    await verifySettingsScreen(tester, viewportSize: const Size(390, 844));
  });

  Future<void> verifyLiveBleEndToEnd(
    WidgetTester tester, {
    required Size viewportSize,
    required Locale locale,
  }) async {
    final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    addTearDown(engine.dispose);
    final ble = FakeBleTransport(
      advertisedDevices: const [
        BleScanDevice(
          deviceId: 'trainer-1',
          name: 'Wahoo KICKR CORE',
          rssi: -52,
          serviceUuids: [BleUuids.ftmsService],
          roles: {BleDeviceRole.smartTrainer},
        ),
        BleScanDevice(
          deviceId: 'hr-1',
          name: 'Polar H10',
          rssi: -60,
          serviceUuids: [BleUuids.heartRateService],
          roles: {BleDeviceRole.heartRate},
        ),
      ],
      servicesByDevice: {
        'trainer-1': const [
          BleServiceInfo(
            uuid: BleUuids.ftmsService,
            characteristicUuids: [
              BleUuids.indoorBikeData,
              BleUuids.ftmsControlPoint,
              BleUuids.ftmsStatus,
            ],
          ),
        ],
        'hr-1': const [
          BleServiceInfo(
            uuid: BleUuids.heartRateService,
            characteristicUuids: [BleUuids.heartRateMeasurement],
          ),
        ],
      },
    );
    addTearDown(ble.dispose);

    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      UniTrainerApp(
        engine: engine,
        locale: locale,
        bleTransport: ble,
      ),
    );
    await tester.pumpAndSettle();

    final isCs = locale.languageCode == 'cs';
    await tester.tap(find.text(isCs ? 'Nastavení' : 'Settings'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('settings_ble_scan_btn')));
    await tester.tap(find.byKey(const Key('settings_ble_scan_btn')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('ble_connect_trainer-1')));
    await tester.tap(find.byKey(const Key('ble_connect_trainer-1')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('ble_connect_hr-1')));
    await tester.tap(find.byKey(const Key('ble_connect_hr-1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Polar H10'), findsWidgets);
    expect(find.text(isCs ? 'Živé BLE' : 'Live BLE'), findsWidgets);

    // Emit live FTMS Indoor Bike Data (230 W, 90 rpm, 28 km/h) and HRS (152 bpm).
    ble.emitNotification('trainer-1', BleUuids.indoorBikeData, [
      0x44, 0x00,
      0xF0, 0x0A,
      0xB4, 0x00,
      0xE6, 0x00,
    ]);
    ble.emitNotification('hr-1', BleUuids.heartRateMeasurement, [0x00, 152]);
    await tester.pumpAndSettle();

    await tester.tap(find.text(isCs ? 'Jízda' : 'Ride'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ride_mode_chip')), findsOneWidget);
    expect(find.text(isCs ? 'ŽIVÉ BLE' : 'LIVE BLE'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ride_step_btn')));
    await tester.pumpAndSettle();

    expect(find.text('230'), findsOneWidget);
    expect(find.text('152'), findsOneWidget);

    // Disconnect both live peripherals and verify Ride HUD reverts to SIM.
    await tester.tap(find.text(isCs ? 'Nastavení' : 'Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ble_disconnect_trainer-1')));
    await tester.tap(find.byKey(const Key('ble_disconnect_trainer-1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ble_disconnect_hr-1')));
    await tester.tap(find.byKey(const Key('ble_disconnect_hr-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.text(isCs ? 'Jízda' : 'Ride'));
    await tester.pumpAndSettle();
    expect(find.text('SIM'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  testWidgets('Live BLE scan, connect, and Ride HUD work on desktop (1280x800, EN)', (
    tester,
  ) async {
    await verifyLiveBleEndToEnd(
      tester,
      viewportSize: const Size(1280, 800),
      locale: const Locale('en'),
    );
  });

  testWidgets('Live BLE scan, connect, and Ride HUD work on mobile (390x844, CS)', (
    tester,
  ) async {
    await verifyLiveBleEndToEnd(
      tester,
      viewportSize: const Size(390, 844),
      locale: const Locale('cs'),
    );
  });

  testWidgets('RoutesScreen preset re-conditions route loaded from RideScreen', (
    tester,
  ) async {
    final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    addTearDown(engine.dispose);

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      UniTrainerApp(
        engine: engine,
        locale: const Locale('en'),
        bleTransport: _createFakeBle(tester),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Load Sample'));
    await tester.tap(find.text('Load Sample'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Routes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Natural Preset'), findsOneWidget);

    await tester.ensureVisible(find.text('Crisp'));
    await tester.tap(find.text('Crisp'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Crisp Preset'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  Future<void> verifyPersistenceAndFileExport(
    WidgetTester tester, {
    required Size viewportSize,
  }) async {
    final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    addTearDown(engine.dispose);
    final store = MemorySettingsStore(
      const PersistedAppSettings(
        riderProfile: RiderProfileModel(
          riderMassKg: 82.5,
          bikeMassKg: 9.5,
          ftpWatts: 280.0,
        ),
        bikeType: BikeTypePreset.gravel,
        localeCode: 'cs',
        powerMatchEnabled: true,
      ),
    );
    final exporter = _FakeRideFileExporter();

    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      UniTrainerApp(
        engine: engine,
        bleTransport: _createFakeBle(tester),
        settingsStore: store,
        rideFileExporter: exporter,
      ),
    );
    await tester.pumpAndSettle();

    // Restored Czech locale, gravel bike + rider mass (82.5 + 9.5 = 92.0 kg), and PowerMatch.
    expect(find.text('CS'), findsOneWidget);
    expect(
      engine.getDebugInfo().recentEvents.any((e) => e.contains('power match: ON')),
      isTrue,
    );
    await tester.tap(find.text('Nastavení'));
    await tester.pumpAndSettle();
    expect(find.textContaining('92.0 kg'), findsOneWidget);

    // Switch locale CS -> EN and verify debounced settings save-back runs.
    await tester.tap(find.byKey(const Key('language_selector_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lang_option_en')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 350));
    expect(store.saveCount, greaterThanOrEqualTo(1));
    expect(store.current?.localeCode, 'en');

    // Seed telemetry on Sync tab (now in EN), verify empty-session message first,
    // then Save .FIT, Share .GPX, dismissed share, and export error handling.
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_fit_btn')));
    await tester.tap(find.byKey(const Key('save_fit_btn')));
    await tester.pumpAndSettle();
    expect(exporter.savedFitCount, 0);
    expect(find.textContaining('No samples recorded yet'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('seed_samples_btn')));
    await tester.tap(find.byKey(const Key('seed_samples_btn')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('save_fit_btn')));
    await tester.tap(find.byKey(const Key('save_fit_btn')));
    await tester.pumpAndSettle();
    expect(exporter.savedFitCount, 1);
    expect(find.textContaining('mock.fit'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('share_gpx_btn')));
    await tester.tap(find.byKey(const Key('share_gpx_btn')));
    await tester.pumpAndSettle();
    expect(exporter.savedGpxCount, 1);
    expect(exporter.sharedFiles, ['mock.gpx']);

    exporter.shareReturns = false;
    await tester.ensureVisible(find.byKey(const Key('share_fit_btn')));
    await tester.tap(find.byKey(const Key('share_fit_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Share canceled for mock.fit'), findsOneWidget);

    exporter.throwOnSave = true;
    await tester.ensureVisible(find.byKey(const Key('save_gpx_btn')));
    await tester.tap(find.byKey(const Key('save_gpx_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('File export failed:'), findsOneWidget);

    expect(tester.takeException(), isNull);
  }

  testWidgets('Restores persisted settings and saves/shares ride files on desktop (1280x800)', (
    tester,
  ) async {
    await verifyPersistenceAndFileExport(
      tester,
      viewportSize: const Size(1280, 800),
    );
  });

  testWidgets('Restores persisted settings and saves/shares ride files on mobile (390x844)', (
    tester,
  ) async {
    await verifyPersistenceAndFileExport(
      tester,
      viewportSize: const Size(390, 844),
    );
  });
}

class _FakeRideFileExporter implements RideFileExporter {
  int savedFitCount = 0;
  int savedGpxCount = 0;
  bool shareReturns = true;
  bool throwOnSave = false;
  final List<String> sharedFiles = [];

  @override
  Future<ExportedRideFile> saveFit({
    required String sessionName,
    required Uint8List bytes,
  }) async {
    if (throwOnSave) throw StateError('disk full');
    savedFitCount++;
    return ExportedRideFile(
      filePath: '/tmp/mock.fit',
      fileName: 'mock.fit',
      byteLength: bytes.length,
    );
  }

  @override
  Future<ExportedRideFile> saveGpx({
    required String sessionName,
    required String gpxXml,
  }) async {
    if (throwOnSave) throw StateError('disk full');
    savedGpxCount++;
    return ExportedRideFile(
      filePath: '/tmp/mock.gpx',
      fileName: 'mock.gpx',
      byteLength: gpxXml.length,
    );
  }

  @override
  Future<bool> shareFile(
    ExportedRideFile file, {
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    sharedFiles.add(file.fileName);
    return shareReturns;
  }
}
