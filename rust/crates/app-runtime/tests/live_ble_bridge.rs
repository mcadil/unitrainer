use app_runtime::{SessionEngine, STALE_SENSOR_MS};
use core_domain::RiderProfile;
use protocol_drivers::{
    decode_fec_frame, DiscoveredTrainer, FecPage, UUID_CSC_MEASUREMENT,
    UUID_CYCLING_POWER_MEASUREMENT, UUID_CYCLING_POWER_SERVICE, UUID_FTMS_CONTROL_POINT,
    UUID_FTMS_SERVICE, UUID_FTMS_STATUS, UUID_HEALTH_THERMOMETER_MEASUREMENT,
    UUID_HEART_RATE_MEASUREMENT, UUID_INDOOR_BIKE_DATA, UUID_TACX_FEC_RX_NOTIFY,
    UUID_TACX_FEC_SERVICE, UUID_TACX_FEC_TX_WRITE, UUID_WAHOO_LEGACY_CONTROL,
};
use workout_engine::{PowerTarget, Workout, WorkoutBlock};

#[test]
fn live_ftms_handshake_sensors_stale_expiry_and_write_rollback() {
    let mut engine = SessionEngine::new(RiderProfile::default());
    let now = 10_000i64;

    // 0x2AD2: flags = bit 2 (cadence) | bit 6 (power) | bit 9 (HR) | bit 0=0 (speed present)
    let flags: u16 = (1 << 2) | (1 << 6) | (1 << 9);
    let mut ibd = Vec::new();
    ibd.extend_from_slice(&flags.to_le_bytes());
    ibd.extend_from_slice(&3000u16.to_le_bytes()); // 30.00 km/h
    ibd.extend_from_slice(&180u16.to_le_bytes()); // 90.0 rpm
    ibd.extend_from_slice(&245i16.to_le_bytes()); // 245 W
    ibd.push(140); // embedded HR 140 bpm

    let ibd_sum = engine
        .ingest_ble_notification(UUID_INDOOR_BIKE_DATA, &ibd, now)
        .expect("decode 0x2AD2");
    assert_eq!(ibd_sum.power_watts, Some(245.0));
    assert_eq!(ibd_sum.cadence_rpm, Some(90.0));
    assert_eq!(ibd_sum.heart_rate_bpm, Some(140));

    // Dedicated HRS 0x2A37 using short 16-bit UUID overrides embedded FTMS HR.
    let hr_sum = engine
        .ingest_ble_notification("2a37", &[0x00, 156], now)
        .expect("decode short 2a37");
    assert_eq!(hr_sum.characteristic_uuid, UUID_HEART_RATE_MEASUREMENT);
    assert_eq!(hr_sum.heart_rate_bpm, Some(156));

    // Two CSC (0x2A5B) packets decode wheel speed and crank cadence using rider profile wheel circ.
    let mut csc1 = vec![0x03]; // wheel + crank present
    csc1.extend_from_slice(&10u32.to_le_bytes());
    csc1.extend_from_slice(&0u16.to_le_bytes());
    csc1.extend_from_slice(&5u16.to_le_bytes());
    csc1.extend_from_slice(&0u16.to_le_bytes());
    engine
        .ingest_ble_notification(UUID_CSC_MEASUREMENT, &csc1, now)
        .expect("decode CSC packet 1");

    let mut csc2 = vec![0x03];
    csc2.extend_from_slice(&14u32.to_le_bytes()); // +4 wheel revs in 1.0 s
    csc2.extend_from_slice(&1024u16.to_le_bytes());
    csc2.extend_from_slice(&6u16.to_le_bytes()); // +1 crank rev in 0.666 s (~90 rpm)
    csc2.extend_from_slice(&683u16.to_le_bytes());
    let csc_sum = engine
        .ingest_ble_notification(UUID_CSC_MEASUREMENT, &csc2, now)
        .expect("decode CSC packet 2");
    assert!(csc_sum.speed_mps.unwrap_or(0.0) > 7.0);
    assert!((csc_sum.cadence_rpm.unwrap_or(0.0) - 90.0).abs() < 1.0);

    let tick = engine.step_live_hardware(1.0, now);
    assert!((tick.sample.power_watts - 245.0).abs() < 1e-6);
    // Dedicated CSC crank cadence (683/1024s -> ~89.96 rpm) takes priority over FTMS trainer cadence.
    assert!((tick.sample.cadence_rpm.unwrap_or(0.0) - 89.956).abs() < 0.05);
    assert_eq!(tick.sample.heart_rate_bpm, Some(156));

    // First outbound write must be FTMS Request Control (0x00).
    let w1 = engine.poll_outbound_gatt_writes(now);
    assert_eq!(w1.len(), 1);
    assert_eq!(w1[0].service_uuid, UUID_FTMS_SERVICE);
    assert_eq!(w1[0].characteristic_uuid, UUID_FTMS_CONTROL_POINT);
    assert_eq!(w1[0].bytes, vec![0x00]);
    assert!(w1[0].with_response);

    // Simulate OS write failure -> rolls back in-flight op so 0x00 is retried.
    engine.report_gatt_write_result(UUID_FTMS_CONTROL_POINT, false, Some("busy".into()));
    let retry = engine.poll_outbound_gatt_writes(now + 100);
    assert_eq!(retry.len(), 1);
    assert_eq!(retry[0].bytes, vec![0x00]);

    // Succeed write and send Control Point indication: [0x80, 0x00, 0x01 Success].
    engine.report_gatt_write_result(UUID_FTMS_CONTROL_POINT, true, None);
    let ind = engine
        .ingest_ble_notification(UUID_FTMS_CONTROL_POINT, &[0x80, 0x00, 0x01], now + 150)
        .expect("decode 0x2AD9 indication");
    assert_eq!(ind.ftms_has_control, Some(true));

    // Next write should be Set Simulation Parameters (0x11).
    let w2 = engine.poll_outbound_gatt_writes(now + 200);
    assert_eq!(w2.len(), 1);
    assert_eq!(w2[0].bytes[0], 0x11);

    // Readings older than STALE_SENSOR_MS expire to 0 W / None.
    let stale_tick = engine.step_live_hardware(1.0, now + STALE_SENSOR_MS + 1);
    assert!((stale_tick.sample.power_watts - 0.0).abs() < 1e-6);
    assert_eq!(stale_tick.sample.heart_rate_bpm, None);
}

