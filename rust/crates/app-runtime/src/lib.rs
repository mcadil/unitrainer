//! Unified `SessionEngine` orchestrating route conditioning, structured workouts
//! and power tests, road-load physics, Stage 3 jerk-limited gradient shaping,
//! virtual partners, accessory controllers, ride recording, and FIT/GPX export.

use chrono::Utc;
use core_domain::{
    compute_elevation_totals, compute_intensity_factor, compute_normalized_power, compute_tss,
    metrics::{integrate_work_joules, resample_power_1hz},
    ActuatorCommand, RecordedRide, RideLapSummary, RiderProfile, SessionSummary, TelemetrySample,
};
use export_io::{encode_fit_activity, encode_gpx_str, ExportError};
use physics_shaper::{
    compute_partner_gap, CyclingPhysicsEngine, FanMode, GradeShaper, PartnerGap,
    PitchActuatorShaper, ShaperPreset, SmartFanController, TrainerWriteGate, VirtualPartner,
    VirtualShifting, MAX_PHYSICS_DT_SECONDS,
};
use protocol_drivers::{
    decode_control_point_response, decode_csc_measurement, decode_cycling_power_measurement,
    decode_health_thermometer, decode_heart_rate_measurement, decode_indoor_bike_data,
    decode_machine_status, encode_fec_page49_target_power, encode_fec_page51_track_resistance,
    encode_wahoo_set_erg_power, encode_wahoo_set_sim_grade, fuse_telemetry, ConnectorDebugInfo,
    CscTracker, DeviceQuirkRegistry, DiscoveredTrainer, FtmsCommand, FtmsControlQueue,
    FtmsMachineStatus, GattTransport, PowerMatchController, ProtocolError, QuirkOverrides,
    TrainerDriver, TrainerProtocol, UniversalTrainerConnector, UUID_CSC_MEASUREMENT,
    UUID_CYCLING_POWER_MEASUREMENT, UUID_CYCLING_POWER_SERVICE, UUID_FTMS_CONTROL_POINT,
    UUID_FTMS_SERVICE, UUID_FTMS_STATUS, UUID_HEALTH_THERMOMETER_MEASUREMENT,
    UUID_HEART_RATE_MEASUREMENT, UUID_INDOOR_BIKE_DATA, UUID_TACX_FEC_RX_NOTIFY,
    UUID_TACX_FEC_SERVICE, UUID_TACX_FEC_TX_WRITE, UUID_WAHOO_LEGACY_CONTROL,
};
use route_engine::{
    condition_route, import_gpx_str, ConditionedRoute, RouteError, SmoothingConfig,
};
use serde::{Deserialize, Serialize};
use sim_harness::{VirtualSensorPack, VirtualTrainer};
use std::collections::VecDeque;
use thiserror::Error;
use workout_engine::{PowerTestResult, TrainerTarget, Workout, WorkoutError, WorkoutPlayer};

/// Maximum number of diagnostic events retained by [`SessionEngine`].
const MAX_RECENT_EVENTS: usize = 16;

/// Live BLE sensor readings older than this threshold expire automatically.
pub const STALE_SENSOR_MS: i64 = 5_000;

/// Maximum queued non-FTMS outbound GATT writes (drops oldest when exceeded).
const MAX_PENDING_NON_FTMS_WRITES: usize = 4;

/// Encoded GATT write frame polled by Flutter to forward over live BLE.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OutboundGattWrite {
    pub write_id: u64,
    pub service_uuid: String,
    pub characteristic_uuid: String,
    pub bytes: Vec<u8>,
    pub with_response: bool,
    pub summary: String,
}

/// Summary returned after decoding a raw BLE notification frame in Rust.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BlePacketSummary {
    pub characteristic_uuid: String,
    pub kind: String,
    pub power_watts: Option<f64>,
    pub cadence_rpm: Option<f64>,
    pub speed_mps: Option<f64>,
    pub heart_rate_bpm: Option<u8>,
    pub core_temp_celsius: Option<f64>,
    pub ftms_has_control: Option<bool>,
}

/// Errors produced by [`SessionEngine`].
#[derive(Debug, Error)]
pub enum RuntimeError {
    #[error("route error: {0}")]
    Route(#[from] RouteError),
    #[error("workout error: {0}")]
    Workout(#[from] WorkoutError),
    #[error("export error: {0}")]
    Export(#[from] ExportError),
    #[error("invalid tick input: {0}")]
    InvalidInput(String),
    #[error("no telemetry samples recorded yet")]
    NoSamples,
}

/// Instantaneous rider and sensor input supplied to [`SessionEngine::tick`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TickInput {
    pub dt_seconds: f64,
    pub rider_power_watts: f64,
    pub cadence_rpm: Option<f64>,
    pub heart_rate_bpm: Option<u8>,
    pub core_temp_celsius: Option<f64>,
    pub skin_temp_celsius: Option<f64>,
    pub heat_strain_index: Option<f64>,
}

/// Validates that all numeric fields in [`TickInput`] are finite and `dt_seconds`
/// is bounded within `0.0..=MAX_PHYSICS_DT_SECONDS`.
pub fn validate_tick_input(input: &TickInput) -> Result<(), RuntimeError> {
    if !input.dt_seconds.is_finite()
        || input.dt_seconds < 0.0
        || input.dt_seconds > MAX_PHYSICS_DT_SECONDS
    {
        return Err(RuntimeError::InvalidInput(format!(
            "dt_seconds must be within 0..={MAX_PHYSICS_DT_SECONDS}, got {}",
            input.dt_seconds
        )));
    }
    if !input.rider_power_watts.is_finite() || input.rider_power_watts < 0.0 {
        return Err(RuntimeError::InvalidInput(format!(
            "rider_power_watts must be finite and non-negative, got {}",
            input.rider_power_watts
        )));
    }
    for (name, opt) in [
        ("cadence_rpm", input.cadence_rpm),
        ("core_temp_celsius", input.core_temp_celsius),
        ("skin_temp_celsius", input.skin_temp_celsius),
        ("heat_strain_index", input.heat_strain_index),
    ] {
        if let Some(val) = opt {
            if !val.is_finite() {
                return Err(RuntimeError::InvalidInput(format!(
                    "{name} must be finite, got {val}"
                )));
            }
        }
    }
    Ok(())
}

/// Telemetry, partner gaps, workout progress, and hardware commands returned by a tick.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TickOutput {
    pub sample: TelemetrySample,
    pub commands: Vec<ActuatorCommand>,
    pub current_gear: u8,
    pub fan_percent: f64,
    pub fan_safety_override: bool,
    pub pitch_grade_percent: f64,
    pub partner_gaps: Vec<(String, PartnerGap)>,
    pub active_segment_label: Option<String>,
    pub segment_remaining_seconds: Option<f64>,
    pub workout_finished: bool,
    pub power_test_result: Option<PowerTestResult>,
}

#[derive(Debug, Clone)]
struct LapMarker {
    sample_idx: usize,
    start_timestamp_ms: i64,
    start_elapsed_seconds: f64,
    start_distance_meters: f64,
    label: Option<String>,
}

/// Comprehensive diagnostic snapshot surfaced to the Flutter Debug Overlay.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct EngineDebugSnapshot {
    pub connector: ConnectorDebugInfo,
    pub session_name: String,
    pub elapsed_seconds: f64,
    pub paused: bool,
    pub sample_count: usize,
    pub lap_count: usize,
    pub raw_grade_percent: f64,
    pub lookahead_grade_percent: f64,
    pub shaped_grade_percent: f64,
    pub shaper_rate_pct_per_s: f64,
    pub uphill_difficulty: f64,
    pub downhill_difficulty: f64,
    pub speed_mps: f64,
    pub distance_meters: f64,
    pub power_watts: f64,
    pub cadence_rpm: Option<f64>,
    pub heart_rate_bpm: Option<u8>,
    pub core_temp_celsius: Option<f64>,
    pub current_gear: u8,
    pub fan_percent: f64,
    pub fan_safety_override: bool,
    pub pitch_grade_percent: f64,
    pub active_mode: String,
    pub active_workout_segment: Option<String>,
    pub recent_events: Vec<String>,
}

