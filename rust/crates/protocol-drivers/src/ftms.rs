//! Bluetooth SIG Fitness Machine Service (FTMS 0x1826) encoders, decoders, and
//! serialized Control Point command queue.

use crate::transport::ProtocolError;
use serde::{Deserialize, Serialize};
use std::collections::VecDeque;

pub const FTMS_OP_REQUEST_CONTROL: u8 = 0x00;
pub const FTMS_OP_RESET: u8 = 0x01;
pub const FTMS_OP_SET_TARGET_RESISTANCE: u8 = 0x04;
pub const FTMS_OP_SET_TARGET_POWER: u8 = 0x05;
pub const FTMS_OP_SET_SIMULATION_PARAMS: u8 = 0x11;
pub const FTMS_OP_RESPONSE_CODE: u8 = 0x80;

pub const FTMS_STATUS_CONTROL_PERMISSION_LOST: u8 = 0xFF;

/// Decoded Indoor Bike Data characteristic (`0x2AD2`).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct IndoorBikeData {
    pub instantaneous_speed_kmh: Option<f64>,
    pub average_speed_kmh: Option<f64>,
    pub instantaneous_cadence_rpm: Option<f64>,
    pub average_cadence_rpm: Option<f64>,
    pub total_distance_meters: Option<u32>,
    pub resistance_level: Option<i16>,
    pub instantaneous_power_watts: Option<i16>,
    pub average_power_watts: Option<i16>,
    pub total_energy_kcal: Option<u16>,
    pub heart_rate_bpm: Option<u8>,
    pub metabolic_equivalent: Option<f64>,
    pub elapsed_seconds: Option<u16>,
    pub remaining_seconds: Option<u16>,
}

/// Decodes FTMS Indoor Bike Data (`0x2AD2`).
///
/// Protocol invariant: bit 0 ("More Data") is **inverted** relative to all
/// other flag bits — instantaneous speed is present **only when `flags & 0x0001 == 0`**.
/// Remaining optional fields appear sequentially in ascending bit order.
pub fn decode_indoor_bike_data(bytes: &[u8]) -> Result<IndoorBikeData, ProtocolError> {
    if bytes.len() < 2 {
        return Err(ProtocolError::PacketTooShort {
            expected: 2,
            actual: bytes.len(),
        });
    }
    let flags = u16::from_le_bytes([bytes[0], bytes[1]]);
    let mut offset = 2usize;
    let mut data = IndoorBikeData::default();

    let take = |off: &mut usize, len: usize| -> Result<&[u8], ProtocolError> {
        if *off + len > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: *off + len,
                actual: bytes.len(),
            });
        }
        let slice = &bytes[*off..*off + len];
        *off += len;
        Ok(slice)
    };

    // Bit 0 == 0 => Instantaneous Speed present (0.01 km/h).
    if (flags & 0x0001) == 0 {
        let s = take(&mut offset, 2)?;
        data.instantaneous_speed_kmh = Some(f64::from(u16::from_le_bytes([s[0], s[1]])) * 0.01);
    }
    if (flags & (1 << 1)) != 0 {
        let s = take(&mut offset, 2)?;
        data.average_speed_kmh = Some(f64::from(u16::from_le_bytes([s[0], s[1]])) * 0.01);
    }
    if (flags & (1 << 2)) != 0 {
        let s = take(&mut offset, 2)?;
        data.instantaneous_cadence_rpm = Some(f64::from(u16::from_le_bytes([s[0], s[1]])) * 0.5);
    }
    if (flags & (1 << 3)) != 0 {
        let s = take(&mut offset, 2)?;
        data.average_cadence_rpm = Some(f64::from(u16::from_le_bytes([s[0], s[1]])) * 0.5);
    }
    if (flags & (1 << 4)) != 0 {
        let s = take(&mut offset, 3)?;
        let dist = u32::from(s[0]) | (u32::from(s[1]) << 8) | (u32::from(s[2]) << 16);
        data.total_distance_meters = Some(dist);
    }
    if (flags & (1 << 5)) != 0 {
        let s = take(&mut offset, 2)?;
        data.resistance_level = Some(i16::from_le_bytes([s[0], s[1]]));
    }
    if (flags & (1 << 6)) != 0 {
        let s = take(&mut offset, 2)?;
        data.instantaneous_power_watts = Some(i16::from_le_bytes([s[0], s[1]]));
    }
    if (flags & (1 << 7)) != 0 {
        let s = take(&mut offset, 2)?;
        data.average_power_watts = Some(i16::from_le_bytes([s[0], s[1]]));
    }
    if (flags & (1 << 8)) != 0 {
        // Expended Energy: total (u16) + per-hour (u16) + per-minute (u8)
        let s = take(&mut offset, 5)?;
        data.total_energy_kcal = Some(u16::from_le_bytes([s[0], s[1]]));
    }
    if (flags & (1 << 9)) != 0 {
        let s = take(&mut offset, 1)?;
        data.heart_rate_bpm = Some(s[0]);
    }
    if (flags & (1 << 10)) != 0 {
        let s = take(&mut offset, 1)?;
        data.metabolic_equivalent = Some(f64::from(s[0]) * 0.1);
    }
    if (flags & (1 << 11)) != 0 {
        let s = take(&mut offset, 2)?;
        data.elapsed_seconds = Some(u16::from_le_bytes([s[0], s[1]]));
    }
    if (flags & (1 << 12)) != 0 {
        let s = take(&mut offset, 2)?;
        data.remaining_seconds = Some(u16::from_le_bytes([s[0], s[1]]));
    }

    Ok(data)
}

