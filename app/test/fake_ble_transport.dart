import 'dart:async';
import 'dart:typed_data';

import 'package:unitrainer_app/hardware/ble_transport.dart';
import 'package:unitrainer_app/hardware/ble_uuids.dart';

/// Recorded GATT write captured by [FakeBleTransport].
class RecordedGattWrite {
  const RecordedGattWrite({
    required this.deviceId,
    required this.serviceUuid,
    required this.characteristicUuid,
    required this.value,
    required this.withResponse,
  });

  final String deviceId;
  final String serviceUuid;
  final String characteristicUuid;
  final Uint8List value;
  final bool withResponse;
}

/// Reusable in-memory [BleHardwareTransport] for headless unit and widget tests.
class FakeBleTransport implements BleHardwareTransport {
  FakeBleTransport({
    this.availabilityState = BleAdapterState.poweredOn,
    this.permissionsGranted = true,
    this.requestPermissionsResult = true,
    this.advertisedDevices = const [],
    this.systemDevices = const [],
    Map<String, List<BleServiceInfo>>? servicesByDevice,
  }) : servicesByDevice = servicesByDevice ?? {};

  BleAdapterState availabilityState;
  bool permissionsGranted;
  bool requestPermissionsResult;
  List<BleScanDevice> advertisedDevices;
  List<BleScanDevice> systemDevices;
  Map<String, List<BleServiceInfo>> servicesByDevice;

  bool isScanning = false;
  bool failNextWrite = false;
  Object? connectError;
  Object? requestPermissionsError;
  final Set<String> connectedDeviceIds = {};
  final Set<String> subscribedKeys = {};
  final List<RecordedGattWrite> recordedWrites = [];
  final Map<String, Uint8List> readableValues = {};

  /// Optional callback fired whenever a characteristic write succeeds.
  void Function(RecordedGattWrite write, FakeBleTransport transport)?
      onWriteSuccess;

  final StreamController<BleAdapterState> _availabilityController =
      StreamController<BleAdapterState>.broadcast();
  final StreamController<BleScanDevice> _scanController =
      StreamController<BleScanDevice>.broadcast();
  final Map<String, StreamController<bool>> _connectionControllers = {};
  final Map<String, StreamController<Uint8List>> _charControllers = {};

  String _charKey(String deviceId, String charUuid) =>
      '${deviceId.toLowerCase()}::${normalizeBleUuid(charUuid)}';

  StreamController<bool> _connCtrl(String deviceId) =>
      _connectionControllers.putIfAbsent(
        deviceId.toLowerCase(),
        () => StreamController<bool>.broadcast(),
      );

  StreamController<Uint8List> _charCtrl(String deviceId, String charUuid) =>
      _charControllers.putIfAbsent(
        _charKey(deviceId, charUuid),
        () => StreamController<Uint8List>.broadcast(),
      );

  void setReadableValue(String deviceId, String charUuid, List<int> bytes) {
    readableValues[_charKey(deviceId, charUuid)] = Uint8List.fromList(bytes);
  }

  void _safeAdd<T>(StreamController<T> ctrl, T event) {
    if (!ctrl.isClosed) {
      ctrl.add(event);
    }
  }

  void emitAvailability(BleAdapterState state) {
    availabilityState = state;
    _safeAdd(_availabilityController, state);
  }

  void emitScanResult(BleScanDevice device) {
    _safeAdd(_scanController, device);
  }

  void emitNotification(String deviceId, String charUuid, List<int> bytes) {
    _safeAdd(_charCtrl(deviceId, charUuid), Uint8List.fromList(bytes));
  }

  void simulateDisconnect(String deviceId) {
    final id = deviceId.toLowerCase();
    connectedDeviceIds.remove(id);
    subscribedKeys.removeWhere((k) => k.startsWith('$id::'));
    _safeAdd(_connCtrl(id), false);
  }

  Future<void> dispose() async {
    await _availabilityController.close();
    await _scanController.close();
    for (final c in _connectionControllers.values) {
      await c.close();
    }
    _connectionControllers.clear();
    for (final c in _charControllers.values) {
      await c.close();
    }
    _charControllers.clear();
  }

  @override
  Stream<BleAdapterState> get availabilityStream =>
      _availabilityController.stream;

  @override
  Future<BleAdapterState> getAvailabilityState() async => availabilityState;

  @override
  Future<bool> hasPermissions() async => permissionsGranted;

  @override
  Future<void> requestPermissions() async {
    if (requestPermissionsError != null) {
      throw requestPermissionsError!;
    }
    permissionsGranted = requestPermissionsResult;
    if (!permissionsGranted) {
      throw StateError('Bluetooth permissions denied by user');
    }
  }

  @override
  Stream<BleScanDevice> get scanStream => _scanController.stream;

  @override
  Future<void> startScan({List<String> withServices = const []}) async {
    isScanning = true;
    final filter = withServices.map(normalizeBleUuid).toSet();
    for (final dev in advertisedDevices) {
      if (filter.isEmpty ||
          dev.serviceUuids.map(normalizeBleUuid).any(filter.contains)) {
        _safeAdd(_scanController, dev);
      }
    }
  }

  @override
  Future<void> stopScan() async {
    isScanning = false;
  }

  @override
  Future<List<BleScanDevice>> getSystemDevices({
    List<String> withServices = const [],
  }) async {
    final filter = withServices.map(normalizeBleUuid).toSet();
    if (filter.isEmpty) return List.unmodifiable(systemDevices);
    return systemDevices
        .where(
          (d) => d.serviceUuids.map(normalizeBleUuid).any(filter.contains),
        )
        .toList(growable: false);
  }

  @override
  Stream<bool> connectionStream(String deviceId) => _connCtrl(deviceId).stream;

  @override
  Future<void> connect(String deviceId, {bool autoConnect = false}) async {
    if (connectError != null) {
      throw connectError!;
    }
    final id = deviceId.toLowerCase();
    connectedDeviceIds.add(id);
    _safeAdd(_connCtrl(id), true);
  }

  @override
  Future<void> disconnect(String deviceId) async {
    simulateDisconnect(deviceId);
  }

  @override
  Future<List<BleServiceInfo>> discoverServices(String deviceId) async {
    final target = deviceId.toLowerCase();
    for (final entry in servicesByDevice.entries) {
      if (entry.key.toLowerCase() == target) {
        return entry.value;
      }
    }
    return const [];
  }

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicUuid, {
    String? serviceUuid,
  }) =>
      _charCtrl(deviceId, characteristicUuid).stream;

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) async {
    subscribedKeys.add(_charKey(deviceId, characteristicUuid));
  }

  @override
  Future<void> subscribeIndications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) async {
    subscribedKeys.add(_charKey(deviceId, characteristicUuid));
  }

  @override
  Future<void> unsubscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) async {
    subscribedKeys.remove(_charKey(deviceId, characteristicUuid));
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    bool withResponse = true,
  }) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('Simulated GATT write failure');
    }
    final write = RecordedGattWrite(
      deviceId: deviceId,
      serviceUuid: normalizeBleUuid(serviceUuid),
      characteristicUuid: normalizeBleUuid(characteristicUuid),
      value: Uint8List.fromList(value),
      withResponse: withResponse,
    );
    recordedWrites.add(write);
    onWriteSuccess?.call(write, this);
  }

  @override
  Future<Uint8List> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) async {
    return readableValues[_charKey(deviceId, characteristicUuid)] ??
        Uint8List(0);
  }
}
