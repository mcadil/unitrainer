import 'package:material_ui/material_ui.dart';

import '../hardware/ble_uuids.dart';
import '../models/ride_models.dart';
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

/// Localization delegates compatible with Flutter 3.50's `material_ui` package
/// (providing Material, Cupertino, Widgets, and UniTrainer `en`/`cs` strings).
const List<LocalizationsDelegate<dynamic>> unitrainerLocalizationsDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

/// Convenience accessor for [AppLocalizations] on any [BuildContext].
extension BuildContextL10n on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// Localized display helpers for shared UI enums.
extension SmoothnessPresetL10n on SmoothnessPreset {
  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case SmoothnessPreset.silk:
        return l10n.presetSilk;
      case SmoothnessPreset.natural:
        return l10n.presetNatural;
      case SmoothnessPreset.crisp:
        return l10n.presetCrisp;
    }
  }
}

extension FanModeOptionL10n on FanModeOption {
  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case FanModeOption.cooling:
        return l10n.fanModeCooling;
      case FanModeOption.heatAcclimation:
        return l10n.fanModeHeatAcclimation;
    }
  }
}

extension CustomBlockTypeL10n on CustomBlockType {
  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case CustomBlockType.warmupRamp:
        return l10n.blockTypeWarmupRamp;
      case CustomBlockType.steady:
        return l10n.blockTypeSteady;
      case CustomBlockType.cooldownRamp:
        return l10n.blockTypeCooldownRamp;
      case CustomBlockType.freeRideSlope:
        return l10n.blockTypeFreeRideSlope;
      case CustomBlockType.repeat:
        return l10n.blockTypeRepeat;
    }
  }
}

extension BikeTypePresetL10n on BikeTypePreset {
  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case BikeTypePreset.road:
        return l10n.bikeTypeRoad;
      case BikeTypePreset.tt:
        return l10n.bikeTypeTt;
      case BikeTypePreset.gravel:
        return l10n.bikeTypeGravel;
      case BikeTypePreset.mtb:
        return l10n.bikeTypeMtb;
    }
  }
}

extension RidingPositionPresetL10n on RidingPositionPreset {
  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case RidingPositionPreset.tops:
        return l10n.posTops;
      case RidingPositionPreset.hoods:
        return l10n.posHoods;
      case RidingPositionPreset.drops:
        return l10n.posDrops;
      case RidingPositionPreset.aero:
        return l10n.posAero;
    }
  }
}

extension BleDeviceRoleL10n on BleDeviceRole {
  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case BleDeviceRole.smartTrainer:
        return l10n.bleRoleTrainer;
      case BleDeviceRole.heartRate:
        return l10n.bleRoleHr;
      case BleDeviceRole.powerMeter:
        return l10n.bleRolePower;
      case BleDeviceRole.cadenceSpeed:
        return l10n.bleRoleCsc;
      case BleDeviceRole.coreTemp:
        return l10n.bleRoleCore;
    }
  }
}