/// Main cross-platform cycling session engine.
pub struct SessionEngine {
    pub session_name: String,
    pub rider_profile: RiderProfile,
    pub route: Option<ConditionedRoute>,
    pub workout_player: Option<WorkoutPlayer>,
    pub physics: CyclingPhysicsEngine,
    pub virtual_shifting: VirtualShifting,
    pub grade_shaper: GradeShaper,
    pub trainer_gate: TrainerWriteGate,
    pub pitch_shaper: PitchActuatorShaper,
    pub fan_controller: SmartFanController,
    pub power_match: PowerMatchController,
    pub ftms_queue: FtmsControlQueue,
    pub quirk_registry: DeviceQuirkRegistry,
    pub trainer_connector: UniversalTrainerConnector,
    pub trainer_overrides: QuirkOverrides,
    pub partners: Vec<VirtualPartner>,
    pub paused: bool,
    pub start_timestamp_ms: i64,
    pub current_timestamp_ms: i64,
    pub elapsed_seconds: f64,
    pub samples: Vec<TelemetrySample>,
    power_match_enabled: bool,
    live_trainer_power: Option<(f64, i64)>,
    live_trainer_cadence: Option<(f64, i64)>,
    live_trainer_speed_kmh: Option<(f64, i64)>,
    live_trainer_hr: Option<(u8, i64)>,
    live_ext_power: Option<(f64, i64)>,
    live_ext_cadence: Option<(f64, i64)>,
    live_csc_speed_mps: Option<(f64, i64)>,
    live_csc_cadence: Option<(f64, i64)>,
    live_hr_bpm: Option<(u8, i64)>,
    live_core_temp: Option<(f64, i64)>,
    live_ext_power_for_tick: Option<f64>,
    csc_tracker: CscTracker,
    cps_prev_crank: Option<(u16, u16, i64)>,
    next_gatt_write_id: u64,
    pending_non_ftms_writes: VecDeque<OutboundGattWrite>,
    in_flight_ftms_write: Option<(u64, u8, String)>,
    last_mode_was_erg: bool,
    last_erg_sent_watts: Option<u16>,
    last_erg_sent_ms: Option<i64>,
    last_lookahead_grade_percent: f64,
    last_active_segment_label: Option<String>,
    last_fan_override: bool,
    recent_events: VecDeque<String>,
    lap_markers: Vec<LapMarker>,
}

impl SessionEngine {
    pub fn new(rider_profile: RiderProfile) -> Self {
        let now_ms = Utc::now().timestamp_millis();
        let quirk_registry = DeviceQuirkRegistry::default_registry();
        let trainer_connector = UniversalTrainerConnector::default();
        let mut engine = Self {
            session_name: "UniTrainer Ride".into(),
            rider_profile,
            route: None,
            workout_player: None,
            physics: CyclingPhysicsEngine::default(),
            virtual_shifting: VirtualShifting::default(),
            grade_shaper: GradeShaper::default(),
            trainer_gate: TrainerWriteGate::default(),
            pitch_shaper: PitchActuatorShaper::default(),
            fan_controller: SmartFanController::default(),
            power_match: PowerMatchController::default(),
            ftms_queue: FtmsControlQueue::new(),
            quirk_registry,
            trainer_connector,
            trainer_overrides: QuirkOverrides::default(),
            partners: Vec::new(),
            paused: false,
            start_timestamp_ms: now_ms,
            current_timestamp_ms: now_ms,
            elapsed_seconds: 0.0,
            samples: Vec::new(),
            power_match_enabled: false,
            live_trainer_power: None,
            live_trainer_cadence: None,
            live_trainer_speed_kmh: None,
            live_trainer_hr: None,
            live_ext_power: None,
            live_ext_cadence: None,
            live_csc_speed_mps: None,
            live_csc_cadence: None,
            live_hr_bpm: None,
            live_core_temp: None,
            live_ext_power_for_tick: None,
            csc_tracker: CscTracker::default(),
            cps_prev_crank: None,
            next_gatt_write_id: 1,
            pending_non_ftms_writes: VecDeque::with_capacity(MAX_PENDING_NON_FTMS_WRITES),
            in_flight_ftms_write: None,
            last_mode_was_erg: false,
            last_erg_sent_watts: None,
            last_erg_sent_ms: None,
            last_lookahead_grade_percent: 0.0,
            last_active_segment_label: None,
            last_fan_override: false,
            recent_events: VecDeque::with_capacity(MAX_RECENT_EVENTS),
            lap_markers: vec![LapMarker {
                sample_idx: 0,
                start_timestamp_ms: now_ms,
                start_elapsed_seconds: 0.0,
                start_distance_meters: 0.0,
                label: Some("Start".into()),
            }],
        };
        engine.record_event("session initialized (Virtual FTMS)".into());
        engine
    }

    fn alloc_write_id(&mut self) -> u64 {
        let id = self.next_gatt_write_id;
        self.next_gatt_write_id = self.next_gatt_write_id.wrapping_add(1).max(1);
        id
    }

    fn record_event(&mut self, msg: String) {
        if self.recent_events.len() >= MAX_RECENT_EVENTS {
            self.recent_events.pop_front();
        }
        self.recent_events.push_back(msg);
    }

    fn enqueue_non_ftms_write(&mut self, write: OutboundGattWrite) {
        if self.pending_non_ftms_writes.len() >= MAX_PENDING_NON_FTMS_WRITES {
            self.pending_non_ftms_writes.pop_front();
        }
        self.pending_non_ftms_writes.push_back(write);
    }

    /// Clears transient live BLE sensor samples and pending outbound writes.
    pub fn clear_live_ble_state(&mut self) {
        self.live_trainer_power = None;
        self.live_trainer_cadence = None;
        self.live_trainer_speed_kmh = None;
        self.live_trainer_hr = None;
        self.live_ext_power = None;
        self.live_ext_cadence = None;
        self.live_csc_speed_mps = None;
        self.live_csc_cadence = None;
        self.live_hr_bpm = None;
        self.live_core_temp = None;
        self.live_ext_power_for_tick = None;
        self.csc_tracker.reset();
        self.cps_prev_crank = None;
        self.pending_non_ftms_writes.clear();
        self.in_flight_ftms_write = None;
        self.power_match.reset();
    }

    /// Enables or disables anti-windup PowerMatch offset control in ERG mode.
    pub fn set_power_match_enabled(&mut self, enabled: bool) {
        self.power_match_enabled = enabled;
        if !enabled {
            self.power_match.reset();
        }
        self.record_event(format!(
            "power match: {}",
            if enabled { "ON" } else { "OFF" }
        ));
    }

    pub fn is_power_match_enabled(&self) -> bool {
        self.power_match_enabled
    }

    /// Negotiates a trainer protocol and quirk profile for `discovered`,
    /// resetting `ftms_queue`, `trainer_gate`, and live BLE buffers, and clearing
    /// prior overrides when `overrides` is `None`.
    pub fn connect_trainer(
        &mut self,
        discovered: &DiscoveredTrainer,
        overrides: Option<QuirkOverrides>,
    ) -> ConnectorDebugInfo {
        self.trainer_overrides = overrides.unwrap_or_default();
        let connector = UniversalTrainerConnector::negotiate(
            discovered,
            &self.quirk_registry,
            Some(&self.trainer_overrides),
        );
        self.ftms_queue = FtmsControlQueue::new();
        self.trainer_gate.min_period_ms = connector.profile.min_command_period_ms;
        self.trainer_gate.reset();
        self.clear_live_ble_state();
        self.last_mode_was_erg = false;
        self.last_erg_sent_watts = None;
        self.last_erg_sent_ms = None;
        let info = connector.debug_info();
        self.trainer_connector = connector;
        self.record_event(format!(
            "trainer: {} -> {:?} ({})",
            info.device_name, info.active_protocol, info.matched_profile_id
        ));
        info
    }

    /// Decodes a raw BLE GATT notification/indication payload assuming it
    /// originated from a standalone sensor or FTMS control characteristic.
    pub fn ingest_ble_notification(
        &mut self,
        characteristic_uuid: &str,
        bytes: &[u8],
        now_ms: i64,
    ) -> Result<BlePacketSummary, RuntimeError> {
        self.ingest_ble_notification_with_source(characteristic_uuid, bytes, now_ms, false)
    }

