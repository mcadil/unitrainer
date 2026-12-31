use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Errors raised when validating, playing, or importing/exporting workouts.
#[derive(Debug, Error)]
pub enum WorkoutError {
    #[error("workout validation error: {0}")]
    InvalidWorkout(String),
    #[error("ZWO parse error: {0}")]
    ZwoParse(String),
    #[error("MRC parse error: {0}")]
    MrcParse(String),
}

/// Target power expressed relative to rider FTP or as absolute watts.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub enum PowerTarget {
    PercentFtp(f64),
    AbsoluteWatts(f64),
}

impl PowerTarget {
    /// Resolves this target to watts using the provided rider FTP.
    pub fn to_watts(self, ftp_watts: f64) -> f64 {
        match self {
            Self::PercentFtp(pct) => (pct * ftp_watts).max(0.0),
            Self::AbsoluteWatts(watts) => watts.max(0.0),
        }
    }

    /// Expresses this target as a fraction of FTP (e.g., `0.90` = 90% FTP).
    pub fn to_ftp_fraction(self, ftp_watts: f64) -> f64 {
        match self {
            Self::PercentFtp(pct) => pct.max(0.0),
            Self::AbsoluteWatts(watts) => {
                if ftp_watts > 0.0 {
                    (watts / ftp_watts).max(0.0)
                } else {
                    0.0
                }
            }
        }
    }
}

/// Special physiological power-test scoring rules attached to a [`Workout`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PowerTestProtocol {
    RampTest,
    Ftp20Min,
}

/// High-level composable workout block.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum WorkoutBlock {
    WarmupRamp {
        duration_seconds: f64,
        start_power: PowerTarget,
        end_power: PowerTarget,
        label: Option<String>,
    },
    Steady {
        duration_seconds: f64,
        power: PowerTarget,
        cadence_target_rpm: Option<f64>,
        label: Option<String>,
    },
    CooldownRamp {
        duration_seconds: f64,
        start_power: PowerTarget,
        end_power: PowerTarget,
        label: Option<String>,
    },
    /// Open-road/SIM block where rider paces freely using virtual gears on a fixed slope.
    FreeRideSlope {
        duration_seconds: f64,
        grade_percent: f64,
        /// Marks the scored 20-minute interval inside [`PowerTestProtocol::Ftp20Min`].
        is_ftp_test_block: bool,
        label: Option<String>,
    },
    /// Single minute step inside a Ramp Test; failure jumps directly to cooldown.
    RampTestStep {
        duration_seconds: f64,
        step_index: u16,
        power_watts: f64,
        label: Option<String>,
    },
    /// Repeats `blocks` `count` times consecutively.
    Repeat {
        count: u16,
        blocks: Vec<WorkoutBlock>,
    },
}

/// Complete structured workout or power test definition.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Workout {
    pub name: String,
    pub description: String,
    pub protocol: Option<PowerTestProtocol>,
    pub blocks: Vec<WorkoutBlock>,
}

/// Single flattened leaf segment produced by expanding [`WorkoutBlock::Repeat`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum FlattenedSegmentKind {
    ErgRamp {
        start_power: PowerTarget,
        end_power: PowerTarget,
    },
    ErgSteady {
        power: PowerTarget,
    },
    FreeRideSlope {
        grade_percent: f64,
        is_ftp_test_block: bool,
    },
    RampTestStep {
        step_index: u16,
        power_watts: f64,
    },
    CooldownRamp {
        start_power: PowerTarget,
        end_power: PowerTarget,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct FlattenedSegment {
    pub index: usize,
    pub start_seconds: f64,
    pub end_seconds: f64,
    pub duration_seconds: f64,
    pub kind: FlattenedSegmentKind,
    pub cadence_target_rpm: Option<f64>,
    pub label: String,
}

/// Estimated training load metrics for a workout given a rider's FTP.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct WorkoutEstimate {
    pub total_duration_seconds: f64,
    pub estimated_tss: f64,
    pub estimated_if: f64,
    pub estimated_work_kj: f64,
}

