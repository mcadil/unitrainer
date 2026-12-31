//! Tacx FE-C over BLE (`6E40FEC1-...`) frame encoder/decoder for Page 49
//! (Target Power) and Page 51 (Track Resistance).

use crate::transport::ProtocolError;

pub const FEC_SYNC_BYTE: u8 = 0xA4;
pub const FEC_PAYLOAD_LEN: u8 = 0x09;
pub const FEC_MSG_TYPE_ACK_DATA: u8 = 0x4F;
pub const FEC_PAGE_TARGET_POWER: u8 = 49; // 0x31
pub const FEC_PAGE_TRACK_RESISTANCE: u8 = 51; // 0x33

/// Decoded 8-byte ANT+ FE-C command page received over Tacx BLE UART framing.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum FecPage {
    TargetPower {
        power_watts: f64,
    },
    TrackResistance {
        grade_percent: f64,
        rolling_resistance_crr: f64,
    },
}

fn xor_checksum(bytes: &[u8]) -> u8 {
    bytes.iter().fold(0u8, |acc, &b| acc ^ b)
}

fn wrap_fec_frame(page: [u8; 8]) -> Vec<u8> {
    // Frame format: [sync=0xA4, len=0x09, type=0x4F, channel=0x05, page[0..8], xor_checksum]
    let mut frame = Vec::with_capacity(13);
    frame.push(FEC_SYNC_BYTE);
    frame.push(FEC_PAYLOAD_LEN);
    frame.push(FEC_MSG_TYPE_ACK_DATA);
    frame.push(0x05);
    frame.extend_from_slice(&page);
    let chk = xor_checksum(&frame);
    frame.push(chk);
    frame
}

/// Encodes FE-C Page 49 (Target Power) at `0.25 W` resolution up to `4000 W`
/// (`raw = 0..=16_000`). Non-finite inputs safely encode as `0 W`.
pub fn encode_fec_page49_target_power(power_watts: f64) -> Vec<u8> {
    let watts = if power_watts.is_finite() {
        power_watts
    } else {
        0.0
    };
    let raw = (watts * 4.0).round().clamp(0.0, 16_000.0) as u16;
    let b = raw.to_le_bytes();
    let page = [
        FEC_PAGE_TARGET_POWER,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        b[0],
        b[1],
    ];
    wrap_fec_frame(page)
}

/// Encodes FE-C Page 51 (Track Resistance):
/// - grade offset by `+200.00%` at `0.01%` resolution (`u16` LE, `-200..=+200%`)
/// - rolling resistance `Crr` at `5e-5` resolution (`u8`, default `0.004`)
///
/// Non-finite inputs safely encode `0%` grade and `0.004` Crr.
pub fn encode_fec_page51_track_resistance(
    grade_percent: f64,
    rolling_resistance_crr: f64,
) -> Vec<u8> {
    let grade = if grade_percent.is_finite() {
        grade_percent
    } else {
        0.0
    };
    let crr = if rolling_resistance_crr.is_finite() {
        rolling_resistance_crr
    } else {
        0.004
    };
    let grade_raw = ((grade + 200.0) * 100.0).round().clamp(0.0, 40_000.0) as u16;
    let crr_raw = (crr / 0.00005).round().clamp(0.0, 254.0) as u8;
    let g = grade_raw.to_le_bytes();
    let page = [
        FEC_PAGE_TRACK_RESISTANCE,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        g[0],
        g[1],
        crr_raw,
    ];
    wrap_fec_frame(page)
}

/// Validates exact frame length, header bytes (`sync=0xA4`, `len=0x09`,
/// `type=0x4F`), and XOR checksum before decoding FE-C Page 49 or Page 51.
pub fn decode_fec_frame(frame: &[u8]) -> Result<FecPage, ProtocolError> {
    if frame.len() != 13 {
        return Err(ProtocolError::InvalidPayload(format!(
            "expected exact 13-byte FE-C frame, got {}",
            frame.len()
        )));
    }
    if frame[0] != FEC_SYNC_BYTE {
        return Err(ProtocolError::UnexpectedOpcode(frame[0]));
    }
    if frame[1] != FEC_PAYLOAD_LEN || frame[2] != FEC_MSG_TYPE_ACK_DATA {
        return Err(ProtocolError::InvalidPayload(format!(
            "unexpected FE-C header len=0x{:02X} type=0x{:02X}",
            frame[1], frame[2]
        )));
    }
    let expected = xor_checksum(&frame[..12]);
    let actual = frame[12];
    if expected != actual {
        return Err(ProtocolError::InvalidChecksum { expected, actual });
    }
    let page = &frame[4..12];
    match page[0] {
        FEC_PAGE_TARGET_POWER => {
            let raw = u16::from_le_bytes([page[6], page[7]]);
            Ok(FecPage::TargetPower {
                power_watts: f64::from(raw) * 0.25,
            })
        }
        FEC_PAGE_TRACK_RESISTANCE => {
            let grade_raw = u16::from_le_bytes([page[5], page[6]]);
            let crr = if page[7] == 0xFF {
                0.004
            } else {
                f64::from(page[7]) * 0.00005
            };
            Ok(FecPage::TrackResistance {
                grade_percent: f64::from(grade_raw) * 0.01 - 200.0,
                rolling_resistance_crr: crr,
            })
        }
        other => Err(ProtocolError::UnexpectedOpcode(other)),
    }
}
