use crate::model::{
    FlattenedSegment, FlattenedSegmentKind, PowerTestProtocol, Workout, WorkoutError,
};
use serde::{Deserialize, Serialize};
use std::collections::VecDeque;

/// Maximum ERG target power slew rate, in watts per second, to prevent abrupt torque spikes.
pub const DEFAULT_ERG_SLEW_W_PER_S: f64 = 12.0;
/// Cadence threshold below which a Ramp Test step counts toward failure.
pub const RAMP_FAILURE_CADENCE_RPM: f64 = 45.0;
/// Continuous low-cadence duration required to trigger automatic Ramp Test failure.
pub const RAMP_FAILURE_DURATION_S: f64 = 5.0;

/// Target sent to the smart trainer for the current workout instant.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub enum TrainerTarget {
    Erg(f64),
    SimSlope(f64),
}

/// Result produced by a completed power test protocol.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PowerTestResult {
    pub protocol: PowerTestProtocol,
    pub metric_power_watts: f64,
    pub estimated_ftp_watts: f64,
}

/// Snapshot emitted on every [`WorkoutPlayer::tick`] call.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WorkoutTick {
    pub elapsed_seconds: f64,
    pub segment_index: usize,
    pub segment_label: String,
    pub segment_remaining_seconds: f64,
    pub trainer_target: TrainerTarget,
    pub lap_boundary: bool,
    pub finished: bool,
    pub power_test_result: Option<PowerTestResult>,
}

/// Stateful player executing a flattened [`Workout`] with smooth ERG slewing,
/// exact proportional `dt` splitting across segment boundaries, and integrated
/// Ramp / 20-minute FTP test scoring.
#[derive(Debug, Clone)]
pub struct WorkoutPlayer {
    workout: Workout,
    segments: Vec<FlattenedSegment>,
    ftp_watts: f64,
    pub elapsed_seconds: f64,
    active_segment_idx: usize,
    last_erg_watts: Option<f64>,
    erg_slew_w_per_s: f64,
    finished: bool,
    // Ramp Test state
    ramp_window: VecDeque<(f64, f64)>, // (dt_s, power_watts)
    ramp_window_duration_s: f64,
    ramp_window_energy_j: f64,
    best_60s_avg_watts: f64,
    low_cadence_elapsed_s: f64,
    ramp_failed: bool,
    // 20-Min FTP Test state
    ftp20_energy_j: f64,
    ftp20_elapsed_s: f64,
    pub test_result: Option<PowerTestResult>,
}

impl WorkoutPlayer {
    pub fn new(workout: Workout, ftp_watts: f64) -> Result<Self, WorkoutError> {
        workout.validate()?;
        let segments = workout.flatten();
        Ok(Self {
            workout,
            segments,
            ftp_watts: if ftp_watts.is_finite() {
                ftp_watts.max(1.0)
            } else {
                250.0
            },
            elapsed_seconds: 0.0,
            active_segment_idx: 0,
            last_erg_watts: None,
            erg_slew_w_per_s: DEFAULT_ERG_SLEW_W_PER_S,
            finished: false,
            ramp_window: VecDeque::new(),
            ramp_window_duration_s: 0.0,
            ramp_window_energy_j: 0.0,
            best_60s_avg_watts: 0.0,
            low_cadence_elapsed_s: 0.0,
            ramp_failed: false,
            ftp20_energy_j: 0.0,
            ftp20_elapsed_s: 0.0,
            test_result: None,
        })
    }

    pub fn workout(&self) -> &Workout {
        &self.workout
    }

    pub fn segments(&self) -> &[FlattenedSegment] {
        &self.segments
    }

    pub fn is_finished(&self) -> bool {
        self.finished
    }

    pub fn is_in_ramp_step(&self) -> bool {
        self.workout.protocol == Some(PowerTestProtocol::RampTest)
            && !self.ramp_failed
            && self
                .segments
                .get(self.active_segment_idx)
                .is_some_and(|s| matches!(s.kind, FlattenedSegmentKind::RampTestStep { .. }))
    }

    pub fn set_erg_slew_rate(&mut self, watts_per_second: f64) {
        if watts_per_second.is_finite() {
            self.erg_slew_w_per_s = watts_per_second.max(1.0);
        }
    }

    /// Manually ends the Ramp Test (only valid while actively inside a
    /// `RampTestStep`), records `FTP = round(0.75 * best_60s_avg_w)`, and jumps
    /// straight into cooldown.
    pub fn trigger_ramp_failure(&mut self) {
        if !self.is_in_ramp_step() {
            return;
        }
        self.finalize_ramp_test();

        if let Some(cooldown_idx) = self
            .segments
            .iter()
            .position(|s| matches!(s.kind, FlattenedSegmentKind::CooldownRamp { .. }))
        {
            self.active_segment_idx = cooldown_idx;
            self.elapsed_seconds = self.segments[cooldown_idx].start_seconds;
        } else {
            self.finished = true;
        }
    }

