//! Binary and JSON payload encoders for smart fans (Wahoo Headwind, MQTT/ESPHome)
//! and motorized bike-pitch stands (Elite Rizer).

use serde::Serialize;

/// Encodes Wahoo Headwind manual fan-speed command (`[0x02, percent_0_to_100]`).
/// Non-finite inputs safely encode as `0%`.
pub fn encode_headwind_speed_percent(fan_percent: f64) -> Vec<u8> {
    let pct = if fan_percent.is_finite() {
        fan_percent.round().clamp(0.0, 100.0) as u8
    } else {
        0
    };
    vec![0x02, pct]
}

/// Encodes an Elite Rizer target incline command in `0.01%` units (`i16` LE),
/// clamped to the hardware range `-10.0%..=+20.0%`. Non-finite inputs encode `0%`.
pub fn encode_rizer_incline_command(grade_percent: f64) -> Vec<u8> {
    let clamped = if grade_percent.is_finite() {
        grade_percent.clamp(-10.0, 20.0)
    } else {
        0.0
    };
    let raw = (clamped * 100.0).round() as i16;
    let b = raw.to_le_bytes();
    vec![0x06, b[0], b[1]]
}

#[derive(Serialize)]
struct MqttAccessoryPayload {
    fan_percent: f64,
    pitch_grade_percent: f64,
    safety_override: bool,
}

/// Encodes a strictly valid JSON MQTT/ESPHome state payload for DIY smart fans
/// and pitch rigs. Non-finite inputs are sanitized to `0.0`, and pitch grade is
/// clamped to the hardware range `-10.0%..=+20.0%` matching Elite Rizer limits.
pub fn encode_mqtt_accessory_payload(
    fan_percent: f64,
    pitch_grade_percent: f64,
    safety_override_active: bool,
) -> String {
    let fan = if fan_percent.is_finite() {
        (fan_percent.clamp(0.0, 100.0) * 10.0).round() / 10.0
    } else {
        0.0
    };
    let pitch = if pitch_grade_percent.is_finite() {
        (pitch_grade_percent.clamp(-10.0, 20.0) * 100.0).round() / 100.0
    } else {
        0.0
    };
    let payload = MqttAccessoryPayload {
        fan_percent: fan,
        pitch_grade_percent: pitch,
        safety_override: safety_override_active,
    };
    serde_json::to_string(&payload).unwrap_or_else(|_| {
        "{\"fan_percent\":0.0,\"pitch_grade_percent\":0.0,\"safety_override\":false}".into()
    })
}
