//! Legacy pre-FTMS Wahoo KICKR / KICKR SNAP BLE control encoders and decoder.
//!
//! Service/characteristic UUID: [`crate::transport::UUID_WAHOO_LEGACY_CONTROL`]
//! (`a026e005-0a7d-4ab3-97fa-f1500f9feb8b`).

use crate::transport::ProtocolError;

pub const WAHOO_OP_SET_RESISTANCE_MODE: u8 = 0x40;
pub const WAHOO_OP_SET_ERG_POWER: u8 = 0x42;
pub const WAHOO_OP_SET_SIM_PARAMS: u8 = 0x43;
pub const WAHOO_OP_SET_SIM_GRADE: u8 = 0x46;

/// Decoded command frame targeting the legacy Wahoo control characteristic.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum WahooLegacyCommand {
    /// Manual brake resistance fraction in `0.0..=1.0`.
    SetResistanceMode { fraction: f64 },
    /// Target ERG power in watts (`0..=4000`).
    SetErgPower { power_watts: u16 },
    /// Simulation physics parameters (`weight_kg`, rolling resistance `crr`,
    /// wind drag area `cwa_m2`).
    SetSimParams {
        weight_kg: f64,
        crr: f64,
        cwa_m2: f64,
    },
    /// Target road grade in percent (`-100.0..=+100.0`).
    SetSimGrade { grade_percent: f64 },
}

/// Encodes legacy Wahoo Set ERG Power (`0x42`, `u16` LE watts clamped `0..=4000`).
/// Non-finite inputs safely encode `0 W`.
pub fn encode_wahoo_set_erg_power(power_watts: f64) -> Vec<u8> {
    let watts = if power_watts.is_finite() {
        power_watts.round().clamp(0.0, 4000.0) as u16
    } else {
        0
    };
    let b = watts.to_le_bytes();
    vec![WAHOO_OP_SET_ERG_POWER, b[0], b[1]]
}

/// Encodes legacy Wahoo Set Sim Grade (`0x46`).
///
/// Protocol invariant: `grade_fraction = (grade_percent / 100.0).clamp(-1.0, 1.0)`
/// maps linearly onto `u16` via `((grade_fraction + 1.0) * 32768.0)` clamped to
/// `0..=65535` (so `0%` grade encodes as `32768`). Non-finite inputs encode `0%`.
pub fn encode_wahoo_set_sim_grade(grade_percent: f64) -> Vec<u8> {
    let grade_fraction = if grade_percent.is_finite() {
        (grade_percent / 100.0).clamp(-1.0, 1.0)
    } else {
        0.0
    };
    let raw = ((grade_fraction + 1.0) * 32_768.0)
        .round()
        .clamp(0.0, 65_535.0) as u16;
    let b = raw.to_le_bytes();
    vec![WAHOO_OP_SET_SIM_GRADE, b[0], b[1]]
}

/// Encodes legacy Wahoo Set Sim Parameters (`0x43`):
/// - `weight_kg`: `u16` LE in `0.01 kg` units
/// - `crr`: `u16` LE in `0.0001` units
/// - `cwa_m2`: `u16` LE in `0.001 m^2` units
///
/// Non-finite inputs fall back to safe defaults (`83.5 kg`, `0.004`, `0.32 m^2`).
pub fn encode_wahoo_set_sim_params(weight_kg: f64, crr: f64, cwa_m2: f64) -> Vec<u8> {
    let safe_weight = if weight_kg.is_finite() {
        weight_kg
    } else {
        83.5
    };
    let safe_crr = if crr.is_finite() { crr } else { 0.004 };
    let safe_cwa = if cwa_m2.is_finite() { cwa_m2 } else { 0.32 };

    let w_raw = (safe_weight * 100.0).round().clamp(0.0, 65_535.0) as u16;
    let crr_raw = (safe_crr * 10_000.0).round().clamp(0.0, 65_535.0) as u16;
    let cwa_raw = (safe_cwa * 1_000.0).round().clamp(0.0, 65_535.0) as u16;

    let wb = w_raw.to_le_bytes();
    let cb = crr_raw.to_le_bytes();
    let ab = cwa_raw.to_le_bytes();
    vec![
        WAHOO_OP_SET_SIM_PARAMS,
        wb[0],
        wb[1],
        cb[0],
        cb[1],
        ab[0],
        ab[1],
    ]
}

/// Encodes legacy Wahoo Set Resistance Mode (`0x40`, `0.0..=1.0` scaled to `0..=16383`).
/// Non-finite inputs safely encode `0.0`.
pub fn encode_wahoo_set_resistance_mode(fraction: f64) -> Vec<u8> {
    let safe = if fraction.is_finite() {
        fraction.clamp(0.0, 1.0)
    } else {
        0.0
    };
    let raw = (safe * 16_383.0).round().clamp(0.0, 16_383.0) as u16;
    let b = raw.to_le_bytes();
    vec![WAHOO_OP_SET_RESISTANCE_MODE, b[0], b[1]]
}

/// Decodes a legacy Wahoo control frame back into a [`WahooLegacyCommand`].
pub fn decode_wahoo_legacy_command(bytes: &[u8]) -> Result<WahooLegacyCommand, ProtocolError> {
    if bytes.is_empty() {
        return Err(ProtocolError::PacketTooShort {
            expected: 1,
            actual: 0,
        });
    }
    match bytes[0] {
        WAHOO_OP_SET_RESISTANCE_MODE => {
            if bytes.len() < 3 {
                return Err(ProtocolError::PacketTooShort {
                    expected: 3,
                    actual: bytes.len(),
                });
            }
            let raw = u16::from_le_bytes([bytes[1], bytes[2]]);
            Ok(WahooLegacyCommand::SetResistanceMode {
                fraction: (f64::from(raw) / 16_383.0).clamp(0.0, 1.0),
            })
        }
        WAHOO_OP_SET_ERG_POWER => {
            if bytes.len() < 3 {
                return Err(ProtocolError::PacketTooShort {
                    expected: 3,
                    actual: bytes.len(),
                });
            }
            let raw = u16::from_le_bytes([bytes[1], bytes[2]]);
            Ok(WahooLegacyCommand::SetErgPower { power_watts: raw })
        }
        WAHOO_OP_SET_SIM_PARAMS => {
            if bytes.len() < 7 {
                return Err(ProtocolError::PacketTooShort {
                    expected: 7,
                    actual: bytes.len(),
                });
            }
            let weight_kg = f64::from(u16::from_le_bytes([bytes[1], bytes[2]])) * 0.01;
            let crr = f64::from(u16::from_le_bytes([bytes[3], bytes[4]])) * 0.0001;
            let cwa_m2 = f64::from(u16::from_le_bytes([bytes[5], bytes[6]])) * 0.001;
            Ok(WahooLegacyCommand::SetSimParams {
                weight_kg,
                crr,
                cwa_m2,
            })
        }
        WAHOO_OP_SET_SIM_GRADE => {
            if bytes.len() < 3 {
                return Err(ProtocolError::PacketTooShort {
                    expected: 3,
                    actual: bytes.len(),
                });
            }
            let raw = u16::from_le_bytes([bytes[1], bytes[2]]);
            let grade_fraction = f64::from(raw) / 32_768.0 - 1.0;
            Ok(WahooLegacyCommand::SetSimGrade {
                grade_percent: grade_fraction * 100.0,
            })
        }
        other => Err(ProtocolError::UnexpectedOpcode(other)),
    }
}
