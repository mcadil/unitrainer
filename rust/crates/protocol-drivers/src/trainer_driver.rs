//! Universal trainer protocol negotiation, multi-source telemetry fusion, and
//! live connector diagnostics.

use crate::ftms::{FtmsCommand, FtmsControlQueue};
use crate::quirk_registry::{
    DeviceQuirkProfile, DeviceQuirkRegistry, QuirkOverrides, TrainerProtocolPreference,
};
use crate::tacx_fec::{encode_fec_page49_target_power, encode_fec_page51_track_resistance};
use crate::transport::{
    GattTransport, ProtocolError, UUID_FTMS_CONTROL_POINT, UUID_FTMS_SERVICE,
    UUID_TACX_FEC_SERVICE, UUID_TACX_FEC_TX_WRITE, UUID_WAHOO_LEGACY_CONTROL,
};
use crate::virtual_power::VirtualPowerCurve;
use crate::wahoo_legacy::{
    encode_wahoo_set_erg_power, encode_wahoo_set_resistance_mode, encode_wahoo_set_sim_grade,
};
use serde::{Deserialize, Serialize};

/// Active wire protocol selected by [`UniversalTrainerConnector::negotiate`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TrainerProtocol {
    Ftms,
    TacxFec,
    WahooLegacy,
    VirtualPowerReadOnly,
}

/// Capabilities exposed by the negotiated protocol and device quirk profile.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrainerCapabilities {
    pub supports_erg: bool,
    pub supports_sim_grade: bool,
    pub supports_resistance: bool,
    pub supports_negative_grade: bool,
    pub supports_road_feel: bool,
    pub read_only_virtual_power: bool,
}

/// BLE advertisement/GATT discovery snapshot fed into protocol negotiation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiscoveredTrainer {
    pub device_name: String,
    #[serde(default)]
    pub manufacturer: Option<String>,
    #[serde(default)]
    pub advertised_service_uuids: Vec<String>,
    #[serde(default)]
    pub characteristic_uuids: Vec<String>,
}

/// Source contributing a fused telemetry metric.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TelemetrySource {
    ExternalPowerMeter,
    TrainerFtms,
    SpeedSensorVirtualPower,
    None,
}

/// Unified telemetry frame produced by [`fuse_telemetry`].
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct FusedTelemetry {
    pub power_watts: Option<f64>,
    pub power_source: TelemetrySource,
    pub cadence_rpm: Option<f64>,
    pub speed_mps: Option<f64>,
}

/// Fuses readings from FTMS Indoor Bike Data (`0x2AD2`), external Cycling Power
/// (`0x2A63`), and Speed/Cadence (`0x2A5B`) + optional [`VirtualPowerCurve`].
///
/// Priority:
/// - Power: external `CPS` (when `prefer_external_power_meter` is true) →
///   FTMS `0x2AD2` → external `CPS` → `CSC` speed via `VirtualPowerCurve`.
/// - Cadence: external `CPS`/dedicated cadence → FTMS cadence.
/// - Speed: FTMS speed (`km/h / 3.6`) → `CSC` wheel speed.
///
/// Note: many independent sensor inputs are intentionally positional; a struct would just move the noise.
#[allow(clippy::too_many_arguments)]
pub fn fuse_telemetry(
    ftms_power_watts: Option<f64>,
    ftms_cadence_rpm: Option<f64>,
    ftms_speed_kmh: Option<f64>,
    external_cps_power_watts: Option<f64>,
    external_cadence_rpm: Option<f64>,
    csc_speed_mps: Option<f64>,
    virtual_power_curve: Option<&VirtualPowerCurve>,
    prefer_external_power_meter: bool,
) -> FusedTelemetry {
    let finite = |o: Option<f64>| o.filter(|v| v.is_finite() && *v >= 0.0);
    let ext_p = finite(external_cps_power_watts);
    let ftms_p = finite(ftms_power_watts);
    let csc_v = finite(csc_speed_mps);
    let ftms_v = finite(ftms_speed_kmh).map(|kmh| kmh / 3.6);

    let (power_watts, power_source) = if prefer_external_power_meter && ext_p.is_some() {
        (ext_p, TelemetrySource::ExternalPowerMeter)
    } else if ftms_p.is_some() {
        (ftms_p, TelemetrySource::TrainerFtms)
    } else if ext_p.is_some() {
        (ext_p, TelemetrySource::ExternalPowerMeter)
    } else if let (Some(v), Some(curve)) = (csc_v, virtual_power_curve) {
        (
            Some(curve.estimate_power_watts(v)),
            TelemetrySource::SpeedSensorVirtualPower,
        )
    } else {
        (None, TelemetrySource::None)
    };

    let cadence_rpm = finite(external_cadence_rpm).or_else(|| finite(ftms_cadence_rpm));
    let speed_mps = ftms_v.or(csc_v);

    FusedTelemetry {
        power_watts,
        power_source,
        cadence_rpm,
        speed_mps,
    }
}

