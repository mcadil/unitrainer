//! Shared domain models, telemetry structures, physiology metrics, and
//! hardware capability/command abstractions for Cyklotrenazer.

pub mod devices;
pub mod metrics;
pub mod telemetry;

pub use devices::{ActuatorCommand, DeviceCapability};
pub use metrics::{
    celsius_to_fahrenheit, compute_elevation_totals, compute_intensity_factor,
    compute_normalized_power, compute_tss, fahrenheit_to_celsius, kmh_to_mps, mps_to_kmh,
    ElevationTotals,
};
pub use telemetry::{RecordedRide, RideLapSummary, RiderProfile, SessionSummary, TelemetrySample};
