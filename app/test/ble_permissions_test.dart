import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitrainer_app/bridge/engine_ffi.dart';
import 'package:unitrainer_app/hardware/ble_permissions.dart';
import 'package:unitrainer_app/hardware/ble_transport.dart';
import 'package:unitrainer_app/main.dart';

import 'fake_ble_transport.dart';

class _SilentGrantTransport extends FakeBleTransport {
  _SilentGrantTransport()
      : super(
          availabilityState: BleAdapterState.poweredOn,
          permissionsGranted: false,
        );

  int requestCalls = 0;

  @override
  Future<void> requestPermissions() async {
    requestCalls += 1;
    // Deliberately return without granting permission to test post-prompt re-check.
  }
}

class _ThrowingTransport extends FakeBleTransport {
  Object? error;

  @override
  Future<BleAdapterState> getAvailabilityState() async {
    if (error != null) throw error!;
    return super.getAvailabilityState();
  }
}

void main() {
  test('BlePermissionsCoordinator checks read-only status without prompting', () async {
    final transport = FakeBleTransport(
      availabilityState: BleAdapterState.poweredOn,
      permissionsGranted: false,
      requestPermissionsResult: true,
    );
    addTearDown(transport.dispose);
    final coordinator = BlePermissionsCoordinator(transport);

    expect(
      (await coordinator.checkStatus()).status,
      BleReadinessStatus.permissionDenied,
    );
    expect(transport.permissionsGranted, isFalse);

    transport.permissionsGranted = true;
    expect((await coordinator.checkStatus()).isReady, isTrue);

    transport.availabilityState = BleAdapterState.poweredOff;
    expect(
      (await coordinator.checkStatus()).status,
      BleReadinessStatus.bluetoothOff,
    );

    transport.availabilityState = BleAdapterState.unavailable;
    expect(
      (await coordinator.checkStatus()).status,
      BleReadinessStatus.unsupported,
    );

    transport.availabilityState = BleAdapterState.unauthorized;
    expect(
      (await coordinator.checkStatus()).status,
      BleReadinessStatus.unauthorized,
    );

    transport.availabilityState = BleAdapterState.unknown;
    expect((await coordinator.checkStatus()).status, BleReadinessStatus.error);
  });

  test('BlePermissionsCoordinator.ensureReady verifies adapter, post-prompt grant, and errors', () async {
    final silent = _SilentGrantTransport();
    addTearDown(silent.dispose);
    final silentCoord = BlePermissionsCoordinator(silent);
    expect(
      (await silentCoord.ensureReady()).status,
      BleReadinessStatus.permissionDenied,
    );
    expect(silent.requestCalls, 1);

    final transport = FakeBleTransport(
      availabilityState: BleAdapterState.unsupported,
      permissionsGranted: false,
      requestPermissionsResult: false,
    );
    addTearDown(transport.dispose);
    final coordinator = BlePermissionsCoordinator(transport);
    // Unsupported adapter short-circuits before prompting permissions.
    expect(
      (await coordinator.ensureReady()).status,
      BleReadinessStatus.unsupported,
    );

    transport.availabilityState = BleAdapterState.poweredOn;
    transport.requestPermissionsResult = true;
    expect((await coordinator.ensureReady()).isReady, isTrue);

    transport.availabilityState = BleAdapterState.poweredOff;
    expect(
      (await coordinator.ensureReady()).status,
      BleReadinessStatus.bluetoothOff,
    );

    final throwing = _ThrowingTransport();
    addTearDown(throwing.dispose);
    final throwCoord = BlePermissionsCoordinator(throwing);
    throwing.error = MissingPluginException('universal_ble');
    expect(
      (await throwCoord.checkStatus()).status,
      BleReadinessStatus.unsupported,
    );
    expect(
      (await throwCoord.ensureReady()).status,
      BleReadinessStatus.unsupported,
    );
    throwing.error = UnsupportedError('no ble');
    expect(
      (await throwCoord.ensureReady()).status,
      BleReadinessStatus.unsupported,
    );
    throwing.error = StateError('boom');
    expect((await throwCoord.ensureReady()).status, BleReadinessStatus.error);
  });

  test('RideWakelock serializes calls, retries PlatformException, and disables on unsupported', () async {
    final calls = <bool>[];
    var failOnce = true;
    final wakelock = RideWakelock(
      onToggle: (enable) async {
        calls.add(enable);
        if (failOnce) {
          failOnce = false;
          throw PlatformException(code: 'transient');
        }
      },
    );

    await wakelock.setEnabled(false);
    expect(calls, isEmpty);

    // First true fails transiently -> _enabled remains false so retry succeeds.
    await wakelock.setEnabled(true);
    expect(wakelock.isEnabled, isFalse);

    await Future.wait([
      wakelock.setEnabled(true),
      wakelock.setEnabled(true),
      wakelock.setEnabled(false),
    ]);
    expect(calls, [true, true, false]);
    expect(wakelock.isEnabled, isFalse);

    var unsupportedCalls = 0;
    final unsupported = RideWakelock(
      onToggle: (_) async {
        unsupportedCalls += 1;
        throw MissingPluginException('wakelock_plus');
      },
    );
    await unsupported.setEnabled(true);
    await unsupported.setEnabled(true);
    expect(unsupported.isEnabled, isFalse);
    expect(unsupportedCalls, 1);
  });

  testWidgets('UniTrainerApp toggles RideWakelock across start, pause, resume, reset, and dispose', (
    tester,
  ) async {
    final libPath = UniTrainerEngine.resolveDesktopDevLibraryPath();
    if (libPath == null) {
      throw StateError('Run "cargo build -p app-ffi" in ../rust first.');
    }
    final engine = UniTrainerEngine.open(libraryPath: libPath);
    addTearDown(engine.dispose);

    final calls = <bool>[];
    final wakelock = RideWakelock(
      onToggle: (enable) async => calls.add(enable),
    );

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final transport = FakeBleTransport();
    addTearDown(transport.dispose);

    await tester.pumpWidget(
      UniTrainerApp(
        engine: engine,
        wakelock: wakelock,
        bleTransport: transport,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ride_play_pause_btn')));
    await tester.pump();
    expect(wakelock.isEnabled, isTrue);

    await tester.tap(find.byKey(const Key('ride_play_pause_btn')));
    await tester.pump();
    expect(wakelock.isEnabled, isFalse);

    await tester.tap(find.byKey(const Key('ride_play_pause_btn')));
    await tester.pump();
    expect(wakelock.isEnabled, isTrue);

    await tester.tap(find.byKey(const Key('ride_stop_btn')));
    await tester.pump();
    expect(wakelock.isEnabled, isFalse);

    // Start again and dispose widget tree to verify dispose releases wakelock.
    await tester.tap(find.byKey(const Key('ride_play_pause_btn')));
    await tester.pump();
    expect(wakelock.isEnabled, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(wakelock.isEnabled, isFalse);
    expect(calls, [true, false, true, false, true, false]);
  });
}