/// Serializable diagnostic snapshot surfaced in `app-runtime` and Flutter debug UI.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ConnectorDebugInfo {
    pub active_protocol: TrainerProtocol,
    pub device_name: String,
    pub matched_profile_id: String,
    pub brand: String,
    pub capabilities: TrainerCapabilities,
    pub has_control: bool,
    pub in_flight_opcode: Option<u8>,
    pub writes_sent: u64,
    pub writes_failed: u64,
    pub last_command_summary: Option<String>,
    pub last_error: Option<String>,
    pub min_command_period_ms: i64,
    pub erg_response_lag_seconds: f64,
    pub grade_scale_bias: f64,
    pub supports_negative_grade: bool,
}

/// Unified control interface across all supported smart and virtual-power trainers.
pub trait TrainerDriver {
    fn set_simulation(
        &mut self,
        wind_speed_mps: f64,
        grade_percent: f64,
        crr: f64,
        cw_kg_m: f64,
        transport: &mut dyn GattTransport,
    ) -> Result<(), ProtocolError>;

    fn set_erg_power(
        &mut self,
        power_watts: f64,
        transport: &mut dyn GattTransport,
    ) -> Result<(), ProtocolError>;

    fn set_resistance(
        &mut self,
        fraction: f64,
        transport: &mut dyn GattTransport,
    ) -> Result<(), ProtocolError>;

    fn debug_info(&self) -> ConnectorDebugInfo;
}

/// Auto-negotiating trainer connector combining [`DeviceQuirkRegistry`],
/// user [`QuirkOverrides`], protocol encoders, FTMS serialization queue, and
/// live diagnostic counters.
#[derive(Debug)]
pub struct UniversalTrainerConnector {
    pub active_protocol: TrainerProtocol,
    pub device_name: String,
    pub discovered: DiscoveredTrainer,
    base_profile: DeviceQuirkProfile,
    pub profile: DeviceQuirkProfile,
    pub capabilities: TrainerCapabilities,
    pub virtual_power_curve: Option<VirtualPowerCurve>,
    pub ftms_queue: FtmsControlQueue,
    has_control: bool,
    writes_sent: u64,
    writes_failed: u64,
    last_command_summary: Option<String>,
    last_error: Option<String>,
}

impl Default for UniversalTrainerConnector {
    fn default() -> Self {
        let registry = DeviceQuirkRegistry::default_registry();
        let discovered = DiscoveredTrainer {
            device_name: "Virtual FTMS Trainer".into(),
            manufacturer: Some("Cyklotrenazer".into()),
            advertised_service_uuids: vec![UUID_FTMS_SERVICE.into()],
            characteristic_uuids: vec![UUID_FTMS_CONTROL_POINT.into()],
        };
        Self::negotiate(&discovered, &registry, None)
    }
}

