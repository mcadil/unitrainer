//! Headless virtual trainer and physiological sensor simulation harness for
//! integration testing and demo mode without physical BLE hardware.

use core_domain::RiderProfile;
use physics_shaper::{CyclingPhysicsEngine, MAX_PHYSICS_DT_SECONDS};
use protocol_drivers::{
    GattTransport, ProtocolError, FTMS_OP_REQUEST_CONTROL, FTMS_OP_RESET, FTMS_OP_RESPONSE_CODE,
    FTMS_OP_SET_SIMULATION_PARAMS, FTMS_OP_SET_TARGET_POWER, FTMS_STATUS_CONTROL_PERMISSION_LOST,
    UUID_FTMS_CONTROL_POINT, UUID_FTMS_FEATURE, UUID_FTMS_STATUS, UUID_INDOOR_BIKE_DATA,
    UUID_SUPPORTED_POWER_RANGE,
};
use serde::{Deserialize, Serialize};
use std::collections::VecDeque;

/// Operating mode currently commanded on [`VirtualTrainer`].
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub enum VirtualTrainerMode {
    Erg {
        target_power_watts: f64,
    },
    Simulation {
        grade_percent: f64,
        crr: f64,
        cw: f64,
    },
}

/// Fault-injection knobs for stress-testing BLE reconnect and queue resilience.
#[derive(Debug, Clone, Copy, Default, PartialEq, Serialize, Deserialize)]
pub struct FaultInjectionConfig {
    /// Drops every Nth write when `Some(n)` (`n >= 1`).
    pub drop_every_nth_write: Option<u32>,
    /// Emits `0xFF` Control Permission Lost status every N seconds when `Some(s)`.
    pub control_loss_period_seconds: Option<f64>,
}

/// Simulated smart trainer implementing [`GattTransport`] with flywheel inertia,
/// first-order actuation lag, FTMS Control Point indications, and fault injection.
#[derive(Debug, Clone)]
pub struct VirtualTrainer {
    pub mode: VirtualTrainerMode,
    pub has_control: bool,
    pub applied_power_watts: f64,
    pub applied_grade_percent: f64,
    pub actuation_tau_seconds: f64,
    pub flywheel_inertia_tau_seconds: f64,
    pub physics: CyclingPhysicsEngine,
    pub faults: FaultInjectionConfig,
    write_count: u32,
    elapsed_since_fault_s: f64,
    indications: VecDeque<Vec<u8>>,
    status_notifications: VecDeque<Vec<u8>>,
}

impl Default for VirtualTrainer {
    fn default() -> Self {
        Self {
            mode: VirtualTrainerMode::Simulation {
                grade_percent: 0.0,
                crr: 0.004,
                cw: 0.35,
            },
            has_control: false,
            applied_power_watts: 0.0,
            applied_grade_percent: 0.0,
            actuation_tau_seconds: 1.5,
            flywheel_inertia_tau_seconds: 1.2,
            physics: CyclingPhysicsEngine::default(),
            faults: FaultInjectionConfig::default(),
            write_count: 0,
            elapsed_since_fault_s: 0.0,
            indications: VecDeque::new(),
            status_notifications: VecDeque::new(),
        }
    }
}

impl VirtualTrainer {
    pub fn pop_indication(&mut self) -> Option<Vec<u8>> {
        self.indications.pop_front()
    }

    pub fn pop_status_notification(&mut self) -> Option<Vec<u8>> {
        self.status_notifications.pop_front()
    }

    /// Manually injects an FTMS Machine Status `0xFF` Control Permission Lost event.
    pub fn inject_control_loss(&mut self) {
        self.has_control = false;
        self.status_notifications
            .push_back(vec![FTMS_STATUS_CONTROL_PERMISSION_LOST]);
    }

    /// Steps trainer actuation lag, flywheel inertia, and road-load physics.
    /// Non-finite inputs are ignored and `dt_seconds` is capped at `MAX_PHYSICS_DT_SECONDS`.
    pub fn step(
        &mut self,
        rider: &RiderProfile,
        rider_input_power_watts: f64,
        dt_seconds: f64,
    ) -> (f64, f64, f64) {
        if !dt_seconds.is_finite() || dt_seconds <= 0.0 {
            return (
                self.applied_power_watts,
                self.physics.speed_mps,
                self.physics.distance_meters,
            );
        }
        let bounded_dt = dt_seconds.min(MAX_PHYSICS_DT_SECONDS);
        let clean_input_power = if rider_input_power_watts.is_finite() {
            rider_input_power_watts.max(0.0)
        } else {
            0.0
        };

        if let Some(period) = self.faults.control_loss_period_seconds {
            if period.is_finite() && period > 0.0 {
                self.elapsed_since_fault_s += bounded_dt;
                if self.elapsed_since_fault_s >= period {
                    self.elapsed_since_fault_s = 0.0;
                    self.inject_control_loss();
                }
            }
        }

        let act_alpha = 1.0 - (-bounded_dt / self.actuation_tau_seconds.max(0.05)).exp();
        let inert_alpha = 1.0 - (-bounded_dt / self.flywheel_inertia_tau_seconds.max(0.05)).exp();

        match self.mode {
            VirtualTrainerMode::Erg { target_power_watts } => {
                self.applied_power_watts +=
                    inert_alpha * (target_power_watts - self.applied_power_watts);
                self.applied_grade_percent += act_alpha * (0.0 - self.applied_grade_percent);
            }
            VirtualTrainerMode::Simulation { grade_percent, .. } => {
                self.applied_grade_percent +=
                    act_alpha * (grade_percent - self.applied_grade_percent);
                self.applied_power_watts +=
                    inert_alpha * (clean_input_power - self.applied_power_watts);
            }
        }

        let (speed_mps, distance_m) = self.physics.step(
            rider,
            self.applied_power_watts,
            self.applied_grade_percent,
            bounded_dt,
        );
        (self.applied_power_watts, speed_mps, distance_m)
    }

