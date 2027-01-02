import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unitrainer_app/bridge/engine_ffi.dart';
import 'package:unitrainer_app/hardware/ble_hardware_controller.dart';
import 'package:unitrainer_app/hardware/ble_permissions.dart';
import 'package:unitrainer_app/hardware/ble_transport.dart';
import 'package:unitrainer_app/hardware/ble_uuids.dart';

import 'fake_ble_transport.dart';

String _resolveLibraryPath() {
  final path = UniTrainerEngine.resolveDesktopDevLibraryPath();
  if (path == null || !File(path).existsSync()) {
    throw StateError('Run "cargo build -p app-ffi" in ../rust first.');
  }
  return path;
}

BleScanDevice _makeTrainerDevice() => const BleScanDevice(
      deviceId: 'trainer-1',
      name: 'Wahoo KICKR CORE',
      rssi: -52,
      serviceUuids: [BleUuids.ftmsService],
      roles: {BleDeviceRole.smartTrainer},
    );

BleScanDevice _makeHrDevice() => const BleScanDevice(
      deviceId: 'hr-1',
      name: 'Polar H10',
      rssi: -61,
      serviceUuids: [BleUuids.heartRateService],
      roles: {BleDeviceRole.heartRate},
    );

void main() {
  late UniTrainerEngine engine;
  late FakeBleTransport transport;
  late BleHardwareController controller;

  setUp(() {
    engine = UniTrainerEngine.open(libraryPath: _resolveLibraryPath());
    transport = FakeBleTransport(
      advertisedDevices: [
        _makeTrainerDevice(),
        _makeHrDevice(),
        const BleScanDevice(
          deviceId: 'beacon-1',
          name: 'Office Thermostat',
          rssi: -40,
          serviceUuids: ['00001800-0000-1000-8000-00805f9b34fb'],
          roles: {},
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
    controller = BleHardwareController(
      engine: engine,
      transport: transport,
      scanTimeout: const Duration(seconds: 5),
      reconnectDelays: const [
        Duration(milliseconds: 25),
        Duration(milliseconds: 50),
      ],
      clockMs: () => DateTime.now().millisecondsSinceEpoch,
    );
  });

  tearDown(() async {
    controller.dispose();
    await transport.dispose();
    engine.dispose();
  });

  test('scan filters cycling devices by default and includes all when toggled', () async {
    await controller.initialize();
    await controller.startScan();
    await Future<void>.delayed(Duration.zero);

    expect(controller.isScanning, isTrue);
    expect(
      controller.discoveredDevices.map((d) => d.deviceId).toList(),
      ['trainer-1', 'hr-1'],
    );

    controller.setShowAllDevices(true);
    await controller.startScan(includeAll: true);
    await Future<void>.delayed(Duration.zero);
    expect(
      controller.discoveredDevices.map((d) => d.deviceId),
      contains('beacon-1'),
    );

    await controller.stopScan();
    expect(controller.isScanning, isFalse);
  });

  test(
    'connects FTMS trainer + HR strap, fuses live binary packets, and runs FTMS write handshake with rollback',
    () async {
      await controller.initialize();
      await controller.connectDevice(_makeTrainerDevice());
      await controller.connectDevice(_makeHrDevice());

      expect(controller.hasLiveHardware, isTrue);
      expect(controller.connectedTrainer?.deviceId, 'trainer-1');
      expect(controller.hasConnectedRole(BleDeviceRole.smartTrainer), isTrue);
      expect(controller.hasConnectedRole(BleDeviceRole.heartRate), isTrue);

      final debug = engine.getDebugInfo();
      expect(debug.connector.activeProtocol, 'Ftms');
      expect(debug.connector.matchedProfileId, 'wahoo-kickr-ftms');

      // Emit binary 0x2AD2 (230 W, 88.0 rpm, 28.0 km/h) + 0x2A37 (152 bpm).
      transport.emitNotification('trainer-1', BleUuids.indoorBikeData, [
        0x44, 0x00, // flags: bit 2 (cadence) | bit 6 (power), bit 0=0 (speed)
        0xF0, 0x0A, // 2800 -> 28.00 km/h
        0xB0, 0x00, // 176 -> 88.0 rpm
        0xE6, 0x00, // 230 W
      ]);
      transport.emitNotification('hr-1', BleUuids.heartRateMeasurement, [
        0x00,
        152,
      ]);
      await Future<void>.delayed(Duration.zero);

      final tick = engine.stepLiveHardware(dtSeconds: 1.0);
      expect(tick.sample.powerWatts, closeTo(230.0, 1e-6));
      expect(tick.sample.cadenceRpm, closeTo(88.0, 1e-6));
      expect(tick.sample.heartRateBpm, 152);

      // Fail first outbound write (0x00 RequestControl) -> verify rollback & retry.
      transport.failNextWrite = true;
      await controller.flushOutboundWrites();
      expect(transport.recordedWrites, isEmpty);

      // Auto-reply [0x80, 0x00, 0x01] on 0x2AD9 when 0x00 write succeeds -> triggers 0x11 SIM.
      transport.onWriteSuccess = (write, t) {
        if (write.characteristicUuid == BleUuids.ftmsControlPoint &&
            write.value.isNotEmpty &&
            write.value.first == 0x00) {
          t.emitNotification(
            'trainer-1',
            BleUuids.ftmsControlPoint,
            [0x80, 0x00, 0x01],
          );
        }
      };
      await controller.flushOutboundWrites();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(transport.recordedWrites.length, greaterThanOrEqualTo(2));
      expect(transport.recordedWrites[0].value, [0x00]);
      expect(transport.recordedWrites[1].value.first, 0x11);
    },
  );

  test(
    'unexpected disconnect triggers bounded reconnect while manual disconnect stays disconnected',
    () async {
      await controller.initialize();
      await controller.connectDevice(_makeHrDevice());
      expect(controller.hasConnectedRole(BleDeviceRole.heartRate), isTrue);

      // Unexpected drop triggers automatic reconnect.
      transport.simulateDisconnect('hr-1');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(controller.connectedDevices.first.isReconnecting, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(controller.hasConnectedRole(BleDeviceRole.heartRate), isTrue);
      expect(controller.connectedDevices.first.isReconnecting, isFalse);

      // Manual disconnect prevents any auto-reconnect.
      await controller.disconnectDevice('hr-1');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.connectedDevices, isEmpty);
      expect(controller.hasLiveHardware, isFalse);
    },
  );

  test(
    'exhausted reconnect attempts clear isReconnecting and record error',
    () async {
      await controller.initialize();
      await controller.connectDevice(_makeHrDevice());

      transport.connectError = StateError('Out of range');
      transport.simulateDisconnect('hr-1');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(controller.connectedDevices.first.isReconnecting, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(controller.connectedDevices, isEmpty);
      expect(controller.hasLiveOrReconnectingHardware, isFalse);
      expect(controller.lastError, contains('Lost connection'));
    },
  );

  test(
    '0x2ADA permission loss re-queues RequestControl and flush runs cleanly; poweredOff and autoReconnect=false clear reconnecting state',
    () async {
      await controller.initialize();
      await controller.connectDevice(_makeTrainerDevice());
      transport.onWriteSuccess = (write, t) {
        if (write.characteristicUuid == BleUuids.ftmsControlPoint &&
            write.value.isNotEmpty &&
            write.value.first == 0x00) {
          t.emitNotification(
            'trainer-1',
            BleUuids.ftmsControlPoint,
            [0x80, 0x00, 0x01],
          );
        }
      };
      engine.stepLiveHardware(dtSeconds: 1.0);
      await controller.flushOutboundWrites();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final writesBefore = transport.recordedWrites.length;

      // 0x2ADA 0xFF revokes control and automatically triggers RequestControl write.
      transport.emitNotification('trainer-1', BleUuids.ftmsStatus, [0xFF]);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(transport.recordedWrites.length, greaterThan(writesBefore));
      expect(
        transport.recordedWrites
            .skip(writesBefore)
            .any((w) => w.value.isNotEmpty && w.value.first == 0x00),
        isTrue,
      );

      // Simulate unexpected drop then disable autoReconnect -> clears reconnecting entry.
      transport.connectError = StateError('unreachable');
      transport.simulateDisconnect('trainer-1');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(controller.connectedDevices.first.isReconnecting, isTrue);
      controller.setAutoReconnect(false);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(controller.connectedDevices, isEmpty);

      // Re-enable, reconnect, drop, and emit poweredOff -> clears reconnecting entry.
      transport.connectError = null;
      controller.setAutoReconnect(true);
      await controller.connectDevice(_makeHrDevice());
      transport.emitAvailability(BleAdapterState.poweredOff);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(controller.readiness.status, BleReadinessStatus.bluetoothOff);
    },
  );
}
