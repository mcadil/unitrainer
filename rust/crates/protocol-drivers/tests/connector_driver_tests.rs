use protocol_drivers::{
    decode_wahoo_legacy_command, encode_wahoo_set_erg_power, encode_wahoo_set_resistance_mode,
    encode_wahoo_set_sim_grade, encode_wahoo_set_sim_params, fuse_telemetry, DeviceQuirkRegistry,
    DiscoveredTrainer, GattTransport, ProtocolError, QuirkOverrides, TelemetrySource,
    TrainerDriver, TrainerProtocol, TrainerProtocolPreference, UniversalTrainerConnector,
    VirtualPowerCurve, WahooLegacyCommand, UUID_FTMS_CONTROL_POINT, UUID_FTMS_SERVICE,
    UUID_TACX_FEC_SERVICE, UUID_TACX_FEC_TX_WRITE, UUID_WAHOO_LEGACY_CONTROL,
};

struct RecordingTransport {
    writes: Vec<(String, Vec<u8>, bool)>,
    fail_next: bool,
}

impl RecordingTransport {
    fn new() -> Self {
        Self {
            writes: Vec::new(),
            fail_next: false,
        }
    }
}

impl GattTransport for RecordingTransport {
    fn write_characteristic(
        &mut self,
        characteristic_uuid: &str,
        data: &[u8],
        with_response: bool,
    ) -> Result<(), ProtocolError> {
        if self.fail_next {
            self.fail_next = false;
            return Err(ProtocolError::Transport("injected write drop".into()));
        }
        self.writes.push((
            characteristic_uuid.to_string(),
            data.to_vec(),
            with_response,
        ));
        Ok(())
    }

    fn read_characteristic(
        &mut self,
        _characteristic_uuid: &str,
    ) -> Result<Vec<u8>, ProtocolError> {
        Ok(Vec::new())
    }
}

#[test]
fn wahoo_legacy_encode_decode_and_nan_safety() {
    let erg = encode_wahoo_set_erg_power(275.0);
    assert_eq!(
        decode_wahoo_legacy_command(&erg).unwrap(),
        WahooLegacyCommand::SetErgPower { power_watts: 275 }
    );
    assert_eq!(
        decode_wahoo_legacy_command(&encode_wahoo_set_erg_power(f64::NAN)).unwrap(),
        WahooLegacyCommand::SetErgPower { power_watts: 0 }
    );
    assert_eq!(
        decode_wahoo_legacy_command(&encode_wahoo_set_erg_power(9999.0)).unwrap(),
        WahooLegacyCommand::SetErgPower { power_watts: 4000 }
    );

    let grade_zero = encode_wahoo_set_sim_grade(0.0);
    assert_eq!(grade_zero, vec![0x46, 0x00, 0x80]); // 32768 LE
    match decode_wahoo_legacy_command(&encode_wahoo_set_sim_grade(7.5)).unwrap() {
        WahooLegacyCommand::SetSimGrade { grade_percent } => {
            assert!((grade_percent - 7.5).abs() < 0.02);
        }
        other => panic!("unexpected command: {other:?}"),
    }
    match decode_wahoo_legacy_command(&encode_wahoo_set_sim_grade(f64::INFINITY)).unwrap() {
        WahooLegacyCommand::SetSimGrade { grade_percent } => {
            assert!(grade_percent.abs() < 0.01);
        }
        other => panic!("unexpected command: {other:?}"),
    }

    let params = encode_wahoo_set_sim_params(82.5, 0.004, 0.345);
    match decode_wahoo_legacy_command(&params).unwrap() {
        WahooLegacyCommand::SetSimParams {
            weight_kg,
            crr,
            cwa_m2,
        } => {
            assert!((weight_kg - 82.5).abs() < 0.01);
            assert!((crr - 0.004).abs() < 1e-4);
            assert!((cwa_m2 - 0.345).abs() < 1e-3);
        }
        other => panic!("unexpected command: {other:?}"),
    }

    let res = encode_wahoo_set_resistance_mode(0.5);
    match decode_wahoo_legacy_command(&res).unwrap() {
        WahooLegacyCommand::SetResistanceMode { fraction } => {
            assert!((fraction - 0.5).abs() < 1e-3);
        }
        other => panic!("unexpected command: {other:?}"),
    }
    assert_eq!(
        decode_wahoo_legacy_command(&encode_wahoo_set_resistance_mode(f64::NAN)).unwrap(),
        WahooLegacyCommand::SetResistanceMode { fraction: 0.0 }
    );
}

