use serde::{Deserialize, Serialize};

/// Upper bound on a single shaper update step to prevent CPU stalls.
pub const MAX_SHAPER_DT_SECONDS: f64 = 60.0;

/// Feel preset for Stage 3 acceleration-limited S-curve grade shaping.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ShaperPreset {
    Silk,
    Natural,
    Crisp,
}

/// Stage 3 time-domain rate- and acceleration-limited grade shaper.
///
/// Uses the exact kinematic braking distance `d_stop = v^2 / (2 * a_max)` so
/// slope changes accelerate smoothly, cruise at `max_rate_pct_per_s`, and
/// decelerate smoothly to zero velocity at the target with zero overshoot and a
/// C1-continuous rate profile (2nd-order trapezoidal/S-curve velocity profile).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct GradeShaper {
    pub current_grade_percent: f64,
    pub current_rate_pct_per_s: f64,
    pub max_rate_pct_per_s: f64,
    pub max_accel_pct_per_s2: f64,
    /// Asymmetric trainer difficulty multiplier for uphill grades (`0.0..=1.5`).
    pub uphill_difficulty: f64,
    /// Asymmetric trainer difficulty multiplier for downhill grades (`0.0..=1.0`).
    pub downhill_difficulty: f64,
}

impl Default for GradeShaper {
    fn default() -> Self {
        Self::from_preset(ShaperPreset::Natural)
    }
}

impl GradeShaper {
    pub fn from_preset(preset: ShaperPreset) -> Self {
        let (max_rate_pct_per_s, max_accel_pct_per_s2) = match preset {
            ShaperPreset::Silk => (0.5, 0.8),
            ShaperPreset::Natural => (1.0, 1.5),
            ShaperPreset::Crisp => (2.0, 3.0),
        };
        Self {
            current_grade_percent: 0.0,
            current_rate_pct_per_s: 0.0,
            max_rate_pct_per_s,
            max_accel_pct_per_s2,
            uphill_difficulty: 1.0,
            downhill_difficulty: 0.5,
        }
    }

    pub fn silk() -> Self {
        Self::from_preset(ShaperPreset::Silk)
    }

    pub fn natural() -> Self {
        Self::from_preset(ShaperPreset::Natural)
    }

    pub fn crisp() -> Self {
        Self::from_preset(ShaperPreset::Crisp)
    }

    /// Sets asymmetric uphill/downhill difficulty multipliers, ignoring non-finite inputs.
    pub fn set_difficulty(&mut self, uphill: f64, downhill: f64) {
        if uphill.is_finite() {
            self.uphill_difficulty = uphill.clamp(0.0, 1.5);
        }
        if downhill.is_finite() {
            self.downhill_difficulty = downhill.clamp(0.0, 1.0);
        }
    }

    /// Scales a raw route grade by the asymmetric uphill/downhill difficulty factors.
    pub fn apply_difficulty(&self, raw_grade_percent: f64) -> f64 {
        if !raw_grade_percent.is_finite() {
            return self.current_grade_percent;
        }
        if raw_grade_percent >= 0.0 {
            raw_grade_percent * self.uphill_difficulty.clamp(0.0, 1.5)
        } else {
            raw_grade_percent * self.downhill_difficulty.clamp(0.0, 1.0)
        }
    }

    /// Advances the grade shaper toward `raw_target_grade_percent` over `dt_seconds`
    /// (bounded to `<= 60 s`). Internally sub-steps so large frame intervals remain
    /// overshoot-free while preserving rate continuity when retargeting mid-transition.
    pub fn update(&mut self, raw_target_grade_percent: f64, dt_seconds: f64) -> f64 {
        if !dt_seconds.is_finite() || dt_seconds <= 0.0 || !raw_target_grade_percent.is_finite() {
            return self.current_grade_percent;
        }

        let target = self.apply_difficulty(raw_target_grade_percent);
        let max_rate = self.max_rate_pct_per_s.max(0.01);
        let max_accel = self.max_accel_pct_per_s2.max(0.01);
        let bounded_dt = dt_seconds.min(MAX_SHAPER_DT_SECONDS);

        const MAX_SUB_DT_S: f64 = 0.01;
        let steps = (bounded_dt / MAX_SUB_DT_S).ceil().max(1.0) as usize;
        let sub_dt = bounded_dt / (steps as f64);

        for _ in 0..steps {
            let error = target - self.current_grade_percent;
            let abs_err = error.abs();

            if abs_err <= 1e-6 && self.current_rate_pct_per_s.abs() <= max_accel * sub_dt {
                self.current_grade_percent = target;
                self.current_rate_pct_per_s = 0.0;
                break;
            }

            let dir = if error >= 0.0 { 1.0 } else { -1.0 };
            let stopping_dist =
                (self.current_rate_pct_per_s * self.current_rate_pct_per_s) / (2.0 * max_accel);

            let moving_toward = self.current_rate_pct_per_s * dir > 0.0;
            let brake_margin = self.current_rate_pct_per_s.abs() * sub_dt * 0.5;
            let target_rate = if moving_toward && stopping_dist + brake_margin >= abs_err {
                0.0
            } else {
                let brake_speed = (2.0 * max_accel * abs_err).sqrt();
                dir * brake_speed.min(max_rate)
            };

            let prev_rate = self.current_rate_pct_per_s;
            let dv = (target_rate - prev_rate).clamp(-max_accel * sub_dt, max_accel * sub_dt);
            let next_rate = (prev_rate + dv).clamp(-max_rate, max_rate);
            let avg_rate = 0.5 * (prev_rate + next_rate);
            let next_grade = self.current_grade_percent + avg_rate * sub_dt;

            // Snap cleanly when landing on the target at low residual speed;
            // if moving fast because target jumped backward, continue braking smoothly.
            let prev_err = target - self.current_grade_percent;
            let next_err = target - next_grade;
            let snap_rate_limit = (max_accel * sub_dt * 5.0).max(0.08);
            if prev_err * next_err <= 0.0 && next_rate.abs() <= snap_rate_limit {
                self.current_grade_percent = target;
                self.current_rate_pct_per_s = 0.0;
                break;
            }

            self.current_grade_percent = next_grade;
            self.current_rate_pct_per_s = next_rate;
        }

        self.current_grade_percent
    }

