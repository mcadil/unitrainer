use core_domain::{
    compute_elevation_totals, compute_intensity_factor, compute_normalized_power, compute_tss,
    RecordedRide, RideLapSummary, RiderProfile, SessionSummary, TelemetrySample,
};
use export_io::{degrees_to_semicircles, encode_fit_activity, encode_gpx_str, ExportError};
use fitparser::profile::MesgNum;
use fitparser::Value;
use route_engine::import_gpx_str;
use workout_engine::{ftp_20min_test_workout, ramp_test_workout, TrainerTarget, WorkoutPlayer};

fn build_sample_ride(name: &str, with_pauses: bool) -> RecordedRide {
    let base_ts = 1_750_000_000_000i64;
    let mut samples = Vec::new();
    let mut distance_m = 0.0;
    let mut elev_m = 250.0;
    let mut elapsed_s = 0.0;

    for i in 0..90 {
        let wall_offset_ms = if with_pauses && i >= 45 {
            (i as i64 + 30) * 1000
        } else {
            (i as i64) * 1000
        };
        let grade = if i < 45 { 6.0 } else { 0.0 };
        let speed = if i < 45 { 4.2 } else { 9.5 };
        let power = if i < 45 { 275.0 } else { 210.0 };
        distance_m += speed;
        elev_m += speed * (grade / 100.0);
        elapsed_s += 1.0;

        samples.push(TelemetrySample {
            timestamp_ms: base_ts + wall_offset_ms,
            elapsed_seconds: elapsed_s,
            distance_meters: distance_m,
            speed_mps: speed,
            power_watts: power,
            cadence_rpm: Some(if i < 45 { 80.0 } else { 92.0 }),
            heart_rate_bpm: Some(if i < 45 { 162 } else { 142 }),
            core_temp_celsius: Some(37.4 + (i as f64) * 0.015),
            skin_temp_celsius: Some(33.5 + (i as f64) * 0.01),
            heat_strain_index: Some(2.0 + (i as f64) * 0.04),
            raw_grade_percent: grade,
            smoothed_grade_percent: grade,
            elevation_meters: elev_m,
            latitude_deg: Some(50.0755 + distance_m / 111_195.0),
            longitude_deg: Some(14.4378),
        });
    }

    let elevs: Vec<f64> = samples.iter().map(|s| s.elevation_meters).collect();
    let elev_totals = compute_elevation_totals(&elevs);
    let powers: Vec<f64> = samples.iter().map(|s| s.power_watts).collect();
    let np = compute_normalized_power(&powers);
    let ftp = 250.0;
    let intensity = np.and_then(|n| compute_intensity_factor(n, ftp));
    let tss = np
        .zip(intensity)
        .and_then(|(n, i_f)| compute_tss(90.0, n, i_f, ftp));

    let lap1 = RideLapSummary {
        lap_index: 0,
        start_timestamp_ms: samples[0].timestamp_ms,
        end_timestamp_ms: samples[44].timestamp_ms,
        elapsed_seconds: 45.0,
        duration_seconds: 45.0,
        distance_meters: samples[44].distance_meters,
        avg_power_watts: 275.0,
        max_power_watts: 275.0,
        normalized_power_watts: Some(275.0),
        avg_speed_mps: 4.2,
        avg_heart_rate_bpm: Some(162),
        max_heart_rate_bpm: Some(162),
        avg_cadence_rpm: Some(80.0),
        total_ascent_meters: elev_totals.ascent_meters,
        total_descent_meters: 0.0,
        label: Some("Climb".into()),
    };
    let lap2 = RideLapSummary {
        lap_index: 1,
        start_timestamp_ms: samples[45].timestamp_ms,
        end_timestamp_ms: samples[89].timestamp_ms,
        elapsed_seconds: 75.0,  // wall clock includes 30 s pause
        duration_seconds: 45.0, // active timer excludes pause
        distance_meters: samples[89].distance_meters - samples[44].distance_meters,
        avg_power_watts: 210.0,
        max_power_watts: 210.0,
        normalized_power_watts: Some(210.0),
        avg_speed_mps: 9.5,
        avg_heart_rate_bpm: Some(142),
        max_heart_rate_bpm: Some(142),
        avg_cadence_rpm: Some(92.0),
        total_ascent_meters: 0.0,
        total_descent_meters: 0.0,
        label: Some("Flat".into()),
    };

    let start_ms = samples.first().unwrap().timestamp_ms;
    let end_ms = samples.last().unwrap().timestamp_ms;
    let total_elapsed_seconds = (end_ms - start_ms) as f64 / 1000.0;

    let summary = SessionSummary {
        start_timestamp_ms: start_ms,
        end_timestamp_ms: end_ms,
        total_elapsed_seconds,
        total_timer_seconds: 90.0,
        total_distance_meters: distance_m,
        total_work_joules: powers.iter().sum(),
        avg_power_watts: powers.iter().sum::<f64>() / powers.len() as f64,
        max_power_watts: 275.0,
        normalized_power_watts: np,
        intensity_factor: intensity,
        tss,
        avg_speed_mps: distance_m / 90.0,
        max_speed_mps: 9.5,
        avg_heart_rate_bpm: Some(152),
        max_heart_rate_bpm: Some(162),
        avg_cadence_rpm: Some(86.0),
        total_ascent_meters: elev_totals.ascent_meters,
        total_descent_meters: elev_totals.descent_meters,
        max_core_temp_celsius: Some(38.735),
    };

    RecordedRide {
        name: name.into(),
        rider_profile: RiderProfile::default(),
        samples,
        laps: vec![lap1, lap2],
        summary,
    }
}

