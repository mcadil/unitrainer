use workout_engine::{
    builtin_workouts, export_mrc_str, export_zwo_str, ftp_20min_test_workout, import_mrc_str,
    import_zwo_str, ramp_test_workout, PowerTarget, PowerTestProtocol, TrainerTarget, Workout,
    WorkoutBlock, WorkoutPlayer,
};

#[test]
fn builtin_catalog_validates_and_has_expected_count() {
    let catalog = builtin_workouts(250.0);
    assert_eq!(catalog.len(), 10);
    for w in &catalog {
        w.validate().expect("builtin workout must be valid");
        let est = w.estimate(250.0);
        assert!(est.total_duration_seconds > 600.0);
        assert!(est.estimated_tss > 0.0);
        assert!(est.estimated_work_kj > 0.0);
    }
}

#[test]
fn ramp_test_ignores_warmup_sprint_guards_manual_fail_and_finalizes_25_steps() {
    let workout = ramp_test_workout(250.0);
    let mut player = WorkoutPlayer::new(workout, 250.0).unwrap();

    // Calling trigger_ramp_failure during warmup must be ignored.
    for _ in 0..100 {
        let _ = player.tick(1.0, 900.0, Some(100.0)); // warmup sprint
    }
    player.trigger_ramp_failure();
    assert!(player.test_result.is_none());

    // Finish warmup (200 s left) and run 10 full steps at 200 W.
    for _ in 0..200 {
        let _ = player.tick(1.0, 100.0, Some(85.0));
    }
    let mut step_power = 0.0_f64;
    for _ in 0..600 {
        let tick = player.tick(1.0, step_power.max(115.0), Some(90.0));
        if let TrainerTarget::Erg(w) = tick.trainer_target {
            step_power = w;
        }
    }
    for _ in 0..30 {
        let _ = player.tick(1.0, 315.0, Some(85.0));
    }
    let mut failed_tick = None;
    for _ in 0..6 {
        let tick = player.tick(1.0, 200.0, Some(40.0));
        if tick.power_test_result.is_some() {
            failed_tick = Some(tick);
            break;
        }
    }
    let res = failed_tick.unwrap().power_test_result.unwrap();
    // Warmup 900 W sprint MUST NOT have polluted the Ramp score.
    assert!((res.metric_power_watts - 305.0).abs() < 5.0);

    // Completing all 25 ramp steps cleanly must still emit a RampTest result.
    let mut full = WorkoutPlayer::new(ramp_test_workout(250.0), 250.0).unwrap();
    for _ in 0..2500 {
        let tick = full.tick(1.0, 250.0, Some(90.0));
        if tick.finished {
            break;
        }
    }
    let full_res = full
        .test_result
        .expect("completed 25-step ramp test scores");
    assert_eq!(full_res.protocol, PowerTestProtocol::RampTest);
    assert!((full_res.metric_power_watts - 250.0).abs() < 1e-3);
}

#[test]
fn ftp_20min_test_switches_erg_and_sim_and_splits_irregular_dt() {
    let workout = ftp_20min_test_workout();
    let mut player = WorkoutPlayer::new(workout, 250.0).unwrap();

    let mut saw_erg = false;
    let mut saw_sim_blowout = false;
    let mut saw_sim_ftp = false;
    let mut final_result = None;

    // 71 min = 4260 s; advance with irregular 7 s ticks to prove boundary splitting.
    for _ in 0..700 {
        let tick = player.tick(7.0, 280.0, Some(90.0));
        match tick.trainer_target {
            TrainerTarget::Erg(_) => saw_erg = true,
            TrainerTarget::SimSlope(g) => {
                assert!((g - 1.5).abs() < 1e-6);
                if tick.segment_label.contains("Blowout") {
                    saw_sim_blowout = true;
                }
                if tick.segment_label.contains("20 min FTP") {
                    saw_sim_ftp = true;
                }
            }
        }
        if let Some(res) = tick.power_test_result {
            final_result = Some(res);
        }
        if tick.finished {
            break;
        }
    }

    assert!(saw_erg);
    assert!(saw_sim_blowout);
    assert!(saw_sim_ftp);

    let res = final_result.expect("20-min FTP result must be produced");
    assert_eq!(res.protocol, PowerTestProtocol::Ftp20Min);
    assert!((res.metric_power_watts - 280.0).abs() < 1e-3);
    assert_eq!(res.estimated_ftp_watts, (280.0 * 0.95_f64).round());
}

#[test]
fn custom_workout_validation_caps_nested_repeats() {
    let mut block = WorkoutBlock::Steady {
        duration_seconds: 10.0,
        power: PowerTarget::PercentFtp(0.8),
        cadence_target_rpm: None,
        label: None,
    };
    for _ in 0..10 {
        block = WorkoutBlock::Repeat {
            count: 1,
            blocks: vec![block],
        };
    }
    let too_deep = Workout {
        name: "Too Deep".into(),
        description: "".into(),
        protocol: None,
        blocks: vec![block],
    };
    assert!(too_deep.validate().is_err());

    let bomb = Workout {
        name: "Bomb".into(),
        description: "".into(),
        protocol: None,
        blocks: vec![WorkoutBlock::Repeat {
            count: 500,
            blocks: vec![WorkoutBlock::Repeat {
                count: 500,
                blocks: vec![WorkoutBlock::Steady {
                    duration_seconds: 1.0,
                    power: PowerTarget::PercentFtp(0.5),
                    cadence_target_rpm: None,
                    label: None,
                }],
            }],
        }],
    };
    assert!(bomb.validate().is_err());
}

#[test]
fn zwo_cdata_invalid_ftp_and_mrc_watts_cooldown_round_trip() {
    let original = builtin_workouts(250.0)
        .into_iter()
        .find(|w| w.name.contains("Sweet Spot"))
        .unwrap();

    assert!(export_zwo_str(&original, 0.0).is_err());
    let zwo = export_zwo_str(&original, 250.0).expect("export zwo");
    let reimported_zwo = import_zwo_str(&zwo).expect("import zwo");
    assert_eq!(reimported_zwo.name, original.name);

    let zwo_cdata = r#"<workout_file><name><![CDATA[CData Workout]]></name>
      <workout><SteadyState Duration="300" Power="0.80"/></workout></workout_file>"#;
    assert_eq!(import_zwo_str(zwo_cdata).unwrap().name, "CData Workout");

    let mrc = export_mrc_str(&original, 250.0).expect("export mrc");
    let reimported_mrc = import_mrc_str(&mrc).expect("import mrc");
    assert_eq!(reimported_mrc.name, original.name);
    assert!(reimported_mrc
        .blocks
        .iter()
        .any(|b| matches!(b, WorkoutBlock::CooldownRamp { .. })));

    let erg_watts = "[COURSE HEADER]\r\nFILE NAME = Watts Test\r\nMINUTES WATTS\r\n[END COURSE HEADER]\r\n[COURSE DATA]\r\n0.0\t250\r\n5.0\t150\r\n[END COURSE DATA]\r\n";
    let parsed_erg = import_mrc_str(erg_watts).expect("parse MINUTES WATTS");
    assert!(matches!(
        &parsed_erg.blocks[0],
        WorkoutBlock::CooldownRamp {
            start_power: PowerTarget::AbsoluteWatts(250.0),
            end_power: PowerTarget::AbsoluteWatts(150.0),
            ..
        }
    ));
}
