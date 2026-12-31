//! JSON-driven per-brand/model [`DeviceQuirkProfile`] registry with user overrides
//! and automatic name/service-based profile resolution.

use crate::transport::{UUID_FTMS_SERVICE, UUID_TACX_FEC_SERVICE, UUID_WAHOO_LEGACY_CONTROL};
use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Preferred wire protocol expressed by a device quirk profile or user override.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum TrainerProtocolPreference {
    #[default]
    Auto,
    Ftms,
    TacxFec,
    WahooLegacy,
    VirtualPowerReadOnly,
}

/// Known hardware timing, protocol, and gradient quirks across direct-drive and
/// wheel-on trainers. Preserves original constructor helpers while adding rich
/// registry metadata defaulted via `#[serde(default)]`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DeviceQuirkProfile {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub brand: String,
    pub model_name: String,
    #[serde(default)]
    pub name_patterns: Vec<String>,
    #[serde(default)]
    pub preferred_protocol: TrainerProtocolPreference,
    pub prefers_tacx_fec: bool,
    pub min_command_period_ms: i64,
    pub grade_scale_bias: f64,
    pub supports_negative_grade: bool,
    pub requires_control_reset_on_reconnect: bool,
    pub erg_response_lag_seconds: f64,
    #[serde(default = "default_max_watts")]
    pub max_supported_watts: u16,
    #[serde(default)]
    pub min_supported_watts: u16,
    #[serde(default)]
    pub supports_road_feel: bool,
    #[serde(default)]
    pub invert_cadence_flag_quirk: bool,
}

fn default_max_watts() -> u16 {
    2000
}

