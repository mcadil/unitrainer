import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:unitrainer_app/hardware/ble_transport.dart';
import 'package:unitrainer_app/hardware/ble_uuids.dart';

import 'fake_ble_transport.dart';

class _StubUniversalBlePlatform extends UniversalBlePlatform {
  AvailabilityState nextState = AvailabilityState.resetting;
  Object? availabilityError;
  Object? permissionsError;
  bool nextHasPermissions = true;
  BleOutputProperty? lastOutputProperty;
  String? lastServiceId;
  String? lastCharId;

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async {
    if (availabilityError != null) throw availabilityError!;
    return nextState;
  }

  @override
  Future<bool> hasPermissions({bool withAndroidFineLocation = false}) async {
    if (permissionsError != null) throw permissionsError!;
    return nextHasPermissions;
  }

  @override
  Future<void> writeValue(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
    BleOutputProperty bleOutputProperty,
  ) async {
    lastServiceId = service;
    lastCharId = characteristic;
    lastOutputProperty = bleOutputProperty;
  }

  @override
  bool get hasAddressDeviceIds => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('normalizeBleUuid expands 16-bit, 32-bit, 0x-prefixed, and mixed-case UUIDs', () {
    expect(normalizeBleUuid('1826'), BleUuids.ftmsService);
    expect(normalizeBleUuid('0x180D'), BleUuids.heartRateService);
    expect(normalizeBleUuid('0X1818'), BleUuids.cyclingPowerService);
    expect(normalizeBleUuid('00001826'), BleUuids.ftmsService);
    expect(normalizeBleUuid('  2AD2  '), BleUuids.indoorBikeData);
    expect(
      normalizeBleUuid('6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E'),
      BleUuids.tacxFecService,
    );
  });

  test('classifyBleDeviceRoles detects trainers, HR, PM, CSC, and CORE', () {
    expect(
      classifyBleDeviceRoles(
        name: 'Wahoo KICKR CORE',
        serviceUuids: ['1826'],
      ),
      {BleDeviceRole.smartTrainer},
    );
    expect(
      classifyBleDeviceRoles(
        name: 'Tacx Vortex',
        serviceUuids: [BleUuids.tacxFecService],
      ),
      {BleDeviceRole.smartTrainer},
    );
    expect(
      classifyBleDeviceRoles(
        name: 'Legacy KICKR',
        serviceUuids: const [],
        characteristicUuids: [BleUuids.wahooLegacyControl],
      ),
      {BleDeviceRole.smartTrainer},
    );
    expect(
      classifyBleDeviceRoles(
        name: 'Polar H10',
        serviceUuids: ['0x180D'],
      ),
      {BleDeviceRole.heartRate},
    );
    expect(
      classifyBleDeviceRoles(
        name: 'Assioma Duo',
        serviceUuids: ['1818', '1816'],
      ),
      {BleDeviceRole.powerMeter, BleDeviceRole.cadenceSpeed},
    );
    expect(
      classifyBleDeviceRoles(
        name: 'CORE Body Temp',
        serviceUuids: const [],
      ),
      {BleDeviceRole.coreTemp},
    );
    expect(
      classifyBleDeviceRoles(
        name: 'Random Headphones',
        serviceUuids: ['180A'],
      ),
      isEmpty,
    );
  });

  test('BleScanDevice.fromUniversalBle handles null/whitespace names and roles', () {
    final dev = BleScanDevice.fromUniversalBle(
      BleDevice(
        deviceId: 'aa:bb:cc:11:22:33',
        name: '   ',
        rssi: -61,
        services: ['1826'],
      ),
    );
    expect(dev.name, 'aa:bb:cc:11:22:33');
    expect(dev.isSystemDevice, isFalse);
    expect(dev.roles, {BleDeviceRole.smartTrainer});
  });

