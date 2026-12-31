use core_domain::RiderProfile;
use physics_shaper::{
    compute_partner_gap, CyclingPhysicsEngine, FanMode, GradeShaper, PitchActuatorShaper,
    SmartFanController, TrainerWriteGate, VirtualPartner, VirtualShifting,
};
use route_engine::{condition_route, PastRideGhostTrace, RawRoutePoint, SmoothingConfig};

#[test]
fn steady_state_flat_climb_and_huge_dt_bound() {
    let rider = RiderProfile::default();
    let engine = CyclingPhysicsEngine::default();

    let flat_mps = engine.steady_state_speed_mps(&rider, 250.0, 0.0);
    let climb_mps = engine.steady_state_speed_mps(&rider, 250.0, 8.0);
    assert!((flat_mps * 3.6) > 33.0 && (flat_mps * 3.6) < 42.0);
    assert!(climb_mps * 3.6 > 10.0 && climb_mps * 3.6 < 16.0);

    let mut sim = CyclingPhysicsEngine {
        speed_mps: 8.0,
        ..Default::default()
    };
    // Huge dt_seconds is capped to 60 s instead of stalling CPU.
    let (v, d) = sim.step(&rider, 0.0, 4.0, 1e9);
    assert_eq!(v, 0.0);
    assert!(d.is_finite());
}

#[test]
fn virtual_shifting_24_gears() {
    let mut shifter = VirtualShifting::new(1);
    let low_ratio = shifter.gear_ratio();
    for _ in 0..30 {
        shifter.shift_up();
    }
    assert_eq!(shifter.current_gear(), 24);
    assert!(shifter.gear_ratio() > low_ratio * 5.0);
    for _ in 0..30 {
        shifter.shift_down();
    }
    assert_eq!(shifter.current_gear(), 1);
}

#[test]
fn s_curve_monotonic_retargeting_and_nan_guards() {
    let mut shaper = GradeShaper::natural();
    shaper.set_difficulty(f64::NAN, f64::INFINITY);
    assert_eq!(shaper.uphill_difficulty, 1.0);
    assert_eq!(shaper.downhill_difficulty, 0.5);

    let mut prev = shaper.current_grade_percent;
    let dt = 0.05;
    let mut max_observed_rate = 0.0f64;

    for _ in 0..400 {
        let next = shaper.update(10.0, dt);
        let rate = (next - prev) / dt;
        max_observed_rate = max_observed_rate.max(rate);
        assert!(next >= prev - 1e-9);
        assert!(next <= 10.0 + 1e-9);
        prev = next;
    }
    assert!((shaper.current_grade_percent - 10.0).abs() < 1e-3);
    assert!(max_observed_rate <= shaper.max_rate_pct_per_s + 1e-2);

    // Mid-transition retargeting backward must not discontinuously snap rate to 0.
    let mut retarget = GradeShaper::natural();
    for _ in 0..40 {
        retarget.update(10.0, 0.05);
    }
    let before_rate = retarget.current_rate_pct_per_s;
    assert!(before_rate > 0.5);
    retarget.update(2.0, 0.02);
    assert!(
        (retarget.current_rate_pct_per_s - before_rate).abs() < 0.2,
        "rate snapped discontinuously from {before_rate} to {}",
        retarget.current_rate_pct_per_s
    );
    assert_eq!(
        retarget.update(f64::NAN, 0.1),
        retarget.current_grade_percent
    );
}

#[test]
fn trainer_gate_and_pitch_deadband_dwell_behavior() {
    let mut gate = TrainerWriteGate::default();
    assert!(!gate.should_send(0, f64::NAN));
    assert!(gate.should_send(0, 2.0));
    assert!(!gate.should_send(100, 5.0));
    assert!(!gate.should_send(400, 2.03));
    assert!(gate.should_send(400, 2.10));

    let mut pitch = PitchActuatorShaper::default();
    // Initial suppressed updates must NOT consume dwell window.
    assert_eq!(pitch.update(0, 0.2, false, 0.2), None);
    assert!(pitch.update(100, 5.0, false, 2.0).is_some());
    // Subsequent write inside 1500 ms dwell is blocked.
    assert_eq!(pitch.update(500, 8.0, false, 0.5), None);
    assert_eq!(pitch.update(1000, 8.0, true, 0.5), None); // ERG lock
}

#[test]
fn smart_fan_core_temp_safety_override_with_hysteresis() {
    let mut fan = SmartFanController {
        mode: FanMode::HeatAcclimation,
        ..Default::default()
    };
    let normal = fan.update(1.0, Some(37.6), Some(140), 190, 180.0, 250.0, 8.0);
    assert!(normal < 60.0);
    assert!(!fan.safety_override_active);

    // >= 39.0 C triggers immediate 100% override.
    assert_eq!(
        fan.update(0.1, Some(39.0), Some(165), 190, 220.0, 250.0, 8.0),
        100.0
    );
    assert!(fan.safety_override_active);

    // Holds override inside hysteresis band (38.8 C > 39.0 - 0.3 = 38.7 C).
    assert_eq!(
        fan.update(0.1, Some(38.8), Some(160), 190, 180.0, 250.0, 8.0),
        100.0
    );
    assert!(fan.safety_override_active);

    // Releases cleanly once temp drops to <= 38.7 C.
    let released = fan.update(1.0, Some(38.6), Some(145), 190, 160.0, 250.0, 8.0);
    assert!(!fan.safety_override_active);
    assert!(released < 100.0);
}

#[test]
fn wattage_pacer_and_ghost_nan_safety() {
    let deg_per_m = 1.0 / 111_195.0;
    let raw: Vec<RawRoutePoint> = (0..=150)
        .map(|i| {
            let s = i as f64 * 10.0;
            let ele = if s < 500.0 {
                100.0
            } else {
                100.0 + (s - 500.0) * 0.08
            };
            RawRoutePoint {
                latitude_deg: 50.0 + s * deg_per_m,
                longitude_deg: 14.0,
                elevation_meters: ele,
                timestamp_ms: None,
                heart_rate_bpm: None,
                cadence_rpm: None,
                power_watts: None,
            }
        })
        .collect();
    let route = condition_route("Climb", "test", &raw, &SmoothingConfig::natural()).unwrap();

    let mut pacer = VirtualPartner::wattage_pacer("200W Bot", 200.0, RiderProfile::default());
    let mut flat_speed = 0.0;
    for _ in 0..40 {
        flat_speed = pacer.step(Some(&route), 0.0, 1.0).0;
    }
    let mut climb_speed = flat_speed;
    for _ in 0..120 {
        climb_speed = pacer.step(Some(&route), 0.0, 1.0).0;
    }
    assert!(climb_speed < flat_speed * 0.6);

    let gap = compute_partner_gap(pacer.distance_meters() + 50.0, 5.0, &pacer);
    assert!((gap.distance_gap_meters - 50.0).abs() < 1e-6);

    let mut ghost = VirtualPartner::from_ghost(PastRideGhostTrace {
        name: "Past".into(),
        points: vec![(0.0, 0.0), (10.0, 100.0)],
    });
    let (d, v) = ghost.step(None, f64::NAN, 1.0);
    assert_eq!((d, v), (0.0, 0.0));
}
