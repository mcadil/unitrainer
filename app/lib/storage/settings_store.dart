import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../hardware/ble_uuids.dart';
import '../models/ride_models.dart';

String _joinPath(String dirPath, String child) {
  final trimmed = dirPath.replaceAll(RegExp(r'[/\\]+$'), '');
  return trimmed.isEmpty ? child : '$trimmed${Platform.pathSeparator}$child';
}

/// Persisted summary of a previously paired BLE peripheral.
class RememberedBleDevice {
  const RememberedBleDevice({
    required this.deviceId,
    required this.name,
    this.roles = const {},
    this.serviceUuids = const [],
  });

  final String deviceId;
  final String name;
  final Set<BleDeviceRole> roles;
  final List<String> serviceUuids;

  Map<String, dynamic> toJson() => {
        'device_id': deviceId,
        'name': name,
        'roles': roles.map((r) => r.name).toList(growable: false),
        'service_uuids': serviceUuids,
      };

  factory RememberedBleDevice.fromJson(Map<String, dynamic> json) {
    final rawRoles = json['roles'];
    final parsedRoles = <BleDeviceRole>{};
    if (rawRoles is List) {
      for (final name in rawRoles.whereType<String>()) {
        for (final role in BleDeviceRole.values) {
          if (role.name == name) {
            parsedRoles.add(role);
            break;
          }
        }
      }
    }
    final rawId = json['device_id'];
    final rawName = json['name'];
    final rawUuids = json['service_uuids'];
    return RememberedBleDevice(
      deviceId: rawId is String ? rawId.trim() : '',
      name: rawName is String ? rawName : '',
      roles: parsedRoles,
      serviceUuids: rawUuids is List
          ? rawUuids
              .whereType<String>()
              .where((s) => s.isNotEmpty)
              .toList(growable: false)
          : const [],
    );
  }
}

/// Versioned local application settings persisted as JSON (`version == 1`).
class PersistedAppSettings {
  const PersistedAppSettings({
    this.version = 1,
    this.riderProfile = const RiderProfileModel(),
    this.bikeType = BikeTypePreset.road,
    this.ridingPosition = RidingPositionPreset.hoods,
    this.localeCode,
    this.smoothnessPreset = SmoothnessPreset.natural,
    this.uphillDifficulty = 1.0,
    this.downhillDifficulty = 0.5,
    this.fanMode = FanModeOption.cooling,
    this.powerMatchEnabled = false,
    this.autoReconnectBle = true,
    this.trainerProfileId,
    this.trainerOverrides,
    this.rememberedBleDevices = const [],
  });

  static const int currentVersion = 1;

  final int version;
  final RiderProfileModel riderProfile;
  final BikeTypePreset bikeType;
  final RidingPositionPreset ridingPosition;
  final String? localeCode;
  final SmoothnessPreset smoothnessPreset;
  final double uphillDifficulty;
  final double downhillDifficulty;
  final FanModeOption fanMode;
  final bool powerMatchEnabled;
  final bool autoReconnectBle;
  final String? trainerProfileId;
  final QuirkOverridesInput? trainerOverrides;
  final List<RememberedBleDevice> rememberedBleDevices;

  Map<String, dynamic> toJson() => {
        'version': version,
        'rider_profile': riderProfile.toRustJson(),
        'bike_type': bikeType.name,
        'riding_position': ridingPosition.name,
        'locale_code': ?localeCode,
        'smoothness_preset': smoothnessPreset.apiValue,
        'uphill_difficulty': uphillDifficulty,
        'downhill_difficulty': downhillDifficulty,
        'fan_mode': fanMode.apiValue,
        'power_match_enabled': powerMatchEnabled,
        'auto_reconnect_ble': autoReconnectBle,
        'trainer_profile_id': ?trainerProfileId,
        'trainer_overrides': ?trainerOverrides?.toRustJson(),
        'remembered_ble_devices':
            rememberedBleDevices.map((d) => d.toJson()).toList(growable: false),
      };

  static T _enumByName<T extends Enum>(
    List<T> values,
    Object? raw,
    T fallback,
  ) {
    final text = raw is String ? raw : null;
    for (final v in values) {
      if (v.name == text) return v;
    }
    return fallback;
  }

  static double _clampNum(
    Object? raw,
    double fallback,
    double minVal,
    double maxVal,
  ) {
    final v = (raw is num && raw.isFinite) ? raw.toDouble() : fallback;
    return v.clamp(minVal, maxVal).toDouble();
  }

