import 'dart:async';

import 'package:flutter/services.dart';
import 'package:universal_ble/universal_ble.dart';

import 'ble_uuids.dart';

/// Platform-agnostic Bluetooth adapter availability state.
enum BleAdapterState {
  unknown,
  unavailable,
  unsupported,
  unauthorized,
  poweredOff,
  poweredOn,
}

/// Normalized BLE scan result or system-connected peripheral summary.
class BleScanDevice {
  const BleScanDevice({
    required this.deviceId,
    required this.name,
    this.rssi,
    this.serviceUuids = const [],
    this.isSystemDevice = false,
    this.roles = const {},
  });

  final String deviceId;
  final String name;
  final int? rssi;
  final List<String> serviceUuids;
  final bool isSystemDevice;
  final Set<BleDeviceRole> roles;

  bool get isCyclingDevice => roles.isNotEmpty;

  factory BleScanDevice.fromUniversalBle(BleDevice device) {
    final normalizedServices =
        device.services.map(normalizeBleUuid).toList(growable: false);
    final displayName = (device.name != null && device.name!.trim().isNotEmpty)
        ? device.name!.trim()
        : device.deviceId;
    return BleScanDevice(
      deviceId: device.deviceId,
      name: displayName,
      rssi: device.rssi,
      serviceUuids: normalizedServices,
      isSystemDevice: device.isSystemDevice ?? false,
      roles: classifyBleDeviceRoles(
        name: displayName,
        serviceUuids: normalizedServices,
      ),
    );
  }
}

/// Discovered GATT service with its normalized characteristic UUIDs.
class BleServiceInfo {
  const BleServiceInfo({
    required this.uuid,
    required this.characteristicUuids,
  });

  final String uuid;
  final List<String> characteristicUuids;
}

/// Abstract BLE GATT transport implemented by [UniversalBleTransport] in
/// production and by `FakeBleTransport` in headless unit/widget tests.
abstract class BleHardwareTransport {
  Stream<BleAdapterState> get availabilityStream;
  Future<BleAdapterState> getAvailabilityState();
  Future<bool> hasPermissions();
  Future<void> requestPermissions();

  Stream<BleScanDevice> get scanStream;
  Future<void> startScan({List<String> withServices = const []});
  Future<void> stopScan();
  Future<List<BleScanDevice>> getSystemDevices({
    List<String> withServices = const [],
  });

  Stream<bool> connectionStream(String deviceId);
  Future<void> connect(String deviceId, {bool autoConnect = false});
  Future<void> disconnect(String deviceId);
  Future<List<BleServiceInfo>> discoverServices(String deviceId);

  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicUuid, {
    String? serviceUuid,
  });
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );
  Future<void> subscribeIndications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );
  Future<void> unsubscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    bool withResponse = true,
  });
  Future<Uint8List> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );
}

BleAdapterState _mapAvailabilityState(AvailabilityState state) {
  switch (state) {
    case AvailabilityState.poweredOn:
      return BleAdapterState.poweredOn;
    case AvailabilityState.poweredOff:
      return BleAdapterState.poweredOff;
    case AvailabilityState.unauthorized:
      return BleAdapterState.unauthorized;
    case AvailabilityState.unsupported:
      return BleAdapterState.unsupported;
    case AvailabilityState.resetting:
      return BleAdapterState.unavailable;
    case AvailabilityState.unknown:
      return BleAdapterState.unknown;
  }
}

bool _isPlatformUnavailableError(UniversalBleException error) {
  if (error.details is MissingPluginException ||
      error.details is UnsupportedError) {
    return true;
  }
  switch (error.code) {
    case UniversalBleErrorCode.notSupported:
    case UniversalBleErrorCode.notImplemented:
    case UniversalBleErrorCode.channelError:
    case UniversalBleErrorCode.bluetoothNotAvailable:
      return true;
    default:
      return false;
  }
}

/// Production [BleHardwareTransport] backed by `universal_ble`.
class UniversalBleTransport implements BleHardwareTransport {
  const UniversalBleTransport();

  @override
  Stream<BleAdapterState> get availabilityStream =>
      UniversalBle.availabilityStream.map(_mapAvailabilityState);

