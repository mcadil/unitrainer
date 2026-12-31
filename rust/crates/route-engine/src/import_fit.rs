use crate::conditioning::{PastRideGhostTrace, RawRoutePoint, RouteError};
use fitparser::profile::MesgNum;
use fitparser::Value;

/// Conversion factor from Garmin FIT semicircles to WGS-84 decimal degrees.
/// `degrees = semicircles * (180.0 / 2^31)`.
pub const SEMICIRCLES_TO_DEG: f64 = 180.0 / 2_147_483_648.0;

/// Imported FIT activity/course data containing raw track points and an optional
/// `(elapsed_seconds, distance_meters)` trace for racing a historical ghost.
#[derive(Debug, Clone, PartialEq)]
pub struct ImportedFit {
    pub name: String,
    pub points: Vec<RawRoutePoint>,
    pub ghost_trace: Option<PastRideGhostTrace>,
}

/// Converts a Garmin FIT semicircle coordinate into decimal degrees.
pub fn semicircles_to_degrees(semicircles: i32) -> f64 {
    f64::from(semicircles) * SEMICIRCLES_TO_DEG
}

/// Parses raw FIT binary bytes using `fitparser`, preferring `enhanced_altitude`
/// over legacy `altitude` and extracting a [`PastRideGhostTrace`] when timestamps
/// and distances are present.
pub fn import_fit_bytes(bytes: &[u8]) -> Result<ImportedFit, RouteError> {
    let records =
        fitparser::from_bytes(bytes).map_err(|err| RouteError::FitParse(err.to_string()))?;

    let mut name: Option<String> = None;
    let mut points = Vec::new();
    let mut ghost_points: Vec<(f64, f64)> = Vec::new();
    let mut first_timestamp_ms: Option<i64> = None;

    for record in records {
        match record.kind() {
            MesgNum::Course => {
                if name.is_none() {
                    for field in record.fields() {
                        if field.name() == "name" {
                            if let Value::String(s) = field.value() {
                                if !s.trim().is_empty() {
                                    name = Some(s.trim().to_string());
                                }
                            }
                        }
                    }
                }
            }
            MesgNum::Record => {
                let mut lat_deg: Option<f64> = None;
                let mut lon_deg: Option<f64> = None;
                let mut enhanced_alt: Option<f64> = None;
                let mut legacy_alt: Option<f64> = None;
                let mut timestamp_ms: Option<i64> = None;
                let mut distance_m: Option<f64> = None;
                let mut heart_rate_bpm: Option<u8> = None;
                let mut cadence_rpm: Option<f64> = None;
                let mut power_watts: Option<f64> = None;

                for field in record.fields() {
                    match field.name() {
                        "position_lat" => {
                            if let Some(semi) = value_as_i32(field.value()) {
                                lat_deg = Some(semicircles_to_degrees(semi));
                            }
                        }
                        "position_long" => {
                            if let Some(semi) = value_as_i32(field.value()) {
                                lon_deg = Some(semicircles_to_degrees(semi));
                            }
                        }
                        "enhanced_altitude" => enhanced_alt = value_as_f64(field.value()),
                        "altitude" => legacy_alt = value_as_f64(field.value()),
                        "distance" => distance_m = value_as_f64(field.value()),
                        "heart_rate" => {
                            if let Some(hr) = value_as_f64(field.value()) {
                                if (0.0..=255.0).contains(&hr) {
                                    heart_rate_bpm = Some(hr.round() as u8);
                                }
                            }
                        }
                        "cadence" => cadence_rpm = value_as_f64(field.value()),
                        "power" => power_watts = value_as_f64(field.value()),
                        "timestamp" => {
                            if let Value::Timestamp(dt) = field.value() {
                                timestamp_ms = Some(dt.timestamp_millis());
                            }
                        }
                        _ => {}
                    }
                }

                if let (Some(ts), Some(dist)) = (timestamp_ms, distance_m) {
                    let base = *first_timestamp_ms.get_or_insert(ts);
                    let elapsed_s = ((ts - base) as f64 / 1000.0).max(0.0);
                    ghost_points.push((elapsed_s, dist.max(0.0)));
                }

                if let (Some(latitude_deg), Some(longitude_deg)) = (lat_deg, lon_deg) {
                    let elevation_meters = enhanced_alt.or(legacy_alt).unwrap_or(0.0);
                    points.push(RawRoutePoint {
                        latitude_deg,
                        longitude_deg,
                        elevation_meters,
                        timestamp_ms,
                        heart_rate_bpm,
                        cadence_rpm,
                        power_watts,
                    });
                }
            }
            _ => {}
        }
    }

    if points.is_empty() {
        return Err(RouteError::FitParse(
            "FIT file contains no geolocated record messages".into(),
        ));
    }

    let route_name = name.unwrap_or_else(|| "Imported FIT Route".into());
    let ghost_trace = if ghost_points.len() >= 2 {
        Some(PastRideGhostTrace {
            name: format!("{route_name} Ghost"),
            points: ghost_points,
        })
    } else {
        None
    };

    Ok(ImportedFit {
        name: route_name,
        points,
        ghost_trace,
    })
}

fn value_as_i32(value: &Value) -> Option<i32> {
    match value {
        Value::SInt32(v) => Some(*v),
        Value::SInt64(v) => i32::try_from(*v).ok(),
        _ => None,
    }
}

fn value_as_f64(value: &Value) -> Option<f64> {
    match value {
        Value::Float64(v) => v.is_finite().then_some(*v),
        Value::Float32(v) => v.is_finite().then_some(f64::from(*v)),
        Value::UInt8(v) => Some(f64::from(*v)),
        Value::UInt16(v) => Some(f64::from(*v)),
        Value::UInt32(v) => Some(f64::from(*v)),
        Value::UInt64(v) => Some(*v as f64),
        Value::SInt8(v) => Some(f64::from(*v)),
        Value::SInt16(v) => Some(f64::from(*v)),
        Value::SInt32(v) => Some(f64::from(*v)),
        Value::SInt64(v) => Some(*v as f64),
        _ => None,
    }
}