  factory PersistedAppSettings.fromJson(Map<String, dynamic> json) {
    final rawProfile = json['rider_profile'];
    final riderProfile = rawProfile is Map<String, dynamic>
        ? RiderProfileModel.fromJson(rawProfile)
        : const RiderProfileModel();

    final rawOverrides = json['trainer_overrides'];
    final trainerOverrides = rawOverrides is Map<String, dynamic>
        ? QuirkOverridesInput.fromJson(rawOverrides)
        : null;

    final rawLocale = json['locale_code'];
    final localeCode =
        (rawLocale == 'en' || rawLocale == 'cs') ? rawLocale as String : null;

    final smoothnessRaw = json['smoothness_preset'];
    final smoothnessPreset = SmoothnessPreset.values.firstWhere(
      (p) => p.apiValue == smoothnessRaw,
      orElse: () => SmoothnessPreset.natural,
    );

    final fanRaw = json['fan_mode'];
    final fanMode = FanModeOption.values.firstWhere(
      (m) => m.apiValue == fanRaw,
      orElse: () => FanModeOption.cooling,
    );

    final rawDevices = json['remembered_ble_devices'];
    final remembered = <RememberedBleDevice>[];
    if (rawDevices is List) {
      for (final item in rawDevices) {
        if (item is Map<String, dynamic>) {
          final dev = RememberedBleDevice.fromJson(item);
          if (dev.deviceId.isNotEmpty) {
            remembered.add(dev);
          }
        }
      }
    }

    final rawPm = json['power_match_enabled'];
    final rawAutoReconnect = json['auto_reconnect_ble'];
    final rawTrainerId = json['trainer_profile_id'];
    final trainerProfileId =
        rawTrainerId is String && rawTrainerId.trim().isNotEmpty
            ? rawTrainerId.trim()
            : null;

    return PersistedAppSettings(
      version: currentVersion,
      riderProfile: riderProfile,
      bikeType: _enumByName(
        BikeTypePreset.values,
        json['bike_type'],
        BikeTypePreset.road,
      ),
      ridingPosition: _enumByName(
        RidingPositionPreset.values,
        json['riding_position'],
        RidingPositionPreset.hoods,
      ),
      localeCode: localeCode,
      smoothnessPreset: smoothnessPreset,
      uphillDifficulty: _clampNum(json['uphill_difficulty'], 1.0, 0.0, 1.5),
      downhillDifficulty: _clampNum(json['downhill_difficulty'], 0.5, 0.0, 1.5),
      fanMode: fanMode,
      powerMatchEnabled: rawPm is bool ? rawPm : false,
      autoReconnectBle: rawAutoReconnect is bool ? rawAutoReconnect : true,
      trainerProfileId: trainerProfileId,
      trainerOverrides: trainerOverrides,
      rememberedBleDevices: remembered,
    );
  }
}

/// Abstract persistence backend for [PersistedAppSettings].
abstract class SettingsStore {
  Future<PersistedAppSettings?> load();
  Future<void> save(PersistedAppSettings settings);
}

/// In-memory [SettingsStore] used in headless unit and widget tests.
class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([this.current]);

  PersistedAppSettings? current;
  int saveCount = 0;

  @override
  Future<PersistedAppSettings?> load() async => current;

  @override
  Future<void> save(PersistedAppSettings settings) async {
    current = settings;
    saveCount++;
  }
}

/// Atomic JSON file store persisted at `<appSupportDir>/unitrainer_settings.json`.
class FileSettingsStore implements SettingsStore {
  FileSettingsStore({
    Future<Directory> Function()? directoryProvider,
    this.fileName = 'unitrainer_settings.json',
  }) : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directoryProvider;
  final String fileName;
  Future<void> _writeChain = Future<void>.value();

  Future<File?> _resolveFile() async {
    try {
      final dir = await _directoryProvider();
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      return File(_joinPath(dir.path, fileName));
    } on MissingPluginException {
      return null;
    } on UnsupportedError {
      return null;
    } on IOException {
      return null;
    }
  }

  @override
  Future<PersistedAppSettings?> load() async {
    await _writeChain;
    final file = await _resolveFile();
    if (file == null || !file.existsSync()) return null;
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final version = decoded['version'];
      if (version != null &&
          (version is! int || version < 1 || version > PersistedAppSettings.currentVersion)) {
        return null;
      }
      return PersistedAppSettings.fromJson(decoded);
    } on FormatException {
      return null;
    } on IOException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Future<void> save(PersistedAppSettings settings) {
    _writeChain = _writeChain.then((_) => _writeNow(settings));
    return _writeChain;
  }

  Future<void> _writeNow(PersistedAppSettings settings) async {
    final file = await _resolveFile();
    if (file == null) return;
    final encoded = const JsonEncoder.withIndent('  ').convert(settings.toJson());
    final tmpFile = File('${file.path}.tmp');
    try {
      await tmpFile.writeAsString(encoded, flush: true);
      await tmpFile.rename(file.path);
    } on IOException {
      try {
        if (tmpFile.existsSync()) {
          await tmpFile.delete();
        }
      } on IOException {
        // Ignore temp cleanup failure.
      }
      try {
        await file.writeAsString(encoded, flush: true);
      } on IOException {
        // Swallow non-fatal disk errors so live riding is never interrupted.
      }
    } catch (_) {
      // Prevent unexpected filesystem errors from poisoning future chained writes.
    }
  }
}