/// Decoded FTMS Feature characteristic (`0x2ACC`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct FtmsFeatures {
    pub machine_features: u32,
    pub target_setting_features: u32,
}

pub fn decode_ftms_features(bytes: &[u8]) -> Result<FtmsFeatures, ProtocolError> {
    if bytes.len() < 8 {
        return Err(ProtocolError::PacketTooShort {
            expected: 8,
            actual: bytes.len(),
        });
    }
    Ok(FtmsFeatures {
        machine_features: u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]),
        target_setting_features: u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]),
    })
}

/// Decoded Supported Power Range characteristic (`0x2AD8`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct SupportedPowerRange {
    pub min_watts: i16,
    pub max_watts: i16,
    pub increment_watts: u16,
}

pub fn decode_supported_power_range(bytes: &[u8]) -> Result<SupportedPowerRange, ProtocolError> {
    if bytes.len() < 6 {
        return Err(ProtocolError::PacketTooShort {
            expected: 6,
            actual: bytes.len(),
        });
    }
    Ok(SupportedPowerRange {
        min_watts: i16::from_le_bytes([bytes[0], bytes[1]]),
        max_watts: i16::from_le_bytes([bytes[2], bytes[3]]),
        increment_watts: u16::from_le_bytes([bytes[4], bytes[5]]),
    })
}

/// Decoded Supported Resistance Level Range characteristic (`0x2AD6`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct SupportedResistanceRange {
    pub min_level: f64,
    pub max_level: f64,
    pub increment: f64,
}

pub fn decode_supported_resistance_range(
    bytes: &[u8],
) -> Result<SupportedResistanceRange, ProtocolError> {
    if bytes.len() < 6 {
        return Err(ProtocolError::PacketTooShort {
            expected: 6,
            actual: bytes.len(),
        });
    }
    Ok(SupportedResistanceRange {
        min_level: f64::from(i16::from_le_bytes([bytes[0], bytes[1]])) * 0.1,
        max_level: f64::from(i16::from_le_bytes([bytes[2], bytes[3]])) * 0.1,
        increment: f64::from(u16::from_le_bytes([bytes[4], bytes[5]])) * 0.1,
    })
}

pub fn encode_request_control() -> Vec<u8> {
    vec![FTMS_OP_REQUEST_CONTROL]
}

pub fn encode_reset() -> Vec<u8> {
    vec![FTMS_OP_RESET]
}

/// Encodes Set Target Power (`0x05`) with `i16` LE watts.
pub fn encode_set_target_power(power_watts: i16) -> Vec<u8> {
    let p = power_watts.to_le_bytes();
    vec![FTMS_OP_SET_TARGET_POWER, p[0], p[1]]
}

