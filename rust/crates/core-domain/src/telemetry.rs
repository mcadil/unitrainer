use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Errors raised when validating domain models such as [`RiderProfile`].
#[derive(Debug, Error, PartialEq)]
pub enum DomainError {
    #[error("rider mass must be positive and finite, got {0} kg")]
    InvalidRiderMassKg(f64),
    #[error("bike mass must be non-negative and finite, got {0} kg")]
    InvalidBikeMassKg(f64),
    #[error("FTP must be positive and finite, got {0} W")]
    InvalidFtpWatts(f64),
    #[error("max heart rate must be positive, got {0} bpm")]
    InvalidMaxHeartRateBpm(u8),
    #[error("rolling resistance Crr must be positive and finite, got {0}")]
    InvalidRollingResistance(f64),
    #[error("drag area CdA must be positive and finite, got {0} m^2")]
    InvalidDragArea(f64),
    #[error("wheel circumference must be positive and finite, got {0} m")]
    InvalidWheelCircumference(f64),
}

/// Physical and physiological parameters for the active rider and bicycle.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RiderProfile {
    pub rider_mass_kg: f64,
    pub bike_mass_kg: f64,
    pub ftp_watts: f64,
    pub max_heart_rate_bpm: u8,
    pub rolling_resistance_crr: f64,
    pub drag_area_cda_m2: f64,
    pub wheel_circumference_m: f64,
}

impl Default for RiderProfile {
    fn default() -> Self {
        Self {
            rider_mass_kg: 75.0,
            bike_mass_kg: 8.5,
            ftp_watts: 250.0,
            max_heart_rate_bpm: 190,
            rolling_resistance_crr: 0.004,
            drag_area_cda_m2: 0.32,
            wheel_circumference_m: 2.096, // 700x23c nominal
        }
    }
}

impl RiderProfile {
    /// Combined system mass used in gravity, rolling, and inertia calculations.
    pub fn total_mass_kg(&self) -> f64 {
        self.rider_mass_kg + self.bike_mass_kg
    }

    /// Validates that all physical and physiological values are finite and in range.
    pub fn validate(&self) -> Result<(), DomainError> {
        if !self.rider_mass_kg.is_finite() || self.rider_mass_kg <= 0.0 {
            return Err(DomainError::InvalidRiderMassKg(self.rider_mass_kg));
        }
        if !self.bike_mass_kg.is_finite() || self.bike_mass_kg < 0.0 {
            return Err(DomainError::InvalidBikeMassKg(self.bike_mass_kg));
        }
        if !self.ftp_watts.is_finite() || self.ftp_watts <= 0.0 {
            return Err(DomainError::InvalidFtpWatts(self.ftp_watts));
        }
        if self.max_heart_rate_bpm == 0 {
            return Err(DomainError::InvalidMaxHeartRateBpm(self.max_heart_rate_bpm));
        }
        if !self.rolling_resistance_crr.is_finite() || self.rolling_resistance_crr <= 0.0 {
            return Err(DomainError::InvalidRollingResistance(
                self.rolling_resistance_crr,
            ));
        }
        if !self.drag_area_cda_m2.is_finite() || self.drag_area_cda_m2 <= 0.0 {
            return Err(DomainError::InvalidDragArea(self.drag_area_cda_m2));
        }
        if !self.wheel_circumference_m.is_finite() || self.wheel_circumference_m <= 0.0 {
            return Err(DomainError::InvalidWheelCircumference(
                self.wheel_circumference_m,
            ));
        }
        Ok(())
    }
}

/// Single instantaneous telemetry sample recorded during a ride session.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TelemetrySample {
    /// Absolute wall-clock timestamp in Unix epoch milliseconds.
    pub timestamp_ms: i64,
    /// Active (non-paused) elapsed time since session start, in seconds.
    pub elapsed_seconds: f64,
    /// Cumulative horizontal distance travelled, in meters.
    pub distance_meters: f64,
    /// Virtual road speed, in meters per second.
    pub speed_mps: f64,
    /// Measured or simulated mechanical power, in watts.
    pub power_watts: f64,
    /// Pedaling cadence in revolutions per minute, if available.
    pub cadence_rpm: Option<f64>,
    /// Heart rate in beats per minute, if available.
    pub heart_rate_bpm: Option<u8>,
    /// Core body temperature in degrees Celsius (e.g., greenTEG CORE sensor).
    pub core_temp_celsius: Option<f64>,
    /// Skin temperature in degrees Celsius.
    pub skin_temp_celsius: Option<f64>,
    /// Thermal heat strain index (typically 0.0..=10.0).
    pub heat_strain_index: Option<f64>,
    /// Unfiltered route slope at the current distance, in percent grade.
    pub raw_grade_percent: f64,
    /// Conditioned and jerk-limited slope sent to the trainer, in percent grade.
    pub smoothed_grade_percent: f64,
    /// Current altitude in meters above mean sea level.
    pub elevation_meters: f64,
    /// WGS-84 latitude in decimal degrees, if following a geospatial route.
    pub latitude_deg: Option<f64>,
    /// WGS-84 longitude in decimal degrees, if following a geospatial route.
    pub longitude_deg: Option<f64>,
}

/// Aggregated statistics for a single lap or workout segment.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RideLapSummary {
    pub lap_index: u16,
    pub start_timestamp_ms: i64,
    pub end_timestamp_ms: i64,
    /// Wall-clock elapsed time between lap start and end (including pauses).
    pub elapsed_seconds: f64,
    /// Active (non-paused) timer duration inside the lap.
    pub duration_seconds: f64,
    pub distance_meters: f64,
    pub avg_power_watts: f64,
    pub max_power_watts: f64,
    pub normalized_power_watts: Option<f64>,
    pub avg_speed_mps: f64,
    pub avg_heart_rate_bpm: Option<u8>,
    pub max_heart_rate_bpm: Option<u8>,
    pub avg_cadence_rpm: Option<f64>,
    pub total_ascent_meters: f64,
    pub total_descent_meters: f64,
    pub label: Option<String>,
}

/// Session-wide roll-up metrics derived from recorded telemetry samples.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SessionSummary {
    pub start_timestamp_ms: i64,
    pub end_timestamp_ms: i64,
    pub total_elapsed_seconds: f64,
    pub total_timer_seconds: f64,
    pub total_distance_meters: f64,
    pub total_work_joules: f64,
    pub avg_power_watts: f64,
    pub max_power_watts: f64,
    pub normalized_power_watts: Option<f64>,
    pub intensity_factor: Option<f64>,
    pub tss: Option<f64>,
    pub avg_speed_mps: f64,
    pub max_speed_mps: f64,
    pub avg_heart_rate_bpm: Option<u8>,
    pub max_heart_rate_bpm: Option<u8>,
    pub avg_cadence_rpm: Option<f64>,
    pub total_ascent_meters: f64,
    pub total_descent_meters: f64,
    pub max_core_temp_celsius: Option<f64>,
}

/// Complete recorded cycling session suitable for FIT/GPX export and cloud upload.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RecordedRide {
    pub name: String,
    pub rider_profile: RiderProfile,
    pub samples: Vec<TelemetrySample>,
    pub laps: Vec<RideLapSummary>,
    pub summary: SessionSummary,
}
