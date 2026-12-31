//! Cubic virtual power curves for non-smart classic fluid and magnetic
//! wheel-on trainers paired with a BLE Speed/Cadence (`0x2A5B`) sensor.

use serde::{Deserialize, Serialize};

/// Cubic polynomial power curve:
/// `power_watts = max(0.0, c0 + c1 * v + c2 * v^2 + c3 * v^3)`
/// where `v` is wheel speed in **m/s**.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VirtualPowerCurve {
    pub name: String,
    pub c0: f64,
    pub c1: f64,
    pub c2: f64,
    pub c3: f64,
}

impl VirtualPowerCurve {
    /// Evaluates estimated wheel power in watts at `speed_mps`.
    /// Non-finite or non-positive speeds safely return `0.0 W`.
    pub fn estimate_power_watts(&self, speed_mps: f64) -> f64 {
        if !speed_mps.is_finite() || speed_mps <= 0.0 {
            return 0.0;
        }
        let v = speed_mps;
        let power = self.c0 + self.c1 * v + self.c2 * v * v + self.c3 * v * v * v;
        if power.is_finite() {
            power.max(0.0)
        } else {
            0.0
        }
    }

    /// Kurt Kinetic Road Machine fluid trainer curve (classic indoor benchmark).
    pub fn kurt_kinetic_road_machine() -> Self {
        Self {
            name: "Kurt Kinetic Road Machine".into(),
            c0: 0.0,
            c1: 11.48,
            c2: -0.095,
            c3: 0.145,
        }
    }

    /// Tacx Blue Matic magnetic trainer (middle resistance setting ~5/10).
    pub fn tacx_blue_matic() -> Self {
        Self {
            name: "Tacx Blue Matic (Lvl 5)".into(),
            c0: 0.0,
            c1: 14.5,
            c2: 0.62,
            c3: 0.025,
        }
    }

    /// Elite Qubo Fluid wheel-on trainer curve.
    pub fn elite_qubo_fluid() -> Self {
        Self {
            name: "Elite Qubo Fluid".into(),
            c0: 0.0,
            c1: 9.8,
            c2: 0.35,
            c3: 0.125,
        }
    }

    /// Balanced default fluid curve for unrecognized classic trainers.
    pub fn generic_fluid() -> Self {
        Self {
            name: "Generic Fluid Trainer".into(),
            c0: 0.0,
            c1: 10.5,
            c2: 0.25,
            c3: 0.13,
        }
    }
}
