import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../hardware/ble_hardware_controller.dart';
import '../../hardware/ble_permissions.dart';
import '../../hardware/ble_uuids.dart';
import '../../l10n/l10n.dart';
import '../../models/ride_models.dart';
import '../../theme/app_theme.dart';

/// Settings screen exposing:
/// 1. Rider & Bike Profile (rider weight, bike weight, bike type, riding
///    position, CdA, Crr, wheel circumference, FTP, max HR) synced live to Rust.
/// 2. Bluetooth Devices (Live BLE scan, pairing, auto-reconnect).
/// 3. Smart Trainer Connection (universal protocol negotiation across all 13
///    built-in quirk profiles + custom quirk overrides).
/// 4. Sensors & Accessories (live BLE status + wired PowerMatch + preview toggles).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.profile,
    required this.bikeType,
    required this.ridingPosition,
    required this.quirkProfiles,
    required this.connectorInfo,
    required this.sensorConfig,
    this.bleController,
    required this.onProfileChanged,
    required this.onBikeTypeChanged,
    required this.onRidingPositionChanged,
    required this.onConnectTrainerProfile,
    required this.onApplyTrainerOverrides,
    required this.onResetTrainerOverrides,
    required this.onSensorConfigChanged,
  });

  final RiderProfileModel profile;
  final BikeTypePreset bikeType;
  final RidingPositionPreset ridingPosition;
  final List<DeviceQuirkProfileModel> quirkProfiles;
  final ConnectorDebugInfoModel? connectorInfo;
  final SensorConnectionConfig sensorConfig;
  final BleHardwareController? bleController;

  final ValueChanged<RiderProfileModel> onProfileChanged;
  final ValueChanged<BikeTypePreset> onBikeTypeChanged;
  final ValueChanged<RidingPositionPreset> onRidingPositionChanged;
  final ValueChanged<DeviceQuirkProfileModel> onConnectTrainerProfile;
  final ValueChanged<QuirkOverridesInput> onApplyTrainerOverrides;
  final VoidCallback onResetTrainerOverrides;
  final ValueChanged<SensorConnectionConfig> onSensorConfigChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late int _minPeriodMs;
  late double _ergLagSeconds;
  late double _gradeScaleBias;
  late bool _supportsNegativeGrade;
  String? _selectedProfileId;
  bool _overridesDirty = false;
  bool _profilePickerDirty = false;

  @override
  void initState() {
    super.initState();
    _syncFromConnector();
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldInfo = oldWidget.connectorInfo;
    final newInfo = widget.connectorInfo;
    if (oldInfo?.matchedProfileId != newInfo?.matchedProfileId ||
        oldInfo?.activeProtocol != newInfo?.activeProtocol) {
      _profilePickerDirty = false;
      _overridesDirty = false;
      _syncFromConnector(syncProfile: true, syncOverrides: true);
    } else if (!(oldInfo?.sameConfigAs(newInfo) ?? newInfo == null)) {
      _syncFromConnector(
        syncProfile: !_profilePickerDirty,
        syncOverrides: !_overridesDirty,
      );
    }
  }

  void _syncFromConnector({
    bool syncProfile = true,
    bool syncOverrides = true,
  }) {
    final c = widget.connectorInfo;
    if (syncOverrides) {
      _minPeriodMs = (c?.minCommandPeriodMs ?? 333).clamp(100, 2000);
      _ergLagSeconds = (c?.ergResponseLagSeconds ?? 2.0).clamp(0.5, 6.0);
      _gradeScaleBias = (c?.gradeScaleBias ?? 1.0).clamp(0.5, 1.5);
      _supportsNegativeGrade = c?.supportsNegativeGrade ?? false;
    }
    if (syncProfile) {
      final matchedId = c?.matchedProfileId;
      if (matchedId != null &&
          widget.quirkProfiles.any((p) => p.id == matchedId)) {
        _selectedProfileId = matchedId;
      } else if (_selectedProfileId == null && widget.quirkProfiles.isNotEmpty) {
        _selectedProfileId = widget.quirkProfiles.first.id;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final controller = widget.bleController;
    Widget buildBody() => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.settingsHeaderTitle,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 12),
              _buildRiderAndBikeCard(l10n),
              if (controller != null) ...[
                const SizedBox(height: 12),
                _buildBleDevicesCard(l10n, controller),
              ],
              const SizedBox(height: 12),
              _buildTrainerConnectionCard(l10n, controller),
              const SizedBox(height: 12),
              _buildSensorsCard(l10n, controller),
            ],
          ),
        );

    if (controller == null) {
      return buildBody();
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) => buildBody(),
    );
  }

  Widget _buildRiderAndBikeCard(AppLocalizations l10n) {
    final p = widget.profile;
    return Card(
      key: const Key('settings_rider_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.person_outline, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        l10n.settingsRiderCardTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Chip(
                      key: const Key('settings_total_mass_chip'),
                      avatar: const Icon(
                        Icons.scale_outlined,
                        size: 16,
                        color: AppColors.power,
                      ),
                      label: Text(
                        l10n.settingsTotalMassChip(
                          p.totalMassKg.toStringAsFixed(1),
                        ),
                      ),
                    ),
                    Chip(
                      avatar: const Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: AppColors.positive,
                      ),
                      label: Text(
                        l10n.settingsSavedToEngine,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            _SliderRow(
              sliderKey: const Key('settings_rider_weight_slider'),
              label: l10n.settingsRiderWeight,
              valueText: '${p.riderMassKg.toStringAsFixed(1)} kg',
              min: 40.0,
              max: 150.0,
              divisions: 220,
              value: p.riderMassKg.clamp(40.0, 150.0),
              onChanged: (v) => widget.onProfileChanged(
                p.copyWith(riderMassKg: (v * 2).round() / 2.0),
              ),
            ),
            _SliderRow(
              sliderKey: const Key('settings_bike_weight_slider'),
              label: l10n.settingsBikeWeight,
              valueText: '${p.bikeMassKg.toStringAsFixed(1)} kg',
              min: 5.0,
              max: 20.0,
              divisions: 30,
              value: p.bikeMassKg.clamp(5.0, 20.0),
              onChanged: (v) => widget.onProfileChanged(
                p.copyWith(bikeMassKg: (v * 2).round() / 2.0),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              l10n.settingsBikeType,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: BikeTypePreset.values
                  .map(
                    (type) => ChoiceChip(
                      key: Key('bike_type_${type.name}'),
                      label: Text(type.localizedLabel(l10n)),
                      selected: widget.bikeType == type,
                      onSelected: (selected) {
                        if (selected) widget.onBikeTypeChanged(type);
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.settingsRidingPosition,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: RidingPositionPreset.values
                  .map(
                    (pos) => ChoiceChip(
                      key: Key('riding_pos_${pos.name}'),
                      label: Text(pos.localizedLabel(l10n)),
                      selected: widget.ridingPosition == pos,
                      onSelected: (selected) {
                        if (selected) widget.onRidingPositionChanged(pos);
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            _SliderRow(
              sliderKey: const Key('settings_cda_slider'),
              label: l10n.settingsAeroCda,
              valueText: '${p.dragAreaCdaM2.toStringAsFixed(2)} m²',
              min: 0.18,
              max: 0.55,
              divisions: 37,
              value: p.dragAreaCdaM2.clamp(0.18, 0.55),
              onChanged: (v) => widget.onProfileChanged(
                p.copyWith(dragAreaCdaM2: (v * 100).round() / 100.0),
              ),
            ),
            _SliderRow(
              sliderKey: const Key('settings_crr_slider'),
              label: l10n.settingsRollingCrr,
              valueText: p.rollingResistanceCrr.toStringAsFixed(4),
              min: 0.0020,
              max: 0.0150,
              divisions: 26,
              value: p.rollingResistanceCrr.clamp(0.0020, 0.0150),
              onChanged: (v) => widget.onProfileChanged(
                p.copyWith(rollingResistanceCrr: (v * 10000).round() / 10000.0),
              ),
            ),
            _SliderRow(
              sliderKey: const Key('settings_wheel_slider'),
              label: l10n.settingsWheelCirc,
              valueText: '${p.wheelCircumferenceM.toStringAsFixed(3)} m',
              min: 1.900,
              max: 2.400,
              divisions: 50,
              value: p.wheelCircumferenceM.clamp(1.900, 2.400),
              onChanged: (v) => widget.onProfileChanged(
                p.copyWith(wheelCircumferenceM: (v * 1000).round() / 1000.0),
              ),
            ),
            const Divider(height: 20),
            _SliderRow(
              sliderKey: const Key('settings_ftp_slider'),
              label: l10n.settingsFtp,
              valueText: '${p.ftpWatts.round()} W',
              min: 80.0,
              max: 500.0,
              divisions: 84,
              value: p.ftpWatts.clamp(80.0, 500.0),
              onChanged: (v) => widget.onProfileChanged(
                p.copyWith(ftpWatts: (v / 5).round() * 5.0),
              ),
            ),
            _SliderRow(
              sliderKey: const Key('settings_max_hr_slider'),
              label: l10n.settingsMaxHr,
              valueText: '${p.maxHeartRateBpm} bpm',
              min: 120.0,
              max: 220.0,
              divisions: 100,
              value: p.maxHeartRateBpm.toDouble().clamp(120.0, 220.0),
              onChanged: (v) => widget.onProfileChanged(
                p.copyWith(maxHeartRateBpm: v.round()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBleDevicesCard(
    AppLocalizations l10n,
    BleHardwareController ble,
  ) {
    final String statusLabel;
    final Color statusColor;
    if (ble.isScanning) {
      statusLabel = l10n.bleStatusScanning;
      statusColor = AppColors.primary;
    } else {
      switch (ble.readiness.status) {
        case BleReadinessStatus.ready:
          statusLabel = l10n.bleStatusReady;
          statusColor = AppColors.positive;
        case BleReadinessStatus.bluetoothOff:
          statusLabel = l10n.bleStatusOff;
          statusColor = AppColors.power;
        case BleReadinessStatus.permissionDenied:
        case BleReadinessStatus.unauthorized:
          statusLabel = l10n.bleStatusPermissionDenied;
          statusColor = AppColors.heartRate;
        case BleReadinessStatus.unsupported:
          statusLabel = l10n.bleStatusUnsupported;
          statusColor = AppColors.textSecondary;
        case BleReadinessStatus.error:
          statusLabel = l10n.bleStatusError;
          statusColor = AppColors.heartRate;
      }
    }

    final connected = ble.connectedDevices;
    final connectedIds = connected.map((d) => d.deviceId.toLowerCase()).toSet();
    final seenDiscovered = <String>{};
    final discovered = ble.discoveredDevices.where((d) {
      final normId = d.deviceId.toLowerCase();
      if (connectedIds.contains(normId)) return false;
      return seenDiscovered.add(normId);
    }).toList(growable: false);

    return Card(
      key: const Key('settings_ble_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.bluetooth_searching, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        l10n.settingsBleCardTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                Chip(
                  key: const Key('settings_ble_status_chip'),
                  label: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  key: const Key('settings_ble_scan_btn'),
                  onPressed: () {
                    if (ble.isScanning) {
                      unawaited(ble.stopScan());
                    } else {
                      unawaited(ble.startScan());
                    }
                  },
                  icon: Icon(
                    ble.isScanning ? Icons.stop : Icons.bluetooth_searching,
                    size: 18,
                  ),
                  label: Text(ble.isScanning ? l10n.btnStopScan : l10n.btnScanBle),
                ),
                FilterChip(
                  key: const Key('settings_ble_show_all_chip'),
                  label: Text(l10n.settingsBleShowAll),
                  selected: ble.showAllDevices,
                  onSelected: (selected) {
                    ble.setShowAllDevices(selected);
                    if (ble.isScanning) {
                      unawaited(ble.startScan(includeAll: selected));
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              key: const Key('settings_ble_autoreconnect_switch'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                l10n.settingsBleAutoReconnect,
                style: const TextStyle(fontSize: 13),
              ),
              value: ble.autoReconnect,
              onChanged: ble.setAutoReconnect,
            ),
            if (ble.lastError != null && ble.lastError!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.heartRate.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  ble.lastError!,
                  style: const TextStyle(fontSize: 12, color: AppColors.heartRate),
                ),
              ),
            ],
            if (connected.isEmpty && discovered.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                l10n.settingsBleEmptyHint,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (connected.isNotEmpty) ...[
              const Divider(height: 20),
              for (final dev in connected)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        dev.isReconnecting
                            ? Icons.sync
                            : Icons.bluetooth_connected,
                        size: 18,
                        color: dev.isReconnecting
                            ? AppColors.power
                            : AppColors.positive,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              dev.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              children: [
                                if (dev.roles.isNotEmpty)
                                  Text(
                                    dev.roles
                                        .map((r) => r.localizedLabel(l10n))
                                        .join(' · '),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                if (dev.isReconnecting)
                                  Text(
                                    l10n.settingsBleReconnecting(
                                      dev.reconnectAttempt,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.power,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: Key('ble_disconnect_${dev.deviceId}'),
                        onPressed: () =>
                            unawaited(ble.disconnectDevice(dev.deviceId)),
                        child: Text(l10n.btnDisconnect),
                      ),
                    ],
                  ),
                ),
            ],
            if (discovered.isNotEmpty) ...[
              const Divider(height: 20),
              for (final dev in discovered)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.bluetooth,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              dev.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              children: [
                                if (dev.rssi != null)
                                  Text(
                                    '${dev.rssi} dBm',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                if (dev.roles.isNotEmpty)
                                  Text(
                                    dev.roles
                                        .map((r) => r.localizedLabel(l10n))
                                        .join(' · '),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.primary,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        key: Key('ble_connect_${dev.deviceId}'),
                        onPressed: () => unawaited(ble.connectDevice(dev)),
                        child: Text(l10n.btnConnect),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTrainerConnectionCard(
    AppLocalizations l10n,
    BleHardwareController? ble,
  ) {
    final c = widget.connectorInfo;
    final profiles = widget.quirkProfiles;
    final validSelectedId = profiles.any((p) => p.id == _selectedProfileId)
        ? _selectedProfileId
        : (profiles.isNotEmpty ? profiles.first.id : null);
    final isLiveTrainer = ble?.connectedTrainer != null;

    return Card(
      key: const Key('settings_trainer_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.bluetooth_connected,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        l10n.settingsTrainerCardTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Chip(
                      label: Text(
                        isLiveTrainer
                            ? l10n.settingsLiveBadge
                            : l10n.settingsSimOnlyBadge,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isLiveTrainer
                              ? AppColors.positive
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                    if (c != null)
                      Chip(
                        label: Text(
                          c.activeProtocol,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              l10n.settingsTrainerBleNote,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            if (profiles.isNotEmpty) ...[
              Text(
                l10n.settingsTrainerProfile,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          key: const Key('settings_trainer_dropdown'),
                          isExpanded: true,
                          value: validSelectedId,
                          dropdownColor: AppColors.surfaceAlt,
                          items: profiles
                              .map(
                                (prof) => DropdownMenuItem<String>(
                                  value: prof.id,
                                  child: Text(
                                    '${prof.modelName} (${prof.brand})',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            if (id == null) return;
                            setState(() {
                              _selectedProfileId = id;
                              _profilePickerDirty = true;
                            });
                          },
                        ),
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    key: const Key('settings_connect_trainer_btn'),
                    onPressed: validSelectedId == null
                        ? null
                        : () {
                            final chosen = profiles.firstWhere(
                              (p) => p.id == validSelectedId,
                            );
                            setState(() {
                              _profilePickerDirty = false;
                              _overridesDirty = false;
                            });
                            widget.onConnectTrainerProfile(chosen);
                          },
                    icon: const Icon(Icons.link, size: 18),
                    label: Text(l10n.btnConnectTrainer),
                  ),
                ],
              ),
            ],
            if (c != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Chip(
                    label: Text('${l10n.settingsActiveProtocol}: ${c.activeProtocol}'),
                  ),
                  Chip(
                    label: Text('${l10n.debugKvProfileId}: ${c.matchedProfileId}'),
                  ),
                  Chip(
                    label: Text(
                      '${l10n.debugKvCapabilities}: ${c.capabilities.toSummaryString()}',
                    ),
                  ),
                ],
              ),
            ],
            const Divider(height: 24),
            Text(
              l10n.settingsQuirkOverrides,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            _SliderRow(
              sliderKey: const Key('settings_min_period_slider'),
              label: l10n.settingsMinPeriod,
              valueText: '$_minPeriodMs ms',
              min: 100,
              max: 2000,
              divisions: 38,
              value: _minPeriodMs.toDouble(),
              onChanged: (v) => setState(() {
                _minPeriodMs = (v / 50).round() * 50;
                _overridesDirty = true;
              }),
            ),
            _SliderRow(
              sliderKey: const Key('settings_erg_lag_slider'),
              label: l10n.settingsErgLag,
              valueText: '${_ergLagSeconds.toStringAsFixed(1)} s',
              min: 0.5,
              max: 6.0,
              divisions: 55,
              value: _ergLagSeconds,
              onChanged: (v) => setState(() {
                _ergLagSeconds = (v * 10).round() / 10.0;
                _overridesDirty = true;
              }),
            ),
            _SliderRow(
              sliderKey: const Key('settings_grade_bias_slider'),
              label: l10n.settingsGradeBias,
              valueText: '${_gradeScaleBias.toStringAsFixed(2)}x',
              min: 0.5,
              max: 1.5,
              divisions: 100,
              value: _gradeScaleBias,
              onChanged: (v) => setState(() {
                _gradeScaleBias = (v * 100).round() / 100.0;
                _overridesDirty = true;
              }),
            ),
            SwitchListTile(
              key: const Key('settings_neg_grade_switch'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                l10n.settingsNegGrade,
                style: const TextStyle(fontSize: 13),
              ),
              value: _supportsNegativeGrade,
              onChanged: (v) => setState(() {
                _supportsNegativeGrade = v;
                _overridesDirty = true;
              }),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('settings_apply_overrides_btn'),
                  onPressed: () {
                    setState(() => _overridesDirty = false);
                    widget.onApplyTrainerOverrides(
                      QuirkOverridesInput(
                        minCommandPeriodMs: _minPeriodMs,
                        ergResponseLagSeconds: _ergLagSeconds,
                        gradeScaleBias: _gradeScaleBias,
                        supportsNegativeGrade: _supportsNegativeGrade,
                      ),
                    );
                  },
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text(l10n.btnApplyOverrides),
                ),
                OutlinedButton(
                  key: const Key('settings_reset_overrides_btn'),
                  onPressed: () {
                    setState(() => _overridesDirty = false);
                    widget.onResetTrainerOverrides();
                  },
                  child: Text(l10n.btnResetOverrides),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSensorsCard(
    AppLocalizations l10n,
    BleHardwareController? ble,
  ) {
    final s = widget.sensorConfig;
    final liveHr = ble?.firstConnectedForRole(BleDeviceRole.heartRate);
    final livePm = ble?.firstConnectedForRole(BleDeviceRole.powerMeter);
    final liveCsc = ble?.firstConnectedForRole(BleDeviceRole.cadenceSpeed);
    final liveCore = ble?.firstConnectedForRole(BleDeviceRole.coreTemp);
    final hasAnyLiveSensor =
        liveHr != null || livePm != null || liveCsc != null || liveCore != null;
    final showPowerMatch = s.externalPowerMeterConnected || livePm != null;

    String statusFor(ConnectedBleDevice? liveDev, bool simEnabled) {
      if (liveDev != null) {
        return l10n.sensorStatusLiveConnected(liveDev.name);
      }
      return simEnabled
          ? l10n.sensorStatusConnected
          : l10n.sensorStatusDisconnected;
    }

    return Card(
      key: const Key('settings_sensors_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.sensors, color: AppColors.cadence),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        l10n.settingsSensorsCardTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                Chip(
                  label: Text(
                    hasAnyLiveSensor
                        ? l10n.settingsLiveBadge
                        : l10n.settingsSimOnlyBadge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: hasAnyLiveSensor
                          ? AppColors.positive
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              l10n.settingsSensorsBleNote,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            _SensorTile(
              tileKey: const Key('sensor_hr_switch'),
              icon: Icons.favorite_outline,
              accent: AppColors.heartRate,
              title: l10n.sensorHrTitle,
              subtitle: l10n.sensorHrSubtitle,
              connected: liveHr != null || s.heartRateConnected,
              statusText: statusFor(liveHr, s.heartRateConnected),
              onChanged: liveHr != null
                  ? null
                  : (v) => widget.onSensorConfigChanged(
                        s.copyWith(heartRateConnected: v),
                      ),
            ),
            _SensorTile(
              tileKey: const Key('sensor_pm_switch'),
              icon: Icons.bolt,
              accent: AppColors.power,
              title: l10n.sensorPmTitle,
              subtitle: l10n.sensorPmSubtitle,
              connected: livePm != null || s.externalPowerMeterConnected,
              statusText: statusFor(livePm, s.externalPowerMeterConnected),
              onChanged: livePm != null
                  ? null
                  : (v) => widget.onSensorConfigChanged(
                        s.copyWith(
                          externalPowerMeterConnected: v,
                          powerMatchEnabled: v ? s.powerMatchEnabled : false,
                        ),
                      ),
            ),
            if (showPowerMatch)
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: SwitchListTile(
                  key: const Key('sensor_powermatch_switch'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    l10n.sensorPowerMatchTitle,
                    style: const TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    l10n.sensorPowerMatchSubtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  value: s.powerMatchEnabled,
                  onChanged: (v) => widget.onSensorConfigChanged(
                    s.copyWith(powerMatchEnabled: v),
                  ),
                ),
              ),
            _SensorTile(
              tileKey: const Key('sensor_csc_switch'),
              icon: Icons.speed,
              accent: AppColors.cadence,
              title: l10n.sensorCscTitle,
              subtitle: l10n.sensorCscSubtitle,
              connected: liveCsc != null || s.cadenceSpeedConnected,
              statusText: statusFor(liveCsc, s.cadenceSpeedConnected),
              onChanged: liveCsc != null
                  ? null
                  : (v) => widget.onSensorConfigChanged(
                        s.copyWith(cadenceSpeedConnected: v),
                      ),
            ),
            _SensorTile(
              tileKey: const Key('sensor_core_switch'),
              icon: Icons.thermostat,
              accent: AppColors.thermal,
              title: l10n.sensorCoreTitle,
              subtitle: l10n.sensorCoreSubtitle,
              connected: liveCore != null || s.coreTempConnected,
              statusText: statusFor(liveCore, s.coreTempConnected),
              onChanged: liveCore != null
                  ? null
                  : (v) => widget.onSensorConfigChanged(
                        s.copyWith(coreTempConnected: v),
                      ),
            ),
            _SensorTile(
              tileKey: const Key('sensor_pitch_switch'),
              icon: Icons.terrain,
              accent: AppColors.pacer,
              title: l10n.sensorPitchTitle,
              subtitle: l10n.sensorPitchSubtitle,
              connected: s.smartPitchConnected,
              statusText: s.smartPitchConnected
                  ? l10n.sensorStatusConnected
                  : l10n.sensorStatusDisconnected,
              onChanged: (v) => widget.onSensorConfigChanged(
                s.copyWith(smartPitchConnected: v),
              ),
            ),
            _SensorTile(
              tileKey: const Key('sensor_fan_switch'),
              icon: Icons.air,
              accent: AppColors.positive,
              title: l10n.sensorFanTitle,
              subtitle: l10n.sensorFanSubtitle,
              connected: s.smartFanConnected,
              statusText: s.smartFanConnected
                  ? l10n.sensorStatusConnected
                  : l10n.sensorStatusDisconnected,
              onChanged: (v) => widget.onSensorConfigChanged(
                s.copyWith(smartFanConnected: v),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    this.sliderKey,
    required this.label,
    required this.valueText,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    required this.onChanged,
  });

  final Key? sliderKey;
  final String label;
  final String valueText;
  final double min;
  final double max;
  final int divisions;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final slider = Slider(
      key: sliderKey,
      min: min,
      max: max,
      divisions: divisions,
      value: value.clamp(min, max),
      onChanged: onChanged,
    );
    final labelWidget = Text(
      label,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 12.5,
        color: AppColors.textSecondary,
      ),
    );
    final valueWidget = Text(
      valueText,
      textAlign: TextAlign.right,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 460) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: labelWidget),
                    const SizedBox(width: 8),
                    valueWidget,
                  ],
                ),
                slider,
              ],
            ),
          );
        }
        return Row(
          children: [
            SizedBox(width: 148, child: labelWidget),
            Expanded(child: slider),
            SizedBox(width: 72, child: valueWidget),
          ],
        );
      },
    );
  }
}

class _SensorTile extends StatelessWidget {
  const _SensorTile({
    this.tileKey,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.connected,
    required this.statusText,
    required this.onChanged,
  });

  final Key? tileKey;
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool connected;
  final String statusText;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      key: tileKey,
      contentPadding: EdgeInsets.zero,
      secondary: Icon(icon, color: connected ? accent : AppColors.textSecondary),
      title: Text(
        title,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '$subtitle  •  $statusText',
        style: TextStyle(
          fontSize: 11.5,
          color: connected ? accent : AppColors.textSecondary,
        ),
      ),
      value: connected,
      onChanged: onChanged,
    );
  }
}
