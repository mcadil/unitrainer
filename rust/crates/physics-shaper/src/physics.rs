use core_domain::RiderProfile;
use serde::{Deserialize, Serialize};

/// Standard gravitational acceleration, in m/s^2.
pub const GRAVITY_MPS2: f64 = 9.80665;
/// Standard sea-level dry air density, in kg/m^3.
pub const DEFAULT_AIR_DENSITY_KG_M3: f64 = 1.225;
/// Upper bound on a single physics integration step to prevent CPU stalls.
pub const MAX_PHYSICS_DT_SECONDS: f64 = 60.0;

/// Configurable environmental and mechanical parameters for [`CyclingPhysicsEngine`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PhysicsParams {
    pub air_density_kg_m3: f64,
    pub headwind_mps: f64,
    /// Aerodynamic drafting multiplier (`1.0` solo, `< 1.0` sheltered in pack).
    pub draft_factor: f64,
    /// Chain/drivetrain mechanical efficiency (`0.0 < eta <= 1.0`).
    pub drivetrain_efficiency: f64,
    /// Maximum allowed virtual speed to guard extreme descents, in m/s.
    pub max_speed_mps: f64,
}

impl Default for PhysicsParams {
    fn default() -> Self {
        Self {
            air_density_kg_m3: DEFAULT_AIR_DENSITY_KG_M3,
            headwind_mps: 0.0,
            draft_factor: 1.0,
            drivetrain_efficiency: 0.97,
            max_speed_mps: 30.0, // 108 km/h safety cap
        }
    }
}

/// Instantaneous force breakdown computed by the road-load model.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RoadLoadForces {
    pub drive_newtons: f64,
    pub gravity_newtons: f64,
    pub rolling_newtons: f64,
    pub aero_newtons: f64,
    pub net_newtons: f64,
}

/// Road-load cycling physics engine using gravity, rolling resistance, and
/// quadratic aerodynamic drag.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CyclingPhysicsEngine {
    pub params: PhysicsParams,
    pub speed_mps: f64,
    pub distance_meters: f64,
}

impl Default for CyclingPhysicsEngine {
    fn default() -> Self {
        Self::new(PhysicsParams::default())
    }
}

impl CyclingPhysicsEngine {
    pub fn new(params: PhysicsParams) -> Self {
        Self {
            params,
            speed_mps: 0.0,
            distance_meters: 0.0,
        }
    }

    pub fn reset(&mut self) {
        self.speed_mps = 0.0;
        self.distance_meters = 0.0;
    }

    /// Evaluates road-load forces at the given speed, power, and road grade.
    pub fn forces(
        &self,
        rider: &RiderProfile,
        power_watts: f64,
        grade_percent: f64,
        speed_mps: f64,
    ) -> RoadLoadForces {
        let mass_kg = rider.total_mass_kg().max(1.0);
        let theta_rad = (grade_percent / 100.0).atan();
        let gravity_newtons = mass_kg * GRAVITY_MPS2 * theta_rad.sin();
        let rolling_newtons =
            rider.rolling_resistance_crr.max(0.0) * mass_kg * GRAVITY_MPS2 * theta_rad.cos();

        let v_rel = speed_mps + self.params.headwind_mps;
        let aero_newtons = 0.5
            * self.params.air_density_kg_m3.max(0.0)
            * rider.drag_area_cda_m2.max(0.0)
            * self.params.draft_factor.clamp(0.1, 1.5)
            * v_rel
            * v_rel.abs();

        // Small-speed floor prevents singular drive force (P / v) when accelerating from rest.
        let v_effective = speed_mps.max(0.5);
        let wheel_power_watts =
            power_watts.max(0.0) * self.params.drivetrain_efficiency.clamp(0.5, 1.0);
        let drive_newtons = wheel_power_watts / v_effective;

        let net_newtons = drive_newtons - (gravity_newtons + rolling_newtons + aero_newtons);
        RoadLoadForces {
            drive_newtons,
            gravity_newtons,
            rolling_newtons,
            aero_newtons,
            net_newtons,
        }
    }