    /// Decodes a raw BLE GATT notification/indication payload, tagging whether
    /// it originated from the connected trainer so dual-advertising trainers
    /// exposing `0x2A63` do not drive PowerMatch against themselves.
    pub fn ingest_ble_notification_with_source(
        &mut self,
        characteristic_uuid: &str,
        bytes: &[u8],
        now_ms: i64,
        from_trainer: bool,
    ) -> Result<BlePacketSummary, RuntimeError> {
        let uuid = normalize_ble_uuid(characteristic_uuid);
        let mut summary = BlePacketSummary {
            characteristic_uuid: uuid.clone(),
            kind: "unknown".into(),
            power_watts: None,
            cadence_rpm: None,
            speed_mps: None,
            heart_rate_bpm: None,
            core_temp_celsius: None,
            ftms_has_control: None,
        };

        match uuid.as_str() {
            UUID_INDOOR_BIKE_DATA => {
                let ibd = decode_indoor_bike_data(bytes)
                    .map_err(|e| RuntimeError::InvalidInput(format!("FTMS 0x2AD2 decode: {e}")))?;
                summary.kind = "ftms_indoor_bike_data".into();
                if let Some(p) = ibd.instantaneous_power_watts {
                    let watts = f64::from(p).max(0.0);
                    self.live_trainer_power = Some((watts, now_ms));
                    summary.power_watts = Some(watts);
                }
                if let Some(cad) = ibd.instantaneous_cadence_rpm {
                    if cad.is_finite() && cad >= 0.0 {
                        self.live_trainer_cadence = Some((cad, now_ms));
                        summary.cadence_rpm = Some(cad);
                    }
                }
                if let Some(spd_kmh) = ibd.instantaneous_speed_kmh {
                    if spd_kmh.is_finite() && spd_kmh >= 0.0 {
                        self.live_trainer_speed_kmh = Some((spd_kmh, now_ms));
                        summary.speed_mps = Some(spd_kmh / 3.6);
                    }
                }
                if let Some(hr) = ibd.heart_rate_bpm {
                    if hr > 0 {
                        self.live_trainer_hr = Some((hr, now_ms));
                        summary.heart_rate_bpm = Some(hr);
                    }
                }
            }
            UUID_FTMS_CONTROL_POINT => {
                let resp = decode_control_point_response(bytes)
                    .map_err(|e| RuntimeError::InvalidInput(format!("FTMS 0x2AD9 decode: {e}")))?;
                summary.kind = "ftms_control_response".into();
                self.ftms_queue.on_indication(resp);
                if self.ftms_queue.in_flight_opcode().is_none() {
                    self.in_flight_ftms_write = None;
                }
                let has_ctrl = self.ftms_queue.has_control();
                self.trainer_connector.sync_ftms_state(has_ctrl);
                summary.ftms_has_control = Some(has_ctrl);
            }
            UUID_FTMS_STATUS => {
                let status = decode_machine_status(bytes)
                    .map_err(|e| RuntimeError::InvalidInput(format!("FTMS 0x2ADA decode: {e}")))?;
                summary.kind = "ftms_status".into();
                self.ftms_queue.on_machine_status(&status);
                if self.ftms_queue.in_flight_opcode().is_none() {
                    self.in_flight_ftms_write = None;
                }
                let has_ctrl = self.ftms_queue.has_control();
                self.trainer_connector.sync_ftms_state(has_ctrl);
                summary.ftms_has_control = Some(has_ctrl);
                if matches!(status, FtmsMachineStatus::ControlPermissionLost) {
                    self.trainer_gate.reset();
                    self.ftms_queue.enqueue(FtmsCommand::RequestControl);
                    self.record_event("FTMS 0xFF control permission lost".into());
                }
            }
            UUID_HEART_RATE_MEASUREMENT => {
                let hrm = decode_heart_rate_measurement(bytes)
                    .map_err(|e| RuntimeError::InvalidInput(format!("HRS 0x2A37 decode: {e}")))?;
                summary.kind = "heart_rate".into();
                let hr = hrm.heart_rate_bpm.min(u16::from(u8::MAX)) as u8;
                if hr > 0 {
                    self.live_hr_bpm = Some((hr, now_ms));
                    summary.heart_rate_bpm = Some(hr);
                }
            }
            UUID_CYCLING_POWER_MEASUREMENT => {
                let cps = decode_cycling_power_measurement(bytes)
                    .map_err(|e| RuntimeError::InvalidInput(format!("CPS 0x2A63 decode: {e}")))?;
                summary.kind = "cycling_power".into();
                let watts = f64::from(cps.instantaneous_power_watts).max(0.0);
                if from_trainer {
                    self.live_trainer_power = Some((watts, now_ms));
                } else {
                    self.live_ext_power = Some((watts, now_ms));
                }
                summary.power_watts = Some(watts);
                if let (Some(revs), Some(ticks)) =
                    (cps.cumulative_crank_revs, cps.last_crank_event_time_1024s)
                {
                    if let Some((prev_revs, prev_ticks, prev_ms)) = self.cps_prev_crank {
                        let elapsed_ms = now_ms.saturating_sub(prev_ms);
                        if !(0..=60_000).contains(&elapsed_ms) {
                            // Reject >64s crank-time wrap aliases or clock jumps.
                            self.cps_prev_crank = Some((revs, ticks, now_ms));
                        } else {
                            let d_revs = revs.wrapping_sub(prev_revs);
                            let d_ticks = ticks.wrapping_sub(prev_ticks);
                            if d_revs == 0 {
                                // Keep prev_ms anchored so coasting drops cadence to 0 after 2.5s.
                                if elapsed_ms >= 2_500 {
                                    if from_trainer {
                                        self.live_trainer_cadence = Some((0.0, now_ms));
                                    } else {
                                        self.live_ext_cadence = Some((0.0, now_ms));
                                    }
                                    summary.cadence_rpm = Some(0.0);
                                }
                            } else if d_ticks > 0 {
                                let dt_s = f64::from(d_ticks) / 1024.0;
                                if dt_s <= CscTracker::MAX_EVENT_GAP_SECONDS {
                                    let rpm = (f64::from(d_revs) / dt_s) * 60.0;
                                    if rpm.is_finite()
                                        && rpm > 0.0
                                        && rpm <= CscTracker::MAX_PLAUSIBLE_CADENCE_RPM
                                    {
                                        if from_trainer {
                                            self.live_trainer_cadence = Some((rpm, now_ms));
                                        } else {
                                            self.live_ext_cadence = Some((rpm, now_ms));
                                        }
                                        summary.cadence_rpm = Some(rpm);
                                    }
                                }
                                self.cps_prev_crank = Some((revs, ticks, now_ms));
                            } else {
                                self.cps_prev_crank = Some((revs, ticks, now_ms));
                            }
                        }
                    } else {
                        self.cps_prev_crank = Some((revs, ticks, now_ms));
                    }
                }
            }
            UUID_CSC_MEASUREMENT => {
                let meas = decode_csc_measurement(bytes)
                    .map_err(|e| RuntimeError::InvalidInput(format!("CSC 0x2A5B decode: {e}")))?;
                summary.kind = "csc".into();
                let sample = self
                    .csc_tracker
                    .update(&meas, self.rider_profile.wheel_circumference_m);
                if let Some(speed_mps) = sample.speed_mps {
                    self.live_csc_speed_mps = Some((speed_mps, now_ms));
                    summary.speed_mps = Some(speed_mps);
                }
                if let Some(cadence_rpm) = sample.cadence_rpm {
                    self.live_csc_cadence = Some((cadence_rpm, now_ms));
                    summary.cadence_rpm = Some(cadence_rpm);
                }
            }
            UUID_HEALTH_THERMOMETER_MEASUREMENT => {
                let temp_c = decode_health_thermometer(bytes)
                    .map_err(|e| RuntimeError::InvalidInput(format!("HTS 0x2A1C decode: {e}")))?;
                summary.kind = "core_temp".into();
                if temp_c.is_finite() {
                    self.live_core_temp = Some((temp_c, now_ms));
                    summary.core_temp_celsius = Some(temp_c);
                }
            }
            UUID_TACX_FEC_RX_NOTIFY => {
                if bytes.len() != 13 {
                    return Err(RuntimeError::InvalidInput(format!(
                        "FE-C frame must be 13 bytes, got {}",
                        bytes.len()
                    )));
                }
                if bytes[0] != 0xA4 || bytes[1] != 0x09 {
                    return Err(RuntimeError::InvalidInput(format!(
                        "unexpected FE-C header [0x{:02X}, 0x{:02X}]",
                        bytes[0], bytes[1]
                    )));
                }
                let expected_chk = bytes[..12].iter().fold(0u8, |acc, &b| acc ^ b);
                if expected_chk != bytes[12] {
                    return Err(RuntimeError::InvalidInput(format!(
                        "FE-C checksum mismatch: expected 0x{expected_chk:02X}, got 0x{:02X}",
                        bytes[12]
                    )));
                }
                summary.kind = "tacx_fec_data".into();
                let page = &bytes[4..12];
                // ANT+ FE-C Specific Trainer Data page (0x19).
                if page[0] == 0x19 {
                    if page[2] != 0xFF {
                        let cad = f64::from(page[2]);
                        self.live_trainer_cadence = Some((cad, now_ms));
                        summary.cadence_rpm = Some(cad);
                    }
                    let raw_power = u16::from(page[5]) | (u16::from(page[6] & 0x0F) << 8);
                    if raw_power != 0x0FFF {
                        let watts = f64::from(raw_power);
                        self.live_trainer_power = Some((watts, now_ms));
                        summary.power_watts = Some(watts);
                    }
                }
            }
            other => {
                return Err(RuntimeError::InvalidInput(format!(
                    "unsupported BLE characteristic UUID: {other}"
                )));
            }
        }

        Ok(summary)
    }

