use protocol_drivers::{
    decode_control_point_response, decode_core_custom_payload, decode_csc_measurement,
    decode_cycling_power_measurement, decode_fec_frame, decode_ftms_features,
    decode_health_thermometer, decode_heart_rate_measurement, decode_ieee11073_float,
    decode_indoor_bike_data, decode_machine_status, decode_supported_power_range,
    decode_supported_resistance_range, encode_fec_page49_target_power,
    encode_fec_page51_track_resistance, encode_headwind_speed_percent,
    encode_mqtt_accessory_payload, encode_request_control, encode_reset,
    encode_rizer_incline_command, encode_set_simulation_params, encode_set_target_power,
    encode_set_target_resistance, CscMeasurement, CscTracker, FecPage, FtmsCommand,
    FtmsControlQueue, FtmsControlResponse, FtmsMachineStatus, FtmsResultCode, PowerMatchController,
    FTMS_OP_REQUEST_CONTROL, FTMS_OP_RESET, FTMS_OP_SET_SIMULATION_PARAMS,
    FTMS_OP_SET_TARGET_POWER,
};

#[test]
fn indoor_bike_data_handles_inverted_bit0_and_all_fields() {
    let flags: u16 = (1 << 2) | (1 << 4) | (1 << 6) | (1 << 9);
    let mut pkt = Vec::new();
    pkt.extend_from_slice(&flags.to_le_bytes());
    pkt.extend_from_slice(&3250u16.to_le_bytes()); // 32.50 km/h
    pkt.extend_from_slice(&180u16.to_le_bytes()); // 90.0 rpm
    pkt.extend_from_slice(&[0x34, 0x12, 0x00]); // 0x1234 = 4660 m
    pkt.extend_from_slice(&265i16.to_le_bytes()); // 265 W
    pkt.push(152); // 152 bpm

    let decoded = decode_indoor_bike_data(&pkt).unwrap();
    assert_eq!(decoded.instantaneous_speed_kmh, Some(32.5));
    assert_eq!(decoded.instantaneous_cadence_rpm, Some(90.0));
    assert_eq!(decoded.total_distance_meters, Some(0x1234));
    assert_eq!(decoded.instantaneous_power_watts, Some(265));
    assert_eq!(decoded.heart_rate_bpm, Some(152));

    let flags_no_speed: u16 = 0x0001 | (1 << 6);
    let mut pkt2 = Vec::new();
    pkt2.extend_from_slice(&flags_no_speed.to_le_bytes());
    pkt2.extend_from_slice(&190i16.to_le_bytes());
    let decoded2 = decode_indoor_bike_data(&pkt2).unwrap();
    assert_eq!(decoded2.instantaneous_speed_kmh, None);
    assert_eq!(decoded2.instantaneous_power_watts, Some(190));
}

#[test]
fn ftms_encoders_decoders_and_negative_grade_le() {
    assert_eq!(encode_request_control(), vec![0x00]);
    assert_eq!(encode_reset(), vec![0x01]);
    assert_eq!(encode_set_target_power(250), vec![0x05, 0xFA, 0x00]);
    assert_eq!(encode_set_target_resistance(4.5), vec![0x04, 45]);

    let sim = encode_set_simulation_params(-1.25, -6.5, 0.004, 0.35);
    assert_eq!(sim.len(), 7);
    assert_eq!(sim[0], 0x11);
    assert_eq!(i16::from_le_bytes([sim[1], sim[2]]), -1250);
    assert_eq!(i16::from_le_bytes([sim[3], sim[4]]), -650);
    assert_eq!(sim[5], 40);
    assert_eq!(sim[6], 35);

    let feat = decode_ftms_features(&[0x01, 0x00, 0x00, 0x00, 0x0C, 0x00, 0x00, 0x00]).unwrap();
    assert_eq!(feat.machine_features, 1);
    assert_eq!(feat.target_setting_features, 0x0C);

    let pr = decode_supported_power_range(&[0x00, 0x00, 0xD0, 0x07, 0x01, 0x00]).unwrap();
    assert_eq!(pr.max_watts, 2000);
    let rr = decode_supported_resistance_range(&[0x00, 0x00, 0xC8, 0x00, 0x05, 0x00]).unwrap();
    assert!((rr.max_level - 20.0).abs() < 1e-9);

    let resp = decode_control_point_response(&[0x80, 0x05, 0x01]).unwrap();
    assert_eq!(resp.request_opcode, 0x05);
    assert_eq!(resp.result, FtmsResultCode::Success);

    assert_eq!(
        decode_machine_status(&[0xFF]).unwrap(),
        FtmsMachineStatus::ControlPermissionLost
    );
}