  test('UniversalBleTransport maps states, error fallbacks, and write flags', () async {
    final stub = _StubUniversalBlePlatform();
    UniversalBle.setInstance(stub);
    const transport = UniversalBleTransport();

    expect(await transport.getAvailabilityState(), BleAdapterState.unavailable);

    stub.availabilityError = UniversalBleException(
      code: UniversalBleErrorCode.channelError,
      message: 'missing plugin',
      details: MissingPluginException('universal_ble'),
    );
    expect(await transport.getAvailabilityState(), BleAdapterState.unsupported);

    stub.availabilityError = UniversalBleException(
      code: UniversalBleErrorCode.bluetoothUnauthorized,
      message: 'denied',
    );
    expect(await transport.getAvailabilityState(), BleAdapterState.unauthorized);

    stub.permissionsError = UniversalBleException(
      code: UniversalBleErrorCode.notSupported,
      message: 'unsupported',
    );
    expect(await transport.hasPermissions(), isFalse);

    await transport.writeCharacteristic(
      'dev-1',
      '1826',
      '2AD9',
      Uint8List.fromList([0x00]),
      withResponse: false,
    );
    expect(stub.lastServiceId, BleUuids.ftmsService);
    expect(stub.lastCharId, BleUuids.ftmsControlPoint);
    expect(stub.lastOutputProperty, BleOutputProperty.withoutResponse);
  });

  test('FakeBleTransport supports scan filtering, failures, disconnect, and read/write', () async {
    final trainer = BleScanDevice(
      deviceId: 'AA:BB:CC:00:00:01',
      name: 'KICKR',
      rssi: -55,
      serviceUuids: const [BleUuids.ftmsService],
      roles: const {BleDeviceRole.smartTrainer},
    );
    final other = BleScanDevice(
      deviceId: 'AA:BB:CC:00:00:02',
      name: 'Watch',
      rssi: -70,
      serviceUuids: const ['0000180a-0000-1000-8000-00805f9b34fb'],
    );
    final transport = FakeBleTransport(
      advertisedDevices: [trainer, other],
      systemDevices: [trainer],
      servicesByDevice: {
        'Aa:Bb:Cc:00:00:01': const [
          BleServiceInfo(
            uuid: BleUuids.ftmsService,
            characteristicUuids: [BleUuids.ftmsControlPoint],
          ),
        ],
      },
    );
    addTearDown(transport.dispose);

    final found = <BleScanDevice>[];
    final sub = transport.scanStream.listen(found.add);
    addTearDown(sub.cancel);

    await transport.startScan(withServices: ['1826']);
    await Future<void>.delayed(Duration.zero);
    expect(found.map((d) => d.deviceId), [trainer.deviceId]);
    expect(transport.isScanning, isTrue);

    expect(
      (await transport.getSystemDevices(withServices: ['1826']))
          .map((d) => d.deviceId),
      [trainer.deviceId],
    );

    await transport.stopScan();
    expect(transport.isScanning, isFalse);

    await transport.connect(trainer.deviceId);
    final services = await transport.discoverServices(trainer.deviceId.toLowerCase());
    expect(services.single.uuid, BleUuids.ftmsService);

    transport.setReadableValue(trainer.deviceId, BleUuids.ftmsFeature, [1, 2]);
    expect(
      await transport.readCharacteristic(
        trainer.deviceId,
        BleUuids.ftmsService,
        BleUuids.ftmsFeature,
      ),
      [1, 2],
    );

    await transport.subscribeNotifications(
      trainer.deviceId,
      BleUuids.ftmsService,
      BleUuids.indoorBikeData,
    );
    final received = <Uint8List>[];
    final nsub = transport
        .characteristicValueStream(trainer.deviceId, BleUuids.indoorBikeData)
        .listen(received.add);
    addTearDown(nsub.cancel);

    transport.emitNotification(trainer.deviceId, BleUuids.indoorBikeData, [1, 2, 3]);
    await Future<void>.delayed(Duration.zero);
    expect(received.single, [1, 2, 3]);

    transport.failNextWrite = true;
    await expectLater(
      transport.writeCharacteristic(
        trainer.deviceId,
        BleUuids.ftmsService,
        BleUuids.ftmsControlPoint,
        Uint8List.fromList([0x00]),
      ),
      throwsStateError,
    );

    await transport.writeCharacteristic(
      trainer.deviceId,
      BleUuids.ftmsService,
      BleUuids.ftmsControlPoint,
      Uint8List.fromList([0x00]),
      withResponse: false,
    );
    expect(transport.recordedWrites.single.withResponse, isFalse);

    final connEvents = <bool>[];
    final csub = transport.connectionStream(trainer.deviceId).listen(connEvents.add);
    addTearDown(csub.cancel);
    transport.simulateDisconnect(trainer.deviceId);
    await Future<void>.delayed(Duration.zero);
    expect(connEvents, [false]);
    expect(transport.subscribedKeys, isEmpty);

    transport.requestPermissionsResult = false;
    await expectLater(transport.requestPermissions(), throwsStateError);
  });
}