#[test]
fn fit_roundtrip_verifies_records_laps_session_and_core_developer_fields() {
    let ride = build_sample_ride("Mountain & Intervals", true);
    let fit_bytes = encode_fit_activity(&ride).expect("encode FIT");
    let records = fitparser::from_bytes(&fit_bytes).expect("fitparser must accept generated FIT");

    let mut file_id_count = 0;
    let mut record_count = 0;
    let mut lap_count = 0;
    let mut session_count = 0;
    let mut activity_count = 0;
    let mut saw_core_temp = false;
    let mut saw_skin_temp = false;
    let mut saw_hsi = false;
    let mut saw_virtual_cycling = false;
    let mut saw_lap_elapsed_vs_timer = false;

    for rec in &records {
        match rec.kind() {
            MesgNum::FileId => file_id_count += 1,
            MesgNum::Record => {
                record_count += 1;
                for f in rec.fields() {
                    match f.name() {
                        "core_temperature" => {
                            if let Value::Float32(v) = f.value() {
                                assert!(*v >= 37.3 && *v <= 39.0);
                                saw_core_temp = true;
                            }
                        }
                        "skin_temperature" => {
                            if let Value::Float32(v) = f.value() {
                                assert!(*v >= 33.4 && *v <= 35.0);
                                saw_skin_temp = true;
                            }
                        }
                        "heat_strain_index" => {
                            if let Value::Float32(v) = f.value() {
                                assert!(*v >= 2.0 && *v <= 6.0);
                                saw_hsi = true;
                            }
                        }
                        _ => {}
                    }
                }
            }
            MesgNum::Lap => {
                lap_count += 1;
                if lap_count == 2 {
                    let elapsed = rec
                        .fields()
                        .iter()
                        .find(|f| f.name() == "total_elapsed_time")
                        .and_then(|f| match f.value() {
                            Value::Float64(v) => Some(*v),
                            _ => None,
                        });
                    let timer = rec
                        .fields()
                        .iter()
                        .find(|f| f.name() == "total_timer_time")
                        .and_then(|f| match f.value() {
                            Value::Float64(v) => Some(*v),
                            _ => None,
                        });
                    if let (Some(e), Some(t)) = (elapsed, timer) {
                        assert!((e - 75.0).abs() < 0.1);
                        assert!((t - 45.0).abs() < 0.1);
                        saw_lap_elapsed_vs_timer = true;
                    }
                }
            }
            MesgNum::Session => {
                session_count += 1;
                let sport = rec
                    .fields()
                    .iter()
                    .find(|f| f.name() == "sport")
                    .map(|f| f.value().to_string());
                let sub_sport = rec
                    .fields()
                    .iter()
                    .find(|f| f.name() == "sub_sport")
                    .map(|f| f.value().to_string());
                assert_eq!(sport.as_deref(), Some("cycling"));
                assert_eq!(sub_sport.as_deref(), Some("virtual_activity"));
                saw_virtual_cycling = true;
                assert!(rec.fields().iter().any(|f| f.name() == "normalized_power"));
                assert!(rec.fields().iter().any(|f| f.name() == "avg_cadence"));
            }
            MesgNum::Activity => activity_count += 1,
            _ => {}
        }
    }

    assert_eq!(file_id_count, 1);
    assert_eq!(record_count, ride.samples.len());
    assert_eq!(lap_count, 2);
    assert_eq!(session_count, 1);
    assert_eq!(activity_count, 1);
    assert!(saw_core_temp);
    assert!(saw_skin_temp);
    assert!(saw_hsi);
    assert!(saw_virtual_cycling);
    assert!(saw_lap_elapsed_vs_timer);
}

#[test]
fn fit_sentinels_handle_missing_core_temp_180_deg_and_non_finite_values() {
    assert_eq!(degrees_to_semicircles(f64::NAN), 0x7FFF_FFFF);
    assert_ne!(degrees_to_semicircles(180.0), 0x7FFF_FFFF);
    assert_eq!(degrees_to_semicircles(180.0), i32::MIN);

    let mut ride = build_sample_ride("Sentinels", false);
    ride.samples[0].core_temp_celsius = None;
    ride.samples[0].cadence_rpm = Some(f64::NAN);
    ride.samples[0].smoothed_grade_percent = f64::INFINITY;
    ride.samples[0].latitude_deg = Some(f64::NAN);
    ride.samples[0].longitude_deg = Some(180.0);

    let bytes = encode_fit_activity(&ride).expect("encode FIT");
    // Verify 0xFFFF_FFFF float32 sentinel appears inside the encoded record payload.
    assert!(bytes.windows(4).any(|w| w == 0xFFFF_FFFFu32.to_le_bytes()));
    let parsed = fitparser::from_bytes(&bytes).expect("fitparser accepts sentinel record");
    assert!(parsed.iter().any(|r| r.kind() == MesgNum::Record));
}

