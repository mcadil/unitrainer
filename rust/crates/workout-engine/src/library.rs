use crate::model::{PowerTarget, PowerTestProtocol, Workout, WorkoutBlock};

/// Standard Ramp Test protocol:
/// 5 min warmup -> 1 min steps starting at `max(100 W, 0.46 * est_ftp)` increasing
/// `+20 W` per step until failure -> 10 min cooldown.
pub fn ramp_test_workout(estimated_ftp_watts: f64) -> Workout {
    let start_watts = (0.46 * estimated_ftp_watts.max(100.0)).max(100.0).round();
    let mut blocks = vec![WorkoutBlock::WarmupRamp {
        duration_seconds: 300.0,
        start_power: PowerTarget::PercentFtp(0.40),
        end_power: PowerTarget::AbsoluteWatts(start_watts),
        label: Some("Ramp Warmup".into()),
    }];

    // 25 steps covers +480 W above the opening step so strong riders never hit a ceiling.
    for step_idx in 0..25u16 {
        let power_watts = start_watts + f64::from(step_idx) * 20.0;
        blocks.push(WorkoutBlock::RampTestStep {
            duration_seconds: 60.0,
            step_index: step_idx + 1,
            power_watts,
            label: Some(format!("Ramp Step {} ({power_watts:.0} W)", step_idx + 1)),
        });
    }

    blocks.push(WorkoutBlock::CooldownRamp {
        duration_seconds: 600.0,
        start_power: PowerTarget::PercentFtp(0.55),
        end_power: PowerTarget::PercentFtp(0.35),
        label: Some("Ramp Cooldown".into()),
    });

    Workout {
        name: "Ramp FTP Test".into(),
        description: "5 min warmup, +20 W/min ERG ramp to exhaustion, 10 min cooldown. FTP = 0.75 * best 60 s power.".into(),
        protocol: Some(PowerTestProtocol::RampTest),
        blocks,
    }
}

/// Allen & Coggan 20-minute FTP Test protocol:
/// 15m warmup + 3x1m spin-up openers (ERG) -> 5m recovery (ERG) -> 5m all-out
/// blowout (SIM 1.5%) -> 10m easy recovery (ERG) -> 20m FTP block (SIM 1.5%) ->
/// 10m cooldown (ERG).
pub fn ftp_20min_test_workout() -> Workout {
    let blocks = vec![
        WorkoutBlock::WarmupRamp {
            duration_seconds: 900.0,
            start_power: PowerTarget::PercentFtp(0.45),
            end_power: PowerTarget::PercentFtp(0.65),
            label: Some("Progressive Warmup".into()),
        },
        WorkoutBlock::Repeat {
            count: 3,
            blocks: vec![
                WorkoutBlock::Steady {
                    duration_seconds: 60.0,
                    power: PowerTarget::PercentFtp(0.95),
                    cadence_target_rpm: Some(100.0),
                    label: Some("Spin-Up Opener".into()),
                },
                WorkoutBlock::Steady {
                    duration_seconds: 60.0,
                    power: PowerTarget::PercentFtp(0.55),
                    cadence_target_rpm: None,
                    label: Some("Opener Recovery".into()),
                },
            ],
        },
        WorkoutBlock::Steady {
            duration_seconds: 300.0,
            power: PowerTarget::PercentFtp(0.55),
            cadence_target_rpm: None,
            label: Some("Pre-Blowout Recovery".into()),
        },
        WorkoutBlock::FreeRideSlope {
            duration_seconds: 300.0,
            grade_percent: 1.5,
            is_ftp_test_block: false,
            label: Some("5 min All-Out Blowout".into()),
        },
        WorkoutBlock::Steady {
            duration_seconds: 600.0,
            power: PowerTarget::PercentFtp(0.50),
            cadence_target_rpm: None,
            label: Some("Pre-Test Recovery".into()),
        },
        WorkoutBlock::FreeRideSlope {
            duration_seconds: 1200.0,
            grade_percent: 1.5,
            is_ftp_test_block: true,
            label: Some("20 min FTP Test Block".into()),
        },
        WorkoutBlock::CooldownRamp {
            duration_seconds: 600.0,
            start_power: PowerTarget::PercentFtp(0.55),
            end_power: PowerTarget::PercentFtp(0.35),
            label: Some("Cooldown".into()),
        },
    ];

    Workout {
        name: "Allen & Coggan 20-Min FTP Test".into(),
        description: "Classic 20-minute paced SIM test after a 5-minute clearing effort. FTP = 0.95 * 20 min avg power.".into(),
        protocol: Some(PowerTestProtocol::Ftp20Min),
        blocks,
    }
}