    /// Encodes current state as an FTMS Indoor Bike Data (`0x2AD2`) notification.
    pub fn build_indoor_bike_data_frame(&self, cadence_rpm: f64, heart_rate_bpm: u8) -> Vec<u8> {
        let flags: u16 = (1 << 2) | (1 << 6) | (1 << 9);
        let speed_raw = (self.physics.speed_mps * 3.6 * 100.0)
            .round()
            .clamp(0.0, 65535.0) as u16;
        let cad_raw = if cadence_rpm.is_finite() {
            (cadence_rpm * 2.0).round().clamp(0.0, 65535.0) as u16
        } else {
            0
        };
        let pwr_raw = self.applied_power_watts.round().clamp(-32768.0, 32767.0) as i16;

        let mut buf = Vec::with_capacity(9);
        buf.extend_from_slice(&flags.to_le_bytes());
        buf.extend_from_slice(&speed_raw.to_le_bytes());
        buf.extend_from_slice(&cad_raw.to_le_bytes());
        buf.extend_from_slice(&pwr_raw.to_le_bytes());
        buf.push(heart_rate_bpm);
        buf
    }

    fn push_indication(&mut self, opcode: u8, result_code: u8) {
        self.indications
            .push_back(vec![FTMS_OP_RESPONSE_CODE, opcode, result_code]);
    }
}

impl GattTransport for VirtualTrainer {
    fn write_characteristic(
        &mut self,
        characteristic_uuid: &str,
        data: &[u8],
        _with_response: bool,
    ) -> Result<(), ProtocolError> {
        self.write_count = self.write_count.wrapping_add(1);
        if let Some(n) = self.faults.drop_every_nth_write {
            if n > 0 && self.write_count.is_multiple_of(n) {
                return Err(ProtocolError::Transport("simulated packet loss".into()));
            }
        }

        if characteristic_uuid != UUID_FTMS_CONTROL_POINT {
            return Ok(());
        }
        if data.is_empty() {
            return Err(ProtocolError::PacketTooShort {
                expected: 1,
                actual: 0,
            });
        }

        match data[0] {
            FTMS_OP_REQUEST_CONTROL => {
                self.has_control = true;
                self.push_indication(FTMS_OP_REQUEST_CONTROL, 0x01);
            }
            FTMS_OP_RESET => {
                self.has_control = false;
                self.mode = VirtualTrainerMode::Simulation {
                    grade_percent: 0.0,
                    crr: 0.004,
                    cw: 0.35,
                };
                self.push_indication(FTMS_OP_RESET, 0x01);
            }
            FTMS_OP_SET_TARGET_POWER => {
                if data.len() < 3 {
                    self.push_indication(FTMS_OP_SET_TARGET_POWER, 0x03); // InvalidParameter
                } else if !self.has_control {
                    self.push_indication(FTMS_OP_SET_TARGET_POWER, 0x05);
                } else {
                    let watts = f64::from(i16::from_le_bytes([data[1], data[2]]));
                    self.mode = VirtualTrainerMode::Erg {
                        target_power_watts: watts.max(0.0),
                    };
                    self.push_indication(FTMS_OP_SET_TARGET_POWER, 0x01);
                }
            }
            FTMS_OP_SET_SIMULATION_PARAMS => {
                if data.len() < 7 {
                    self.push_indication(FTMS_OP_SET_SIMULATION_PARAMS, 0x03); // InvalidParameter
                } else if !self.has_control {
                    self.push_indication(FTMS_OP_SET_SIMULATION_PARAMS, 0x05);
                } else {
                    let grade = f64::from(i16::from_le_bytes([data[3], data[4]])) * 0.01;
                    let crr = f64::from(data[5]) * 0.0001;
                    let cw = f64::from(data[6]) * 0.01;
                    self.mode = VirtualTrainerMode::Simulation {
                        grade_percent: grade,
                        crr,
                        cw,
                    };
                    self.push_indication(FTMS_OP_SET_SIMULATION_PARAMS, 0x01);
                }
            }
            other => {
                self.push_indication(other, 0x02);
            }
        }
        Ok(())
    }

