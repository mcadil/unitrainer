/// Standard Bluetooth SIG and vendor GATT UUIDs matching
/// `rust/crates/protocol-drivers/src/transport.rs` (128-bit lowercase).
class BleUuids {
  BleUuids._();

  // Services
  static const String ftmsService = '00001826-0000-1000-8000-00805f9b34fb';
  static const String heartRateService = '0000180d-0000-1000-8000-00805f9b34fb';
  static const String cyclingPowerService =
      '00001818-0000-1000-8000-00805f9b34fb';
  static const String cscService = '00001816-0000-1000-8000-00805f9b34fb';
  static const String healthThermometerService =
      '00001809-0000-1000-8000-00805f9b34fb';
  static const String tacxFecService = '6e40fec1-b5a3-f393-e0a9-e50e24dcca9e';

  // Characteristics
  static const String ftmsFeature = '00002acc-0000-1000-8000-00805f9b34fb';
  static const String indoorBikeData = '00002ad2-0000-1000-8000-00805f9b34fb';
  static const String ftmsControlPoint = '00002ad9-0000-1000-8000-00805f9b34fb';
  static const String ftmsStatus = '00002ada-0000-1000-8000-00805f9b34fb';
  static const String heartRateMeasurement =
      '00002a37-0000-1000-8000-00805f9b34fb';
  static const String cyclingPowerMeasurement =
      '00002a63-0000-1000-8000-00805f9b34fb';
  static const String cscMeasurement = '00002a5b-0000-1000-8000-00805f9b34fb';
  static const String healthThermometerMeasurement =
      '00002a1c-0000-1000-8000-00805f9b34fb';
  static const String tacxFecRxNotify = '6e40fec2-b5a3-f393-e0a9-e50e24dcca9e';
  static const String tacxFecTxWrite = '6e40fec3-b5a3-f393-e0a9-e50e24dcca9e';
  static const String wahooLegacyControl =
      'a026e005-0a7d-4ab3-97fa-f1500f9feb8b';

  /// Default scan filter list covering supported smart trainers and sensors.
  static const List<String> cyclingScanServiceUuids = [
    ftmsService,
    tacxFecService,
    heartRateService,
    cyclingPowerService,
    cscService,
    healthThermometerService,
  ];
}

/// Functional roles inferred from advertised/discovered GATT services or device name.
enum BleDeviceRole {
  smartTrainer,
  heartRate,
  powerMeter,
  cadenceSpeed,
  coreTemp,
}

final RegExp _shortHexUuid = RegExp(r'^[0-9a-f]{4}$');
final RegExp _short32HexUuid = RegExp(r'^[0-9a-f]{8}$');

/// Normalizes 16-bit (`1826`, `0x1826`), 32-bit, or 128-bit UUID strings to
/// canonical lowercase 128-bit Bluetooth SIG format.
String normalizeBleUuid(String raw) {
  var cleaned = raw.trim().toLowerCase();
  if (cleaned.startsWith('0x')) {
    cleaned = cleaned.substring(2);
  }
  if (_shortHexUuid.hasMatch(cleaned)) {
    return '0000$cleaned-0000-1000-8000-00805f9b34fb';
  }
  if (_short32HexUuid.hasMatch(cleaned)) {
    return '$cleaned-0000-1000-8000-00805f9b34fb';
  }
  return cleaned;
}

/// Classifies a discovered BLE peripheral into one or more cycling roles based
/// on normalized service UUIDs, characteristic UUIDs, and advertising name.
Set<BleDeviceRole> classifyBleDeviceRoles({
  required String name,
  required List<String> serviceUuids,
  List<String> characteristicUuids = const [],
}) {
  final roles = <BleDeviceRole>{};
  final svcs = serviceUuids.map(normalizeBleUuid).toSet();
  final chars = characteristicUuids.map(normalizeBleUuid).toSet();
  final nameLc = name.toLowerCase();

  if (svcs.contains(BleUuids.ftmsService) ||
      svcs.contains(BleUuids.tacxFecService) ||
      chars.contains(BleUuids.ftmsControlPoint) ||
      chars.contains(BleUuids.indoorBikeData) ||
      chars.contains(BleUuids.tacxFecTxWrite) ||
      chars.contains(BleUuids.wahooLegacyControl)) {
    roles.add(BleDeviceRole.smartTrainer);
  }
  if (svcs.contains(BleUuids.heartRateService) ||
      chars.contains(BleUuids.heartRateMeasurement)) {
    roles.add(BleDeviceRole.heartRate);
  }
  if (svcs.contains(BleUuids.cyclingPowerService) ||
      chars.contains(BleUuids.cyclingPowerMeasurement)) {
    roles.add(BleDeviceRole.powerMeter);
  }
  if (svcs.contains(BleUuids.cscService) ||
      chars.contains(BleUuids.cscMeasurement)) {
    roles.add(BleDeviceRole.cadenceSpeed);
  }
  if (svcs.contains(BleUuids.healthThermometerService) ||
      chars.contains(BleUuids.healthThermometerMeasurement) ||
      (nameLc.contains('core') && !nameLc.contains('kickr'))) {
    roles.add(BleDeviceRole.coreTemp);
  }
  return roles;
}