impl UniversalTrainerConnector {
    /// Resolves device quirks, applies optional user overrides, and picks the
    /// highest-priority protocol actually advertised by `discovered`:
    /// `Ftms` > `TacxFec` > `WahooLegacy` > `VirtualPowerReadOnly`.
    pub fn negotiate(
        discovered: &DiscoveredTrainer,
        registry: &DeviceQuirkRegistry,
        overrides: Option<&QuirkOverrides>,
    ) -> Self {
        let svc_refs: Vec<&str> = discovered
            .advertised_service_uuids
            .iter()
            .map(String::as_str)
            .collect();
        let base_profile = registry.resolve(
            &discovered.device_name,
            discovered.manufacturer.as_deref(),
            &svc_refs,
        );
        let profile = match overrides {
            Some(ov) => ov.apply_to(&base_profile),
            None => base_profile.clone(),
        };

        let has_service = |target: &str| {
            discovered
                .advertised_service_uuids
                .iter()
                .any(|u| u.eq_ignore_ascii_case(target))
                || discovered
                    .characteristic_uuids
                    .iter()
                    .any(|u| u.eq_ignore_ascii_case(target))
        };

        let supports_ftms = has_service(UUID_FTMS_SERVICE) || has_service(UUID_FTMS_CONTROL_POINT);
        let supports_fec =
            has_service(UUID_TACX_FEC_SERVICE) || has_service(UUID_TACX_FEC_TX_WRITE);
        let supports_wahoo = has_service(UUID_WAHOO_LEGACY_CONTROL);

        let preferred = match profile.preferred_protocol {
            TrainerProtocolPreference::Ftms if supports_ftms => Some(TrainerProtocol::Ftms),
            TrainerProtocolPreference::TacxFec if supports_fec => Some(TrainerProtocol::TacxFec),
            TrainerProtocolPreference::WahooLegacy if supports_wahoo => {
                Some(TrainerProtocol::WahooLegacy)
            }
            TrainerProtocolPreference::VirtualPowerReadOnly => {
                Some(TrainerProtocol::VirtualPowerReadOnly)
            }
            _ => None,
        };

        let active_protocol = preferred.unwrap_or({
            if supports_ftms {
                TrainerProtocol::Ftms
            } else if supports_fec {
                TrainerProtocol::TacxFec
            } else if supports_wahoo {
                TrainerProtocol::WahooLegacy
            } else {
                TrainerProtocol::VirtualPowerReadOnly
            }
        });

        let capabilities = match active_protocol {
            TrainerProtocol::Ftms => TrainerCapabilities {
                supports_erg: true,
                supports_sim_grade: true,
                supports_resistance: true,
                supports_negative_grade: profile.supports_negative_grade,
                supports_road_feel: profile.supports_road_feel,
                read_only_virtual_power: false,
            },
            TrainerProtocol::TacxFec => TrainerCapabilities {
                supports_erg: true,
                supports_sim_grade: true,
                supports_resistance: false,
                supports_negative_grade: profile.supports_negative_grade,
                supports_road_feel: profile.supports_road_feel,
                read_only_virtual_power: false,
            },
            TrainerProtocol::WahooLegacy => TrainerCapabilities {
                supports_erg: true,
                supports_sim_grade: true,
                supports_resistance: true,
                supports_negative_grade: profile.supports_negative_grade,
                supports_road_feel: false,
                read_only_virtual_power: false,
            },
            TrainerProtocol::VirtualPowerReadOnly => TrainerCapabilities {
                supports_erg: false,
                supports_sim_grade: false,
                supports_resistance: false,
                supports_negative_grade: false,
                supports_road_feel: false,
                read_only_virtual_power: true,
            },
        };

        let virtual_power_curve = if active_protocol == TrainerProtocol::VirtualPowerReadOnly {
            let name_lc = discovered.device_name.to_ascii_lowercase();
            Some(if name_lc.contains("kinetic") {
                VirtualPowerCurve::kurt_kinetic_road_machine()
            } else if name_lc.contains("blue matic") {
                VirtualPowerCurve::tacx_blue_matic()
            } else if name_lc.contains("qubo") {
                VirtualPowerCurve::elite_qubo_fluid()
            } else {
                VirtualPowerCurve::generic_fluid()
            })
        } else {
            None
        };

        let has_control = matches!(
            active_protocol,
            TrainerProtocol::TacxFec | TrainerProtocol::WahooLegacy
        );

        Self {
            active_protocol,
            device_name: discovered.device_name.clone(),
            discovered: discovered.clone(),
            base_profile,
            profile,
            capabilities,
            virtual_power_curve,
            ftms_queue: FtmsControlQueue::new(),
            has_control,
            writes_sent: 0,
            writes_failed: 0,
            last_command_summary: Some(format!("negotiated {active_protocol:?}")),
            last_error: None,
        }
    }

