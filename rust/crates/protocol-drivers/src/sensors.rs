//! Decoders for BLE cycling and physiological sensors: Heart Rate (`0x2A37`),
//! Cycling Power (`0x2A63`), Speed/Cadence (`0x2A5B`), Health Thermometer (`0x2A1C`),
//! and greenTEG CORE custom thermal telemetry.

use crate::transport::ProtocolError;
use serde::{Deserialize, Serialize};

/// Decoded Heart Rate Measurement (`0x2A37`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HeartRateMeasurement {
    pub heart_rate_bpm: u16,
    pub sensor_contact_detected: Option<bool>,
    pub energy_expended_kj: Option<u16>,
    pub rr_intervals_1024s: Vec<u16>,
}

pub fn decode_heart_rate_measurement(bytes: &[u8]) -> Result<HeartRateMeasurement, ProtocolError> {
    if bytes.len() < 2 {
        return Err(ProtocolError::PacketTooShort {
            expected: 2,
            actual: bytes.len(),
        });
    }
    let flags = bytes[0];
    let mut offset = 1usize;

    let heart_rate_bpm = if (flags & 0x01) != 0 {
        if bytes.len() < 3 {
            return Err(ProtocolError::PacketTooShort {
                expected: 3,
                actual: bytes.len(),
            });
        }
        let hr = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
        offset += 2;
        hr
    } else {
        let hr = u16::from(bytes[offset]);
        offset += 1;
        hr
    };

    let sensor_contact_detected = if (flags & 0x04) != 0 {
        Some((flags & 0x02) != 0)
    } else {
        None
    };

    let energy_expended_kj = if (flags & 0x08) != 0 {
        if offset + 2 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 2,
                actual: bytes.len(),
            });
        }
        let e = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
        offset += 2;
        Some(e)
    } else {
        None
    };

    let mut rr_intervals_1024s = Vec::new();
    if (flags & 0x10) != 0 {
        while offset + 2 <= bytes.len() {
            rr_intervals_1024s.push(u16::from_le_bytes([bytes[offset], bytes[offset + 1]]));
            offset += 2;
        }
    }

    Ok(HeartRateMeasurement {
        heart_rate_bpm,
        sensor_contact_detected,
        energy_expended_kj,
        rr_intervals_1024s,
    })
}

/// Decoded Cycling Power Measurement (`0x2A63`).
///
/// Protocol unit distinction per Bluetooth SIG CPS v1.1:
/// - `last_wheel_event_time_2048s` uses **1/2048 s** ticks (unlike CSC `0x2A5B`!).
/// - `last_crank_event_time_1024s` uses **1/1024 s** ticks.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CyclingPowerMeasurement {
    pub instantaneous_power_watts: i16,
    pub pedal_power_balance_percent: Option<f64>,
    pub accumulated_torque_nm: Option<f64>,
    pub cumulative_wheel_revs: Option<u32>,
    pub last_wheel_event_time_2048s: Option<u16>,
    pub cumulative_crank_revs: Option<u16>,
    pub last_crank_event_time_1024s: Option<u16>,
}

pub fn decode_cycling_power_measurement(
    bytes: &[u8],
) -> Result<CyclingPowerMeasurement, ProtocolError> {
    if bytes.len() < 4 {
        return Err(ProtocolError::PacketTooShort {
            expected: 4,
            actual: bytes.len(),
        });
    }
    let flags = u16::from_le_bytes([bytes[0], bytes[1]]);
    let instantaneous_power_watts = i16::from_le_bytes([bytes[2], bytes[3]]);
    let mut offset = 4usize;

    let pedal_power_balance_percent = if (flags & (1 << 0)) != 0 {
        if offset + 1 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 1,
                actual: bytes.len(),
            });
        }
        let val = f64::from(bytes[offset]) * 0.5;
        offset += 1;
        Some(val)
    } else {
        None
    };

    let accumulated_torque_nm = if (flags & (1 << 2)) != 0 {
        if offset + 2 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 2,
                actual: bytes.len(),
            });
        }
        let val = f64::from(u16::from_le_bytes([bytes[offset], bytes[offset + 1]])) / 32.0;
        offset += 2;
        Some(val)
    } else {
        None
    };

    let (cumulative_wheel_revs, last_wheel_event_time_2048s) = if (flags & (1 << 4)) != 0 {
        if offset + 6 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 6,
                actual: bytes.len(),
            });
        }
        let revs = u32::from_le_bytes([
            bytes[offset],
            bytes[offset + 1],
            bytes[offset + 2],
            bytes[offset + 3],
        ]);
        let time = u16::from_le_bytes([bytes[offset + 4], bytes[offset + 5]]);
        offset += 6;
        (Some(revs), Some(time))
    } else {
        (None, None)
    };

    let (cumulative_crank_revs, last_crank_event_time_1024s) = if (flags & (1 << 5)) != 0 {
        if offset + 4 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 4,
                actual: bytes.len(),
            });
        }
        let revs = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
        let time = u16::from_le_bytes([bytes[offset + 2], bytes[offset + 3]]);
        (Some(revs), Some(time))
    } else {
        (None, None)
    };

    Ok(CyclingPowerMeasurement {
        instantaneous_power_watts,
        pedal_power_balance_percent,
        accumulated_torque_nm,
        cumulative_wheel_revs,
        last_wheel_event_time_2048s,
        cumulative_crank_revs,
        last_crank_event_time_1024s,
    })
}

