import 'package:material_ui/material_ui.dart';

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