#[test]
fn power_match_and_tacx_fec_live_bridge() {
    let mut engine = SessionEngine::new(RiderProfile::default());
    engine
        .load_workout(Workout {
            name: "ERG Match".into(),
            description: "Test".into(),
            protocol: None,
            blocks: vec![WorkoutBlock::Steady {
                duration_seconds: 60.0,
                power: PowerTarget::AbsoluteWatts(200.0),
                cadence_target_rpm: None,
                label: Some("Steady".into()),
            }],
        })
        .expect("load workout");
    engine.set_power_match_enabled(true);

    let now = 5_000i64;
    // Connect Tacx FE-C trainer.
    let tacx = DiscoveredTrainer {
        device_name: "Tacx Vortex".into(),
        manufacturer: Some("Tacx".into()),
        advertised_service_uuids: vec![UUID_TACX_FEC_SERVICE.into()],
        characteristic_uuids: vec![UUID_TACX_FEC_TX_WRITE.into()],
    };
    let info = engine.connect_trainer(&tacx, None);
    assert_eq!(format!("{:?}", info.active_protocol), "TacxFec");

    // Ingest FE-C page 0x19 frame: cadence 88 rpm, power 180 W.
    let mut frame = [0u8; 13];
    frame[0] = 0xA4;
    frame[1] = 0x09;
    frame[2] = 0x4E;
    frame[3] = 0x05;
    frame[4] = 0x19; // Page 25 (0x19) General Trainer Data
    frame[6] = 88; // cadence
    frame[9] = 180; // instant power low byte
    frame[10] = 0; // instant power high nibble
    frame[12] = frame[..12].iter().fold(0u8, |acc, &b| acc ^ b);
    let fec_sum = engine
        .ingest_ble_notification(UUID_TACX_FEC_RX_NOTIFY, &frame, now)
        .expect("decode FE-C 0x19");
    assert_eq!(fec_sum.power_watts, Some(180.0));
    assert_eq!(fec_sum.cadence_rpm, Some(88.0));

    // Ingest external CPS 0x2A63 reading 180 W -> PowerMatch boosts ERG target above 200 W.
    let mut cps = vec![0x00, 0x00];
    cps.extend_from_slice(&180i16.to_le_bytes());
    engine
        .ingest_ble_notification(UUID_CYCLING_POWER_MEASUREMENT, &cps, now)
        .expect("decode CPS 0x2A63");

    let _ = engine.step_live_hardware(1.0, now);
    let writes = engine.poll_outbound_gatt_writes(now);
    assert_eq!(writes.len(), 1);
    assert_eq!(writes[0].characteristic_uuid, UUID_TACX_FEC_TX_WRITE);
    assert!(!writes[0].with_response);
    match decode_fec_frame(&writes[0].bytes).expect("valid FE-C page 49") {
        FecPage::TargetPower { power_watts } => {
            assert!(
                power_watts > 200.0,
                "expected PowerMatch boost > 200W, got {power_watts}"
            );
        }
        other => panic!("expected TargetPower, got {other:?}"),
    }
}