/// Decoded Cycling Speed and Cadence (CSC) measurement (`0x2A5B`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct CscMeasurement {
    pub cumulative_wheel_revs: Option<u32>,
    pub last_wheel_event_time_1024s: Option<u16>,
    pub cumulative_crank_revs: Option<u16>,
    pub last_crank_event_time_1024s: Option<u16>,
}

/// Computed speed and cadence deltas after wrapping rollover subtraction.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct CscSample {
    pub speed_mps: Option<f64>,
    pub cadence_rpm: Option<f64>,
}

pub fn decode_csc_measurement(bytes: &[u8]) -> Result<CscMeasurement, ProtocolError> {
    if bytes.is_empty() {
        return Err(ProtocolError::PacketTooShort {
            expected: 1,
            actual: 0,
        });
    }
    let flags = bytes[0];
    let mut offset = 1usize;

    let (cumulative_wheel_revs, last_wheel_event_time_1024s) = if (flags & 0x01) != 0 {
        if offset + 6 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 6,
                actual: bytes.len(),
            });
        }
        let revs = u32::from_le_bytes([
            bytes[offset],
            bytes[offset + 1],
            bytes[offset + 2],
            bytes[offset + 3],
        ]);
        let time = u16::from_le_bytes([bytes[offset + 4], bytes[offset + 5]]);
        offset += 6;
        (Some(revs), Some(time))
    } else {
        (None, None)
    };

    let (cumulative_crank_revs, last_crank_event_time_1024s) = if (flags & 0x02) != 0 {
        if offset + 4 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 4,
                actual: bytes.len(),
            });
        }
        let revs = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
        let time = u16::from_le_bytes([bytes[offset + 2], bytes[offset + 3]]);
        (Some(revs), Some(time))
    } else {
        (None, None)
    };

    Ok(CscMeasurement {
        cumulative_wheel_revs,
        last_wheel_event_time_1024s,
        cumulative_crank_revs,
        last_crank_event_time_1024s,
    })
}

/// Stateful helper that computes speed (m/s) and cadence (RPM) across CSC
/// `u32`/`u16` counter wrap-around using modular wrapping subtraction, rejecting
/// invalid wheel circumferences, pause gaps, and implausible spikes.
#[derive(Debug, Default)]
pub struct CscTracker {
    prev_wheel: Option<(u32, u16)>,
    prev_crank: Option<(u16, u16)>,
}

impl CscTracker {
    pub const MAX_PLAUSIBLE_SPEED_MPS: f64 = 45.0; // 162 km/h
    pub const MAX_PLAUSIBLE_CADENCE_RPM: f64 = 250.0;
    pub const MAX_EVENT_GAP_SECONDS: f64 = 10.0;

    pub fn reset(&mut self) {
        self.prev_wheel = None;
        self.prev_crank = None;
    }

    pub fn update(&mut self, msg: &CscMeasurement, wheel_circumference_m: f64) -> CscSample {
        let valid_circ = wheel_circumference_m.is_finite() && wheel_circumference_m > 0.0;
        let mut speed_mps = None;
        if let (Some(revs), Some(time)) =
            (msg.cumulative_wheel_revs, msg.last_wheel_event_time_1024s)
        {
            if let Some((prev_revs, prev_time)) = self.prev_wheel {
                let d_revs = revs.wrapping_sub(prev_revs);
                let d_time = time.wrapping_sub(prev_time);
                if d_time > 0 && valid_circ {
                    let dt_s = f64::from(d_time) / 1024.0;
                    if d_revs == 0 {
                        speed_mps = Some(0.0);
                    } else if dt_s <= Self::MAX_EVENT_GAP_SECONDS {
                        let candidate = (f64::from(d_revs) * wheel_circumference_m) / dt_s;
                        if candidate <= Self::MAX_PLAUSIBLE_SPEED_MPS {
                            speed_mps = Some(candidate);
                        }
                    }
                }
            }
            self.prev_wheel = Some((revs, time));
        }

        let mut cadence_rpm = None;
        if let (Some(revs), Some(time)) =
            (msg.cumulative_crank_revs, msg.last_crank_event_time_1024s)
        {
            if let Some((prev_revs, prev_time)) = self.prev_crank {
                let d_revs = revs.wrapping_sub(prev_revs);
                let d_time = time.wrapping_sub(prev_time);
                if d_time > 0 {
                    let dt_s = f64::from(d_time) / 1024.0;
                    if d_revs == 0 {
                        cadence_rpm = Some(0.0);
                    } else if dt_s <= Self::MAX_EVENT_GAP_SECONDS {
                        let candidate = (f64::from(d_revs) / dt_s) * 60.0;
                        if candidate <= Self::MAX_PLAUSIBLE_CADENCE_RPM {
                            cadence_rpm = Some(candidate);
                        }
                    }
                }
            }
            self.prev_crank = Some((revs, time));
        }

        CscSample {
            speed_mps,
            cadence_rpm,
        }
    }
}