#[test]
fn ftms_control_queue_enforces_order_coalescing_and_permission_loss() {
    let mut q = FtmsControlQueue::new();
    q.enqueue(FtmsCommand::SetTargetPowerWatts(150));
    q.enqueue(FtmsCommand::SetTargetPowerWatts(220));

    let first = q.poll_next_write().expect("request control");
    assert_eq!(first, vec![FTMS_OP_REQUEST_CONTROL]);
    assert!(q.poll_next_write().is_none());

    // Stale/mismatched indication must NOT clear in-flight or grant control.
    q.on_indication(FtmsControlResponse {
        request_opcode: FTMS_OP_SET_TARGET_POWER,
        result: FtmsResultCode::Success,
    });
    assert!(!q.has_control());
    assert_eq!(q.in_flight_opcode(), Some(FTMS_OP_REQUEST_CONTROL));

    q.on_indication(FtmsControlResponse {
        request_opcode: FTMS_OP_REQUEST_CONTROL,
        result: FtmsResultCode::Success,
    });
    assert!(q.has_control());

    let second = q.poll_next_write().expect("coalesced target power");
    assert_eq!(second, encode_set_target_power(220));
    q.on_indication(FtmsControlResponse {
        request_opcode: FTMS_OP_SET_TARGET_POWER,
        result: FtmsResultCode::Success,
    });

    q.on_machine_status(&FtmsMachineStatus::ControlPermissionLost);
    assert!(!q.has_control());
    q.enqueue(FtmsCommand::SetSimulation {
        wind_speed_mps: 0.0,
        grade_percent: 4.0,
        crr: 0.004,
        cw_kg_m: 0.35,
    });
    assert_eq!(q.poll_next_write().unwrap(), vec![FTMS_OP_REQUEST_CONTROL]);
    q.on_indication(FtmsControlResponse {
        request_opcode: FTMS_OP_REQUEST_CONTROL,
        result: FtmsResultCode::Success,
    });
    assert_eq!(
        q.poll_next_write().unwrap()[0],
        FTMS_OP_SET_SIMULATION_PARAMS
    );
}

#[test]
fn ftms_queue_reset_ordering_write_failed_and_timeout_recovery() {
    let mut q = FtmsControlQueue::new();
    q.enqueue(FtmsCommand::SetTargetPowerWatts(250));
    q.enqueue(FtmsCommand::Reset);
    // Reset MUST be emitted first, never blocked behind a stale RequestControl.
    assert_eq!(q.poll_next_write_at(100).unwrap(), vec![FTMS_OP_RESET]);

    // Write failure rolls Reset back to the front.
    q.on_write_failed(FTMS_OP_RESET);
    assert_eq!(q.in_flight_opcode(), None);
    assert_eq!(q.poll_next_write_at(200).unwrap(), vec![FTMS_OP_RESET]);

    // Timeout watchdog clears stalled in-flight Reset.
    assert_eq!(q.poll_timeout(1000), None);
    assert_eq!(q.poll_timeout(4000), Some(FTMS_OP_RESET));
    assert_eq!(q.poll_next_write_at(4100).unwrap(), vec![FTMS_OP_RESET]);

    q.on_indication(FtmsControlResponse {
        request_opcode: FTMS_OP_RESET,
        result: FtmsResultCode::Success,
    });
    // Target command was cleared by Reset, so queue is now idle.
    assert!(q.poll_next_write_at(4200).is_none());

    // Write failure on a target command restores it if no newer target replaced it.
    q.enqueue(FtmsCommand::SetTargetPowerWatts(200));
    assert_eq!(
        q.poll_next_write_at(5000).unwrap(),
        vec![FTMS_OP_REQUEST_CONTROL]
    );
    q.on_indication(FtmsControlResponse {
        request_opcode: FTMS_OP_REQUEST_CONTROL,
        result: FtmsResultCode::Success,
    });
    assert_eq!(
        q.poll_next_write_at(5100).unwrap(),
        encode_set_target_power(200)
    );
    q.on_write_failed(FTMS_OP_SET_TARGET_POWER);
    assert_eq!(
        q.poll_next_write_at(5200).unwrap(),
        encode_set_target_power(200)
    );
}

