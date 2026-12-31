import 'package:unitrainer_app/bridge/engine_ffi.dart';
import 'package:unitrainer_app/features/workouts/workout_builder_screen.dart';
import 'package:unitrainer_app/l10n/l10n.dart';
import 'package:unitrainer_app/main.dart';
import 'package:unitrainer_app/models/ride_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String _resolveLibraryPath() {
  final path = UniTrainerEngine.resolveDesktopDevLibraryPath();
  if (path == null) {
    throw StateError('Run "cargo build -p app-ffi" in ../rust first.');
  }
  return path;
}

Future<void> _pumpAppAcrossAllTabs(
  WidgetTester tester, {
  required Size viewportSize,
  required bool useRail,
}) async {
  final engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
  addTearDown(engine.dispose);

  tester.view.physicalSize = viewportSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(UniTrainerApp(engine: engine));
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
  expect(find.textContaining('<power>: true'), findsOneWidget);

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

    await tester.pumpWidget(UniTrainerApp(engine: engine));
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
      UniTrainerApp(engine: engine, locale: const Locale('en')),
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

    await tester.tap(find.text('Synchronizace'));
    await tester.pumpAndSettle();
    expect(find.text('Export a cloudová synchronizace'), findsOneWidget);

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
}