    /// Re-applies user [`QuirkOverrides`] against the original resolved base
    /// profile so cleared (`None`) fields revert cleanly without losing counters.
    /// When `preferred_protocol` changes, protocol selection and capabilities are
    /// recomputed against the original [`DiscoveredTrainer`] snapshot.
    pub fn apply_overrides(&mut self, overrides: &QuirkOverrides) {
        let next_profile = overrides.apply_to(&self.base_profile);
        if next_profile.preferred_protocol != self.profile.preferred_protocol {
            let registry = DeviceQuirkRegistry {
                schema_version: 1,
                profiles: vec![self.base_profile.clone()],
            };
            let renegotiated = Self::negotiate(&self.discovered, &registry, Some(overrides));
            self.active_protocol = renegotiated.active_protocol;
            self.capabilities = renegotiated.capabilities;
            self.virtual_power_curve = renegotiated.virtual_power_curve;
            self.has_control = renegotiated.has_control;
            self.ftms_queue = FtmsControlQueue::new();
        }
        self.profile = next_profile;
        if self.active_protocol == TrainerProtocol::VirtualPowerReadOnly {
            self.capabilities.supports_negative_grade = false;
        } else {
            self.capabilities.supports_negative_grade = self.profile.supports_negative_grade;
        }
    }

    /// Updates `last_command_summary` for read-only / unsupported commands without
    /// incrementing `writes_sent` or `writes_failed`.
    pub fn record_ignored_command(&mut self, summary: String) {
        self.last_command_summary = Some(summary);
    }

    /// Records a write attempt executed externally (e.g., from `SessionEngine`'s
    /// queue drain loop) so diagnostic counters stay accurate.
    pub fn record_write_attempt(
        &mut self,
        summary: String,
        result: Result<(), &ProtocolError>,
        ftms_has_control: Option<bool>,
    ) {
        if let Some(ctrl) = ftms_has_control {
            if self.active_protocol == TrainerProtocol::Ftms {
                self.has_control = ctrl;
            }
        }
        self.last_command_summary = Some(summary);
        match result {
            Ok(()) => {
                self.writes_sent = self.writes_sent.saturating_add(1);
                self.last_error = None;
            }
            Err(err) => {
                self.writes_failed = self.writes_failed.saturating_add(1);
                self.last_error = Some(err.to_string());
            }
        }
    }

    /// Syncs FTMS control state without incrementing write counters.
    pub fn sync_ftms_state(&mut self, has_control: bool) {
        if self.active_protocol == TrainerProtocol::Ftms {
            self.has_control = has_control;
        }
    }

    /// Applies profile grade scaling and negative-grade clamping safely.
    pub fn apply_grade_quirks(&self, grade_percent: f64) -> f64 {
        let safe = if grade_percent.is_finite() {
            grade_percent
        } else {
            0.0
        };
        let scaled = safe * self.profile.grade_scale_bias;
        if !self.profile.supports_negative_grade && scaled < 0.0 {
            0.0
        } else {
            scaled
        }
    }