/// Encodes Set Target Resistance Level (`0x04`) at `0.1` resolution (`u8`).
pub fn encode_set_target_resistance(level: f64) -> Vec<u8> {
    let raw = (level * 10.0).round().clamp(0.0, 255.0) as u8;
    vec![FTMS_OP_SET_TARGET_RESISTANCE, raw]
}

/// Encodes Set Indoor Bike Simulation Parameters (`0x11`):
/// - wind speed: `i16` LE in `0.001 m/s`
/// - grade: `i16` LE in `0.01%`
/// - Crr: `u8` in `0.0001`
/// - Cw: `u8` in `0.01 kg/m`
pub fn encode_set_simulation_params(
    wind_speed_mps: f64,
    grade_percent: f64,
    rolling_resistance_crr: f64,
    wind_resistance_cw_kg_m: f64,
) -> Vec<u8> {
    let wind_raw = (wind_speed_mps * 1000.0)
        .round()
        .clamp(f64::from(i16::MIN), f64::from(i16::MAX)) as i16;
    let grade_raw = (grade_percent * 100.0)
        .round()
        .clamp(f64::from(i16::MIN), f64::from(i16::MAX)) as i16;
    let crr_raw = (rolling_resistance_crr * 10_000.0)
        .round()
        .clamp(0.0, 255.0) as u8;
    let cw_raw = (wind_resistance_cw_kg_m * 100.0).round().clamp(0.0, 255.0) as u8;

    let wind_b = wind_raw.to_le_bytes();
    let grade_b = grade_raw.to_le_bytes();
    vec![
        FTMS_OP_SET_SIMULATION_PARAMS,
        wind_b[0],
        wind_b[1],
        grade_b[0],
        grade_b[1],
        crr_raw,
        cw_raw,
    ]
}

/// Result status codes returned inside an FTMS Control Point indication (`0x2AD9`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum FtmsResultCode {
    Success,
    OpCodeNotSupported,
    InvalidParameter,
    OperationFailed,
    ControlNotPermitted,
    Unknown(u8),
}

impl From<u8> for FtmsResultCode {
    fn from(code: u8) -> Self {
        match code {
            0x01 => Self::Success,
            0x02 => Self::OpCodeNotSupported,
            0x03 => Self::InvalidParameter,
            0x04 => Self::OperationFailed,
            0x05 => Self::ControlNotPermitted,
            other => Self::Unknown(other),
        }
    }
}

/// Decoded indication from FTMS Control Point (`0x2AD9`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct FtmsControlResponse {
    pub request_opcode: u8,
    pub result: FtmsResultCode,
}

pub fn decode_control_point_response(bytes: &[u8]) -> Result<FtmsControlResponse, ProtocolError> {
    if bytes.len() < 3 {
        return Err(ProtocolError::PacketTooShort {
            expected: 3,
            actual: bytes.len(),
        });
    }
    if bytes[0] != FTMS_OP_RESPONSE_CODE {
        return Err(ProtocolError::UnexpectedOpcode(bytes[0]));
    }
    Ok(FtmsControlResponse {
        request_opcode: bytes[1],
        result: FtmsResultCode::from(bytes[2]),
    })
}

/// Decoded FTMS Machine Status notification (`0x2ADA`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum FtmsMachineStatus {
    Reset,
    StoppedOrPausedByUser(u8),
    StoppedBySafetyKey,
    StartedOrResumedByUser,
    TargetPowerChanged(i16),
    TargetResistanceChanged(u8),
    ControlPermissionLost,
    Other { opcode: u8, payload: Vec<u8> },
}

pub fn decode_machine_status(bytes: &[u8]) -> Result<FtmsMachineStatus, ProtocolError> {
    if bytes.is_empty() {
        return Err(ProtocolError::PacketTooShort {
            expected: 1,
            actual: 0,
        });
    }
    match bytes[0] {
        0x01 => Ok(FtmsMachineStatus::Reset),
        0x02 => Ok(FtmsMachineStatus::StoppedOrPausedByUser(
            bytes.get(1).copied().unwrap_or(0),
        )),
        0x03 => Ok(FtmsMachineStatus::StoppedBySafetyKey),
        0x04 => Ok(FtmsMachineStatus::StartedOrResumedByUser),
        0x08 if bytes.len() >= 3 => {
            Ok(FtmsMachineStatus::TargetPowerChanged(i16::from_le_bytes([
                bytes[1], bytes[2],
            ])))
        }
        0x07 if bytes.len() >= 2 => Ok(FtmsMachineStatus::TargetResistanceChanged(bytes[1])),
        FTMS_STATUS_CONTROL_PERMISSION_LOST => Ok(FtmsMachineStatus::ControlPermissionLost),
        opcode => Ok(FtmsMachineStatus::Other {
            opcode,
            payload: bytes[1..].to_vec(),
        }),
    }
}

