import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../bridge/engine_ffi.dart';
import '../models/ride_models.dart';
import 'ble_permissions.dart';
import 'ble_transport.dart';
import 'ble_uuids.dart';

/// Snapshot of an actively connected BLE peripheral and its discovered GATT map.
class ConnectedBleDevice {
  const ConnectedBleDevice({
    required this.deviceId,
    required this.name,
    required this.roles,
    required this.services,
    required this.characteristicToService,
    this.isReconnecting = false,
    this.reconnectAttempt = 0,
  });

  final String deviceId;
  final String name;
  final Set<BleDeviceRole> roles;
  final List<BleServiceInfo> services;
  final Map<String, String> characteristicToService;
  final bool isReconnecting;
  final int reconnectAttempt;

  ConnectedBleDevice copyWith({
    Set<BleDeviceRole>? roles,
    List<BleServiceInfo>? services,
    Map<String, String>? characteristicToService,
    bool? isReconnecting,
    int? reconnectAttempt,
  }) {
    return ConnectedBleDevice(
      deviceId: deviceId,
      name: name,
      roles: roles ?? this.roles,
      services: services ?? this.services,
      characteristicToService:
          characteristicToService ?? this.characteristicToService,
      isReconnecting: isReconnecting ?? this.isReconnecting,
      reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
    );
  }
}

/// Manages live BLE scanning, device pairing, GATT subscriptions, bounded
/// auto-reconnect, and serialized outbound trainer control writes.
class BleHardwareController extends ChangeNotifier {
  BleHardwareController({
    required this._engine,
    required this._transport,
    BlePermissionsCoordinator? permissions,
    this.scanTimeout = const Duration(seconds: 15),
    this.reconnectDelays = const [
      Duration(seconds: 3),
      Duration(seconds: 6),
      Duration(seconds: 12),
    ],
    int Function()? clockMs,
  })  : _permissions = permissions ?? BlePermissionsCoordinator(_transport),
        _clockMs = clockMs ?? _defaultClockMs;

  static int _defaultClockMs() => DateTime.now().millisecondsSinceEpoch;

  static const Set<String> _notifyCharacteristics = {
    BleUuids.indoorBikeData,
    BleUuids.ftmsStatus,
    BleUuids.tacxFecRxNotify,
    BleUuids.heartRateMeasurement,
    BleUuids.cyclingPowerMeasurement,
    BleUuids.cscMeasurement,
    BleUuids.healthThermometerMeasurement,
  };

  final UniTrainerEngine _engine;
  final BleHardwareTransport _transport;
  final BlePermissionsCoordinator _permissions;
  final Duration scanTimeout;
  final List<Duration> reconnectDelays;
  final int Function() _clockMs;

  BleReadinessResult _readiness = const BleReadinessResult(
    status: BleReadinessStatus.unsupported,
  );
  bool _initialized = false;
  bool _disposed = false;
  bool _isScanning = false;
  bool _showAllDevices = false;
  bool _autoReconnect = true;
  String? _lastError;
  String? _activeTrainerDeviceId;
  int _scanEpoch = 0;
  int _availabilityEpoch = 0;

  StreamSubscription<BleAdapterState>? _availabilitySub;
  StreamSubscription<BleScanDevice>? _scanSub;
  Timer? _scanTimer;

  final Map<String, BleScanDevice> _discoveredById = {};
  final Map<String, BleScanDevice> _lastDeviceMetaById = {};
  final Map<String, ConnectedBleDevice> _connectedById = {};
  final Map<String, List<StreamSubscription<Uint8List>>> _charSubs = {};
  final Map<String, StreamSubscription<bool>> _connSubs = {};
  final Map<String, Timer> _reconnectTimers = {};
  final Map<String, int> _reconnectAttempts = {};
  final Set<String> _manualDisconnects = {};
  final Set<String> _connectingIds = {};
  final Set<String> _disconnectingIds = {};

  bool _flushingWrites = false;
  bool _flushPending = false;

  BleReadinessResult get readiness => _readiness;
  bool get isScanning => _isScanning;
  bool get showAllDevices => _showAllDevices;
  bool get autoReconnect => _autoReconnect;
  String? get lastError => _lastError;
  bool get hasLiveHardware =>
      _connectedById.values.any((d) => !d.isReconnecting);
  bool get hasLiveOrReconnectingHardware => _connectedById.isNotEmpty;