/// Decodes IEEE-11073 32-bit FLOAT (`mantissa: i24 LE`, `exponent: i8`) used by
/// Health Thermometer (`0x2A1C`).
pub fn decode_ieee11073_float(bytes: [u8; 4]) -> Result<f64, ProtocolError> {
    let raw = u32::from_le_bytes(bytes);
    // Reserved IEEE-11073 sentinels: NaN, NRes, RFU, +Inf, and -Inf.
    if matches!(raw, 0x007F_FFFE..=0x0080_0002) {
        return Err(ProtocolError::InvalidPayload(
            "IEEE-11073 float is NaN, RFU, or sentinel".into(),
        ));
    }
    let mut mantissa = (raw & 0x00FF_FFFF) as i32;
    if (mantissa & 0x0080_0000) != 0 {
        mantissa |= !0x00FF_FFFF; // sign-extend 24-bit two's complement
    }
    let exponent = bytes[3] as i8;
    let value = f64::from(mantissa) * 10_f64.powi(i32::from(exponent));
    if !value.is_finite() {
        return Err(ProtocolError::InvalidPayload(
            "IEEE-11073 float overflows f64".into(),
        ));
    }
    Ok(value)
}

/// Decodes Health Thermometer Measurement (`0x2A1C`), returning temperature in Celsius.
pub fn decode_health_thermometer(bytes: &[u8]) -> Result<f64, ProtocolError> {
    if bytes.len() < 5 {
        return Err(ProtocolError::PacketTooShort {
            expected: 5,
            actual: bytes.len(),
        });
    }
    let flags = bytes[0];
    let temp = decode_ieee11073_float([bytes[1], bytes[2], bytes[3], bytes[4]])?;
    if (flags & 0x01) != 0 {
        Ok(core_domain::fahrenheit_to_celsius(temp))
    } else {
        Ok(temp)
    }
}

/// Decoded greenTEG CORE BLE Body Temperature Measurement (`0x2101`) payload.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct CoreThermalTelemetry {
    pub core_temp_celsius: f64,
    pub skin_temp_celsius: Option<f64>,
    pub quality_score: Option<u8>,
    pub heat_strain_index: Option<f64>,
}

/// Decodes a greenTEG CORE BLE notification matching the documented `0x2101` flags:
/// - byte 0: flags
///   - bit 0 (`0x01`): skin temperature present (`i16` LE, `0.01`)
///   - bit 1 (`0x02`): core temperature reserved flag
///   - bit 2 (`0x04`): quality/state byte present (`u8`)
///   - bit 3 (`0x08`): temperature values encoded in °F (converted to °C)
///   - bit 4 (`0x10`): heat strain index present (`u8`, `0.1`; `0xFF` = invalid)
/// - bytes 1..3: core temperature (`i16` LE, `0.01`; `i16::MAX`/`i16::MIN` invalid)
/// - optional fields in ascending flag order (`skin`, `quality`, `HSI`).
pub fn decode_core_custom_payload(bytes: &[u8]) -> Result<CoreThermalTelemetry, ProtocolError> {
    if bytes.len() < 3 {
        return Err(ProtocolError::PacketTooShort {
            expected: 3,
            actual: bytes.len(),
        });
    }
    let flags = bytes[0];
    let in_fahrenheit = (flags & 0x08) != 0;
    let convert = |raw: i16| -> f64 {
        let v = f64::from(raw) * 0.01;
        if in_fahrenheit {
            core_domain::fahrenheit_to_celsius(v)
        } else {
            v
        }
    };

    let core_raw = i16::from_le_bytes([bytes[1], bytes[2]]);
    if matches!(core_raw, i16::MAX | i16::MIN) {
        return Err(ProtocolError::InvalidPayload(
            "CORE core temperature contains invalid sentinel".into(),
        ));
    }
    let core_temp_celsius = convert(core_raw);
    let mut offset = 3usize;

    let skin_temp_celsius = if (flags & 0x01) != 0 {
        if offset + 2 > bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 2,
                actual: bytes.len(),
            });
        }
        let raw = i16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
        offset += 2;
        if matches!(raw, i16::MAX | i16::MIN) {
            None
        } else {
            Some(convert(raw))
        }
    } else {
        None
    };

    let quality_score = if (flags & 0x04) != 0 {
        if offset >= bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 1,
                actual: bytes.len(),
            });
        }
        let q = bytes[offset];
        offset += 1;
        Some(q)
    } else {
        None
    };

    let heat_strain_index = if (flags & 0x10) != 0 {
        if offset >= bytes.len() {
            return Err(ProtocolError::PacketTooShort {
                expected: offset + 1,
                actual: bytes.len(),
            });
        }
        let raw = bytes[offset];
        if raw == 0xFF {
            None
        } else {
            Some(f64::from(raw) * 0.1)
        }
    } else {
        None
    };

    Ok(CoreThermalTelemetry {
        core_temp_celsius,
        skin_temp_celsius,
        quality_score,
        heat_strain_index,
    })
}