/// Logical command queued inside [`FtmsControlQueue`].
#[derive(Debug, Clone, PartialEq)]
pub enum FtmsCommand {
    RequestControl,
    Reset,
    SetTargetPowerWatts(i16),
    SetTargetResistance(f64),
    SetSimulation {
        wind_speed_mps: f64,
        grade_percent: f64,
        crr: f64,
        cw_kg_m: f64,
    },
}

impl FtmsCommand {
    pub fn opcode(&self) -> u8 {
        match self {
            Self::RequestControl => FTMS_OP_REQUEST_CONTROL,
            Self::Reset => FTMS_OP_RESET,
            Self::SetTargetPowerWatts(_) => FTMS_OP_SET_TARGET_POWER,
            Self::SetTargetResistance(_) => FTMS_OP_SET_TARGET_RESISTANCE,
            Self::SetSimulation { .. } => FTMS_OP_SET_SIMULATION_PARAMS,
        }
    }

    pub fn encode(&self) -> Vec<u8> {
        match self {
            Self::RequestControl => encode_request_control(),
            Self::Reset => encode_reset(),
            Self::SetTargetPowerWatts(w) => encode_set_target_power(*w),
            Self::SetTargetResistance(r) => encode_set_target_resistance(*r),
            Self::SetSimulation {
                wind_speed_mps,
                grade_percent,
                crr,
                cw_kg_m,
            } => encode_set_simulation_params(*wind_speed_mps, *grade_percent, *crr, *cw_kg_m),
        }
    }

    fn is_coalescible_target(&self) -> bool {
        matches!(
            self,
            Self::SetTargetPowerWatts(_)
                | Self::SetTargetResistance(_)
                | Self::SetSimulation { .. }
        )
    }
}

/// Serializes FTMS Control Point (`0x2AD9`) writes per the FTMS v1.0 state machine:
/// - Executes lifecycle commands (`Reset`) ahead of lazily generated `RequestControl`.
/// - Always acquires `RequestControl` (`0x00`) before dispatching target writes.
/// - Allows at most **one** in-flight command awaiting an indication at a time.
/// - Coalesces superseded pending target commands ("latest wins").
/// - Ignores stale/mismatched indications whose opcode != `in_flight_opcode`.
/// - Rolls back via [`Self::on_write_failed`] or [`Self::poll_timeout`] so dropped
///   writes or missing indications can never deadlock the queue.
/// - Clears control grant immediately on `Reset` or Machine Status `0xFF`.
#[derive(Debug)]
pub struct FtmsControlQueue {
    has_control: bool,
    in_flight: Option<(FtmsCommand, i64)>,
    lifecycle_queue: VecDeque<FtmsCommand>,
    latest_target: Option<FtmsCommand>,
    pub indication_timeout_ms: i64,
}

impl Default for FtmsControlQueue {
    fn default() -> Self {
        Self {
            has_control: false,
            in_flight: None,
            lifecycle_queue: VecDeque::new(),
            latest_target: None,
            indication_timeout_ms: 3000,
        }
    }
}

impl FtmsControlQueue {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn has_control(&self) -> bool {
        self.has_control
    }

    pub fn in_flight_opcode(&self) -> Option<u8> {
        self.in_flight.as_ref().map(|(cmd, _)| cmd.opcode())
    }