#[test]
fn virtual_power_curves_are_monotonic_and_nan_safe() {
    for curve in [
        VirtualPowerCurve::kurt_kinetic_road_machine(),
        VirtualPowerCurve::tacx_blue_matic(),
        VirtualPowerCurve::elite_qubo_fluid(),
        VirtualPowerCurve::generic_fluid(),
    ] {
        assert_eq!(curve.estimate_power_watts(0.0), 0.0);
        assert_eq!(curve.estimate_power_watts(-5.0), 0.0);
        assert_eq!(curve.estimate_power_watts(f64::NAN), 0.0);
        assert_eq!(curve.estimate_power_watts(f64::INFINITY), 0.0);
        let p_slow = curve.estimate_power_watts(5.0);
        let p_fast = curve.estimate_power_watts(12.0);
        assert!(p_slow > 20.0);
        assert!(p_fast > p_slow * 2.0);
    }
}

#[test]
fn quirk_registry_json_round_trip_resolution_and_overrides() {
    let reg = DeviceQuirkRegistry::default_registry();
    assert!(reg.profiles().len() >= 13);

    let json = reg.to_json_pretty().expect("serialize registry");
    let reloaded = DeviceQuirkRegistry::from_json_str(&json).expect("deserialize registry");
    assert_eq!(reg, reloaded);

    let neo = reg.resolve("Tacx NEO 2T 1234", Some("Garmin"), &[UUID_FTMS_SERVICE]);
    assert_eq!(neo.id, "tacx-neo-2t");
    assert!(neo.supports_negative_grade);
    assert!(neo.supports_road_feel);

    let vortex = reg.resolve("Tacx Vortex Smart", None, &[UUID_TACX_FEC_SERVICE]);
    assert_eq!(vortex.id, "tacx-legacy-fec");
    assert_eq!(
        vortex.preferred_protocol,
        TrainerProtocolPreference::TacxFec
    );

    let unknown_ftms = reg.resolve("Acme Direct Drive", None, &[UUID_FTMS_SERVICE]);
    assert_eq!(unknown_ftms.id, "generic-ftms");

    let unknown_fluid = reg.resolve("Garage Roller", None, &[]);
    assert_eq!(unknown_fluid.id, "classic-fluid-virtual-power");

    let ov = QuirkOverrides {
        preferred_protocol: Some(TrainerProtocolPreference::TacxFec),
        min_command_period_ms: Some(10),          // clamped to >= 100
        erg_response_lag_seconds: Some(f64::NAN), // ignored
        grade_scale_bias: Some(1.15),
        supports_negative_grade: Some(false),
    };
    let applied = ov.apply_to(&neo);
    assert_eq!(applied.min_command_period_ms, 100);
    assert_eq!(
        applied.erg_response_lag_seconds,
        neo.erg_response_lag_seconds
    );
    assert!((applied.grade_scale_bias - 1.15).abs() < 1e-9);
    assert!(!applied.supports_negative_grade);
}