  @override
  Future<BleAdapterState> getAvailabilityState() async {
    try {
      final state = await UniversalBle.getBluetoothAvailabilityState();
      return _mapAvailabilityState(state);
    } on UniversalBleException catch (err) {
      if (_isPlatformUnavailableError(err)) {
        return BleAdapterState.unsupported;
      }
      if (err.code == UniversalBleErrorCode.bluetoothUnauthorized ||
          err.code == UniversalBleErrorCode.bluetoothNotAllowed) {
        return BleAdapterState.unauthorized;
      }
      rethrow;
    } on MissingPluginException {
      return BleAdapterState.unsupported;
    } on UnsupportedError {
      return BleAdapterState.unsupported;
    }
  }

  @override
  Future<bool> hasPermissions() async {
    try {
      return await UniversalBle.hasPermissions();
    } on UniversalBleException catch (err) {
      if (_isPlatformUnavailableError(err)) {
        return false;
      }
      rethrow;
    } on MissingPluginException {
      return false;
    } on UnsupportedError {
      return false;
    }
  }

  @override
  Future<void> requestPermissions() {
    return UniversalBle.requestPermissions();
  }

  @override
  Stream<BleScanDevice> get scanStream =>
      UniversalBle.scanStream.map(BleScanDevice.fromUniversalBle);

  @override
  Future<void> startScan({List<String> withServices = const []}) {
    final normalized = withServices.map(normalizeBleUuid).toList();
    return UniversalBle.startScan(
      scanFilter:
          normalized.isEmpty ? null : ScanFilter(withServices: normalized),
      skipDuplicates: false,
    );
  }

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  @override
  Future<List<BleScanDevice>> getSystemDevices({
    List<String> withServices = const [],
  }) async {
    final normalized = withServices.map(normalizeBleUuid).toList();
    final devices = await UniversalBle.getSystemDevices(
      withServices: normalized,
    );
    return devices.map(BleScanDevice.fromUniversalBle).toList(growable: false);
  }

  @override
  Stream<bool> connectionStream(String deviceId) =>
      UniversalBle.connectionStream(deviceId);

  @override
  Future<void> connect(String deviceId, {bool autoConnect = false}) =>
      UniversalBle.connect(deviceId, autoConnect: autoConnect);

  @override
  Future<void> disconnect(String deviceId) => UniversalBle.disconnect(deviceId);

  @override
  Future<List<BleServiceInfo>> discoverServices(String deviceId) async {
    final services = await UniversalBle.discoverServices(deviceId);
    return services
        .map(
          (svc) => BleServiceInfo(
            uuid: normalizeBleUuid(svc.uuid),
            characteristicUuids: svc.characteristics
                .map((c) => normalizeBleUuid(c.uuid))
                .toList(growable: false),
          ),
        )
        .toList(growable: false);
  }

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicUuid, {
    String? serviceUuid,
  }) {
    return UniversalBle.characteristicValueStream(
      deviceId,
      normalizeBleUuid(characteristicUuid),
      serviceId: serviceUuid != null ? normalizeBleUuid(serviceUuid) : null,
    );
  }

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) {
    return UniversalBle.subscribeNotifications(
      deviceId,
      normalizeBleUuid(serviceUuid),
      normalizeBleUuid(characteristicUuid),
    );
  }

  @override
  Future<void> subscribeIndications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) {
    return UniversalBle.subscribeIndications(
      deviceId,
      normalizeBleUuid(serviceUuid),
      normalizeBleUuid(characteristicUuid),
    );
  }

  @override
  Future<void> unsubscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) {
    return UniversalBle.unsubscribe(
      deviceId,
      normalizeBleUuid(serviceUuid),
      normalizeBleUuid(characteristicUuid),
    );
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    bool withResponse = true,
  }) {
    return UniversalBle.write(
      deviceId,
      normalizeBleUuid(serviceUuid),
      normalizeBleUuid(characteristicUuid),
      value,
      withoutResponse: !withResponse,
    );
  }

  @override
  Future<Uint8List> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) {
    return UniversalBle.read(
      deviceId,
      normalizeBleUuid(serviceUuid),
      normalizeBleUuid(characteristicUuid),
    );
  }
}