    /// Enqueues a command. Target commands coalesce ("latest wins") and lazily
    /// trigger `RequestControl` only when `lifecycle_queue` is empty.
    pub fn enqueue(&mut self, cmd: FtmsCommand) {
        if cmd.is_coalescible_target() {
            self.latest_target = Some(cmd);
        } else if matches!(cmd, FtmsCommand::Reset) {
            // Reset supersedes any pending RequestControl or queued target writes.
            self.has_control = false;
            self.latest_target = None;
            self.lifecycle_queue
                .retain(|c| !matches!(c, FtmsCommand::RequestControl));
            self.lifecycle_queue.push_back(cmd);
        } else if matches!(cmd, FtmsCommand::RequestControl) {
            if !self.has_control
                && !self.has_pending_request_control()
                && self.in_flight_opcode() != Some(FTMS_OP_REQUEST_CONTROL)
            {
                self.lifecycle_queue.push_back(cmd);
            }
        } else {
            self.lifecycle_queue.push_back(cmd);
        }
    }

    /// Convenience wrapper calling [`Self::poll_next_write_at`] with timestamp `0`.
    pub fn poll_next_write(&mut self) -> Option<Vec<u8>> {
        self.poll_next_write_at(0)
    }

    /// Returns the next encoded FTMS frame to write if the channel is idle.
    pub fn poll_next_write_at(&mut self, now_ms: i64) -> Option<Vec<u8>> {
        if self.in_flight.is_some() {
            return None;
        }
        let cmd = if let Some(lifecycle) = self.lifecycle_queue.pop_front() {
            lifecycle
        } else if self.latest_target.is_some() {
            if !self.has_control {
                FtmsCommand::RequestControl
            } else {
                self.latest_target.take()?
            }
        } else {
            return None;
        };

        let bytes = cmd.encode();
        self.in_flight = Some((cmd, now_ms));
        Some(bytes)
    }

    /// Rolls back an in-flight command after a transport write failure so the
    /// queue can retry cleanly instead of deadlocking.
    pub fn on_write_failed(&mut self, opcode: u8) {
        let Some((cmd, sent_ms)) = self.in_flight.take() else {
            return;
        };
        if cmd.opcode() != opcode {
            self.in_flight = Some((cmd, sent_ms));
            return;
        }
        if cmd.is_coalescible_target() {
            if self.latest_target.is_none() {
                self.latest_target = Some(cmd);
            }
        } else if matches!(cmd, FtmsCommand::Reset) {
            self.lifecycle_queue.push_front(cmd);
        }
        // For RequestControl failure, poll_next_write_at will lazily re-issue it
        // whenever a target command is still pending.
    }

    /// Watchdog clearing a stalled in-flight command whose indication never arrived.
    /// Returns `Some(opcode)` if a timeout rollback occurred.
    pub fn poll_timeout(&mut self, now_ms: i64) -> Option<u8> {
        let (opcode, sent_ms) = self.in_flight.as_ref().map(|(c, t)| (c.opcode(), *t))?;
        if now_ms.saturating_sub(sent_ms) >= self.indication_timeout_ms {
            self.on_write_failed(opcode);
            return Some(opcode);
        }
        None
    }

    /// Processes a Control Point indication (`0x2AD9`). Stale or mismatched
    /// indications are ignored without mutating control state.
    pub fn on_indication(&mut self, response: FtmsControlResponse) {
        if self.in_flight_opcode() != Some(response.request_opcode) {
            return;
        }
        self.in_flight = None;

        match (response.request_opcode, response.result) {
            (FTMS_OP_REQUEST_CONTROL, FtmsResultCode::Success) => {
                self.has_control = true;
            }
            (FTMS_OP_RESET, FtmsResultCode::Success) => {
                self.has_control = false;
            }
            (_, FtmsResultCode::ControlNotPermitted) => {
                self.has_control = false;
            }
            _ => {}
        }
    }

    /// Processes a Machine Status notification (`0x2ADA`), revoking control
    /// grant immediately on `0xFF` (Control Permission Lost) or `Reset`.
    pub fn on_machine_status(&mut self, status: &FtmsMachineStatus) {
        if matches!(
            status,
            FtmsMachineStatus::ControlPermissionLost | FtmsMachineStatus::Reset
        ) {
            self.has_control = false;
            self.in_flight = None;
        }
    }

    fn has_pending_request_control(&self) -> bool {
        self.lifecycle_queue
            .iter()
            .any(|c| matches!(c, FtmsCommand::RequestControl))
    }
}