  ConnectedBleDevice? get connectedTrainer {
    final id = _activeTrainerDeviceId;
    if (id == null) return null;
    final dev = _connectedById[id];
    if (dev == null || dev.isReconnecting) return null;
    return dev;
  }

  List<ConnectedBleDevice> get connectedDevices =>
      List.unmodifiable(_connectedById.values);

  List<BleScanDevice> get discoveredDevices {
    final list = _discoveredById.values.where((d) {
      if (_showAllDevices) return true;
      return d.isCyclingDevice || _connectedById.containsKey(_key(d.deviceId));
    }).toList();
    list.sort((a, b) {
      final cyclingCmp =
          (b.isCyclingDevice ? 1 : 0) - (a.isCyclingDevice ? 1 : 0);
      if (cyclingCmp != 0) return cyclingCmp;
      final rssiA = a.rssi ?? -999;
      final rssiB = b.rssi ?? -999;
      if (rssiA != rssiB) return rssiB.compareTo(rssiA);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return List.unmodifiable(list);
  }

  Set<BleDeviceRole> get activeRoles {
    final roles = <BleDeviceRole>{};
    for (final dev in _connectedById.values) {
      if (!dev.isReconnecting) {
        roles.addAll(dev.roles);
      }
    }
    return roles;
  }

  bool hasConnectedRole(BleDeviceRole role) => activeRoles.contains(role);

  ConnectedBleDevice? firstConnectedForRole(BleDeviceRole role) {
    for (final dev in _connectedById.values) {
      if (!dev.isReconnecting && dev.roles.contains(role)) {
        return dev;
      }
    }
    return null;
  }

  String _key(String deviceId) => deviceId.toLowerCase();

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void setShowAllDevices(bool value) {
    if (_showAllDevices == value) return;
    _showAllDevices = value;
    _safeNotify();
  }

  void setAutoReconnect(bool value) {
    if (_autoReconnect == value) return;
    _autoReconnect = value;
    if (!value) {
      final reconnectingKeys = _connectedById.entries
          .where((e) => e.value.isReconnecting)
          .map((e) => e.key)
          .toList(growable: false);
      for (final timer in _reconnectTimers.values) {
        timer.cancel();
      }
      _reconnectTimers.clear();
      for (final k in reconnectingKeys) {
        unawaited(_finalizeDeviceRemoval(k));
      }
    }
    _safeNotify();
  }

  /// Probes Bluetooth availability read-only (never shows OS permission dialogs)
  /// and subscribes to adapter state transitions. Always yields once before
  /// notifying listeners so callers inside `initState()` remain safe.
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    await Future<void>.value();
    if (_disposed) return;

    try {
      _availabilitySub = _transport.availabilityStream.listen(
        (state) {
          if (_disposed) return;
          final epoch = ++_availabilityEpoch;
          unawaited(_handleAvailabilityChange(state, epoch));
        },
        onError: (Object err) {
          if (_disposed) return;
          _lastError = err.toString();
          _safeNotify();
        },
      );
    } on MissingPluginException {
      _readiness = const BleReadinessResult(
        status: BleReadinessStatus.unsupported,
      );
      _safeNotify();
      return;
    } on UnsupportedError {
      _readiness = const BleReadinessResult(
        status: BleReadinessStatus.unsupported,
      );
      _safeNotify();
      return;
    } catch (err) {
      _lastError = err.toString();
    }

    final epoch = ++_availabilityEpoch;
    try {
      final status = await _permissions.checkStatus();
      if (_disposed || epoch != _availabilityEpoch) return;
      _readiness = status;
    } on MissingPluginException {
      if (_disposed || epoch != _availabilityEpoch) return;
      _readiness = const BleReadinessResult(
        status: BleReadinessStatus.unsupported,
      );
    } on UnsupportedError {
      if (_disposed || epoch != _availabilityEpoch) return;
      _readiness = const BleReadinessResult(
        status: BleReadinessStatus.unsupported,
      );
    } catch (err) {
      if (_disposed || epoch != _availabilityEpoch) return;
      _lastError = err.toString();
      _readiness = BleReadinessResult(
        status: BleReadinessStatus.error,
        detail: err.toString(),
      );
    }
    _safeNotify();
  }

  Future<void> _handleAvailabilityChange(
    BleAdapterState state,
    int epoch,
  ) async {
    if (state == BleAdapterState.poweredOff) {
      await stopScan();
      if (_disposed || epoch != _availabilityEpoch) return;
      for (final timer in _reconnectTimers.values) {
        timer.cancel();
      }
      _reconnectTimers.clear();
      final reconnectingKeys = _connectedById.entries
          .where((e) => e.value.isReconnecting)
          .map((e) => e.key)
          .toList(growable: false);
      for (final k in reconnectingKeys) {
        await _finalizeDeviceRemoval(k);
      }
      if (_disposed || epoch != _availabilityEpoch) return;
      _readiness = const BleReadinessResult(
        status: BleReadinessStatus.bluetoothOff,
      );
    } else {
      BleReadinessResult checked;
      try {
        checked = await _permissions.checkStatus();
      } catch (err) {
        checked = BleReadinessResult(
          status: BleReadinessStatus.error,
          detail: err.toString(),
        );
      }
      if (_disposed || epoch != _availabilityEpoch) return;
      _readiness = checked;
    }
    _safeNotify();
  }

  /// Requests permissions if needed and starts scanning for cycling BLE devices.
  Future<void> startScan({bool? includeAll}) async {
    if (_disposed) return;
    final epoch = ++_scanEpoch;
    if (includeAll != null) {
      _showAllDevices = includeAll;
    }
    _lastError = null;
    final ready = await _permissions.ensureReady();
    if (_disposed || epoch != _scanEpoch) return;
    _readiness = ready;
    if (!ready.isReady) {
      _lastError = ready.detail;
      _safeNotify();
      return;
    }

    await _stopScanInternal(incrementEpoch: false);
    if (_disposed || epoch != _scanEpoch) return;

    // Prune stale non-connected peripherals from previous scans.
    _discoveredById.removeWhere((k, _) => !_connectedById.containsKey(k));

    final serviceFilter =
        _showAllDevices ? const <String>[] : BleUuids.cyclingScanServiceUuids;

    // Seed results with peripherals already paired/connected at OS level.
    try {
      final sysDevices =
          await _transport.getSystemDevices(withServices: serviceFilter);
      if (_disposed || epoch != _scanEpoch) return;
      for (final d in sysDevices) {
        final k = _key(d.deviceId);
        _discoveredById[k] = d;
        _lastDeviceMetaById[k] = d;
      }
    } on MissingPluginException {
      // Ignore unsupported system-device lookup on certain desktop stacks.
    } on UnsupportedError {
      // Ignore unsupported system-device lookup.
    } catch (err) {
      _lastError = err.toString();
    }

    if (_disposed || epoch != _scanEpoch) return;
    await _scanSub?.cancel();
    _scanSub = _transport.scanStream.listen(
      (device) {
        if (_disposed || epoch != _scanEpoch) return;
        final k = _key(device.deviceId);
        _discoveredById[k] = device;
        _lastDeviceMetaById[k] = device;
        _safeNotify();
      },
      onError: (Object err) {
        if (_disposed || epoch != _scanEpoch) return;
        _lastError = err.toString();
        _safeNotify();
      },
    );

    _isScanning = true;
    _safeNotify();

    try {
      await _transport.startScan(withServices: serviceFilter);
      if (_disposed || epoch != _scanEpoch) {
        await _stopScanInternal(incrementEpoch: false);
        return;
      }
      _scanTimer?.cancel();
      _scanTimer = Timer(scanTimeout, () {
        if (!_disposed && epoch == _scanEpoch) {
          unawaited(stopScan());
        }
      });
    } catch (err) {
      if (epoch == _scanEpoch) {
        _isScanning = false;
        await _scanSub?.cancel();
        _scanSub = null;
        _lastError = err.toString();
        _safeNotify();
      }
    }
  }

  /// Stops an active BLE scan safely and aborts any in-flight `startScan()`.
  Future<void> stopScan() => _stopScanInternal(incrementEpoch: true);

  Future<void> _stopScanInternal({required bool incrementEpoch}) async {
    if (incrementEpoch) {
      _scanEpoch++;
    }
    _scanTimer?.cancel();
    _scanTimer = null;
    await _scanSub?.cancel();
    _scanSub = null;
    final wasScanning = _isScanning;
    _isScanning = false;
    if (wasScanning) {
      try {
        await _transport.stopScan();
      } on MissingPluginException {
        // Ignore on unsupported hosts.
      } on UnsupportedError {
        // Ignore on unsupported hosts.
      } catch (err) {
        _lastError = err.toString();
      }
      _safeNotify();
    }
  }

  /// Connects to [device], discovers services, attaches GATT listeners before
  /// subscribing, and negotiates trainer quirks with Rust when applicable.
  Future<void> connectDevice(
    BleScanDevice device, {
    QuirkOverridesInput? trainerOverrides,
  }) async {
    if (_disposed || _engine.isDisposed) return;
    final k = _key(device.deviceId);
    if (_connectingIds.contains(k)) return;
    _connectingIds.add(k);
    _manualDisconnects.remove(k);
    _reconnectTimers.remove(k)?.cancel();
    _lastDeviceMetaById[k] = device;
    _lastError = null;
    _safeNotify();

    final newCharSubs = <StreamSubscription<Uint8List>>[];
    bool isAborted() =>
        _disposed || _engine.isDisposed || _manualDisconnects.contains(k);

    try {
      await _transport.connect(device.deviceId);
      if (isAborted()) {
        await _safeDisconnect(device.deviceId);
        return;
      }

      final services = await _transport.discoverServices(device.deviceId);
      if (isAborted()) {
        await _safeDisconnect(device.deviceId);
        return;
      }

      final charToService = <String, String>{};
      final allServiceUuids = <String>{
        ...device.serviceUuids.map(normalizeBleUuid),
      };
      final allCharUuids = <String>{};
      for (final svc in services) {
        final normSvc = normalizeBleUuid(svc.uuid);
        allServiceUuids.add(normSvc);
        for (final ch in svc.characteristicUuids) {
          final normChar = normalizeBleUuid(ch);
          allCharUuids.add(normChar);
          charToService[normChar] = normSvc;
        }
      }

      final roles = classifyBleDeviceRoles(
        name: device.name,
        serviceUuids: allServiceUuids.toList(growable: false),
        characteristicUuids: allCharUuids.toList(growable: false),
      );
      final isTrainer = roles.contains(BleDeviceRole.smartTrainer);

      // Disconnect any previous active trainer before replacing it.
      if (isTrainer &&
          _activeTrainerDeviceId != null &&
          _activeTrainerDeviceId != k) {
        await disconnectDevice(_activeTrainerDeviceId!);
        if (isAborted()) {
          await _safeDisconnect(device.deviceId);
          return;
        }
      }

      // Tear down any stale subscriptions from an earlier connection attempt.
      await _cancelDeviceCharSubs(k);
      await _connSubs.remove(k)?.cancel();
      _charSubs[k] = newCharSubs;

      Future<void> attach(String charUuid, {required bool isIndication}) async {
        final svcUuid = charToService[charUuid];
        if (svcUuid == null || isAborted()) return;
        // Listen BEFORE enabling CCCD notifications/indications to avoid losing early frames.
        final sub = _transport
            .characteristicValueStream(
              device.deviceId,
              charUuid,
              serviceUuid: svcUuid,
            )
            .listen(
              (bytes) {
                if (_disposed || _engine.isDisposed) return;
                try {
                  _engine.ingestBleNotification(
                    characteristicUuid: charUuid,
                    bytes: bytes,
                    nowMs: _clockMs(),
                    fromTrainer: isTrainer,
                  );
                  if (charUuid == BleUuids.ftmsControlPoint ||
                      charUuid == BleUuids.ftmsStatus) {
                    unawaited(flushOutboundWrites());
                  }
                } catch (err) {
                  _lastError = err.toString();
                  _safeNotify();
                }
              },
              onError: (Object err) {
                if (_disposed) return;
                _lastError = err.toString();
                _safeNotify();
              },
            );
        newCharSubs.add(sub);

        if (isIndication) {
          try {
            await _transport.subscribeIndications(
              device.deviceId,
              svcUuid,
              charUuid,
            );
          } on MissingPluginException {
            await _transport.subscribeNotifications(
              device.deviceId,
              svcUuid,
              charUuid,
            );
          } on UnsupportedError {
            await _transport.subscribeNotifications(
              device.deviceId,
              svcUuid,
              charUuid,
            );
          }
        } else {
          await _transport.subscribeNotifications(
            device.deviceId,
            svcUuid,
            charUuid,
          );
        }
      }

      if (charToService.containsKey(BleUuids.ftmsControlPoint)) {
        await attach(BleUuids.ftmsControlPoint, isIndication: true);
      }
      for (final charUuid in _notifyCharacteristics) {
        if (charToService.containsKey(charUuid)) {
          await attach(charUuid, isIndication: false);
        }
      }
      if (isAborted()) {
        await _cancelDeviceCharSubs(k);
        await _safeDisconnect(device.deviceId);
        return;
      }

      _reconnectAttempts[k] = 0;

      if (isTrainer) {
        _activeTrainerDeviceId = k;
        _engine.connectTrainer(
          DiscoveredTrainerInput(
            deviceName: device.name,
            advertisedServiceUuids: allServiceUuids.toList(growable: false),
            characteristicUuids: allCharUuids.toList(growable: false),
          ),
          overrides: trainerOverrides,
        );
      }

      _connectedById[k] = ConnectedBleDevice(
        deviceId: device.deviceId,
        name: device.name,
        roles: roles,
        services: services,
        characteristicToService: charToService,
      );

      _connSubs[k] = _transport.connectionStream(device.deviceId).listen(
        (connected) {
          if (_disposed) return;
          if (!connected) {
            unawaited(_handleUnexpectedDisconnect(k));
          }
        },
        onError: (Object err) {
          if (_disposed) return;
          _lastError = err.toString();
          _safeNotify();
        },
      );
      _safeNotify();
    } catch (err) {
      await _cancelDeviceCharSubs(k);
      await _connSubs.remove(k)?.cancel();
      await _safeDisconnect(device.deviceId);
      final existing = _connectedById[k];
      if (_autoReconnect &&
          !isAborted() &&
          existing != null &&
          existing.isReconnecting) {
        final nextAttempt = _reconnectAttempts[k] ?? 0;
        if (nextAttempt >= reconnectDelays.length) {
          await _finalizeDeviceRemoval(
            k,
            errorMessage: 'Lost connection to ${existing.name}',
          );
        } else {
          _connectedById[k] = existing.copyWith(
            isReconnecting: true,
            reconnectAttempt: nextAttempt + 1,
          );
          _scheduleReconnect(k);
        }
      } else {
        _lastError = err.toString();
      }
      _safeNotify();
    } finally {
      _connectingIds.remove(k);
    }
  }

  Future<void> _finalizeDeviceRemoval(
    String key, {
    String? errorMessage,
  }) async {
    _reconnectTimers.remove(key)?.cancel();
    _reconnectAttempts.remove(key);
    await _cancelDeviceCharSubs(key);
    await _connSubs.remove(key)?.cancel();
    _connectedById.remove(key);
    if (_activeTrainerDeviceId == key) {
      _activeTrainerDeviceId = null;
    }
    if (errorMessage != null) {
      _lastError = errorMessage;
    }
  }

  Future<void> _handleUnexpectedDisconnect(String key) async {
    if (_disposed || _disconnectingIds.contains(key)) return;
    _disconnectingIds.add(key);
    try {
      final existing = _connectedById[key];
      if (existing == null || existing.isReconnecting) {
        if (_manualDisconnects.contains(key)) {
          await _finalizeDeviceRemoval(key);
          _safeNotify();
        }
        return;
      }

      await _cancelDeviceCharSubs(key);
      if (_manualDisconnects.contains(key)) {
        await _finalizeDeviceRemoval(key);
        _safeNotify();
        return;
      }

      if (!_autoReconnect || reconnectDelays.isEmpty) {
        await _finalizeDeviceRemoval(key);
        _safeNotify();
        return;
      }

      final attemptsSoFar = _reconnectAttempts[key] ?? 0;
      if (attemptsSoFar >= reconnectDelays.length) {
        await _finalizeDeviceRemoval(
          key,
          errorMessage: 'Lost connection to ${existing.name}',
        );
        _safeNotify();
        return;
      }

      _connectedById[key] = existing.copyWith(
        isReconnecting: true,
        reconnectAttempt: attemptsSoFar + 1,
      );
      _safeNotify();
      _scheduleReconnect(key);
    } finally {
      _disconnectingIds.remove(key);
    }
  }

  void _scheduleReconnect(String key) {
    if (_disposed || !_autoReconnect || _manualDisconnects.contains(key)) {
      return;
    }
    final attemptIdx = _reconnectAttempts[key] ?? 0;
    if (attemptIdx >= reconnectDelays.length) return;
    final delay = reconnectDelays[attemptIdx];
    _reconnectAttempts[key] = attemptIdx + 1;
    _reconnectTimers.remove(key)?.cancel();
    _reconnectTimers[key] = Timer(delay, () {
      if (_disposed || _manualDisconnects.contains(key)) return;
      final meta = _lastDeviceMetaById[key];
      if (meta != null) {
        unawaited(connectDevice(meta));
      }
    });
  }

  /// Disconnects [deviceId] explicitly and cancels any automatic reconnect loop.
  Future<void> disconnectDevice(String deviceId) async {
    final k = _key(deviceId);
    _manualDisconnects.add(k);
    final removed = _connectedById[k];
    await _finalizeDeviceRemoval(k);
    await _safeDisconnect(removed?.deviceId ?? deviceId);
    _safeNotify();
  }

  /// Polls queued outbound GATT frames from Rust and dispatches them serially
  /// to the connected trainer peripheral, reporting write outcomes with `writeId`.
  Future<void> flushOutboundWrites() async {
    if (_disposed || _engine.isDisposed) return;
    if (_flushingWrites) {
      _flushPending = true;
      return;
    }
    _flushingWrites = true;
    try {
      do {
        _flushPending = false;
        final trainer = connectedTrainer;
        if (trainer == null || _disposed || _engine.isDisposed) break;
        List<OutboundGattWriteModel> writes;
        try {
          writes = _engine.pollOutboundGattWrites(nowMs: _clockMs());
        } on EngineFfiException catch (err) {
          _lastError = err.message;
          _safeNotify();
          break;
        }
        for (final write in writes) {
          if (_disposed ||
              _engine.isDisposed ||
              connectedTrainer?.deviceId != trainer.deviceId) {
            break;
          }
          final normChar = normalizeBleUuid(write.characteristicUuid);
          final serviceUuid =
              trainer.characteristicToService[normChar] ?? write.serviceUuid;
          try {
            await _transport.writeCharacteristic(
              trainer.deviceId,
              serviceUuid,
              normChar,
              write.bytes,
              withResponse: write.withResponse,
            );
            if (!_disposed && !_engine.isDisposed) {
              try {
                _engine.reportGattWriteResult(
                  characteristicUuid: normChar,
                  ok: true,
                  writeId: write.writeId,
                );
              } on EngineFfiException catch (err) {
                _lastError = err.message;
                _safeNotify();
              }
            }
          } catch (err) {
            if (!_disposed && !_engine.isDisposed) {
              try {
                _engine.reportGattWriteResult(
                  characteristicUuid: normChar,
                  ok: false,
                  error: err.toString(),
                  writeId: write.writeId,
                );
              } on EngineFfiException {
                // Surface the original BLE error below.
              }
              _lastError = err.toString();
              _safeNotify();
            }
          }
        }
      } while (_flushPending && !_disposed && !_engine.isDisposed);
    } finally {
      _flushingWrites = false;
    }
  }

  Future<void> _cancelDeviceCharSubs(String key) async {
    final subs = _charSubs.remove(key);
    if (subs != null) {
      for (final sub in subs) {
        await sub.cancel();
      }
    }
  }

  Future<void> _safeDisconnect(String deviceId) async {
    try {
      await _transport.disconnect(deviceId);
    } catch (_) {
      // Ignore disconnect errors during teardown or failed connection recovery.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _scanEpoch++;
    _availabilityEpoch++;
    final wasScanning = _isScanning;
    _isScanning = false;
    _scanTimer?.cancel();
    _scanTimer = null;
    if (wasScanning) {
      unawaited(
        _transport.stopScan().catchError((Object _) {}),
      );
    }
    for (final timer in _reconnectTimers.values) {
      timer.cancel();
    }
    _reconnectTimers.clear();
    unawaited(_availabilitySub?.cancel());
    unawaited(_scanSub?.cancel());
    for (final subs in _charSubs.values) {
      for (final sub in subs) {
        unawaited(sub.cancel());
      }
    }
    _charSubs.clear();
    for (final sub in _connSubs.values) {
      unawaited(sub.cancel());
    }
    _connSubs.clear();
    super.dispose();
  }
}