    pub fn reset(&mut self, grade_percent: f64) {
        if grade_percent.is_finite() {
            self.current_grade_percent = grade_percent;
        }
        self.current_rate_pct_per_s = 0.0;
    }
}

/// Rate-limits and deadbands grade writes to BLE smart trainers
/// (default: max 3 Hz / 333 ms min period, `0.05%` deadband).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TrainerWriteGate {
    pub min_period_ms: i64,
    pub deadband_percent: f64,
    last_sent_ms: Option<i64>,
    last_sent_grade_percent: Option<f64>,
}

impl Default for TrainerWriteGate {
    fn default() -> Self {
        Self {
            min_period_ms: 333,
            deadband_percent: 0.05,
            last_sent_ms: None,
            last_sent_grade_percent: None,
        }
    }
}

impl TrainerWriteGate {
    pub fn should_send(&mut self, now_ms: i64, grade_percent: f64) -> bool {
        if !grade_percent.is_finite() {
            return false;
        }
        if let (Some(prev_ms), Some(prev_grade)) = (self.last_sent_ms, self.last_sent_grade_percent)
        {
            if now_ms.saturating_sub(prev_ms) < self.min_period_ms {
                return false;
            }
            if (grade_percent - prev_grade).abs() < self.deadband_percent {
                return false;
            }
        }
        self.last_sent_ms = Some(now_ms);
        self.last_sent_grade_percent = Some(grade_percent);
        true
    }

    pub fn reset(&mut self) {
        self.last_sent_ms = None;
        self.last_sent_grade_percent = None;
    }
}

/// Deadband, dwell-time, rate limiter, and ERG lock filter for motorized bike-pitch
/// actuators (e.g., Elite Rizer, Wahoo KICKR CLIMB).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PitchActuatorShaper {
    pub shaper: GradeShaper,
    pub deadband_percent: f64,
    pub min_dwell_ms: i64,
    pub erg_pitch_lock: bool,
    pub min_pitch_percent: f64,
    pub max_pitch_percent: f64,
    last_sent_ms: Option<i64>,
    last_sent_pitch_percent: f64,
}

impl Default for PitchActuatorShaper {
    fn default() -> Self {
        let mut shaper = GradeShaper::silk();
        shaper.max_rate_pct_per_s = 0.8;
        shaper.max_accel_pct_per_s2 = 1.0;
        shaper.uphill_difficulty = 1.0;
        shaper.downhill_difficulty = 1.0;
        Self {
            shaper,
            deadband_percent: 0.4,
            min_dwell_ms: 1500,
            erg_pitch_lock: true,
            min_pitch_percent: -10.0,
            max_pitch_percent: 20.0,
            last_sent_ms: None,
            last_sent_pitch_percent: 0.0,
        }
    }
}

impl PitchActuatorShaper {
    /// Returns `Some(pitch_grade_percent)` only when the actuator should move
    /// (outside deadband, after min dwell, and unlocked if in ERG mode).
    /// `last_sent_ms` is updated **only** when a command is actually emitted.
    pub fn update(
        &mut self,
        now_ms: i64,
        target_grade_percent: f64,
        is_erg_mode: bool,
        dt_seconds: f64,
    ) -> Option<f64> {
        if (is_erg_mode && self.erg_pitch_lock)
            || !target_grade_percent.is_finite()
            || !dt_seconds.is_finite()
            || dt_seconds <= 0.0
        {
            return None;
        }
        let clamped_target =
            target_grade_percent.clamp(self.min_pitch_percent, self.max_pitch_percent);
        let shaped = self.shaper.update(clamped_target, dt_seconds);

        if let Some(prev_ms) = self.last_sent_ms {
            if now_ms.saturating_sub(prev_ms) < self.min_dwell_ms {
                return None;
            }
            if (shaped - self.last_sent_pitch_percent).abs() < self.deadband_percent {
                return None;
            }
        } else if (shaped - self.last_sent_pitch_percent).abs() < self.deadband_percent {
            return None;
        }

        self.last_sent_ms = Some(now_ms);
        self.last_sent_pitch_percent = shaped;
        Some(shaped)
    }

