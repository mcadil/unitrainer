use app_runtime::{SessionEngine, TickInput};
use core_domain::{ActuatorCommand, RiderProfile};
use physics_shaper::VirtualPartner;
use route_engine::SmoothingConfig;
use sim_harness::{VirtualSensorPack, VirtualTrainer, VirtualTrainerMode};
use workout_engine::{ftp_20min_test_workout, ramp_test_workout, PowerTestProtocol};

fn synthetic_mountain_gpx() -> String {
    let mut xml = String::from(
        r#"<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1"><trk><name>Noisy Mountain</name><trkseg>"#,
    );
    let deg_per_m = 1.0 / 111_195.0;
    for i in 0..=160 {
        let s = i as f64 * 10.0;
        let base_ele = if s < 400.0 {
            300.0
        } else {
            300.0 + (s - 400.0) * 0.065
        };
        let noise = if i % 2 == 0 { 2.0 } else { -2.0 };
        xml.push_str(&format!(
            r#"<trkpt lat="{:.7}" lon="14.4000000"><ele>{:.2}</ele></trkpt>"#,
            50.0 + s * deg_per_m,
            base_ele + noise
        ));
    }
    xml.push_str("</trkseg></trk></gpx>");
    xml
}

#[test]
fn step_simulated_without_fault_injection_does_not_deadlock() {
    let mut engine = SessionEngine::new(RiderProfile::default());
    engine
        .load_gpx_route(
            "Noisy Mountain",
            &synthetic_mountain_gpx(),
            &SmoothingConfig::natural(),
        )
        .expect("load GPX");
    engine.add_partner(VirtualPartner::wattage_pacer(
        "200W Pacer",
        200.0,
        RiderProfile::default(),
    ));

    // Zero control_loss fault injection proves ftms_queue drives cleanly without bypass.
    let mut trainer = VirtualTrainer::default();
    let mut sensors = VirtualSensorPack::default();

    let mut prev_grade = 0.0;
    let mut saw_sim_cmd = false;
    for _ in 0..180 {
        let out = engine.step_simulated(&mut trainer, &mut sensors, 250.0, 1.0);
        assert!((out.sample.smoothed_grade_percent - prev_grade).abs() <= 1.2);
        prev_grade = out.sample.smoothed_grade_percent;
        if out
            .commands
            .iter()
            .any(|c| matches!(c, ActuatorCommand::SetSimulation { .. }))
        {
            saw_sim_cmd = true;
        }
    }
    assert!(saw_sim_cmd);
    assert!(trainer.has_control);
    assert!(matches!(
        trainer.mode,
        VirtualTrainerMode::Simulation { .. }
    ));

    let ride = engine.build_recorded_ride().expect("recorded ride");
    assert_eq!(ride.samples.len(), 180);
    assert!(ride.summary.normalized_power_watts.is_some());
    assert!(engine.export_fit().is_ok());
    assert!(engine.export_gpx().is_ok());
}