/// Returns the complete built-in workout catalog (2 power tests + 8 structured workouts).
pub fn builtin_workouts(estimated_ftp_watts: f64) -> Vec<Workout> {
    vec![
        ramp_test_workout(estimated_ftp_watts),
        ftp_20min_test_workout(),
        zone2_endurance(),
        tempo_3x12(),
        sweet_spot_3x15(),
        threshold_2x20(),
        over_unders_3x12(),
        vo2max_5x4(),
        micro_bursts_30_15(),
        active_recovery_30(),
    ]
}

fn zone2_endurance() -> Workout {
    Workout {
        name: "Zone 2 Endurance (60m)".into(),
        description: "Steady aerobic endurance ride at 65% FTP.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.45),
                end_power: PowerTarget::PercentFtp(0.65),
                label: Some("Warmup".into()),
            },
            WorkoutBlock::Steady {
                duration_seconds: 2400.0,
                power: PowerTarget::PercentFtp(0.65),
                cadence_target_rpm: Some(88.0),
                label: Some("Zone 2 Steady".into()),
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.65),
                end_power: PowerTarget::PercentFtp(0.45),
                label: Some("Cooldown".into()),
            },
        ],
    }
}

fn tempo_3x12() -> Workout {
    Workout {
        name: "Tempo (3x12m)".into(),
        description: "Three 12-minute Zone 3 tempo intervals at 82% FTP.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.45),
                end_power: PowerTarget::PercentFtp(0.75),
                label: Some("Warmup".into()),
            },
            WorkoutBlock::Repeat {
                count: 3,
                blocks: vec![
                    WorkoutBlock::Steady {
                        duration_seconds: 720.0,
                        power: PowerTarget::PercentFtp(0.82),
                        cadence_target_rpm: Some(85.0),
                        label: Some("Tempo".into()),
                    },
                    WorkoutBlock::Steady {
                        duration_seconds: 240.0,
                        power: PowerTarget::PercentFtp(0.55),
                        cadence_target_rpm: None,
                        label: Some("Recovery".into()),
                    },
                ],
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 480.0,
                start_power: PowerTarget::PercentFtp(0.55),
                end_power: PowerTarget::PercentFtp(0.40),
                label: Some("Cooldown".into()),
            },
        ],
    }
}

fn sweet_spot_3x15() -> Workout {
    Workout {
        name: "Sweet Spot (3x15m)".into(),
        description: "Three 15-minute Sweet Spot blocks at 89% FTP.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.45),
                end_power: PowerTarget::PercentFtp(0.80),
                label: Some("Warmup".into()),
            },
            WorkoutBlock::Repeat {
                count: 3,
                blocks: vec![
                    WorkoutBlock::Steady {
                        duration_seconds: 900.0,
                        power: PowerTarget::PercentFtp(0.89),
                        cadence_target_rpm: Some(88.0),
                        label: Some("Sweet Spot".into()),
                    },
                    WorkoutBlock::Steady {
                        duration_seconds: 300.0,
                        power: PowerTarget::PercentFtp(0.55),
                        cadence_target_rpm: None,
                        label: Some("Recovery".into()),
                    },
                ],
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 480.0,
                start_power: PowerTarget::PercentFtp(0.55),
                end_power: PowerTarget::PercentFtp(0.40),
                label: Some("Cooldown".into()),
            },
        ],
    }
}

fn threshold_2x20() -> Workout {
    Workout {
        name: "Threshold (2x20m)".into(),
        description: "Two classic 20-minute FTP intervals at 98% FTP.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.45),
                end_power: PowerTarget::PercentFtp(0.85),
                label: Some("Warmup".into()),
            },
            WorkoutBlock::Repeat {
                count: 2,
                blocks: vec![
                    WorkoutBlock::Steady {
                        duration_seconds: 1200.0,
                        power: PowerTarget::PercentFtp(0.98),
                        cadence_target_rpm: Some(90.0),
                        label: Some("Threshold".into()),
                    },
                    WorkoutBlock::Steady {
                        duration_seconds: 300.0,
                        power: PowerTarget::PercentFtp(0.52),
                        cadence_target_rpm: None,
                        label: Some("Recovery".into()),
                    },
                ],
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 480.0,
                start_power: PowerTarget::PercentFtp(0.55),
                end_power: PowerTarget::PercentFtp(0.40),
                label: Some("Cooldown".into()),
            },
        ],
    }
}

