use serde::{Deserialize, Serialize};

/// Capabilities exposed by a connected indoor trainer, sensor, or accessory.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum DeviceCapability {
    TrainerResistance,
    TrainerErg,
    TrainerSimulation,
    PowerMeasurement,
    CadenceMeasurement,
    SpeedMeasurement,
    HeartRateMeasurement,
    CoreTemperatureMeasurement,
    PitchActuator,
    SmartFanActuator,
}

/// High-level hardware actuator commands produced by the session runtime and
/// translated into protocol-specific frames by `protocol-drivers`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum ActuatorCommand {
    /// FTMS/FE-C road simulation parameters.
    SetSimulation {
        grade_percent: f64,
        wind_speed_mps: f64,
        rolling_resistance_crr: f64,
        aero_drag_cw_kg_per_m: f64,
    },
    /// Constant target power for ERG mode workouts.
    SetErgPower { power_watts: u16 },
    /// Motorized bike-tilt command (e.g., Elite Rizer, KICKR CLIMB).
    SetPitchPercent { grade_percent: f64 },
    /// Closed-loop cooling fan speed command (`0.0..=100.0`).
    SetFanPercent { fan_percent: f64 },
}