#[test]
fn erg_to_sim_switch_at_same_zero_grade_always_emits_set_simulation_and_pause_freezes() {
    let mut engine = SessionEngine::new(RiderProfile::default());
    let mut trainer = VirtualTrainer::default();
    let mut sensors = VirtualSensorPack::default();

    // Load flat ERG workout and run 1 tick (mode = ERG).
    let w = workout_engine::Workout {
        name: "Short ERG".into(),
        description: "".into(),
        protocol: None,
        blocks: vec![workout_engine::WorkoutBlock::Steady {
            duration_seconds: 10.0,
            power: workout_engine::PowerTarget::AbsoluteWatts(200.0),
            cadence_target_rpm: None,
            label: None,
        }],
    };
    engine.load_workout(w).unwrap();
    let erg_out = engine.step_simulated(&mut trainer, &mut sensors, 200.0, 1.0);
    assert!(erg_out
        .commands
        .iter()
        .any(|c| matches!(c, ActuatorCommand::SetErgPower { .. })));

    // Pause must freeze distance, sample count, and sensor temperature.
    let dist_before = engine.physics.distance_meters;
    let temp_before = sensors.core_temp_celsius;
    let count_before = engine.samples.len();
    engine.paused = true;
    let _ = engine.step_simulated(&mut trainer, &mut sensors, 350.0, 5.0);
    assert_eq!(engine.physics.distance_meters, dist_before);
    assert_eq!(sensors.core_temp_celsius, temp_before);
    assert_eq!(engine.samples.len(), count_before);

    // Resume, remove workout, and return to SIM at 0.0% grade -> MUST emit SetSimulation!
    engine.paused = false;
    engine.workout_player = None;
    let sim_out = engine.step_simulated(&mut trainer, &mut sensors, 200.0, 1.0);
    assert!(sim_out
        .commands
        .iter()
        .any(|c| matches!(c, ActuatorCommand::SetSimulation { .. })));

    // Core temp >= 39.0 C triggers 100% fan safety override inside SessionEngine.
    let hot_out = engine.tick(TickInput {
        dt_seconds: 1.0,
        rider_power_watts: 200.0,
        cadence_rpm: Some(85.0),
        heart_rate_bpm: Some(175),
        core_temp_celsius: Some(39.2),
        skin_temp_celsius: Some(35.0),
        heat_strain_index: Some(8.0),
    });
    assert_eq!(hot_out.fan_percent, 100.0);
    assert!(hot_out.fan_safety_override);
}

#[test]
fn headless_e2e_ramp_test_and_20min_ftp_test() {
    let mut ramp_engine = SessionEngine::new(RiderProfile::default());
    ramp_engine
        .load_workout(ramp_test_workout(250.0))
        .expect("load ramp test");
    let mut last_result = None;
    for step in 0..750 {
        let power = 120.0 + (step as f64 / 60.0).floor() * 20.0;
        let cad = if step >= 700 { 40.0 } else { 90.0 };
        let out = ramp_engine.tick(TickInput {
            dt_seconds: 1.0,
            rider_power_watts: power,
            cadence_rpm: Some(cad),
            heart_rate_bpm: Some(165),
            core_temp_celsius: Some(38.0),
            skin_temp_celsius: Some(34.0),
            heat_strain_index: Some(4.5),
        });
        if out.power_test_result.is_some() {
            last_result = out.power_test_result;
            break;
        }
    }
    let res = last_result.expect("ramp test should auto-finish on low cadence");
    assert_eq!(res.protocol, PowerTestProtocol::RampTest);
    assert!(res.estimated_ftp_watts > 150.0);

    let mut ftp_engine = SessionEngine::new(RiderProfile::default());
    ftp_engine
        .load_workout(ftp_20min_test_workout())
        .expect("load 20-min FTP test");
    let mut res20 = None;
    for _ in 0..4260 {
        let out = ftp_engine.tick(TickInput {
            dt_seconds: 1.0,
            rider_power_watts: 260.0,
            cadence_rpm: Some(90.0),
            heart_rate_bpm: Some(170),
            core_temp_celsius: Some(38.2),
            skin_temp_celsius: Some(34.2),
            heat_strain_index: Some(5.0),
        });
        if out.power_test_result.is_some() {
            res20 = out.power_test_result;
        }
        if out.workout_finished {
            break;
        }
    }
    let res20 = res20.expect("20-min FTP test result");
    assert_eq!(res20.protocol, PowerTestProtocol::Ftp20Min);
    assert_eq!(res20.estimated_ftp_watts, (260.0 * 0.95_f64).round());
}