    /// Advances the session using fused live BLE sensor streams, expiring stale
    /// values older than [`STALE_SENSOR_MS`] relative to `now_ms`.
    pub fn step_live_hardware(&mut self, dt_seconds: f64, now_ms: i64) -> TickOutput {
        let is_fresh = |ts: i64| (-1_000..=STALE_SENSOR_MS).contains(&now_ms.saturating_sub(ts));
        let fresh_f64 = |entry: Option<(f64, i64)>| -> Option<f64> {
            entry.and_then(|(val, ts)| is_fresh(ts).then_some(val))
        };
        let fresh_u8 = |entry: Option<(u8, i64)>| -> Option<u8> {
            entry.and_then(|(val, ts)| is_fresh(ts).then_some(val))
        };

        let fresh_ext_power = fresh_f64(self.live_ext_power);
        let fused = fuse_telemetry(
            fresh_f64(self.live_trainer_power),
            fresh_f64(self.live_trainer_cadence),
            fresh_f64(self.live_trainer_speed_kmh),
            fresh_ext_power,
            fresh_f64(self.live_ext_cadence).or_else(|| fresh_f64(self.live_csc_cadence)),
            fresh_f64(self.live_csc_speed_mps),
            self.trainer_connector.virtual_power_curve.as_ref(),
            self.power_match_enabled,
        );

        let hr_bpm = fresh_u8(self.live_hr_bpm).or_else(|| fresh_u8(self.live_trainer_hr));
        let core_temp = fresh_f64(self.live_core_temp);

        let dt = if dt_seconds.is_finite() && dt_seconds >= 0.0 {
            dt_seconds.min(MAX_PHYSICS_DT_SECONDS)
        } else {
            0.0
        };

        // Keep tick() on its own continuous clock while passing sensor freshness
        // evaluated strictly against the caller's `now_ms`.
        self.live_ext_power_for_tick = fresh_ext_power;
        let out = self.tick(TickInput {
            dt_seconds: dt,
            rider_power_watts: fused.power_watts.unwrap_or(0.0),
            cadence_rpm: fused.cadence_rpm,
            heart_rate_bpm: hr_bpm,
            core_temp_celsius: core_temp,
            skin_temp_celsius: None,
            heat_strain_index: None,
        });
        self.live_ext_power_for_tick = None;
        out
    }

    /// Polls at most one FTMS Control Point frame (enforcing single-in-flight
    /// serialization) or drains queued Tacx FE-C / Wahoo legacy frames.
    pub fn poll_outbound_gatt_writes(&mut self, now_ms: i64) -> Vec<OutboundGattWrite> {
        if let Some(timed_out_op) = self.ftms_queue.poll_timeout(now_ms) {
            self.in_flight_ftms_write = None;
            self.record_event(format!("FTMS timeout op=0x{timed_out_op:02X}"));
        }

        if self.trainer_connector.active_protocol == TrainerProtocol::Ftms {
            if let Some(frame) = self.ftms_queue.poll_next_write_at(now_ms) {
                let Some(opcode) = frame.first().copied() else {
                    return Vec::new();
                };
                let write_id = self.alloc_write_id();
                let summary = format_ftms_summary(&frame);
                self.in_flight_ftms_write = Some((write_id, opcode, summary.clone()));
                return vec![OutboundGattWrite {
                    write_id,
                    service_uuid: UUID_FTMS_SERVICE.into(),
                    characteristic_uuid: UUID_FTMS_CONTROL_POINT.into(),
                    bytes: frame,
                    with_response: true,
                    summary,
                }];
            }
            return Vec::new();
        }

        self.pending_non_ftms_writes.drain(..).collect()
    }

    /// Reports the OS BLE write completion status for an outbound GATT frame.
    pub fn report_gatt_write_result(
        &mut self,
        characteristic_uuid: &str,
        ok: bool,
        error: Option<String>,
    ) {
        self.report_gatt_write_result_for_write(characteristic_uuid, ok, error, None);
    }

    /// Reports OS BLE write completion status, ignoring stale callbacks whose
    /// `write_id` no longer matches the currently in-flight FTMS operation.
    pub fn report_gatt_write_result_for_write(
        &mut self,
        characteristic_uuid: &str,
        ok: bool,
        error: Option<String>,
        write_id: Option<u64>,
    ) {
        let uuid = normalize_ble_uuid(characteristic_uuid);
        if uuid == UUID_FTMS_CONTROL_POINT {
            if let Some((in_flight_id, _, _)) = &self.in_flight_ftms_write {
                if let Some(cb_id) = write_id {
                    if cb_id != *in_flight_id {
                        return;
                    }
                }
            } else {
                // Indication or timeout already settled the op; ignore stale write callback.
                if write_id.is_some() {
                    return;
                }
                if !ok {
                    if let Some(opcode) = self.ftms_queue.in_flight_opcode() {
                        self.ftms_queue.on_write_failed(opcode);
                        let msg = error.unwrap_or_else(|| "write failed".into());
                        let err = ProtocolError::Transport(msg.clone());
                        self.trainer_connector.record_write_attempt(
                            format!("FTMS write op=0x{opcode:02X}"),
                            Err(&err),
                            Some(self.ftms_queue.has_control()),
                        );
                        self.record_event(format!("FTMS write failed op=0x{opcode:02X}: {msg}"));
                    }
                }
                return;
            }
            if let Some((_, opcode, summary)) = self.in_flight_ftms_write.take() {
                if ok {
                    self.trainer_connector.record_write_attempt(
                        summary,
                        Ok(()),
                        Some(self.ftms_queue.has_control()),
                    );
                } else {
                    self.ftms_queue.on_write_failed(opcode);
                    let err =
                        ProtocolError::Transport(error.unwrap_or_else(|| "write failed".into()));
                    self.trainer_connector.record_write_attempt(
                        summary,
                        Err(&err),
                        Some(self.ftms_queue.has_control()),
                    );
                    self.record_event(format!("FTMS write failed op=0x{opcode:02X}"));
                }
            }
        } else if !ok {
            let msg = error.unwrap_or_else(|| "write failed".into());
            let err = ProtocolError::Transport(msg.clone());
            self.trainer_connector.record_write_attempt(
                format!("GATT write failed ({uuid})"),
                Err(&err),
                None,
            );
            self.record_event(format!("GATT write failed: {msg}"));
        }
    }

    /// Updates user quirk overrides on the active trainer connector and syncs
    /// the trainer write gate period immediately. Re-negotiates protocol and
    /// resets `ftms_queue` if the active protocol changes.
    pub fn update_trainer_overrides(&mut self, overrides: QuirkOverrides) -> ConnectorDebugInfo {
        let prev_protocol = self.trainer_connector.active_protocol;
        self.trainer_overrides = overrides;
        self.trainer_connector
            .apply_overrides(&self.trainer_overrides);
        if self.trainer_connector.active_protocol != prev_protocol {
            self.ftms_queue = FtmsControlQueue::new();
            self.in_flight_ftms_write = None;
            self.pending_non_ftms_writes.clear();
            self.trainer_gate.reset();
        }
        self.trainer_gate.min_period_ms = self.trainer_connector.profile.min_command_period_ms;
        let info = self.trainer_connector.debug_info();
        self.record_event(format!(
            "overrides updated: period={}ms lag={:.1}s bias={:.2}",
            info.min_command_period_ms, info.erg_response_lag_seconds, info.grade_scale_bias
        ));
        info
    }