/// Safety ceilings guarding `Workout::validate` and `Workout::flatten`.
pub const MAX_REPEAT_DEPTH: usize = 8;
pub const MAX_FLATTENED_SEGMENTS: usize = 5_000;
pub const MAX_WORKOUT_DURATION_S: f64 = 24.0 * 3600.0;

impl Workout {
    /// Validates durations, repeat counts, nesting depth, total size, and power targets.
    pub fn validate(&self) -> Result<(), WorkoutError> {
        if self.name.trim().is_empty() {
            return Err(WorkoutError::InvalidWorkout(
                "workout name cannot be empty".into(),
            ));
        }
        if self.blocks.is_empty() {
            return Err(WorkoutError::InvalidWorkout(
                "workout must contain at least one block".into(),
            ));
        }
        let mut total_segments = 0usize;
        let mut total_duration_s = 0.0f64;
        for block in &self.blocks {
            let (segs, dur) = validate_block(block, 0)?;
            total_segments = total_segments.saturating_add(segs);
            total_duration_s += dur;
            if total_segments > MAX_FLATTENED_SEGMENTS {
                return Err(WorkoutError::InvalidWorkout(format!(
                    "workout expands to more than {MAX_FLATTENED_SEGMENTS} segments"
                )));
            }
            if !total_duration_s.is_finite() || total_duration_s > MAX_WORKOUT_DURATION_S {
                return Err(WorkoutError::InvalidWorkout(format!(
                    "workout duration exceeds maximum {MAX_WORKOUT_DURATION_S:.0} s"
                )));
            }
        }
        Ok(())
    }

    /// Flattens nested `Repeat` blocks into a linear timeline of [`FlattenedSegment`]s.
    pub fn flatten(&self) -> Vec<FlattenedSegment> {
        let mut out = Vec::new();
        let mut cursor_s = 0.0;
        flatten_blocks(&self.blocks, &mut out, &mut cursor_s);
        out
    }

    /// Total scheduled duration across all blocks, in seconds.
    pub fn total_duration_seconds(&self) -> f64 {
        self.flatten().last().map(|s| s.end_seconds).unwrap_or(0.0)
    }

    /// Estimates TSS, IF, and mechanical work (kJ) by sampling the workout at 1 Hz.
    pub fn estimate(&self, ftp_watts: f64) -> WorkoutEstimate {
        let segments = self.flatten();
        let total_duration_seconds = segments.last().map(|s| s.end_seconds).unwrap_or(0.0);
        if total_duration_seconds <= 0.0 || ftp_watts <= 0.0 {
            return WorkoutEstimate {
                total_duration_seconds: 0.0,
                estimated_tss: 0.0,
                estimated_if: 0.0,
                estimated_work_kj: 0.0,
            };
        }

        let mut samples = Vec::with_capacity(total_duration_seconds.ceil() as usize);
        for seg in &segments {
            let secs = seg.duration_seconds.round().max(1.0) as usize;
            for s in 0..secs {
                let frac = if secs <= 1 {
                    0.5
                } else {
                    s as f64 / (secs - 1) as f64
                };
                let watts = match &seg.kind {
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
                        p0 + frac * (p1 - p0)
                    }
                    FlattenedSegmentKind::ErgSteady { power } => power.to_watts(ftp_watts),
                    FlattenedSegmentKind::RampTestStep { power_watts, .. } => *power_watts,
                    FlattenedSegmentKind::FreeRideSlope {
                        is_ftp_test_block, ..
                    } => {
                        if *is_ftp_test_block {
                            ftp_watts * 1.05
                        } else {
                            ftp_watts * 0.90
                        }
                    }
                };
                samples.push(watts);
            }
        }

        let estimated_work_kj: f64 = samples.iter().sum::<f64>() / 1000.0;
        let np = core_domain::compute_normalized_power(&samples)
            .unwrap_or_else(|| samples.iter().sum::<f64>() / samples.len() as f64);
        let estimated_if = core_domain::compute_intensity_factor(np, ftp_watts).unwrap_or(0.0);
        let estimated_tss =
            core_domain::compute_tss(samples.len() as f64, np, estimated_if, ftp_watts)
                .unwrap_or(0.0);