fn over_unders_3x12() -> Workout {
    Workout {
        name: "Over-Unders (3x12m)".into(),
        description: "Three 12-minute lactate clearance sets alternating 95% and 105% FTP.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.45),
                end_power: PowerTarget::PercentFtp(0.82),
                label: Some("Warmup".into()),
            },
            WorkoutBlock::Repeat {
                count: 3,
                blocks: vec![
                    WorkoutBlock::Repeat {
                        count: 3,
                        blocks: vec![
                            WorkoutBlock::Steady {
                                duration_seconds: 120.0,
                                power: PowerTarget::PercentFtp(0.95),
                                cadence_target_rpm: Some(90.0),
                                label: Some("Under".into()),
                            },
                            WorkoutBlock::Steady {
                                duration_seconds: 120.0,
                                power: PowerTarget::PercentFtp(1.05),
                                cadence_target_rpm: Some(95.0),
                                label: Some("Over".into()),
                            },
                        ],
                    },
                    WorkoutBlock::Steady {
                        duration_seconds: 300.0,
                        power: PowerTarget::PercentFtp(0.52),
                        cadence_target_rpm: None,
                        label: Some("Recovery".into()),
                    },
                ],
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 420.0,
                start_power: PowerTarget::PercentFtp(0.55),
                end_power: PowerTarget::PercentFtp(0.40),
                label: Some("Cooldown".into()),
            },
        ],
    }
}

fn vo2max_5x4() -> Workout {
    Workout {
        name: "VO2max (5x4m)".into(),
        description: "Five 4-minute aerobic capacity efforts at 115% FTP.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.45),
                end_power: PowerTarget::PercentFtp(0.85),
                label: Some("Warmup".into()),
            },
            WorkoutBlock::Repeat {
                count: 5,
                blocks: vec![
                    WorkoutBlock::Steady {
                        duration_seconds: 240.0,
                        power: PowerTarget::PercentFtp(1.15),
                        cadence_target_rpm: Some(98.0),
                        label: Some("VO2max".into()),
                    },
                    WorkoutBlock::Steady {
                        duration_seconds: 240.0,
                        power: PowerTarget::PercentFtp(0.50),
                        cadence_target_rpm: None,
                        label: Some("Recovery".into()),
                    },
                ],
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 480.0,
                start_power: PowerTarget::PercentFtp(0.55),
                end_power: PowerTarget::PercentFtp(0.40),
                label: Some("Cooldown".into()),
            },
        ],
    }
}

fn micro_bursts_30_15() -> Workout {
    Workout {
        name: "Micro-bursts (30/15s)".into(),
        description: "Two sets of 10x(30s @ 125% / 15s @ 55%) Rønnestad intervals.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 600.0,
                start_power: PowerTarget::PercentFtp(0.45),
                end_power: PowerTarget::PercentFtp(0.85),
                label: Some("Warmup".into()),
            },
            WorkoutBlock::Repeat {
                count: 2,
                blocks: vec![
                    WorkoutBlock::Repeat {
                        count: 10,
                        blocks: vec![
                            WorkoutBlock::Steady {
                                duration_seconds: 30.0,
                                power: PowerTarget::PercentFtp(1.25),
                                cadence_target_rpm: Some(100.0),
                                label: Some("Burst".into()),
                            },
                            WorkoutBlock::Steady {
                                duration_seconds: 15.0,
                                power: PowerTarget::PercentFtp(0.55),
                                cadence_target_rpm: None,
                                label: Some("Float".into()),
                            },
                        ],
                    },
                    WorkoutBlock::Steady {
                        duration_seconds: 300.0,
                        power: PowerTarget::PercentFtp(0.50),
                        cadence_target_rpm: None,
                        label: Some("Set Recovery".into()),
                    },
                ],
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 480.0,
                start_power: PowerTarget::PercentFtp(0.55),
                end_power: PowerTarget::PercentFtp(0.40),
                label: Some("Cooldown".into()),
            },
        ],
    }
}

fn active_recovery_30() -> Workout {
    Workout {
        name: "Active Recovery (30m)".into(),
        description: "Easy spinning at 48% FTP to flush fatigue.".into(),
        protocol: None,
        blocks: vec![
            WorkoutBlock::WarmupRamp {
                duration_seconds: 300.0,
                start_power: PowerTarget::PercentFtp(0.40),
                end_power: PowerTarget::PercentFtp(0.48),
                label: Some("Easy Start".into()),
            },
            WorkoutBlock::Steady {
                duration_seconds: 1200.0,
                power: PowerTarget::PercentFtp(0.48),
                cadence_target_rpm: Some(90.0),
                label: Some("Recovery Spin".into()),
            },
            WorkoutBlock::CooldownRamp {
                duration_seconds: 300.0,
                start_power: PowerTarget::PercentFtp(0.48),
                end_power: PowerTarget::PercentFtp(0.38),
                label: Some("Cooldown".into()),
            },
        ],
    }
}