    /// Returns a live diagnostic snapshot combining connector state, grade
    /// shaping pipeline, telemetry, actuators, and recent engine events.
    pub fn debug_snapshot(&self) -> EngineDebugSnapshot {
        let last = self.samples.last();
        let mut connector = self.trainer_connector.debug_info();
        if self.trainer_connector.active_protocol == TrainerProtocol::Ftms {
            connector.in_flight_opcode = self.ftms_queue.in_flight_opcode();
            connector.has_control = self.ftms_queue.has_control();
        }
        EngineDebugSnapshot {
            connector,
            session_name: self.session_name.clone(),
            elapsed_seconds: self.elapsed_seconds,
            paused: self.paused,
            sample_count: self.samples.len(),
            lap_count: self.lap_count(),
            raw_grade_percent: last.map(|s| s.raw_grade_percent).unwrap_or(0.0),
            lookahead_grade_percent: self.last_lookahead_grade_percent,
            shaped_grade_percent: self.grade_shaper.current_grade_percent,
            shaper_rate_pct_per_s: self.grade_shaper.current_rate_pct_per_s,
            uphill_difficulty: self.grade_shaper.uphill_difficulty,
            downhill_difficulty: self.grade_shaper.downhill_difficulty,
            speed_mps: self.physics.speed_mps,
            distance_meters: self.physics.distance_meters,
            power_watts: last.map(|s| s.power_watts).unwrap_or(0.0),
            cadence_rpm: last.and_then(|s| s.cadence_rpm),
            heart_rate_bpm: last.and_then(|s| s.heart_rate_bpm),
            core_temp_celsius: last.and_then(|s| s.core_temp_celsius),
            current_gear: self.virtual_shifting.current_gear(),
            fan_percent: self.fan_controller.smoothed_fan_percent,
            fan_safety_override: self.fan_controller.safety_override_active,
            pitch_grade_percent: self.pitch_shaper.last_commanded_pitch(),
            active_mode: if self.last_mode_was_erg {
                "ERG".into()
            } else {
                "SIM".into()
            },
            active_workout_segment: self.last_active_segment_label.clone(),
            recent_events: self.recent_events.iter().cloned().collect(),
        }
    }

    pub fn load_route(&mut self, route: ConditionedRoute) {
        self.session_name = route.name.clone();
        self.record_event(format!(
            "route loaded: {} ({:.2} km, {} climbs)",
            route.name,
            route.total_distance_meters / 1000.0,
            route.climbs.len()
        ));
        self.route = Some(route);
    }

    pub fn load_gpx_route(
        &mut self,
        name: &str,
        gpx_xml: &str,
        config: &SmoothingConfig,
    ) -> Result<ConditionedRoute, RuntimeError> {
        let imported = import_gpx_str(gpx_xml)?;
        let route_name = if name.trim().is_empty() {
            imported.name.as_str()
        } else {
            name
        };
        let conditioned = condition_route(route_name, "gpx", &imported.points, config)?;
        self.load_route(conditioned.clone());
        Ok(conditioned)
    }

    pub fn load_workout(&mut self, workout: Workout) -> Result<(), RuntimeError> {
        let wname = workout.name.clone();
        let player = WorkoutPlayer::new(workout, self.rider_profile.ftp_watts)?;
        self.session_name = wname.clone();
        self.workout_player = Some(player);
        self.record_event(format!("workout loaded: {wname}"));
        Ok(())
    }

    pub fn add_partner(&mut self, partner: VirtualPartner) {
        self.record_event(format!("partner added: {}", partner.name()));
        self.partners.push(partner);
    }

    pub fn set_shaper_preset(&mut self, preset: ShaperPreset) {
        let uphill = self.grade_shaper.uphill_difficulty;
        let downhill = self.grade_shaper.downhill_difficulty;
        let current_grade = self.grade_shaper.current_grade_percent;
        self.grade_shaper = GradeShaper::from_preset(preset);
        self.grade_shaper.set_difficulty(uphill, downhill);
        self.grade_shaper.current_grade_percent = current_grade;
        self.record_event(format!("shaper preset: {preset:?}"));
    }

    pub fn set_fan_mode(&mut self, mode: FanMode) {
        self.fan_controller.mode = mode;
        self.record_event(format!("fan mode: {mode:?}"));
    }

    pub fn trigger_ramp_failure(&mut self) {
        if let Some(player) = self.workout_player.as_mut() {
            player.trigger_ramp_failure();
            self.record_event("ramp failure triggered".into());
        }
    }

    pub fn lap_count(&self) -> usize {
        self.lap_markers.len().max(1)
    }

    pub fn mark_lap(&mut self, label: Option<String>) {
        self.record_event(format!(
            "lap {}: {}",
            self.lap_markers.len() + 1,
            label.as_deref().unwrap_or("Manual")
        ));
        self.lap_markers.push(LapMarker {
            sample_idx: self.samples.len(),
            start_timestamp_ms: self.current_timestamp_ms,
            start_elapsed_seconds: self.elapsed_seconds,
            start_distance_meters: self.physics.distance_meters,
            label,
        });
    }