#[test]
fn ftms_status_revoke_timeout_and_stale_write_id_safety() {
    let mut engine = SessionEngine::new(RiderProfile::default());
    let now = 1_000i64;
    engine.step_live_hardware(1.0, now);

    // 1. Poll 0x00 RequestControl (write_id = 1), simulate indication arriving before OS callback.
    let w1 = engine.poll_outbound_gatt_writes(now);
    assert_eq!(w1.len(), 1);
    assert_eq!(w1[0].bytes, vec![0x00]);
    let w1_id = w1[0].write_id;

    let ind = engine
        .ingest_ble_notification(UUID_FTMS_CONTROL_POINT, &[0x80, 0x00, 0x01], now + 50)
        .expect("indication");
    assert_eq!(ind.ftms_has_control, Some(true));

    // Next write is 0x11 SIM (write_id = 2).
    let w2 = engine.poll_outbound_gatt_writes(now + 100);
    assert_eq!(w2.len(), 1);
    assert_eq!(w2[0].bytes[0], 0x11);
    assert_ne!(w2[0].write_id, w1_id);

    // Late OS failure callback for w1_id must NOT roll back w2.
    engine.report_gatt_write_result_for_write(
        UUID_FTMS_CONTROL_POINT,
        false,
        Some("late error".into()),
        Some(w1_id),
    );
    assert!(engine.poll_outbound_gatt_writes(now + 150).is_empty());

    // 2. Machine Status 0xFF (Control Permission Lost) revokes control and clears in-flight.
    let st = engine
        .ingest_ble_notification(UUID_FTMS_STATUS, &[0xFF], now + 200)
        .expect("0x2ADA 0xFF");
    assert_eq!(st.ftms_has_control, Some(false));
    engine.step_live_hardware(1.0, now + 250);
    let w3 = engine.poll_outbound_gatt_writes(now + 250);
    assert_eq!(w3.len(), 1);
    assert_eq!(w3[0].bytes, vec![0x00]);

    // 3. Watchdog timeout clears in-flight write so 0x00 is retried cleanly.
    let w4 = engine.poll_outbound_gatt_writes(now + 10_000);
    assert_eq!(w4.len(), 1);
    assert_eq!(w4[0].bytes, vec![0x00]);
    assert!(engine
        .debug_snapshot()
        .recent_events
        .iter()
        .any(|e| e.contains("timeout")));
}

