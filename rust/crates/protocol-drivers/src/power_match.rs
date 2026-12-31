use serde::{Deserialize, Serialize};

/// Slow anti-windup PI controller matching an external bicycle power meter's
/// readings by applying a bounded offset to the smart trainer's ERG setpoint.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PowerMatchController {
    pub kp: f64,
    pub ki: f64,
    pub max_offset_watts: f64,
    pub min_active_power_watts: f64,
    integral_watts: f64,
    last_offset_watts: f64,
}

impl Default for PowerMatchController {
    fn default() -> Self {
        Self {
            kp: 0.20,
            ki: 0.08,
            max_offset_watts: 40.0,
            min_active_power_watts: 50.0,
            integral_watts: 0.0,
            last_offset_watts: 0.0,
        }
    }
}

impl PowerMatchController {
    /// Given the workout's desired ERG target power and the external power meter's
    /// measured power, returns the adjusted setpoint to command on the trainer.
    pub fn update(
        &mut self,
        target_power_watts: f64,
        external_power_watts: f64,
        dt_seconds: f64,
    ) -> f64 {
        if !target_power_watts.is_finite() {
            return 0.0;
        }
        if !external_power_watts.is_finite()
            || !dt_seconds.is_finite()
            || dt_seconds <= 0.0
            || target_power_watts < self.min_active_power_watts
            || external_power_watts < self.min_active_power_watts * 0.5
        {
            return target_power_watts.max(0.0);
        }

        let error = target_power_watts - external_power_watts;
        let tentative_integral = self.integral_watts + self.ki * error * dt_seconds;
        let p_term = self.kp * error;
        let raw_output = p_term + tentative_integral;

        // Conditional integration anti-windup: freeze the integrator when saturated
        // and the error would push further into saturation.
        let saturated_high = raw_output > self.max_offset_watts && error > 0.0;
        let saturated_low = raw_output < -self.max_offset_watts && error < 0.0;
        if !saturated_high && !saturated_low {
            self.integral_watts =
                tentative_integral.clamp(-self.max_offset_watts, self.max_offset_watts);
        }

        self.last_offset_watts =
            (p_term + self.integral_watts).clamp(-self.max_offset_watts, self.max_offset_watts);
        (target_power_watts + self.last_offset_watts).max(0.0)
    }

    pub fn current_offset_watts(&self) -> f64 {
        self.last_offset_watts
    }

    pub fn reset(&mut self) {
        self.integral_watts = 0.0;
        self.last_offset_watts = 0.0;
    }
}