    /// Advances speed and distance over `dt_seconds` using fixed sub-steps for
    /// stability across variable UI/telemetry frame intervals.
    ///
    /// Returns `(speed_mps, distance_meters)`.
    pub fn step(
        &mut self,
        rider: &RiderProfile,
        power_watts: f64,
        grade_percent: f64,
        dt_seconds: f64,
    ) -> (f64, f64) {
        if !dt_seconds.is_finite() || dt_seconds <= 0.0 {
            return (self.speed_mps, self.distance_meters);
        }

        let bounded_dt = dt_seconds.min(MAX_PHYSICS_DT_SECONDS);
        const MAX_SUB_DT_S: f64 = 0.05;
        let steps = (bounded_dt / MAX_SUB_DT_S).ceil().max(1.0) as usize;
        let sub_dt = bounded_dt / (steps as f64);
        let mass_kg = rider.total_mass_kg().max(1.0);
        let clean_power = if power_watts.is_finite() {
            power_watts.max(0.0)
        } else {
            0.0
        };
        let clean_grade = if grade_percent.is_finite() {
            grade_percent
        } else {
            0.0
        };

        for _ in 0..steps {
            let f = self.forces(rider, clean_power, clean_grade, self.speed_mps);
            let accel_mps2 = f.net_newtons / mass_kg;
            let next_speed = self.speed_mps + accel_mps2 * sub_dt;

            // Never allow backwards rolling when power is zero and resisting slope.
            if next_speed <= 0.0 {
                self.speed_mps = 0.0;
            } else {
                self.speed_mps = next_speed.min(self.params.max_speed_mps);
            }
            self.distance_meters += self.speed_mps * sub_dt;
        }

        (self.speed_mps, self.distance_meters)
    }

    /// Solves the steady-state speed (m/s) for a constant power and grade via
    /// bisection over `[0, max_speed_mps]`.
    pub fn steady_state_speed_mps(
        &self,
        rider: &RiderProfile,
        power_watts: f64,
        grade_percent: f64,
    ) -> f64 {
        let mut lo = 0.0;
        let mut hi = self.params.max_speed_mps;
        for _ in 0..64 {
            let mid = 0.5 * (lo + hi);
            let net = self
                .forces(rider, power_watts, grade_percent, mid)
                .net_newtons;
            if net > 0.0 {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        0.5 * (lo + hi)
    }
}

/// 24-gear virtual shifting table spanning easy climbing (`0.75`) to sprint (`4.55`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VirtualShifting {
    ratios: [f64; 24],
    gear_index: usize,
}

impl Default for VirtualShifting {
    fn default() -> Self {
        Self::new(12)
    }
}

impl VirtualShifting {
    pub const TOTAL_GEARS: usize = 24;

    /// Constructs a 24-gear virtual shifter initialized at `initial_gear` (`1..=24`).
    pub fn new(initial_gear: u8) -> Self {
        let ratios = [
            0.75, 0.82, 0.90, 0.98, 1.07, 1.16, 1.27, 1.38, 1.50, 1.63, 1.77, 1.92, 2.08, 2.25,
            2.43, 2.63, 2.84, 3.07, 3.31, 3.55, 3.80, 4.05, 4.30, 4.55,
        ];
        let gear_index = (initial_gear.clamp(1, Self::TOTAL_GEARS as u8) - 1) as usize;
        Self { ratios, gear_index }
    }

    pub fn shift_up(&mut self) -> u8 {
        if self.gear_index + 1 < Self::TOTAL_GEARS {
            self.gear_index += 1;
        }
        self.current_gear()
    }

    pub fn shift_down(&mut self) -> u8 {
        if self.gear_index > 0 {
            self.gear_index -= 1;
        }
        self.current_gear()
    }

    /// Returns 1-indexed current gear (`1..=24`).
    pub fn current_gear(&self) -> u8 {
        (self.gear_index + 1) as u8
    }

    /// Returns current virtual gear ratio (chainring teeth / sprocket teeth equivalent).
    pub fn gear_ratio(&self) -> f64 {
        self.ratios[self.gear_index]
    }

    /// Estimates virtual road speed (m/s) from pedaling cadence and wheel circumference.
    pub fn wheel_speed_mps(&self, cadence_rpm: f64, wheel_circumference_m: f64) -> f64 {
        (cadence_rpm.max(0.0) / 60.0) * self.gear_ratio() * wheel_circumference_m.max(0.1)
    }
}