    /// Advances the simulation, shaping pipeline, workout player, partners,
    /// accessories, and recording by `input.dt_seconds` (bounded to `<= 60 s`).
    pub fn tick(&mut self, input: TickInput) -> TickOutput {
        let dt = if input.dt_seconds.is_finite() && input.dt_seconds > 0.0 {
            input.dt_seconds.min(MAX_PHYSICS_DT_SECONDS)
        } else {
            0.0
        };
        let rider_power = if input.rider_power_watts.is_finite() {
            input.rider_power_watts.max(0.0)
        } else {
            0.0
        };
        let clean_cadence = input.cadence_rpm.filter(|c| c.is_finite() && *c >= 0.0);
        let clean_core = input.core_temp_celsius.filter(|c| c.is_finite());
        let clean_skin = input.skin_temp_celsius.filter(|c| c.is_finite());
        let clean_hsi = input.heat_strain_index.filter(|c| c.is_finite());

        let dt_ms = (dt * 1000.0).round() as i64;
        self.current_timestamp_ms = self.current_timestamp_ms.saturating_add(dt_ms);

        if self.paused {
            let last_sample = self.samples.last().cloned().unwrap_or(TelemetrySample {
                timestamp_ms: self.current_timestamp_ms,
                elapsed_seconds: self.elapsed_seconds,
                distance_meters: self.physics.distance_meters,
                speed_mps: 0.0,
                power_watts: 0.0,
                cadence_rpm: clean_cadence,
                heart_rate_bpm: input.heart_rate_bpm,
                core_temp_celsius: clean_core,
                skin_temp_celsius: clean_skin,
                heat_strain_index: clean_hsi,
                raw_grade_percent: 0.0,
                smoothed_grade_percent: self.grade_shaper.current_grade_percent,
                elevation_meters: 0.0,
                latitude_deg: None,
                longitude_deg: None,
            });
            return TickOutput {
                sample: last_sample,
                commands: Vec::new(),
                current_gear: self.virtual_shifting.current_gear(),
                fan_percent: self.fan_controller.smoothed_fan_percent,
                fan_safety_override: self.fan_controller.safety_override_active,
                pitch_grade_percent: self.pitch_shaper.last_commanded_pitch(),
                partner_gaps: Vec::new(),
                active_segment_label: None,
                segment_remaining_seconds: None,
                workout_finished: self
                    .workout_player
                    .as_ref()
                    .is_some_and(|p| p.is_finished()),
                power_test_result: self.workout_player.as_ref().and_then(|p| p.test_result),
            };
        }

        self.elapsed_seconds += dt;

        // 1. Workout player tick (optional).
        let mut erg_target_watts: Option<f64> = None;
        let mut sim_override_grade: Option<f64> = None;
        let mut active_segment_label = None;
        let mut segment_remaining_seconds = None;
        let mut workout_finished = false;
        let mut power_test_result = None;
        let mut lap_boundary = false;

        if let Some(player) = self.workout_player.as_mut() {
            let wtick = player.tick(dt, rider_power, clean_cadence);
            active_segment_label = Some(wtick.segment_label);
            segment_remaining_seconds = Some(wtick.segment_remaining_seconds);
            workout_finished = wtick.finished;
            power_test_result = wtick.power_test_result;
            lap_boundary = wtick.lap_boundary;
            match wtick.trainer_target {
                TrainerTarget::Erg(w) => erg_target_watts = Some(w),
                TrainerTarget::SimSlope(g) => sim_override_grade = Some(g),
            }
        }

        // 2. Separate current road grade (for physics/recording) from Stage 2
        //    speed-adaptive spatial lookahead (strictly for the trainer shaper).
        let (current_grade_percent, lookahead_grade_percent, elevation_meters, lat_deg, lon_deg) =
            if let Some(route) = self.route.as_ref() {
                let pt = route.sample_at_distance(self.physics.distance_meters);
                let lookahead_m = (self.physics.speed_mps * 2.0).clamp(10.0, 45.0);
                let window_half_m = (self.physics.speed_mps * 1.2).clamp(8.0, 30.0);
                let current_g = sim_override_grade.unwrap_or(pt.grade_percent);
                let lookahead_g = sim_override_grade.unwrap_or_else(|| {
                    route.sample_lookahead_grade(pt.distance_meters, lookahead_m, window_half_m)
                });
                (
                    current_g,
                    lookahead_g,
                    pt.smoothed_elevation_meters,
                    Some(pt.latitude_deg),
                    Some(pt.longitude_deg),
                )
            } else {
                let g = sim_override_grade.unwrap_or(0.0);
                (g, g, 0.0, None, None)
            };

        // 3. Track lookahead and segment label for live debug snapshot, then run Stage 3.
        self.last_lookahead_grade_percent = lookahead_grade_percent;
        self.last_active_segment_label = active_segment_label.clone();
        let smoothed_grade_percent = if erg_target_watts.is_some() {
            self.grade_shaper.update(0.0, dt)
        } else {
            self.grade_shaper.update(lookahead_grade_percent, dt)
        };

        // 4. Advance rider road-load physics using true current route grade.
        let physics_grade = if erg_target_watts.is_some() {
            0.0
        } else {
            current_grade_percent
        };
        let (speed_mps, distance_meters) =
            self.physics
                .step(&self.rider_profile, rider_power, physics_grade, dt);

        // 5. Advance virtual partners and calculate gaps.
        let route_ref = self.route.as_ref();
        let mut partner_gaps = Vec::with_capacity(self.partners.len());
        for partner in &mut self.partners {
            partner.step(route_ref, self.elapsed_seconds, dt);
            let gap = compute_partner_gap(distance_meters, speed_mps, partner);
            partner_gaps.push((partner.name().to_string(), gap));
        }

        // 6. Generate rate-limited hardware commands for trainer, pitch, and fan.
        let mut commands = Vec::new();
        let is_erg = erg_target_watts.is_some();
        let cw_kg_m =
            0.5 * self.physics.params.air_density_kg_m3 * self.rider_profile.drag_area_cda_m2;

        if let Some(erg_w) = erg_target_watts {
            if !self.last_mode_was_erg {
                self.power_match.reset();
                self.record_event("mode switch: SIM -> ERG".into());
            }
            self.trainer_gate.reset();
            let matched_erg_w = if self.power_match_enabled {
                if let Some(ext_w) = self.live_ext_power_for_tick {
                    self.power_match.update(erg_w, ext_w, dt)
                } else {
                    self.power_match.reset();
                    erg_w
                }
            } else {
                erg_w
            };
            let rounded_w = self
                .trainer_connector
                .apply_power_quirks(matched_erg_w)
                .round() as u16;
            let should_send_erg = match (self.last_erg_sent_watts, self.last_erg_sent_ms) {
                (Some(prev_w), Some(prev_ms)) if self.last_mode_was_erg => {
                    rounded_w.abs_diff(prev_w) >= 1
                        || self.current_timestamp_ms.saturating_sub(prev_ms) >= 1000
                }
                _ => true,
            };
            if should_send_erg {
                self.last_erg_sent_watts = Some(rounded_w);
                self.last_erg_sent_ms = Some(self.current_timestamp_ms);
                match self.trainer_connector.active_protocol {
                    TrainerProtocol::Ftms => {
                        self.ftms_queue
                            .enqueue(FtmsCommand::SetTargetPowerWatts(rounded_w as i16));
                        commands.push(ActuatorCommand::SetErgPower {
                            power_watts: rounded_w,
                        });
                    }
                    TrainerProtocol::TacxFec => {
                        commands.push(ActuatorCommand::SetErgPower {
                            power_watts: rounded_w,
                        });
                        let summary = format!("FE-C Page 49 ERG {rounded_w}W");
                        let write_id = self.alloc_write_id();
                        self.enqueue_non_ftms_write(OutboundGattWrite {
                            write_id,
                            service_uuid: UUID_TACX_FEC_SERVICE.into(),
                            characteristic_uuid: UUID_TACX_FEC_TX_WRITE.into(),
                            bytes: encode_fec_page49_target_power(f64::from(rounded_w)),
                            with_response: false,
                            summary: summary.clone(),
                        });
                        self.trainer_connector
                            .record_write_attempt(summary, Ok(()), None);
                    }
                    TrainerProtocol::WahooLegacy => {
                        commands.push(ActuatorCommand::SetErgPower {
                            power_watts: rounded_w,
                        });
                        let summary = format!("Wahoo 0x42 ERG {rounded_w}W");
                        let write_id = self.alloc_write_id();
                        self.enqueue_non_ftms_write(OutboundGattWrite {
                            write_id,
                            service_uuid: UUID_CYCLING_POWER_SERVICE.into(),
                            characteristic_uuid: UUID_WAHOO_LEGACY_CONTROL.into(),
                            bytes: encode_wahoo_set_erg_power(f64::from(rounded_w)),
                            with_response: true,
                            summary: summary.clone(),
                        });
                        self.trainer_connector
                            .record_write_attempt(summary, Ok(()), None);
                    }
                    TrainerProtocol::VirtualPowerReadOnly => {
                        self.trainer_connector
                            .record_ignored_command("ERG ignored (VirtualPowerReadOnly)".into());
                    }
                }
            }
            self.last_mode_was_erg = true;
        } else {
            let force_mode_switch = self.last_mode_was_erg;
            if force_mode_switch {
                self.record_event("mode switch: ERG -> SIM".into());
                self.trainer_gate.reset();
            }
            if force_mode_switch
                || self
                    .trainer_gate
                    .should_send(self.current_timestamp_ms, smoothed_grade_percent)
            {
                let effective_grade = self
                    .trainer_connector
                    .apply_grade_quirks(smoothed_grade_percent);
                match self.trainer_connector.active_protocol {
                    TrainerProtocol::Ftms => {
                        self.ftms_queue.enqueue(FtmsCommand::SetSimulation {
                            wind_speed_mps: self.physics.params.headwind_mps,
                            grade_percent: effective_grade,
                            crr: self.rider_profile.rolling_resistance_crr,
                            cw_kg_m,
                        });
                        commands.push(ActuatorCommand::SetSimulation {
                            grade_percent: effective_grade,
                            wind_speed_mps: self.physics.params.headwind_mps,
                            rolling_resistance_crr: self.rider_profile.rolling_resistance_crr,
                            aero_drag_cw_kg_per_m: cw_kg_m,
                        });
                    }
                    TrainerProtocol::TacxFec => {
                        commands.push(ActuatorCommand::SetSimulation {
                            grade_percent: effective_grade,
                            wind_speed_mps: self.physics.params.headwind_mps,
                            rolling_resistance_crr: self.rider_profile.rolling_resistance_crr,
                            aero_drag_cw_kg_per_m: cw_kg_m,
                        });
                        let summary = format!("FE-C Page 51 SIM {effective_grade:.2}%");
                        let write_id = self.alloc_write_id();
                        self.enqueue_non_ftms_write(OutboundGattWrite {
                            write_id,
                            service_uuid: UUID_TACX_FEC_SERVICE.into(),
                            characteristic_uuid: UUID_TACX_FEC_TX_WRITE.into(),
                            bytes: encode_fec_page51_track_resistance(
                                effective_grade,
                                self.rider_profile.rolling_resistance_crr,
                            ),
                            with_response: false,
                            summary: summary.clone(),
                        });
                        self.trainer_connector
                            .record_write_attempt(summary, Ok(()), None);
                    }
                    TrainerProtocol::WahooLegacy => {
                        commands.push(ActuatorCommand::SetSimulation {
                            grade_percent: effective_grade,
                            wind_speed_mps: self.physics.params.headwind_mps,
                            rolling_resistance_crr: self.rider_profile.rolling_resistance_crr,
                            aero_drag_cw_kg_per_m: cw_kg_m,
                        });
                        let summary = format!("Wahoo 0x46 SIM {effective_grade:.2}%");
                        let write_id = self.alloc_write_id();
                        self.enqueue_non_ftms_write(OutboundGattWrite {
                            write_id,
                            service_uuid: UUID_CYCLING_POWER_SERVICE.into(),
                            characteristic_uuid: UUID_WAHOO_LEGACY_CONTROL.into(),
                            bytes: encode_wahoo_set_sim_grade(effective_grade),
                            with_response: true,
                            summary: summary.clone(),
                        });
                        self.trainer_connector
                            .record_write_attempt(summary, Ok(()), None);
                    }
                    TrainerProtocol::VirtualPowerReadOnly => {
                        self.trainer_connector
                            .record_ignored_command("SIM ignored (VirtualPowerReadOnly)".into());
                    }
                }
            }
            self.last_mode_was_erg = false;
            self.last_erg_sent_watts = None;
            self.last_erg_sent_ms = None;
        }

        if let Some(pitch_grade) = self.pitch_shaper.update(
            self.current_timestamp_ms,
            smoothed_grade_percent,
            is_erg,
            dt,
        ) {
            commands.push(ActuatorCommand::SetPitchPercent {
                grade_percent: pitch_grade,
            });
        }

        let fan_percent = self.fan_controller.update(
            dt,
            clean_core,
            input.heart_rate_bpm,
            self.rider_profile.max_heart_rate_bpm,
            rider_power,
            self.rider_profile.ftp_watts,
            speed_mps,
        );
        if self.fan_controller.safety_override_active != self.last_fan_override {
            self.last_fan_override = self.fan_controller.safety_override_active;
            if self.last_fan_override {
                self.record_event("ALERT: thermal fan override 100%".into());
            } else {
                self.record_event("thermal fan override cleared".into());
            }
        }
        commands.push(ActuatorCommand::SetFanPercent { fan_percent });

        // 7. Record telemetry sample and then mark lap boundaries so the new lap
        //    starts at the following sample cleanly without off-by-one overlap.
        let sample = TelemetrySample {
            timestamp_ms: self.current_timestamp_ms,
            elapsed_seconds: self.elapsed_seconds,
            distance_meters,
            speed_mps,
            power_watts: rider_power,
            cadence_rpm: clean_cadence,
            heart_rate_bpm: input.heart_rate_bpm,
            core_temp_celsius: clean_core,
            skin_temp_celsius: clean_skin,
            heat_strain_index: clean_hsi,
            raw_grade_percent: current_grade_percent,
            smoothed_grade_percent,
            elevation_meters,
            latitude_deg: lat_deg,
            longitude_deg: lon_deg,
        };
        self.samples.push(sample.clone());

        if lap_boundary && !workout_finished {
            self.mark_lap(active_segment_label.clone());
        }

        TickOutput {
            sample,
            commands,
            current_gear: self.virtual_shifting.current_gear(),
            fan_percent,
            fan_safety_override: self.fan_controller.safety_override_active,
            pitch_grade_percent: self.pitch_shaper.last_commanded_pitch(),
            partner_gaps,
            active_segment_label,
            segment_remaining_seconds,
            workout_finished,
            power_test_result,
        }
    }