#[test]
fn sensor_decoders_csc_rollover_spikes_and_sentinels() {
    let hr = decode_heart_rate_measurement(&[0x00, 148]).unwrap();
    assert_eq!(hr.heart_rate_bpm, 148);
    let hr16 = decode_heart_rate_measurement(&[0x01, 0x05, 0x01]).unwrap();
    assert_eq!(hr16.heart_rate_bpm, 261);

    // 0x2A63 with wheel rev flag (bit 4) verifies 1/2048 s field name.
    let mut cp_bytes = vec![0x10, 0x00, 0x2C, 0x01]; // 300 W
    cp_bytes.extend_from_slice(&100u32.to_le_bytes());
    cp_bytes.extend_from_slice(&2048u16.to_le_bytes());
    let cp = decode_cycling_power_measurement(&cp_bytes).unwrap();
    assert_eq!(cp.instantaneous_power_watts, 300);
    assert_eq!(cp.cumulative_wheel_revs, Some(100));
    assert_eq!(cp.last_wheel_event_time_2048s, Some(2048));

    let mut tracker = CscTracker::default();
    let mut m1 = vec![0x03];
    m1.extend_from_slice(&u32::MAX.to_le_bytes());
    m1.extend_from_slice(&65_000u16.to_le_bytes());
    m1.extend_from_slice(&u16::MAX.to_le_bytes());
    m1.extend_from_slice(&65_000u16.to_le_bytes());
    let _ = tracker.update(&decode_csc_measurement(&m1).unwrap(), 2.0);

    let mut m2 = vec![0x03];
    m2.extend_from_slice(&1u32.to_le_bytes());
    m2.extend_from_slice(&488u16.to_le_bytes());
    m2.extend_from_slice(&1u16.to_le_bytes());
    m2.extend_from_slice(&488u16.to_le_bytes());
    let sample = tracker.update(&decode_csc_measurement(&m2).unwrap(), 2.0);
    assert!((sample.speed_mps.unwrap() - 4.0).abs() < 1e-3);
    assert!((sample.cadence_rpm.unwrap() - 120.0).abs() < 1e-2);

    // Invalid wheel circumference and implausible spike return None.
    assert_eq!(
        tracker
            .update(
                &CscMeasurement {
                    cumulative_wheel_revs: Some(10),
                    last_wheel_event_time_1024s: Some(500),
                    cumulative_crank_revs: Some(50),
                    last_crank_event_time_1024s: Some(500),
                },
                0.0
            )
            .speed_mps,
        None
    );

    // Pause gap > 10 s suppresses stale average spike.
    let spike = tracker.update(
        &CscMeasurement {
            cumulative_wheel_revs: Some(200),
            last_wheel_event_time_1024s: Some(15_000),
            cumulative_crank_revs: Some(80),
            last_crank_event_time_1024s: Some(15_000),
        },
        2.0,
    );
    assert_eq!(spike.speed_mps, None);
    assert_eq!(spike.cadence_rpm, None);

    // IEEE-11073 FLOAT valid + RFU sentinel 0x00800001 rejected.
    let temp_c = decode_health_thermometer(&[0x00, 0x05, 0x0F, 0x00, 0xFE]).unwrap();
    assert!((temp_c - 38.45).abs() < 1e-6);
    assert!(decode_ieee11073_float(0x0080_0001u32.to_le_bytes()).is_err());

    // CORE 0x2101: flags 0x15 (skin bit 0 + quality bit 2 + HSI bit 4).
    let mut core = vec![0x15];
    core.extend_from_slice(&3850i16.to_le_bytes());
    core.extend_from_slice(&3420i16.to_le_bytes());
    core.push(95);
    core.push(65);
    let parsed_core = decode_core_custom_payload(&core).unwrap();
    assert!((parsed_core.core_temp_celsius - 38.50).abs() < 1e-6);
    assert!((parsed_core.skin_temp_celsius.unwrap() - 34.20).abs() < 1e-6);
    assert_eq!(parsed_core.quality_score, Some(95));
    assert!((parsed_core.heat_strain_index.unwrap() - 6.5).abs() < 1e-6);

    // Invalid core sentinel rejected.
    let mut bad_core = vec![0x00];
    bad_core.extend_from_slice(&i16::MAX.to_le_bytes());
    assert!(decode_core_custom_payload(&bad_core).is_err());
}