    /// Advances the workout clock by `dt_seconds`, splitting `dt_seconds`
    /// proportionally across segment boundaries so power-test averages remain
    /// exact even for irregular tick intervals.
    pub fn tick(
        &mut self,
        dt_seconds: f64,
        actual_power_watts: f64,
        cadence_rpm: Option<f64>,
    ) -> WorkoutTick {
        let dt = if dt_seconds.is_finite() && dt_seconds > 0.0 {
            dt_seconds
        } else {
            0.0
        };
        let power = if actual_power_watts.is_finite() {
            actual_power_watts.max(0.0)
        } else {
            0.0
        };
        let clean_cadence = cadence_rpm.filter(|c| c.is_finite() && *c >= 0.0);

        if self.finished || self.segments.is_empty() {
            let last = self.segments.last();
            return WorkoutTick {
                elapsed_seconds: self.elapsed_seconds,
                segment_index: self.segments.len().saturating_sub(1),
                segment_label: last.map(|s| s.label.clone()).unwrap_or_default(),
                segment_remaining_seconds: 0.0,
                trainer_target: TrainerTarget::Erg(0.0),
                lap_boundary: false,
                finished: true,
                power_test_result: self.test_result,
            };
        }

        let mut remaining_dt = dt;
        let mut lap_boundary = false;

        while remaining_dt > 0.0 && !self.finished {
            let seg_end = self.segments[self.active_segment_idx].end_seconds;
            let time_to_end = (seg_end - self.elapsed_seconds).max(0.0);
            let slice_dt = remaining_dt.min(time_to_end);
            let kind = self.segments[self.active_segment_idx].kind.clone();
            let prev_seg_idx = self.active_segment_idx;

            if slice_dt > 0.0 {
                self.update_protocol_tracking(slice_dt, power, clean_cadence, &kind);
            }

            // Automatic Ramp Test failure jumped straight into cooldown on this slice.
            if self.active_segment_idx != prev_seg_idx {
                lap_boundary = true;
                break;
            }

            self.elapsed_seconds += slice_dt;
            remaining_dt -= slice_dt;

            if self.elapsed_seconds + 1e-9 >= seg_end {
                match kind {
                    FlattenedSegmentKind::FreeRideSlope {
                        is_ftp_test_block: true,
                        ..
                    } => {
                        self.finalize_ftp20_test();
                    }
                    FlattenedSegmentKind::RampTestStep { .. } => {
                        // Finalize Ramp Test automatically if the rider completed the final step.
                        let next_is_ramp = self
                            .segments
                            .get(self.active_segment_idx + 1)
                            .is_some_and(|s| {
                                matches!(s.kind, FlattenedSegmentKind::RampTestStep { .. })
                            });
                        if !next_is_ramp && !self.ramp_failed {
                            self.finalize_ramp_test();
                        }
                    }
                    _ => {}
                }

                if self.active_segment_idx + 1 >= self.segments.len() {
                    self.finished = true;
                    break;
                }
                self.active_segment_idx += 1;
                lap_boundary = true;
            }
        }

        let seg = &self.segments[self.active_segment_idx];
        let seg_elapsed =
            (self.elapsed_seconds - seg.start_seconds).clamp(0.0, seg.duration_seconds);
        let seg_remaining = (seg.end_seconds - self.elapsed_seconds).max(0.0);
        let raw_target = segment_target(seg, seg_elapsed, self.ftp_watts);
        let trainer_target = match raw_target {
            TrainerTarget::Erg(watts) => {
                let slewed = match self.last_erg_watts {
                    Some(prev) if dt > 0.0 => {
                        let max_delta = self.erg_slew_w_per_s * dt;
                        prev + (watts - prev).clamp(-max_delta, max_delta)
                    }
                    _ => watts,
                };
                self.last_erg_watts = Some(slewed);
                TrainerTarget::Erg(slewed)
            }
            TrainerTarget::SimSlope(grade) => {
                self.last_erg_watts = None;
                TrainerTarget::SimSlope(grade)
            }
        };

        WorkoutTick {
            elapsed_seconds: self.elapsed_seconds,
            segment_index: seg.index,
            segment_label: seg.label.clone(),
            segment_remaining_seconds: seg_remaining,
            trainer_target,
            lap_boundary,
            finished: self.finished,
            power_test_result: self.test_result,
        }
    }