    /// Clamps ERG target power to the trainer profile's safe watt bounds.
    /// Guarantees `min_w <= max_w` so `f64::clamp` can never panic even for
    /// unvalidated deserialized profiles.
    pub fn apply_power_quirks(&self, power_watts: f64) -> f64 {
        let safe = if power_watts.is_finite() {
            power_watts.max(0.0)
        } else {
            0.0
        };
        let min_w = f64::from(self.profile.min_supported_watts);
        let max_w = f64::from(self.profile.max_supported_watts.max(100)).max(min_w);
        safe.clamp(min_w, max_w)
    }

    fn write_frame(
        &mut self,
        transport: &mut dyn GattTransport,
        characteristic_uuid: &str,
        frame: &[u8],
        with_response: bool,
        summary: String,
    ) -> Result<(), ProtocolError> {
        let res = transport.write_characteristic(characteristic_uuid, frame, with_response);
        self.last_command_summary = Some(summary);
        match &res {
            Ok(()) => {
                self.writes_sent = self.writes_sent.saturating_add(1);
                self.last_error = None;
            }
            Err(err) => {
                self.writes_failed = self.writes_failed.saturating_add(1);
                self.last_error = Some(err.to_string());
            }
        }
        res
    }
}

impl TrainerDriver for UniversalTrainerConnector {
    fn set_simulation(
        &mut self,
        wind_speed_mps: f64,
        grade_percent: f64,
        crr: f64,
        cw_kg_m: f64,
        transport: &mut dyn GattTransport,
    ) -> Result<(), ProtocolError> {
        let grade = self.apply_grade_quirks(grade_percent);
        match self.active_protocol {
            TrainerProtocol::Ftms => {
                self.ftms_queue.enqueue(FtmsCommand::SetSimulation {
                    wind_speed_mps,
                    grade_percent: grade,
                    crr,
                    cw_kg_m,
                });
                if let Some(frame) = self.ftms_queue.poll_next_write() {
                    let op = frame[0];
                    let summary = format!("FTMS op=0x{op:02X} SIM {grade:.2}%");
                    let res =
                        self.write_frame(transport, UUID_FTMS_CONTROL_POINT, &frame, true, summary);
                    if res.is_err() {
                        self.ftms_queue.on_write_failed(op);
                    }
                    self.has_control = self.ftms_queue.has_control();
                    return res;
                }
                Ok(())
            }
            TrainerProtocol::TacxFec => {
                let frame = encode_fec_page51_track_resistance(grade, crr);
                self.write_frame(
                    transport,
                    UUID_TACX_FEC_TX_WRITE,
                    &frame,
                    false,
                    format!("FE-C Page 51 SIM {grade:.2}%"),
                )
            }
            TrainerProtocol::WahooLegacy => {
                let frame = encode_wahoo_set_sim_grade(grade);
                self.write_frame(
                    transport,
                    UUID_WAHOO_LEGACY_CONTROL,
                    &frame,
                    true,
                    format!("Wahoo 0x46 SIM {grade:.2}%"),
                )
            }
            TrainerProtocol::VirtualPowerReadOnly => {
                self.last_command_summary = Some("SIM ignored (VirtualPowerReadOnly)".into());
                Ok(())
            }
        }
    }