#[test]
fn tacx_fec_high_power_nan_power_match_and_accessories() {
    // Page 49 supports up to 4000 W (raw 16_000), not truncated at 1000 W.
    let p49_high = encode_fec_page49_target_power(1500.0);
    assert_eq!(
        decode_fec_frame(&p49_high).unwrap(),
        FecPage::TargetPower {
            power_watts: 1500.0
        }
    );
    let p49_nan = encode_fec_page49_target_power(f64::NAN);
    assert_eq!(
        decode_fec_frame(&p49_nan).unwrap(),
        FecPage::TargetPower { power_watts: 0.0 }
    );

    let p51 = encode_fec_page51_track_resistance(-4.25, 0.004);
    match decode_fec_frame(&p51).unwrap() {
        FecPage::TrackResistance {
            grade_percent,
            rolling_resistance_crr,
        } => {
            assert!((grade_percent - (-4.25)).abs() < 1e-2);
            assert!((rolling_resistance_crr - 0.004).abs() < 1e-5);
        }
        other => panic!("unexpected page: {other:?}"),
    }
    let p51_nan = encode_fec_page51_track_resistance(f64::NAN, f64::INFINITY);
    match decode_fec_frame(&p51_nan).unwrap() {
        FecPage::TrackResistance {
            grade_percent,
            rolling_resistance_crr,
        } => {
            assert!((grade_percent - 0.0).abs() < 1e-6);
            assert!((rolling_resistance_crr - 0.004).abs() < 1e-5);
        }
        other => panic!("unexpected page: {other:?}"),
    }

    // PowerMatch ignores NaN without poisoning state.
    let mut pm = PowerMatchController::default();
    assert_eq!(pm.update(250.0, f64::NAN, 1.0), 250.0);
    assert_eq!(pm.current_offset_watts(), 0.0);
    let mut cmd = 250.0;
    for _ in 0..80 {
        cmd = pm.update(250.0, cmd - 15.0, 1.0);
    }
    assert!(
        (cmd - 265.0).abs() < 1.0,
        "expected PowerMatch to converge near 265 W, got {cmd:.2} W"
    );

    assert_eq!(encode_headwind_speed_percent(120.0), vec![0x02, 100]);
    assert_eq!(encode_headwind_speed_percent(f64::NAN), vec![0x02, 0]);
    assert_eq!(encode_rizer_incline_command(8.5), vec![0x06, 0x52, 0x03]);
    let mqtt_nan = encode_mqtt_accessory_payload(f64::NAN, 25.0, false);
    assert_eq!(
        mqtt_nan,
        "{\"fan_percent\":0.0,\"pitch_grade_percent\":20.0,\"safety_override\":false}"
    );
}