        WorkoutEstimate {
            total_duration_seconds,
            estimated_tss,
            estimated_if,
            estimated_work_kj,
        }
    }
}

fn validate_target(target: PowerTarget) -> Result<(), WorkoutError> {
    let val = match target {
        PowerTarget::PercentFtp(p) => p,
        PowerTarget::AbsoluteWatts(w) => w,
    };
    if !val.is_finite() || val < 0.0 {
        return Err(WorkoutError::InvalidWorkout(format!(
            "power target must be finite and non-negative, got {val}"
        )));
    }
    if let PowerTarget::PercentFtp(p) = target {
        if p > 5.0 {
            return Err(WorkoutError::InvalidWorkout(format!(
                "PercentFtp target looks too large ({p}); expected fraction like 0.90"
            )));
        }
    }
    Ok(())
}

fn validate_block(block: &WorkoutBlock, depth: usize) -> Result<(usize, f64), WorkoutError> {
    if depth > MAX_REPEAT_DEPTH {
        return Err(WorkoutError::InvalidWorkout(format!(
            "repeat nesting exceeds maximum depth {MAX_REPEAT_DEPTH}"
        )));
    }
    match block {
        WorkoutBlock::WarmupRamp {
            duration_seconds,
            start_power,
            end_power,
            ..
        }
        | WorkoutBlock::CooldownRamp {
            duration_seconds,
            start_power,
            end_power,
            ..
        } => {
            if !duration_seconds.is_finite() || *duration_seconds <= 0.0 {
                return Err(WorkoutError::InvalidWorkout(
                    "ramp duration must be positive".into(),
                ));
            }
            validate_target(*start_power)?;
            validate_target(*end_power)?;
            Ok((1, *duration_seconds))
        }
        WorkoutBlock::Steady {
            duration_seconds,
            power,
            cadence_target_rpm,
            ..
        } => {
            if !duration_seconds.is_finite() || *duration_seconds <= 0.0 {
                return Err(WorkoutError::InvalidWorkout(
                    "steady block duration must be positive".into(),
                ));
            }
            validate_target(*power)?;
            if let Some(cad) = cadence_target_rpm {
                if !cad.is_finite() || *cad <= 0.0 {
                    return Err(WorkoutError::InvalidWorkout(
                        "cadence target must be positive".into(),
                    ));
                }
            }
            Ok((1, *duration_seconds))
        }
        WorkoutBlock::FreeRideSlope {
            duration_seconds,
            grade_percent,
            ..
        } => {
            if !duration_seconds.is_finite() || *duration_seconds <= 0.0 {
                return Err(WorkoutError::InvalidWorkout(
                    "free-ride block duration must be positive".into(),
                ));
            }
            if !grade_percent.is_finite() || !(-25.0..=25.0).contains(grade_percent) {
                return Err(WorkoutError::InvalidWorkout(
                    "free-ride grade_percent must be within -25..=25".into(),
                ));
            }
            Ok((1, *duration_seconds))
        }
        WorkoutBlock::RampTestStep {
            duration_seconds,
            power_watts,
            ..
        } => {
            if !duration_seconds.is_finite() || *duration_seconds <= 0.0 {
                return Err(WorkoutError::InvalidWorkout(
                    "ramp step duration must be positive".into(),
                ));
            }
            if !power_watts.is_finite() || *power_watts <= 0.0 {
                return Err(WorkoutError::InvalidWorkout(
                    "ramp step power must be positive".into(),
                ));
            }
            Ok((1, *duration_seconds))
        }
        WorkoutBlock::Repeat { count, blocks } => {
            if *count == 0 {
                return Err(WorkoutError::InvalidWorkout(
                    "repeat count must be >= 1".into(),
                ));
            }
            if blocks.is_empty() {
                return Err(WorkoutError::InvalidWorkout(
                    "repeat block must contain child blocks".into(),
                ));
            }
            let mut inner_segs = 0usize;
            let mut inner_dur = 0.0f64;
            for child in blocks {
                let (s, d) = validate_block(child, depth + 1)?;
                inner_segs = inner_segs.saturating_add(s);
                inner_dur += d;
            }
            let total_segs = inner_segs.saturating_mul(usize::from(*count));
            let total_dur = inner_dur * f64::from(*count);
            if total_segs > MAX_FLATTENED_SEGMENTS {
                return Err(WorkoutError::InvalidWorkout(format!(
                    "repeat expands to more than {MAX_FLATTENED_SEGMENTS} segments"
                )));
            }
            if !total_dur.is_finite() || total_dur > MAX_WORKOUT_DURATION_S {
                return Err(WorkoutError::InvalidWorkout(format!(
                    "repeat duration exceeds maximum {MAX_WORKOUT_DURATION_S:.0} s"
                )));
            }
            Ok((total_segs, total_dur))
        }
    }
}