#[test]
fn cps_cadence_coasting_wrap_source_routing_hts_wahoo_and_errors() {
    let mut engine = SessionEngine::new(RiderProfile::default());
    let now = 5_000i64;

    // 0x2A63 with crank revolutions (bit 5 = 0x20): first packet seeds baseline.
    let make_cps = |watts: i16, revs: u16, ticks: u16| {
        let mut b = vec![0x20, 0x00];
        b.extend_from_slice(&watts.to_le_bytes());
        b.extend_from_slice(&revs.to_le_bytes());
        b.extend_from_slice(&ticks.to_le_bytes());
        b
    };
    engine
        .ingest_ble_notification(UUID_CYCLING_POWER_MEASUREMENT, &make_cps(210, 10, 100), now)
        .expect("cps1");
    // Second packet 1.0 s later (+1.5? use +2 revs in 1024 ticks -> 120 rpm).
    let s2 = engine
        .ingest_ble_notification(
            UUID_CYCLING_POWER_MEASUREMENT,
            &make_cps(210, 12, 1124),
            now + 1_000,
        )
        .expect("cps2");
    assert!((s2.cadence_rpm.unwrap_or(0.0) - 120.0).abs() < 0.1);

    // Coasting: same crank revs repeated 2.6 s later -> cadence drops to 0.
    let coast = engine
        .ingest_ble_notification(
            UUID_CYCLING_POWER_MEASUREMENT,
            &make_cps(0, 12, 1124),
            now + 3_600,
        )
        .expect("cps coast");
    assert_eq!(coast.cadence_rpm, Some(0.0));

    // >60 s pause rejects aliased crank time wrap and resets baseline (no cadence output).
    let after_pause = engine
        .ingest_ble_notification(
            UUID_CYCLING_POWER_MEASUREMENT,
            &make_cps(180, 13, 1800),
            now + 70_000,
        )
        .expect("cps pause");
    assert_eq!(after_pause.cadence_rpm, None);

    // Health Thermometer 0x2A1C: 37.85 °C (3785 * 10^-2).
    let hts = [0x00, 0xC9, 0x0E, 0x00, 0xFE]; // 3785 = 0x000EC9, exp = -2 (0xFE)
    let hts_sum = engine
        .ingest_ble_notification(UUID_HEALTH_THERMOMETER_MEASUREMENT, &hts, now + 70_100)
        .expect("hts");
    assert!((hts_sum.core_temp_celsius.unwrap_or(0.0) - 37.85).abs() < 1e-6);

    // Trainer-sourced CPS 0x2A63 does not populate external PM PowerMatch cache.
    engine
        .load_workout(Workout {
            name: "PM Isolation".into(),
            description: "Test".into(),
            protocol: None,
            blocks: vec![WorkoutBlock::Steady {
                duration_seconds: 60.0,
                power: PowerTarget::AbsoluteWatts(200.0),
                cadence_target_rpm: None,
                label: None,
            }],
        })
        .expect("load workout");
    engine.set_power_match_enabled(true);
    let wahoo = DiscoveredTrainer {
        device_name: "KICKR SNAP".into(),
        manufacturer: Some("Wahoo".into()),
        advertised_service_uuids: vec![UUID_CYCLING_POWER_SERVICE.into()],
        characteristic_uuids: vec![UUID_WAHOO_LEGACY_CONTROL.into()],
    };
    let info = engine.connect_trainer(&wahoo, None);
    assert_eq!(format!("{:?}", info.active_protocol), "WahooLegacy");

    engine
        .ingest_ble_notification_with_source(
            UUID_CYCLING_POWER_MEASUREMENT,
            &make_cps(150, 20, 2000),
            now + 71_000,
            true,
        )
        .expect("trainer cps");
    engine.step_live_hardware(1.0, now + 71_000);
    let wahoo_writes = engine.poll_outbound_gatt_writes(now + 71_000);
    assert_eq!(wahoo_writes.len(), 1);
    assert_eq!(wahoo_writes[0].service_uuid, UUID_CYCLING_POWER_SERVICE);
    assert_eq!(
        wahoo_writes[0].characteristic_uuid,
        UUID_WAHOO_LEGACY_CONTROL
    );
    // Exact 200 W (no PowerMatch boost from trainer's own 150 W CPS packet).
    assert_eq!(wahoo_writes[0].bytes, vec![0x42, 200, 0]);

    // Invalid frames and unsupported UUIDs return Err cleanly.
    assert!(engine
        .ingest_ble_notification("00001800-0000-1000-8000-00805f9b34fb", &[0x00], now)
        .is_err());
    assert!(engine
        .ingest_ble_notification(UUID_TACX_FEC_RX_NOTIFY, &[0xA4; 12], now)
        .is_err());
    assert!(engine
        .ingest_ble_notification(UUID_TACX_FEC_RX_NOTIFY, &[0xA4; 13], now)
        .is_err());
    assert!(engine
        .ingest_ble_notification(UUID_HEART_RATE_MEASUREMENT, &[0x00], now)
        .is_err());
    assert!(engine
        .ingest_ble_notification("{00002A37-0000-1000-8000-00805F9B34FB}", &[0x00, 142], now)
        .is_ok());
    assert!(engine
        .ingest_ble_notification("00002a3700001000800000805f9b34fb", &[0x00, 143], now)
        .is_ok());
}