#[test]
fn gpx_roundtrip_places_power_under_extensions_and_rejects_gps_less_rides() {
    let ride = build_sample_ride("Climb <A> & <B>", false);
    let gpx = encode_gpx_str(&ride).expect("encode GPX");
    assert!(gpx.contains("&lt;A&gt; &amp; &lt;B&gt;"));
    assert!(gpx.contains("<power>275</power>"));
    assert!(!gpx.contains("<gpxtpx:power>"));
    // Verify Milliseconds RFC 3339 format.
    assert!(gpx.contains(".000Z</time>"));

    let imported = import_gpx_str(&gpx).expect("re-import GPX");
    assert_eq!(imported.name, "Climb <A> & <B>");
    assert_eq!(imported.points.len(), ride.samples.len());
    assert_eq!(imported.points[0].heart_rate_bpm, Some(162));
    assert_eq!(imported.points[0].cadence_rpm, Some(80.0));
    assert_eq!(imported.points[0].power_watts, Some(275.0));

    // Indoor GPS-less rides must return NoGpsCoordinates instead of (0,0) Null Island.
    let mut indoor = build_sample_ride("Indoor ERG", false);
    for s in &mut indoor.samples {
        s.latitude_deg = None;
        s.longitude_deg = None;
    }
    assert!(matches!(
        encode_gpx_str(&indoor),
        Err(ExportError::NoGpsCoordinates)
    ));
}

#[test]
fn exports_actual_recorded_ramp_and_20min_ftp_tests_to_fit() {
    let mut ramp_player = WorkoutPlayer::new(ramp_test_workout(250.0), 250.0).unwrap();
    let mut ramp_samples = Vec::new();
    let base_ts = 1_750_000_000_000i64;
    for sec in 0..400 {
        let tick = ramp_player.tick(1.0, 220.0, Some(90.0));
        let watts = match tick.trainer_target {
            TrainerTarget::Erg(w) => w,
            TrainerTarget::SimSlope(_) => 220.0,
        };
        ramp_samples.push(TelemetrySample {
            timestamp_ms: base_ts + sec * 1000,
            elapsed_seconds: (sec + 1) as f64,
            distance_meters: (sec + 1) as f64 * 8.0,
            speed_mps: 8.0,
            power_watts: watts,
            cadence_rpm: Some(90.0),
            heart_rate_bpm: Some(160),
            core_temp_celsius: Some(37.8),
            skin_temp_celsius: None,
            heat_strain_index: None,
            raw_grade_percent: 0.0,
            smoothed_grade_percent: 0.0,
            elevation_meters: 100.0,
            latitude_deg: None,
            longitude_deg: None,
        });
    }
    ramp_player.trigger_ramp_failure();
    let ramp_res = ramp_player.test_result.expect("ramp result");
    let mut ramp_ride = build_sample_ride("Ramp FTP Test", false);
    ramp_ride.name = format!("Ramp Test (FTP {:.0} W)", ramp_res.estimated_ftp_watts);
    ramp_ride.samples = ramp_samples;
    let ramp_fit = encode_fit_activity(&ramp_ride).expect("encode ramp FIT");
    assert!(fitparser::from_bytes(&ramp_fit).is_ok());

    let mut ftp_player = WorkoutPlayer::new(ftp_20min_test_workout(), 250.0).unwrap();
    let mut ftp_samples = Vec::new();
    for sec in 0..4260 {
        let tick = ftp_player.tick(1.0, 270.0, Some(90.0));
        ftp_samples.push(TelemetrySample {
            timestamp_ms: base_ts + sec * 1000,
            elapsed_seconds: (sec + 1) as f64,
            distance_meters: (sec + 1) as f64 * 9.0,
            speed_mps: 9.0,
            power_watts: 270.0,
            cadence_rpm: Some(90.0),
            heart_rate_bpm: Some(170),
            core_temp_celsius: None,
            skin_temp_celsius: None,
            heat_strain_index: None,
            raw_grade_percent: 1.5,
            smoothed_grade_percent: 1.5,
            elevation_meters: 100.0,
            latitude_deg: None,
            longitude_deg: None,
        });
        if tick.finished {
            break;
        }
    }
    let res20 = ftp_player.test_result.expect("20-min FTP result");
    let mut ftp_ride = build_sample_ride("20-Min FTP Test", false);
    ftp_ride.name = format!("20-Min FTP Test ({:.0} W)", res20.estimated_ftp_watts);
    ftp_ride.samples = ftp_samples;
    let ftp_fit = encode_fit_activity(&ftp_ride).expect("encode 20-min FIT");
    assert!(fitparser::from_bytes(&ftp_fit).is_ok());
}