#[test]
fn connector_overrides_and_debug_snapshot_track_live_state() {
    use protocol_drivers::{
        DiscoveredTrainer, QuirkOverrides, TrainerProtocol, UUID_TACX_FEC_SERVICE,
    };

    let mut engine = SessionEngine::new(RiderProfile::default());
    let fec = DiscoveredTrainer {
        device_name: "Tacx Vortex".into(),
        manufacturer: Some("Tacx".into()),
        advertised_service_uuids: vec![UUID_TACX_FEC_SERVICE.into()],
        characteristic_uuids: Vec::new(),
    };
    let info = engine.connect_trainer(&fec, None);
    assert_eq!(info.active_protocol, TrainerProtocol::TacxFec);
    assert_eq!(info.matched_profile_id, "tacx-legacy-fec");
    assert_eq!(engine.trainer_gate.min_period_ms, 500);

    let ov_info = engine.update_trainer_overrides(QuirkOverrides {
        min_command_period_ms: Some(750),
        grade_scale_bias: Some(1.1),
        ..Default::default()
    });
    assert_eq!(ov_info.min_command_period_ms, 750);
    assert_eq!(engine.trainer_gate.min_period_ms, 750);

    engine
        .load_gpx_route(
            "Debug Hill",
            &synthetic_mountain_gpx(),
            &SmoothingConfig::natural(),
        )
        .unwrap();
    let mut trainer = VirtualTrainer::default();
    let mut sensors = VirtualSensorPack::default();
    for _ in 0..5 {
        engine.step_simulated(&mut trainer, &mut sensors, 240.0, 1.0);
    }

    let snap = engine.debug_snapshot();
    assert_eq!(snap.connector.active_protocol, TrainerProtocol::TacxFec);
    assert!(snap.connector.writes_sent >= 1);
    assert_eq!(snap.sample_count, 5);
    assert_eq!(snap.active_mode, "SIM");
    assert!(snap.recent_events.iter().any(|e| e.contains("Tacx Vortex")));
    assert!(snap.recent_events.iter().any(|e| e.contains("Debug Hill")));
}

#[test]
fn virtual_power_readonly_and_reconnect_reset_stay_isolated() {
    use protocol_drivers::{DiscoveredTrainer, QuirkOverrides, TrainerProtocol};
    let mut engine = SessionEngine::new(RiderProfile::default());
    let mut trainer = VirtualTrainer::default();
    let mut sensors = VirtualSensorPack::default();

    // Prime FTMS queue with a tick so has_control / queue state are populated.
    engine.step_simulated(&mut trainer, &mut sensors, 200.0, 1.0);
    let ftms_snap = engine.debug_snapshot();
    assert_eq!(ftms_snap.connector.active_protocol, TrainerProtocol::Ftms);

    // Apply an override on FTMS trainer.
    engine.update_trainer_overrides(QuirkOverrides {
        min_command_period_ms: Some(1200),
        ..Default::default()
    });
    assert_eq!(engine.trainer_gate.min_period_ms, 1200);

    // Switching to VirtualPowerReadOnly with overrides: None must clear overrides,
    // reset ftms_queue, emit zero writes_sent, and keep has_control == false.
    let vp = DiscoveredTrainer {
        device_name: "Kurt Kinetic Road Machine".into(),
        manufacturer: Some("Kinetic".into()),
        advertised_service_uuids: Vec::new(),
        characteristic_uuids: Vec::new(),
    };
    let vp_info = engine.connect_trainer(&vp, None);
    assert_eq!(
        vp_info.active_protocol,
        TrainerProtocol::VirtualPowerReadOnly
    );
    assert_eq!(vp_info.min_command_period_ms, 1000);
    assert!(!vp_info.has_control);

    for _ in 0..3 {
        let out = engine.step_simulated(&mut trainer, &mut sensors, 200.0, 1.0);
        assert!(
            out.commands.iter().all(|c| !matches!(
                c,
                ActuatorCommand::SetErgPower { .. } | ActuatorCommand::SetSimulation { .. }
            )),
            "read-only virtual power trainer must not emit trainer control commands"
        );
    }
    let after = engine.debug_snapshot();
    assert_eq!(after.connector.writes_sent, 0);
    assert!(!after.connector.has_control);
    assert_eq!(after.connector.in_flight_opcode, None);
}