#[test]
fn universal_connector_negotiates_all_protocols_and_falls_back_safely() {
    let reg = DeviceQuirkRegistry::default_registry();
    let mut tx = RecordingTransport::new();

    // 1. FTMS preferred and advertised
    let ftms_dev = DiscoveredTrainer {
        device_name: "Elite Justo 2".into(),
        manufacturer: Some("Elite".into()),
        advertised_service_uuids: vec![UUID_FTMS_SERVICE.into()],
        characteristic_uuids: vec![UUID_FTMS_CONTROL_POINT.into()],
    };
    let mut conn = UniversalTrainerConnector::negotiate(&ftms_dev, &reg, None);
    assert_eq!(conn.active_protocol, TrainerProtocol::Ftms);
    conn.set_erg_power(220.0, &mut tx).unwrap();
    assert_eq!(conn.debug_info().writes_sent, 1);
    assert_eq!(tx.writes[0].0, UUID_FTMS_CONTROL_POINT);

    // 2. Tacx FE-C negotiated when preferred and advertised
    let fec_dev = DiscoveredTrainer {
        device_name: "Tacx Vortex".into(),
        manufacturer: Some("Tacx".into()),
        advertised_service_uuids: vec![UUID_TACX_FEC_SERVICE.into()],
        characteristic_uuids: vec![UUID_TACX_FEC_TX_WRITE.into()],
    };
    let mut conn_fec = UniversalTrainerConnector::negotiate(&fec_dev, &reg, None);
    assert_eq!(conn_fec.active_protocol, TrainerProtocol::TacxFec);
    conn_fec
        .set_simulation(0.0, -5.0, 0.004, 0.35, &mut tx)
        .unwrap();
    assert_eq!(tx.writes.last().unwrap().0, UUID_TACX_FEC_TX_WRITE);

    // 3. Preferred TacxFec override ignored safely when device only advertises Wahoo Legacy
    let wahoo_dev = DiscoveredTrainer {
        device_name: "Wahoo KICKR".into(),
        manufacturer: Some("Wahoo".into()),
        advertised_service_uuids: vec![UUID_WAHOO_LEGACY_CONTROL.into()],
        characteristic_uuids: vec![UUID_WAHOO_LEGACY_CONTROL.into()],
    };
    let ov = QuirkOverrides {
        preferred_protocol: Some(TrainerProtocolPreference::TacxFec),
        ..Default::default()
    };
    let mut conn_wahoo = UniversalTrainerConnector::negotiate(&wahoo_dev, &reg, Some(&ov));
    assert_eq!(conn_wahoo.active_protocol, TrainerProtocol::WahooLegacy);
    conn_wahoo.set_erg_power(250.0, &mut tx).unwrap();
    assert_eq!(tx.writes.last().unwrap().0, UUID_WAHOO_LEGACY_CONTROL);

    // Failed write increments writes_failed and records last_error
    tx.fail_next = true;
    assert!(conn_wahoo.set_sim_grade_err_check(&mut tx).is_err());
    assert_eq!(conn_wahoo.debug_info().writes_failed, 1);
    assert!(conn_wahoo.debug_info().last_error.is_some());

    // 4. Classic Fluid (no controllable service) -> VirtualPowerReadOnly + Kurt Kinetic curve
    let fluid_dev = DiscoveredTrainer {
        device_name: "Kurt Kinetic Road Machine".into(),
        manufacturer: None,
        advertised_service_uuids: vec![],
        characteristic_uuids: vec![],
    };
    let mut conn_fluid = UniversalTrainerConnector::negotiate(&fluid_dev, &reg, None);
    assert_eq!(
        conn_fluid.active_protocol,
        TrainerProtocol::VirtualPowerReadOnly
    );
    assert!(conn_fluid.capabilities.read_only_virtual_power);
    assert!(conn_fluid.virtual_power_curve.is_some());
    conn_fluid.set_erg_power(300.0, &mut tx).unwrap();
}

trait SimErrHelper {
    fn set_sim_grade_err_check(&mut self, tx: &mut dyn GattTransport) -> Result<(), ProtocolError>;
}

impl SimErrHelper for UniversalTrainerConnector {
    fn set_sim_grade_err_check(&mut self, tx: &mut dyn GattTransport) -> Result<(), ProtocolError> {
        self.set_simulation(0.0, 4.0, 0.004, 0.35, tx)
    }
}