    /// Drives the session using the headless `VirtualTrainer` + `VirtualSensorPack`.
    /// ALL trainer commands travel strictly through `self.ftms_queue` with
    /// opcode-matched indications, write-failure rollback, and timeout watchdog.
    pub fn step_simulated(
        &mut self,
        trainer: &mut VirtualTrainer,
        sensors: &mut VirtualSensorPack,
        rider_power_watts: f64,
        dt_seconds: f64,
    ) -> TickOutput {
        let dt = if dt_seconds.is_finite() && dt_seconds > 0.0 {
            dt_seconds.min(MAX_PHYSICS_DT_SECONDS)
        } else {
            0.0
        };

        if self.paused {
            return self.tick(TickInput {
                dt_seconds: dt,
                rider_power_watts: 0.0,
                cadence_rpm: Some(0.0),
                heart_rate_bpm: Some(sensors.heart_rate_bpm.round().clamp(30.0, 240.0) as u8),
                core_temp_celsius: Some(sensors.core_temp_celsius),
                skin_temp_celsius: Some(sensors.skin_temp_celsius),
                heat_strain_index: None,
            });
        }

        self.drain_ftms_queue(trainer);

        let (applied_power, _, _) = trainer.step(&self.rider_profile, rider_power_watts, dt);
        let reading = sensors.step(
            &self.rider_profile,
            applied_power,
            self.fan_controller.smoothed_fan_percent,
            dt,
        );

        let out = self.tick(TickInput {
            dt_seconds: dt,
            rider_power_watts: reading.power_watts,
            cadence_rpm: Some(reading.cadence_rpm),
            heart_rate_bpm: Some(reading.heart_rate_bpm),
            core_temp_celsius: Some(reading.core_temp_celsius),
            skin_temp_celsius: Some(reading.skin_temp_celsius),
            heat_strain_index: Some(reading.heat_strain_index),
        });

        // Flush newly enqueued commands strictly through ftms_queue (no bypass).
        self.drain_ftms_queue(trainer);
        out
    }

    fn drain_ftms_queue(&mut self, trainer: &mut VirtualTrainer) {
        if self.trainer_connector.active_protocol != TrainerProtocol::Ftms {
            return;
        }
        while let Some(status_bytes) = trainer.pop_status_notification() {
            if let Ok(status) = decode_machine_status(&status_bytes) {
                self.ftms_queue.on_machine_status(&status);
                self.trainer_connector
                    .sync_ftms_state(self.ftms_queue.has_control());
                if matches!(status, FtmsMachineStatus::ControlPermissionLost) {
                    self.record_event("FTMS 0xFF control permission lost".into());
                }
            }
        }
        while let Some(ind_bytes) = trainer.pop_indication() {
            match decode_control_point_response(&ind_bytes) {
                Ok(resp) => {
                    self.ftms_queue.on_indication(resp);
                    self.trainer_connector
                        .sync_ftms_state(self.ftms_queue.has_control());
                }
                Err(err) => {
                    self.record_event(format!("FTMS malformed indication: {err}"));
                }
            }
        }
        if let Some(timed_out_op) = self.ftms_queue.poll_timeout(self.current_timestamp_ms) {
            self.record_event(format!("FTMS timeout op=0x{timed_out_op:02X}"));
        }

        // Drain up to a bounded number of handshake/command round-trips per tick.
        for _ in 0..4 {
            let Some(frame) = self
                .ftms_queue
                .poll_next_write_at(self.current_timestamp_ms)
            else {
                break;
            };
            let opcode = frame[0];
            let summary = format_ftms_summary(&frame);
            if let Err(err) = trainer.write_characteristic(UUID_FTMS_CONTROL_POINT, &frame, true) {
                self.ftms_queue.on_write_failed(opcode);
                self.trainer_connector.record_write_attempt(
                    summary,
                    Err(&err),
                    Some(self.ftms_queue.has_control()),
                );
                self.record_event(format!("FTMS write failed op=0x{opcode:02X}"));
                break;
            }
            if let Some(ind) = trainer.pop_indication() {
                match decode_control_point_response(&ind) {
                    Ok(resp) => {
                        self.ftms_queue.on_indication(resp);
                    }
                    Err(err) => {
                        self.record_event(format!("FTMS malformed indication: {err}"));
                    }
                }
                self.trainer_connector.record_write_attempt(
                    summary,
                    Ok(()),
                    Some(self.ftms_queue.has_control()),
                );
            } else {
                self.trainer_connector.record_write_attempt(
                    summary,
                    Ok(()),
                    Some(self.ftms_queue.has_control()),
                );
                break;
            }
        }
    }