    pub fn last_commanded_pitch(&self) -> f64 {
        self.last_sent_pitch_percent
    }
}

/// Operating mode for [`SmartFanController`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum FanMode {
    /// Maximizes comfort and evaporative cooling.
    Cooling,
    /// Reduces airflow to promote controlled heat adaptation while keeping
    /// the hard core-temperature safety override active.
    HeatAcclimation,
}

/// Thermal closed-loop fan controller blending core temperature, heart rate,
/// power ratio, and virtual road speed through an EMA filter, with hysteresis
/// on the `>= 39.0 °C` safety override.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SmartFanController {
    pub mode: FanMode,
    pub ema_tau_seconds: f64,
    pub safety_override_core_temp_c: f64,
    pub safety_hysteresis_c: f64,
    pub smoothed_fan_percent: f64,
    pub safety_override_active: bool,
}

impl Default for SmartFanController {
    fn default() -> Self {
        Self {
            mode: FanMode::Cooling,
            ema_tau_seconds: 8.0,
            safety_override_core_temp_c: 39.0,
            safety_hysteresis_c: 0.3,
            smoothed_fan_percent: 0.0,
            safety_override_active: false,
        }
    }
}

impl SmartFanController {
    /// Computes the next fan duty cycle (`0.0..=100.0`).
    ///
    /// Hard safety invariant: if `core_temp_celsius >= 39.0` (or configured
    /// `safety_override_core_temp_c`), the fan bypasses EMA smoothing and
    /// immediately commands `100.0%` regardless of [`FanMode`], holding the
    /// override until core temp drops to `<= threshold - safety_hysteresis_c`.
    #[allow(clippy::too_many_arguments)]
    pub fn update(
        &mut self,
        dt_seconds: f64,
        core_temp_celsius: Option<f64>,
        heart_rate_bpm: Option<u8>,
        max_heart_rate_bpm: u8,
        power_watts: f64,
        ftp_watts: f64,
        speed_mps: f64,
    ) -> f64 {
        let valid_core = core_temp_celsius.filter(|c| c.is_finite());
        if let Some(core_c) = valid_core {
            let release_temp = self.safety_override_core_temp_c - self.safety_hysteresis_c.max(0.0);
            if core_c >= self.safety_override_core_temp_c
                || (self.safety_override_active && core_c > release_temp)
            {
                self.safety_override_active = true;
                self.smoothed_fan_percent = 100.0;
                return 100.0;
            }
        }
        self.safety_override_active = false;

        let clean_power = if power_watts.is_finite() {
            power_watts.max(0.0)
        } else {
            return self.smoothed_fan_percent;
        };
        let clean_speed = if speed_mps.is_finite() {
            speed_mps.max(0.0)
        } else {
            return self.smoothed_fan_percent;
        };
        let clean_ftp = if ftp_watts.is_finite() {
            ftp_watts
        } else {
            0.0
        };

        let power_demand = if clean_ftp > 0.0 {
            ((clean_power / clean_ftp) * 100.0).clamp(0.0, 100.0)
        } else {
            0.0
        };
        let speed_demand = (clean_speed * 3.6 * 2.0).clamp(0.0, 100.0);
        let hr_demand = match heart_rate_bpm {
            Some(hr) if max_heart_rate_bpm > 0 => {
                (((f64::from(hr) / f64::from(max_heart_rate_bpm)) - 0.50) / 0.45 * 100.0)
                    .clamp(0.0, 100.0)
            }
            _ => power_demand,
        };
        let core_demand = match valid_core {
            Some(temp) => ((temp - 37.0) / 1.8 * 100.0).clamp(0.0, 100.0),
            None => 0.5 * (hr_demand + power_demand),
        };

        let raw_target = match self.mode {
            FanMode::Cooling => {
                0.40 * core_demand + 0.25 * hr_demand + 0.20 * power_demand + 0.15 * speed_demand
            }
            FanMode::HeatAcclimation => {
                (0.35 * core_demand + 0.25 * hr_demand + 0.15 * power_demand).min(55.0)
            }
        }
        .clamp(0.0, 100.0);

        if dt_seconds.is_finite() && dt_seconds > 0.0 && self.ema_tau_seconds > 1e-3 {
            let bounded_dt = dt_seconds.min(MAX_SHAPER_DT_SECONDS);
            let alpha = 1.0 - (-bounded_dt / self.ema_tau_seconds).exp();
            self.smoothed_fan_percent += alpha * (raw_target - self.smoothed_fan_percent);
        } else {
            self.smoothed_fan_percent = raw_target;
        }

        self.smoothed_fan_percent.clamp(0.0, 100.0)
    }
}