#[test]
fn fuse_telemetry_respects_priority_and_virtual_power_fallback() {
    let curve = VirtualPowerCurve::kurt_kinetic_road_machine();

    // External PM preferred over FTMS
    let ext = fuse_telemetry(
        Some(240.0),
        Some(88.0),
        Some(32.4),
        Some(255.0),
        Some(90.0),
        Some(8.0),
        Some(&curve),
        true,
    );
    assert_eq!(ext.power_source, TelemetrySource::ExternalPowerMeter);
    assert_eq!(ext.power_watts, Some(255.0));
    assert_eq!(ext.cadence_rpm, Some(90.0));
    assert!((ext.speed_mps.unwrap() - 9.0).abs() < 1e-6);

    // FTMS preferred when prefer_external_power_meter is false
    let ftms = fuse_telemetry(
        Some(240.0),
        Some(88.0),
        Some(32.4),
        Some(255.0),
        None,
        None,
        None,
        false,
    );
    assert_eq!(ftms.power_source, TelemetrySource::TrainerFtms);
    assert_eq!(ftms.power_watts, Some(240.0));

    // Falls back to CPS when FTMS power missing
    let cps = fuse_telemetry(None, None, None, Some(210.0), None, Some(8.0), None, false);
    assert_eq!(cps.power_source, TelemetrySource::ExternalPowerMeter);
    assert_eq!(cps.power_watts, Some(210.0));

    // Falls back to CSC + virtual power curve when neither power source present
    let vp = fuse_telemetry(
        None,
        None,
        None,
        None,
        Some(85.0),
        Some(10.0),
        Some(&curve),
        false,
    );
    assert_eq!(vp.power_source, TelemetrySource::SpeedSensorVirtualPower);
    assert!(vp.power_watts.unwrap() > 150.0);
    assert_eq!(vp.cadence_rpm, Some(85.0));
    assert_eq!(vp.speed_mps, Some(10.0));
}

#[test]
fn review_regressions_wahoo_matching_validation_and_override_revert() {
    let reg = DeviceQuirkRegistry::default_registry();

    // Wahoo KICKR SNAP and KICKR 1 must match legacy even with manufacturer="Wahoo".
    let snap = reg.resolve(
        "Wahoo KICKR SNAP",
        Some("Wahoo"),
        &[UUID_WAHOO_LEGACY_CONTROL],
    );
    assert_eq!(snap.id, "wahoo-kickr-legacy");
    let kickr1 = reg.resolve("KICKR 1", Some("Wahoo"), &[UUID_WAHOO_LEGACY_CONTROL]);
    assert_eq!(kickr1.id, "wahoo-kickr-legacy");

    // Unrelated "X500" must not match Magene/ThinkRider "thinkrider x5".
    let x500 = reg.resolve("Trainer X500", None, &[UUID_FTMS_SERVICE]);
    assert_eq!(x500.id, "generic-ftms");

    // Invalid JSON registry with min_supported_watts > max_supported_watts must be rejected.
    let mut bad_reg = DeviceQuirkRegistry::default_registry();
    bad_reg.profiles[0].min_supported_watts = 900;
    bad_reg.profiles[0].max_supported_watts = 400;
    let bad_json = bad_reg.to_json_pretty().unwrap();
    assert!(DeviceQuirkRegistry::from_json_str(&bad_json).is_err());

    // Cleared overrides must revert to base profile, and protocol override must re-negotiate.
    let dual = DiscoveredTrainer {
        device_name: "Tacx NEO 2T".into(),
        manufacturer: Some("Garmin / Tacx".into()),
        advertised_service_uuids: vec![UUID_FTMS_SERVICE.into(), UUID_TACX_FEC_SERVICE.into()],
        characteristic_uuids: Vec::new(),
    };
    let mut conn = UniversalTrainerConnector::negotiate(&dual, &reg, None);
    assert_eq!(conn.active_protocol, TrainerProtocol::Ftms);
    let base_period = conn.profile.min_command_period_ms;

    conn.apply_overrides(&QuirkOverrides {
        preferred_protocol: Some(TrainerProtocolPreference::TacxFec),
        min_command_period_ms: Some(900),
        ..Default::default()
    });
    assert_eq!(conn.active_protocol, TrainerProtocol::TacxFec);
    assert_eq!(conn.profile.min_command_period_ms, 900);

    conn.apply_overrides(&QuirkOverrides::default());
    assert_eq!(conn.active_protocol, TrainerProtocol::Ftms);
    assert_eq!(conn.profile.min_command_period_ms, base_period);
}