impl DeviceQuirkProfile {
    pub fn tacx_neo_2t() -> Self {
        Self {
            id: "tacx-neo-2t".into(),
            brand: "Garmin / Tacx".into(),
            model_name: "Tacx NEO 2T".into(),
            name_patterns: vec!["tacx neo 2t".into(), "neo 2t".into(), "tacx neo".into()],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 333,
            grade_scale_bias: 1.0,
            supports_negative_grade: true, // motorized downhill drive
            requires_control_reset_on_reconnect: true,
            erg_response_lag_seconds: 1.5,
            max_supported_watts: 2200,
            min_supported_watts: 0,
            supports_road_feel: true,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn tacx_flux() -> Self {
        Self {
            id: "tacx-flux".into(),
            brand: "Garmin / Tacx".into(),
            model_name: "Tacx Flux".into(),
            name_patterns: vec!["tacx flux".into(), "flux s".into(), "flux 2".into()],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 500,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: true,
            erg_response_lag_seconds: 2.2,
            max_supported_watts: 2000,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn tacx_legacy_fec() -> Self {
        Self {
            id: "tacx-legacy-fec".into(),
            brand: "Garmin / Tacx".into(),
            model_name: "Tacx Vortex / Bushido / Genius (FE-C)".into(),
            name_patterns: vec![
                "tacx vortex".into(),
                "tacx bushido".into(),
                "tacx genius".into(),
                "vortex".into(),
                "bushido".into(),
                "genius".into(),
            ],
            preferred_protocol: TrainerProtocolPreference::TacxFec,
            prefers_tacx_fec: true,
            min_command_period_ms: 500,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 2.8,
            max_supported_watts: 1400,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn elite_justo_2() -> Self {
        Self {
            id: "elite-justo-2".into(),
            brand: "Elite".into(),
            model_name: "Elite Justo 2".into(),
            name_patterns: vec!["justo 2".into(), "justo".into()],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 333,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 1.8,
            max_supported_watts: 2300,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn elite_direto_xr() -> Self {
        Self {
            id: "elite-direto-xr".into(),
            brand: "Elite".into(),
            model_name: "Elite Direto XR".into(),
            name_patterns: vec!["direto xr".into(), "direto".into()],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 400,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 2.5,
            max_supported_watts: 2300,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn elite_suito_avanti_rivo() -> Self {
        Self {
            id: "elite-suito-avanti-rivo".into(),
            brand: "Elite".into(),
            model_name: "Elite Suito / Avanti / Rivo".into(),
            name_patterns: vec!["suito".into(), "avanti".into(), "rivo".into()],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 400,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 2.1,
            max_supported_watts: 1900,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn wahoo_kickr_ftms() -> Self {
        Self {
            id: "wahoo-kickr-ftms".into(),
            brand: "Wahoo".into(),
            model_name: "Wahoo KICKR (FTMS)".into(),
            name_patterns: vec![
                "wahoo kickr".into(),
                "kickr core".into(),
                "kickr move".into(),
                "kickr bike".into(),
                "kickr".into(),
            ],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 333,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 1.4,
            max_supported_watts: 2200,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn wahoo_kickr_legacy() -> Self {
        Self {
            id: "wahoo-kickr-legacy".into(),
            brand: "Wahoo".into(),
            model_name: "Wahoo KICKR / SNAP (Legacy)".into(),
            name_patterns: vec![
                "wahoo kickr legacy".into(),
                "wahoo kickr snap".into(),
                "wahoo kickr 1".into(),
                "kickr legacy".into(),
                "kickr snap".into(),
                "kickr 1".into(),
            ],
            preferred_protocol: TrainerProtocolPreference::WahooLegacy,
            prefers_tacx_fec: false,
            min_command_period_ms: 500,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 2.3,
            max_supported_watts: 1500,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn jetblack_victory() -> Self {
        Self {
            id: "jetblack-victory".into(),
            brand: "JetBlack".into(),
            model_name: "JetBlack Victory".into(),
            name_patterns: vec!["jetblack".into(), "victory".into()],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 333,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 1.6,
            max_supported_watts: 1800,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn saris_h3() -> Self {
        Self {
            id: "saris-h3".into(),
            brand: "Saris".into(),
            model_name: "Saris H3 / Hammer".into(),
            name_patterns: vec!["saris h3".into(), "saris h4".into(), "hammer".into()],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 500,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 2.0,
            max_supported_watts: 2000,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn magene_thinkrider() -> Self {
        Self {
            id: "magene-thinkrider".into(),
            brand: "Magene / ThinkRider".into(),
            model_name: "Magene / ThinkRider FTMS".into(),
            name_patterns: vec![
                "magene".into(),
                "thinkrider x5".into(),
                "thinkrider".into(),
                "t300".into(),
            ],
            preferred_protocol: TrainerProtocolPreference::Ftms,
            prefers_tacx_fec: false,
            min_command_period_ms: 500,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 2.4,
            max_supported_watts: 2500,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: true,
        }
    }

    pub fn generic_ftms() -> Self {
        Self {
            id: "generic-ftms".into(),
            brand: "Generic".into(),
            model_name: "Generic FTMS Trainer".into(),
            name_patterns: Vec::new(),
            preferred_protocol: TrainerProtocolPreference::Auto,
            prefers_tacx_fec: false,
            min_command_period_ms: 500,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 2.0,
            max_supported_watts: 2000,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }

    pub fn classic_fluid_virtual_power() -> Self {
        Self {
            id: "classic-fluid-virtual-power".into(),
            brand: "Generic".into(),
            model_name: "Classic Fluid (Virtual Power)".into(),
            name_patterns: vec![
                "kurt kinetic".into(),
                "kinetic road".into(),
                "blue matic".into(),
                "qubo fluid".into(),
                "classic fluid".into(),
            ],
            preferred_protocol: TrainerProtocolPreference::VirtualPowerReadOnly,
            prefers_tacx_fec: false,
            min_command_period_ms: 1000,
            grade_scale_bias: 1.0,
            supports_negative_grade: false,
            requires_control_reset_on_reconnect: false,
            erg_response_lag_seconds: 3.0,
            max_supported_watts: 1500,
            min_supported_watts: 0,
            supports_road_feel: false,
            invert_cadence_flag_quirk: false,
        }
    }
}

/// User-supplied runtime overrides applied on top of a resolved [`DeviceQuirkProfile`].
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct QuirkOverrides {
    #[serde(default)]
    pub preferred_protocol: Option<TrainerProtocolPreference>,
    #[serde(default)]
    pub min_command_period_ms: Option<i64>,
    #[serde(default)]
    pub erg_response_lag_seconds: Option<f64>,
    #[serde(default)]
    pub grade_scale_bias: Option<f64>,
    #[serde(default)]
    pub supports_negative_grade: Option<bool>,
}

impl QuirkOverrides {
    /// Applies valid, bounded override fields to a base profile. Non-finite or
    /// nonsensical numeric values are ignored rather than corrupting control loops.
    pub fn apply_to(&self, base: &DeviceQuirkProfile) -> DeviceQuirkProfile {
        let mut out = base.clone();
        if let Some(pref) = self.preferred_protocol {
            out.preferred_protocol = pref;
            out.prefers_tacx_fec = pref == TrainerProtocolPreference::TacxFec;
        }
        if let Some(period_ms) = self.min_command_period_ms {
            out.min_command_period_ms = period_ms.clamp(100, 5_000);
        }
        if let Some(lag_s) = self.erg_response_lag_seconds {
            if lag_s.is_finite() {
                out.erg_response_lag_seconds = lag_s.clamp(0.1, 10.0);
            }
        }
        if let Some(bias) = self.grade_scale_bias {
            if bias.is_finite() {
                out.grade_scale_bias = bias.clamp(0.2, 2.0);
            }
        }
        if let Some(neg) = self.supports_negative_grade {
            out.supports_negative_grade = neg;
        }
        out
    }
}

#[derive(Debug, Error)]
pub enum QuirkRegistryError {
    #[error("failed to parse device quirk registry JSON: {0}")]
    Json(#[from] serde_json::Error),
    #[error("invalid quirk profile '{id}': {reason}")]
    InvalidProfile { id: String, reason: String },
}

/// JSON-serializable catalog of trainer quirk profiles.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DeviceQuirkRegistry {
    pub schema_version: u32,
    pub profiles: Vec<DeviceQuirkProfile>,
}

impl Default for DeviceQuirkRegistry {
    fn default() -> Self {
        Self::default_registry()
    }
}

impl DeviceQuirkRegistry {
    /// Returns the built-in 13-profile registry covering major trainer brands
    /// plus generic FTMS and classic virtual-power fallbacks.
    pub fn default_registry() -> Self {
        Self {
            schema_version: 1,
            profiles: vec![
                DeviceQuirkProfile::tacx_neo_2t(),
                DeviceQuirkProfile::tacx_flux(),
                DeviceQuirkProfile::tacx_legacy_fec(),
                DeviceQuirkProfile::elite_justo_2(),
                DeviceQuirkProfile::elite_direto_xr(),
                DeviceQuirkProfile::elite_suito_avanti_rivo(),
                DeviceQuirkProfile::wahoo_kickr_ftms(),
                DeviceQuirkProfile::wahoo_kickr_legacy(),
                DeviceQuirkProfile::jetblack_victory(),
                DeviceQuirkProfile::saris_h3(),
                DeviceQuirkProfile::magene_thinkrider(),
                DeviceQuirkProfile::generic_ftms(),
                DeviceQuirkProfile::classic_fluid_virtual_power(),
            ],
        }
    }

    /// Parses and validates a custom or community-maintained quirk registry from JSON.
    pub fn from_json_str(json: &str) -> Result<Self, QuirkRegistryError> {
        let registry: Self = serde_json::from_str(json)?;
        for profile in &registry.profiles {
            if profile.min_supported_watts > profile.max_supported_watts {
                return Err(QuirkRegistryError::InvalidProfile {
                    id: profile.id.clone(),
                    reason: format!(
                        "min_supported_watts ({}) > max_supported_watts ({})",
                        profile.min_supported_watts, profile.max_supported_watts
                    ),
                });
            }
            if profile.min_command_period_ms <= 0 {
                return Err(QuirkRegistryError::InvalidProfile {
                    id: profile.id.clone(),
                    reason: format!(
                        "min_command_period_ms must be > 0, got {}",
                        profile.min_command_period_ms
                    ),
                });
            }
            if !profile.grade_scale_bias.is_finite() || profile.grade_scale_bias <= 0.0 {
                return Err(QuirkRegistryError::InvalidProfile {
                    id: profile.id.clone(),
                    reason: format!(
                        "grade_scale_bias must be finite and > 0, got {}",
                        profile.grade_scale_bias
                    ),
                });
            }
            if !profile.erg_response_lag_seconds.is_finite()
                || profile.erg_response_lag_seconds < 0.0
            {
                return Err(QuirkRegistryError::InvalidProfile {
                    id: profile.id.clone(),
                    reason: format!(
                        "erg_response_lag_seconds must be finite and >= 0, got {}",
                        profile.erg_response_lag_seconds
                    ),
                });
            }
        }
        Ok(registry)
    }

    /// Serializes the registry as formatted JSON for export or inspection.
    pub fn to_json_pretty(&self) -> Result<String, QuirkRegistryError> {
        Ok(serde_json::to_string_pretty(self)?)
    }

    pub fn profiles(&self) -> &[DeviceQuirkProfile] {
        &self.profiles
    }

    /// Resolves the best matching [`DeviceQuirkProfile`] using longest
    /// case-insensitive pattern match across `device_name` and optional
    /// `manufacturer`. Falls back to `generic-ftms` when a controllable trainer
    /// service UUID is advertised, or `classic-fluid-virtual-power` otherwise.
    pub fn resolve(
        &self,
        device_name: &str,
        manufacturer: Option<&str>,
        advertised_services: &[&str],
    ) -> DeviceQuirkProfile {
        let name_lc = device_name.to_ascii_lowercase();
        let combined_lc = match manufacturer {
            Some(m) if !m.trim().is_empty() => format!("{} {name_lc}", m.to_ascii_lowercase()),
            _ => name_lc.clone(),
        };

        let mut best: Option<(usize, &DeviceQuirkProfile)> = None;
        for profile in &self.profiles {
            for pattern in &profile.name_patterns {
                let pat = pattern.to_ascii_lowercase();
                if pat.is_empty() {
                    continue;
                }
                if name_lc.contains(&pat) || combined_lc.contains(&pat) {
                    let score = pat.len();
                    if best.is_none_or(|(best_score, _)| score > best_score) {
                        best = Some((score, profile));
                    }
                }
            }
        }
        if let Some((_, profile)) = best {
            return profile.clone();
        }

        let has_controllable_service = advertised_services.iter().any(|uuid| {
            let u = uuid.to_ascii_lowercase();
            u == UUID_FTMS_SERVICE || u == UUID_TACX_FEC_SERVICE || u == UUID_WAHOO_LEGACY_CONTROL
        });
        if has_controllable_service {
            self.profiles
                .iter()
                .find(|p| p.id == "generic-ftms")
                .cloned()
                .unwrap_or_else(DeviceQuirkProfile::generic_ftms)
        } else {
            self.profiles
                .iter()
                .find(|p| p.id == "classic-fluid-virtual-power")
                .cloned()
                .unwrap_or_else(DeviceQuirkProfile::classic_fluid_virtual_power)
        }
    }
}