fn flatten_blocks(blocks: &[WorkoutBlock], out: &mut Vec<FlattenedSegment>, cursor_s: &mut f64) {
    for block in blocks {
        match block {
            WorkoutBlock::WarmupRamp {
                duration_seconds,
                start_power,
                end_power,
                label,
            } => {
                push_seg(
                    out,
                    cursor_s,
                    *duration_seconds,
                    FlattenedSegmentKind::ErgRamp {
                        start_power: *start_power,
                        end_power: *end_power,
                    },
                    None,
                    label.clone().unwrap_or_else(|| "Warmup".into()),
                );
            }
            WorkoutBlock::Steady {
                duration_seconds,
                power,
                cadence_target_rpm,
                label,
            } => {
                push_seg(
                    out,
                    cursor_s,
                    *duration_seconds,
                    FlattenedSegmentKind::ErgSteady { power: *power },
                    *cadence_target_rpm,
                    label.clone().unwrap_or_else(|| "Steady".into()),
                );
            }
            WorkoutBlock::CooldownRamp {
                duration_seconds,
                start_power,
                end_power,
                label,
            } => {
                push_seg(
                    out,
                    cursor_s,
                    *duration_seconds,
                    FlattenedSegmentKind::CooldownRamp {
                        start_power: *start_power,
                        end_power: *end_power,
                    },
                    None,
                    label.clone().unwrap_or_else(|| "Cooldown".into()),
                );
            }
            WorkoutBlock::FreeRideSlope {
                duration_seconds,
                grade_percent,
                is_ftp_test_block,
                label,
            } => {
                push_seg(
                    out,
                    cursor_s,
                    *duration_seconds,
                    FlattenedSegmentKind::FreeRideSlope {
                        grade_percent: *grade_percent,
                        is_ftp_test_block: *is_ftp_test_block,
                    },
                    None,
                    label.clone().unwrap_or_else(|| "Free Ride".into()),
                );
            }
            WorkoutBlock::RampTestStep {
                duration_seconds,
                step_index,
                power_watts,
                label,
            } => {
                push_seg(
                    out,
                    cursor_s,
                    *duration_seconds,
                    FlattenedSegmentKind::RampTestStep {
                        step_index: *step_index,
                        power_watts: *power_watts,
                    },
                    None,
                    label.clone().unwrap_or_else(|| {
                        format!("Ramp Step {} ({:.0} W)", step_index, power_watts)
                    }),
                );
            }
            WorkoutBlock::Repeat { count, blocks } => {
                for _ in 0..*count {
                    flatten_blocks(blocks, out, cursor_s);
                }
            }
        }
    }
}

fn push_seg(
    out: &mut Vec<FlattenedSegment>,
    cursor_s: &mut f64,
    duration_seconds: f64,
    kind: FlattenedSegmentKind,
    cadence_target_rpm: Option<f64>,
    label: String,
) {
    let start_seconds = *cursor_s;
    let end_seconds = start_seconds + duration_seconds;
    *cursor_s = end_seconds;
    out.push(FlattenedSegment {
        index: out.len(),
        start_seconds,
        end_seconds,
        duration_seconds,
        kind,
        cadence_target_rpm,
        label,
    });
}