    fn set_erg_power(
        &mut self,
        power_watts: f64,
        transport: &mut dyn GattTransport,
    ) -> Result<(), ProtocolError> {
        let watts = self.apply_power_quirks(power_watts);
        match self.active_protocol {
            TrainerProtocol::Ftms => {
                self.ftms_queue
                    .enqueue(FtmsCommand::SetTargetPowerWatts(watts.round() as i16));
                if let Some(frame) = self.ftms_queue.poll_next_write() {
                    let op = frame[0];
                    let summary = format!("FTMS op=0x{op:02X} ERG {watts:.0}W");
                    let res =
                        self.write_frame(transport, UUID_FTMS_CONTROL_POINT, &frame, true, summary);
                    if res.is_err() {
                        self.ftms_queue.on_write_failed(op);
                    }
                    self.has_control = self.ftms_queue.has_control();
                    return res;
                }
                Ok(())
            }
            TrainerProtocol::TacxFec => {
                let frame = encode_fec_page49_target_power(watts);
                self.write_frame(
                    transport,
                    UUID_TACX_FEC_TX_WRITE,
                    &frame,
                    false,
                    format!("FE-C Page 49 ERG {watts:.0}W"),
                )
            }
            TrainerProtocol::WahooLegacy => {
                let frame = encode_wahoo_set_erg_power(watts);
                self.write_frame(
                    transport,
                    UUID_WAHOO_LEGACY_CONTROL,
                    &frame,
                    true,
                    format!("Wahoo 0x42 ERG {watts:.0}W"),
                )
            }
            TrainerProtocol::VirtualPowerReadOnly => {
                self.last_command_summary = Some("ERG ignored (VirtualPowerReadOnly)".into());
                Ok(())
            }
        }
    }

    fn set_resistance(
        &mut self,
        fraction: f64,
        transport: &mut dyn GattTransport,
    ) -> Result<(), ProtocolError> {
        let safe_frac = if fraction.is_finite() {
            fraction.clamp(0.0, 1.0)
        } else {
            0.0
        };
        match self.active_protocol {
            TrainerProtocol::Ftms => {
                self.ftms_queue
                    .enqueue(FtmsCommand::SetTargetResistance(safe_frac * 20.0));
                if let Some(frame) = self.ftms_queue.poll_next_write() {
                    let op = frame[0];
                    let summary = format!("FTMS op=0x{op:02X} RES {:.0}%", safe_frac * 100.0);
                    let res =
                        self.write_frame(transport, UUID_FTMS_CONTROL_POINT, &frame, true, summary);
                    if res.is_err() {
                        self.ftms_queue.on_write_failed(op);
                    }
                    self.has_control = self.ftms_queue.has_control();
                    return res;
                }
                Ok(())
            }
            TrainerProtocol::TacxFec => {
                self.last_command_summary = Some("Resistance unsupported on Tacx FE-C".into());
                Ok(())
            }
            TrainerProtocol::WahooLegacy => {
                let frame = encode_wahoo_set_resistance_mode(safe_frac);
                self.write_frame(
                    transport,
                    UUID_WAHOO_LEGACY_CONTROL,
                    &frame,
                    true,
                    format!("Wahoo 0x40 RES {:.0}%", safe_frac * 100.0),
                )
            }
            TrainerProtocol::VirtualPowerReadOnly => {
                self.last_command_summary =
                    Some("Resistance ignored (VirtualPowerReadOnly)".into());
                Ok(())
            }
        }
    }

    fn debug_info(&self) -> ConnectorDebugInfo {
        let in_flight_opcode = if self.active_protocol == TrainerProtocol::Ftms {
            self.ftms_queue.in_flight_opcode()
        } else {
            None
        };
        ConnectorDebugInfo {
            active_protocol: self.active_protocol,
            device_name: self.device_name.clone(),
            matched_profile_id: self.profile.id.clone(),
            brand: self.profile.brand.clone(),
            capabilities: self.capabilities,
            has_control: self.has_control,
            in_flight_opcode,
            writes_sent: self.writes_sent,
            writes_failed: self.writes_failed,
            last_command_summary: self.last_command_summary.clone(),
            last_error: self.last_error.clone(),
            min_command_period_ms: self.profile.min_command_period_ms,
            erg_response_lag_seconds: self.profile.erg_response_lag_seconds,
            grade_scale_bias: self.profile.grade_scale_bias,
            supports_negative_grade: self.profile.supports_negative_grade,
        }
    }
}
