use crate::physics::CyclingPhysicsEngine;
use core_domain::RiderProfile;
use route_engine::{ConditionedRoute, PastRideGhostTrace};
use serde::{Deserialize, Serialize};

/// Current distance/time gap between the active rider and a virtual partner.
/// Positive distance/time means the rider is **ahead** of the partner.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PartnerGap {
    pub partner_distance_meters: f64,
    pub partner_speed_mps: f64,
    pub distance_gap_meters: f64,
    pub time_gap_seconds: f64,
}

/// Virtual pacing opponent driven either by a recorded FIT ride trace or a
/// constant-power rider simulated through the identical [`CyclingPhysicsEngine`].
#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum VirtualPartner {
    PastRideGhost {
        trace: PastRideGhostTrace,
        current_distance_meters: f64,
        current_speed_mps: f64,
    },
    WattagePacer {
        name: String,
        target_power_watts: f64,
        rider_profile: RiderProfile,
        physics: CyclingPhysicsEngine,
    },
}

impl VirtualPartner {
    pub fn from_ghost(trace: PastRideGhostTrace) -> Self {
        Self::PastRideGhost {
            trace,
            current_distance_meters: 0.0,
            current_speed_mps: 0.0,
        }
    }

    pub fn wattage_pacer(
        name: impl Into<String>,
        target_power_watts: f64,
        rider_profile: RiderProfile,
    ) -> Self {
        Self::WattagePacer {
            name: name.into(),
            target_power_watts: target_power_watts.max(0.0),
            rider_profile,
            physics: CyclingPhysicsEngine::default(),
        }
    }

    pub fn name(&self) -> &str {
        match self {
            Self::PastRideGhost { trace, .. } => &trace.name,
            Self::WattagePacer { name, .. } => name,
        }
    }

    pub fn distance_meters(&self) -> f64 {
        match self {
            Self::PastRideGhost {
                current_distance_meters,
                ..
            } => *current_distance_meters,
            Self::WattagePacer { physics, .. } => physics.distance_meters,
        }
    }

    pub fn speed_mps(&self) -> f64 {
        match self {
            Self::PastRideGhost {
                current_speed_mps, ..
            } => *current_speed_mps,
            Self::WattagePacer { physics, .. } => physics.speed_mps,
        }
    }

    /// Advances the virtual partner over `dt_seconds` at session time `elapsed_seconds`.
    pub fn step(
        &mut self,
        route: Option<&ConditionedRoute>,
        elapsed_seconds: f64,
        dt_seconds: f64,
    ) -> (f64, f64) {
        match self {
            Self::PastRideGhost {
                trace,
                current_distance_meters,
                current_speed_mps,
            } => {
                let (dist, speed) = sample_ghost_trace(&trace.points, elapsed_seconds);
                *current_distance_meters = dist;
                *current_speed_mps = speed;
                (dist, speed)
            }
            Self::WattagePacer {
                target_power_watts,
                rider_profile,
                physics,
                ..
            } => {
                let grade_percent = route
                    .map(|r| r.sample_at_distance(physics.distance_meters).grade_percent)
                    .unwrap_or(0.0);
                physics.step(
                    rider_profile,
                    *target_power_watts,
                    grade_percent,
                    dt_seconds,
                )
            }
        }
    }
}

/// Computes distance and estimated time gap between rider and virtual partner.
/// Positive values indicate the rider is ahead.
pub fn compute_partner_gap(
    rider_distance_meters: f64,
    rider_speed_mps: f64,
    partner: &VirtualPartner,
) -> PartnerGap {
    let partner_distance_meters = partner.distance_meters();
    let partner_speed_mps = partner.speed_mps();
    let distance_gap_meters = rider_distance_meters - partner_distance_meters;
    let ref_speed = rider_speed_mps.max(partner_speed_mps).max(1.0);
    let time_gap_seconds = distance_gap_meters / ref_speed;

    PartnerGap {
        partner_distance_meters,
        partner_speed_mps,
        distance_gap_meters,
        time_gap_seconds,
    }
}

fn sample_ghost_trace(points: &[(f64, f64)], elapsed_seconds: f64) -> (f64, f64) {
    if points.is_empty() {
        return (0.0, 0.0);
    }
    if !elapsed_seconds.is_finite() || points.len() == 1 || elapsed_seconds <= points[0].0 {
        return (points[0].1, 0.0);
    }
    let last = points.len() - 1;
    if elapsed_seconds >= points[last].0 {
        return (points[last].1, 0.0);
    }

    let idx = points.partition_point(|&(t, _)| t < elapsed_seconds);
    let i0 = idx.saturating_sub(1);
    let i1 = idx.min(last);
    let (t0, d0) = points[i0];
    let (t1, d1) = points[i1];
    let dt = t1 - t0;
    if dt <= 1e-9 {
        return (d1, 0.0);
    }
    let frac = ((elapsed_seconds - t0) / dt).clamp(0.0, 1.0);
    let dist = d0 + frac * (d1 - d0);
    let speed = ((d1 - d0) / dt).max(0.0);
    (dist, speed)
}
