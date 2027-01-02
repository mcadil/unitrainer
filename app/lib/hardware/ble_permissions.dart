import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'ble_transport.dart';

/// High-level readiness status before scanning or connecting to BLE devices.
enum BleReadinessStatus {
  ready,
  permissionDenied,
  bluetoothOff,
  unauthorized,
  unsupported,
  error,
}

/// Outcome of probing or requesting Bluetooth permissions and adapter state.
class BleReadinessResult {
  const BleReadinessResult({
    required this.status,
    this.detail,
  });

  final BleReadinessStatus status;
  final String? detail;

  bool get isReady => status == BleReadinessStatus.ready;
}

/// Coordinates runtime Bluetooth permissions and adapter-state checks across
/// Android, iOS, macOS, Windows, and Linux.
class BlePermissionsCoordinator {
  const BlePermissionsCoordinator(this._transport);

  final BleHardwareTransport _transport;

  /// Read-only probe that never shows an OS permission dialog.
  Future<BleReadinessResult> checkStatus() async {
    try {
      final state = await _transport.getAvailabilityState();
      if (state == BleAdapterState.unsupported ||
          state == BleAdapterState.unavailable) {
        return const BleReadinessResult(status: BleReadinessStatus.unsupported);
      }
      if (state == BleAdapterState.unauthorized) {
        return const BleReadinessResult(
          status: BleReadinessStatus.unauthorized,
        );
      }
      final hasPerm = await _transport.hasPermissions();
      if (!hasPerm) {
        return const BleReadinessResult(
          status: BleReadinessStatus.permissionDenied,
        );
      }
      return _mapAdapterState(state);
    } on MissingPluginException {
      return const BleReadinessResult(status: BleReadinessStatus.unsupported);
    } on UnsupportedError {
      return const BleReadinessResult(status: BleReadinessStatus.unsupported);
    } catch (err) {
      return BleReadinessResult(
        status: BleReadinessStatus.error,
        detail: err.toString(),
      );
    }
  }

  /// Ensures the adapter is supported/available, runtime Bluetooth permissions
  /// are granted (re-verifying after prompting), and Bluetooth is powered on.
  Future<BleReadinessResult> ensureReady() async {
    try {
      final initialState = await _transport.getAvailabilityState();
      if (initialState == BleAdapterState.unsupported ||
          initialState == BleAdapterState.unavailable) {
        return const BleReadinessResult(status: BleReadinessStatus.unsupported);
      }
      if (initialState == BleAdapterState.unauthorized) {
        return const BleReadinessResult(
          status: BleReadinessStatus.unauthorized,
        );
      }

      var granted = await _transport.hasPermissions();
      if (!granted) {
        try {
          await _transport.requestPermissions();
        } on MissingPluginException {
          return const BleReadinessResult(
            status: BleReadinessStatus.unsupported,
          );
        } on UnsupportedError {
          return const BleReadinessResult(
            status: BleReadinessStatus.unsupported,
          );
        } catch (err) {
          return BleReadinessResult(
            status: BleReadinessStatus.permissionDenied,
            detail: err.toString(),
          );
        }
        granted = await _transport.hasPermissions();
        if (!granted) {
          return const BleReadinessResult(
            status: BleReadinessStatus.permissionDenied,
            detail: 'Bluetooth permission was not granted',
          );
        }
      }

      final state = await _transport.getAvailabilityState();
      return _mapAdapterState(state);
    } on MissingPluginException {
      return const BleReadinessResult(status: BleReadinessStatus.unsupported);
    } on UnsupportedError {
      return const BleReadinessResult(status: BleReadinessStatus.unsupported);
    } catch (err) {
      return BleReadinessResult(
        status: BleReadinessStatus.error,
        detail: err.toString(),
      );
    }
  }

  BleReadinessResult _mapAdapterState(BleAdapterState state) {
    switch (state) {
      case BleAdapterState.poweredOn:
        return const BleReadinessResult(status: BleReadinessStatus.ready);
      case BleAdapterState.poweredOff:
        return const BleReadinessResult(
          status: BleReadinessStatus.bluetoothOff,
        );
      case BleAdapterState.unauthorized:
        return const BleReadinessResult(
          status: BleReadinessStatus.unauthorized,
        );
      case BleAdapterState.unsupported:
      case BleAdapterState.unavailable:
        return const BleReadinessResult(status: BleReadinessStatus.unsupported);
      case BleAdapterState.unknown:
        return const BleReadinessResult(
          status: BleReadinessStatus.error,
          detail: 'Bluetooth adapter state is unknown',
        );
    }
  }
}

/// Safe, serialized, idempotent screen wake-lock wrapper used while an indoor
/// ride is live. Only commits state after the underlying OS call succeeds so
/// transient `PlatformException` failures remain retryable.
class RideWakelock {
  RideWakelock({this.onToggle});

  final Future<void> Function(bool enable)? onToggle;
  bool _enabled = false;
  bool _unsupported = false;
  Future<void> _pending = Future<void>.value();

  bool get isEnabled => _enabled;

  Future<void> setEnabled(bool enabled) {
    final next = _pending.then((_) => _apply(enabled));
    _pending = next.catchError((_) {});
    return next;
  }

  Future<void> _apply(bool enabled) async {
    if (_unsupported || _enabled == enabled) return;
    try {
      if (onToggle != null) {
        await onToggle!(enabled);
      } else {
        await WakelockPlus.toggle(enable: enabled);
      }
      _enabled = enabled;
    } on MissingPluginException {
      _unsupported = true;
    } on UnsupportedError {
      _unsupported = true;
    } on PlatformException {
      // Keep _enabled unchanged so the next transition can retry safely.
    }
  }
}