    fn read_characteristic(&mut self, characteristic_uuid: &str) -> Result<Vec<u8>, ProtocolError> {
        match characteristic_uuid {
            UUID_FTMS_FEATURE => {
                let mut buf = Vec::with_capacity(8);
                buf.extend_from_slice(&0x0000_0003u32.to_le_bytes());
                buf.extend_from_slice(&0x0000_200Cu32.to_le_bytes());
                Ok(buf)
            }
            UUID_SUPPORTED_POWER_RANGE => {
                let mut buf = Vec::with_capacity(6);
                buf.extend_from_slice(&0i16.to_le_bytes());
                buf.extend_from_slice(&2000i16.to_le_bytes());
                buf.extend_from_slice(&1u16.to_le_bytes());
                Ok(buf)
            }
            UUID_INDOOR_BIKE_DATA => Ok(self.build_indoor_bike_data_frame(88.0, 140)),
            UUID_FTMS_STATUS => Ok(self
                .status_notifications
                .pop_front()
                .unwrap_or_else(|| vec![0x00])),
            other => Err(ProtocolError::Transport(format!(
                "unknown characteristic UUID: {other}"
            ))),
        }
    }
}

/// Snapshot produced by [`VirtualSensorPack::step`].
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct VirtualSensorReading {
    pub power_watts: f64,
    pub cadence_rpm: f64,
    pub heart_rate_bpm: u8,
    pub core_temp_celsius: f64,
    pub skin_temp_celsius: f64,
    pub heat_strain_index: f64,
}

/// Physiological sensor simulator generating coupled HR, cadence, power, and
/// core body temperature rise (attenuated by smart fan cooling).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VirtualSensorPack {
    pub heart_rate_bpm: f64,
    pub cadence_rpm: f64,
    pub core_temp_celsius: f64,
    pub skin_temp_celsius: f64,
    pub resting_hr_bpm: f64,
    pub ambient_temp_celsius: f64,
}

impl Default for VirtualSensorPack {
    fn default() -> Self {
        Self {
            heart_rate_bpm: 62.0,
            cadence_rpm: 88.0,
            core_temp_celsius: 37.0,
            skin_temp_celsius: 32.5,
            resting_hr_bpm: 60.0,
            ambient_temp_celsius: 21.0,
        }
    }
}

impl VirtualSensorPack {
    pub fn step(
        &mut self,
        rider: &RiderProfile,
        power_watts: f64,
        fan_percent: f64,
        dt_seconds: f64,
    ) -> VirtualSensorReading {
        let clean_dt = if dt_seconds.is_finite() && dt_seconds > 0.0 {
            dt_seconds.min(MAX_PHYSICS_DT_SECONDS)
        } else {
            0.0
        };
        let clean_power = if power_watts.is_finite() {
            power_watts.max(0.0)
        } else {
            0.0
        };
        let clean_fan = if fan_percent.is_finite() {
            fan_percent.clamp(0.0, 100.0)
        } else {
            0.0
        };

        let ftp = rider.ftp_watts.max(100.0);
        let intensity = (clean_power / ftp).clamp(0.0, 1.8);
        let hr_range = (f64::from(rider.max_heart_rate_bpm) - self.resting_hr_bpm).max(1.0);
        let target_hr = self.resting_hr_bpm + hr_range * (0.25 + 0.72 * intensity).clamp(0.0, 1.0);
        let hr_alpha = 1.0 - (-clean_dt / 18.0).exp();
        self.heart_rate_bpm += hr_alpha * (target_hr - self.heart_rate_bpm);

        let target_cadence = if clean_power <= 1.0 {
            0.0
        } else {
            (76.0 + 18.0 * intensity).clamp(60.0, 102.0)
        };
        self.cadence_rpm += (1.0 - (-clean_dt / 4.0).exp()) * (target_cadence - self.cadence_rpm);

        let cooling_factor = clean_fan / 100.0;
        let target_core = 37.0
            + intensity * (2.2 - 0.9 * cooling_factor)
            + ((self.ambient_temp_celsius - 20.0) * 0.04).max(0.0);
        let core_alpha = 1.0 - (-clean_dt / 360.0).exp();
        self.core_temp_celsius += core_alpha * (target_core - self.core_temp_celsius);

        let target_skin = 32.0 + intensity * 3.0 - cooling_factor * 1.4;
        let skin_alpha = 1.0 - (-clean_dt / 90.0).exp();
        self.skin_temp_celsius += skin_alpha * (target_skin - self.skin_temp_celsius);

        let hsi = (((self.core_temp_celsius - 37.0) / 2.5) * 7.0
            + ((self.heart_rate_bpm - self.resting_hr_bpm) / hr_range) * 3.0)
            .clamp(0.0, 10.0);

        VirtualSensorReading {
            power_watts: clean_power,
            cadence_rpm: self.cadence_rpm,
            heart_rate_bpm: self.heart_rate_bpm.round().clamp(30.0, 240.0) as u8,
            core_temp_celsius: self.core_temp_celsius,
            skin_temp_celsius: self.skin_temp_celsius,
            heat_strain_index: hsi,
        }
    }
}