    /// Assembles lap summaries and session roll-up statistics from recorded samples.
    pub fn build_recorded_ride(&self) -> Result<RecordedRide, RuntimeError> {
        if self.samples.is_empty() {
            return Err(RuntimeError::NoSamples);
        }

        let mut laps = Vec::new();
        let mut seq_index = 0u16;
        for (i, marker) in self.lap_markers.iter().enumerate() {
            let end_idx = self
                .lap_markers
                .get(i + 1)
                .map(|m| m.sample_idx)
                .unwrap_or(self.samples.len())
                .min(self.samples.len());
            if marker.sample_idx >= end_idx || marker.sample_idx >= self.samples.len() {
                continue;
            }
            let slice = &self.samples[marker.sample_idx..end_idx];
            laps.push(summarize_lap(seq_index, marker, slice));
            seq_index = seq_index.saturating_add(1);
        }

        let first = &self.samples[0];
        let last = &self.samples[self.samples.len() - 1];
        let elevs: Vec<f64> = self.samples.iter().map(|s| s.elevation_meters).collect();
        let elev_totals = compute_elevation_totals(&elevs);
        let power_1hz = resample_power_1hz(&self.samples);
        let normalized_power_watts = compute_normalized_power(&power_1hz);
        let intensity_factor = normalized_power_watts
            .and_then(|np| compute_intensity_factor(np, self.rider_profile.ftp_watts));
        let tss = normalized_power_watts
            .zip(intensity_factor)
            .and_then(|(np, i_f)| {
                compute_tss(self.elapsed_seconds, np, i_f, self.rider_profile.ftp_watts)
            });

        let avg_power_watts =
            self.samples.iter().map(|s| s.power_watts).sum::<f64>() / self.samples.len() as f64;
        let max_power_watts = self
            .samples
            .iter()
            .map(|s| s.power_watts)
            .fold(0.0_f64, f64::max);
        let max_speed_mps = self
            .samples
            .iter()
            .map(|s| s.speed_mps)
            .fold(0.0_f64, f64::max);
        let avg_speed_mps = if self.elapsed_seconds > 0.0 {
            last.distance_meters / self.elapsed_seconds
        } else {
            0.0
        };

        let hr_vals: Vec<u8> = self
            .samples
            .iter()
            .filter_map(|s| s.heart_rate_bpm)
            .collect();
        let avg_heart_rate_bpm = (!hr_vals.is_empty()).then(|| {
            (hr_vals.iter().map(|&h| u64::from(h)).sum::<u64>() / hr_vals.len() as u64) as u8
        });
        let max_heart_rate_bpm = hr_vals.into_iter().max();

        let cad_vals: Vec<f64> = self.samples.iter().filter_map(|s| s.cadence_rpm).collect();
        let avg_cadence_rpm =
            (!cad_vals.is_empty()).then(|| cad_vals.iter().sum::<f64>() / cad_vals.len() as f64);

        let max_core_temp_celsius = self
            .samples
            .iter()
            .filter_map(|s| s.core_temp_celsius)
            .reduce(f64::max);

        let total_elapsed_seconds =
            ((last.timestamp_ms.saturating_sub(self.start_timestamp_ms)) as f64 / 1000.0)
                .max(self.elapsed_seconds);

        let summary = SessionSummary {
            start_timestamp_ms: first.timestamp_ms,
            end_timestamp_ms: last.timestamp_ms,
            total_elapsed_seconds,
            total_timer_seconds: self.elapsed_seconds,
            total_distance_meters: last.distance_meters,
            total_work_joules: integrate_work_joules(&self.samples),
            avg_power_watts,
            max_power_watts,
            normalized_power_watts,
            intensity_factor,
            tss,
            avg_speed_mps,
            max_speed_mps,
            avg_heart_rate_bpm,
            max_heart_rate_bpm,
            avg_cadence_rpm,
            total_ascent_meters: elev_totals.ascent_meters,
            total_descent_meters: elev_totals.descent_meters,
            max_core_temp_celsius,
        };

        Ok(RecordedRide {
            name: self.session_name.clone(),
            rider_profile: self.rider_profile.clone(),
            samples: self.samples.clone(),
            laps,
            summary,
        })
    }

    pub fn export_fit(&self) -> Result<Vec<u8>, RuntimeError> {
        let ride = self.build_recorded_ride()?;
        Ok(encode_fit_activity(&ride)?)
    }

    pub fn export_gpx(&self) -> Result<String, RuntimeError> {
        let ride = self.build_recorded_ride()?;
        Ok(encode_gpx_str(&ride)?)
    }
}

fn normalize_ble_uuid(raw: &str) -> String {
    let trimmed = raw
        .trim()
        .trim_start_matches('{')
        .trim_end_matches('}')
        .to_ascii_lowercase();
    let cleaned = trimmed.strip_prefix("0x").unwrap_or(&trimmed);
    if cleaned.len() == 4 && cleaned.bytes().all(|b| b.is_ascii_hexdigit()) {
        format!("0000{cleaned}-0000-1000-8000-00805f9b34fb")
    } else if cleaned.len() == 8 && cleaned.bytes().all(|b| b.is_ascii_hexdigit()) {
        format!("{cleaned}-0000-1000-8000-00805f9b34fb")
    } else if cleaned.len() == 32 && cleaned.bytes().all(|b| b.is_ascii_hexdigit()) {
        format!(
            "{}-{}-{}-{}-{}",
            &cleaned[0..8],
            &cleaned[8..12],
            &cleaned[12..16],
            &cleaned[16..20],
            &cleaned[20..32]
        )
    } else {
        cleaned.to_string()
    }
}

fn format_ftms_summary(frame: &[u8]) -> String {
    match frame.first().copied() {
        Some(0x00) => "FTMS 0x00 RequestControl".into(),
        Some(0x01) => "FTMS 0x01 Reset".into(),
        Some(0x05) if frame.len() >= 3 => {
            let w = i16::from_le_bytes([frame[1], frame[2]]);
            format!("FTMS 0x05 ERG {w}W")
        }
        Some(0x11) if frame.len() >= 5 => {
            let g = f64::from(i16::from_le_bytes([frame[3], frame[4]])) * 0.01;
            format!("FTMS 0x11 SIM {g:.2}%")
        }
        Some(op) => format!("FTMS 0x{op:02X}"),
        None => "FTMS <empty>".into(),
    }
}

fn summarize_lap(
    lap_index: u16,
    marker: &LapMarker,
    samples: &[TelemetrySample],
) -> RideLapSummary {
    let last = &samples[samples.len() - 1];
    // Use tracked lap-start baseline so 1-sample and multi-sample laps do not
    // undercount duration or distance by 1 tick.
    let duration_seconds = (last.elapsed_seconds - marker.start_elapsed_seconds).max(0.0);
    let elapsed_seconds = ((last.timestamp_ms.saturating_sub(marker.start_timestamp_ms)) as f64
        / 1000.0)
        .max(duration_seconds);
    let distance_meters = (last.distance_meters - marker.start_distance_meters).max(0.0);
    let avg_power_watts = samples.iter().map(|s| s.power_watts).sum::<f64>() / samples.len() as f64;
    let max_power_watts = samples
        .iter()
        .map(|s| s.power_watts)
        .fold(0.0_f64, f64::max);
    let normalized_power_watts = compute_normalized_power(&resample_power_1hz(samples));
    let avg_speed_mps = if duration_seconds > 0.0 {
        distance_meters / duration_seconds
    } else {
        samples.iter().map(|s| s.speed_mps).sum::<f64>() / samples.len() as f64
    };

    let hr_vals: Vec<u8> = samples.iter().filter_map(|s| s.heart_rate_bpm).collect();
    let avg_heart_rate_bpm = (!hr_vals.is_empty())
        .then(|| (hr_vals.iter().map(|&h| u64::from(h)).sum::<u64>() / hr_vals.len() as u64) as u8);
    let max_heart_rate_bpm = hr_vals.into_iter().max();

    let cad_vals: Vec<f64> = samples.iter().filter_map(|s| s.cadence_rpm).collect();
    let avg_cadence_rpm =
        (!cad_vals.is_empty()).then(|| cad_vals.iter().sum::<f64>() / cad_vals.len() as f64);

    let elevs: Vec<f64> = samples.iter().map(|s| s.elevation_meters).collect();
    let elev_totals = compute_elevation_totals(&elevs);

    RideLapSummary {
        lap_index,
        start_timestamp_ms: marker.start_timestamp_ms,
        end_timestamp_ms: last.timestamp_ms,
        elapsed_seconds,
        duration_seconds,
        distance_meters,
        avg_power_watts,
        max_power_watts,
        normalized_power_watts,
        avg_speed_mps,
        avg_heart_rate_bpm,
        max_heart_rate_bpm,
        avg_cadence_rpm,
        total_ascent_meters: elev_totals.ascent_meters,
        total_descent_meters: elev_totals.descent_meters,
        label: marker.label.clone(),
    }
}