    fn update_protocol_tracking(
        &mut self,
        dt_seconds: f64,
        power_watts: f64,
        cadence_rpm: Option<f64>,
        kind: &FlattenedSegmentKind,
    ) {
        if self.workout.protocol == Some(PowerTestProtocol::RampTest)
            && !self.ramp_failed
            && matches!(kind, FlattenedSegmentKind::RampTestStep { .. })
        {
            self.push_ramp_power_sample(dt_seconds, power_watts);

            if let Some(cad) = cadence_rpm {
                if cad < RAMP_FAILURE_CADENCE_RPM {
                    self.low_cadence_elapsed_s += dt_seconds;
                    if self.low_cadence_elapsed_s + 1e-9 >= RAMP_FAILURE_DURATION_S {
                        self.trigger_ramp_failure();
                    }
                } else {
                    self.low_cadence_elapsed_s = 0.0;
                }
            }
        }

        if let FlattenedSegmentKind::FreeRideSlope {
            is_ftp_test_block: true,
            ..
        } = kind
        {
            self.ftp20_energy_j += power_watts * dt_seconds;
            self.ftp20_elapsed_s += dt_seconds;
        }
    }

    fn push_ramp_power_sample(&mut self, dt_seconds: f64, power_watts: f64) {
        self.ramp_window.push_back((dt_seconds, power_watts));
        self.ramp_window_duration_s += dt_seconds;
        self.ramp_window_energy_j += dt_seconds * power_watts;

        // Maintain exact 60.0 s trailing window by splitting the oldest entry if needed.
        while self.ramp_window_duration_s > 60.0 {
            let excess = self.ramp_window_duration_s - 60.0;
            if let Some(front) = self.ramp_window.front_mut() {
                if front.0 <= excess + 1e-9 {
                    let (old_dt, old_p) = self.ramp_window.pop_front().unwrap_or((0.0, 0.0));
                    self.ramp_window_duration_s -= old_dt;
                    self.ramp_window_energy_j -= old_dt * old_p;
                } else {
                    front.0 -= excess;
                    self.ramp_window_duration_s -= excess;
                    self.ramp_window_energy_j -= excess * front.1;
                    break;
                }
            } else {
                break;
            }
        }

        if self.ramp_window_duration_s >= 59.9 {
            let avg = self.ramp_window_energy_j / self.ramp_window_duration_s;
            if avg > self.best_60s_avg_watts {
                self.best_60s_avg_watts = avg;
            }
        }
    }

    fn finalize_ramp_test(&mut self) {
        if self.workout.protocol == Some(PowerTestProtocol::RampTest) && !self.ramp_failed {
            self.ramp_failed = true;
            // Fall back to the partial window average if the rider stopped in < 60 s.
            let metric = if self.best_60s_avg_watts > 0.0 {
                self.best_60s_avg_watts
            } else if self.ramp_window_duration_s > 0.0 {
                self.ramp_window_energy_j / self.ramp_window_duration_s
            } else {
                0.0
            };
            self.best_60s_avg_watts = metric;
            self.test_result = Some(PowerTestResult {
                protocol: PowerTestProtocol::RampTest,
                metric_power_watts: metric,
                estimated_ftp_watts: (metric * 0.75).round(),
            });
        }
    }

    fn finalize_ftp20_test(&mut self) {
        if self.workout.protocol == Some(PowerTestProtocol::Ftp20Min)
            && self.ftp20_elapsed_s > 0.0
            && self.test_result.is_none()
        {
            let avg_20min_w = self.ftp20_energy_j / self.ftp20_elapsed_s;
            self.test_result = Some(PowerTestResult {
                protocol: PowerTestProtocol::Ftp20Min,
                metric_power_watts: avg_20min_w,
                estimated_ftp_watts: (avg_20min_w * 0.95).round(),
            });
        }
    }
}

fn segment_target(seg: &FlattenedSegment, seg_elapsed_s: f64, ftp_watts: f64) -> TrainerTarget {
    let frac = if seg.duration_seconds <= 1e-9 {
        1.0
    } else {
        (seg_elapsed_s / seg.duration_seconds).clamp(0.0, 1.0)
    };
    match &seg.kind {
        FlattenedSegmentKind::ErgRamp {
            start_power,
            end_power,
        }
        | FlattenedSegmentKind::CooldownRamp {
            start_power,
            end_power,
        } => {
            let p0 = start_power.to_watts(ftp_watts);
            let p1 = end_power.to_watts(ftp_watts);
            TrainerTarget::Erg(p0 + frac * (p1 - p0))
        }
        FlattenedSegmentKind::ErgSteady { power } => TrainerTarget::Erg(power.to_watts(ftp_watts)),
        FlattenedSegmentKind::FreeRideSlope { grade_percent, .. } => {
            TrainerTarget::SimSlope(*grade_percent)
        }
        FlattenedSegmentKind::RampTestStep { power_watts, .. } => TrainerTarget::Erg(*power_watts),
    }
}
