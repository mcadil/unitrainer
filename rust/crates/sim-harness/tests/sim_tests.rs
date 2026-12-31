use core_domain::RiderProfile;
use protocol_drivers::{
    GattTransport, ProtocolError, FTMS_OP_SET_TARGET_POWER, UUID_FTMS_CONTROL_POINT,
};
use sim_harness::{VirtualSensorPack, VirtualTrainer};

#[test]
fn virtual_trainer_faults_nan_dt_invalid_param_and_unknown_uuid() {
    let rider = RiderProfile::default();
    let mut trainer = VirtualTrainer::default();
    trainer.faults.drop_every_nth_write = Some(2);

    // First write succeeds, second drops with Transport error.
    assert!(trainer
        .write_characteristic(UUID_FTMS_CONTROL_POINT, &[0x00], true)
        .is_ok());
    assert!(matches!(
        trainer.write_characteristic(UUID_FTMS_CONTROL_POINT, &[0x00], true),
        Err(ProtocolError::Transport(_))
    ));

    // Short SET_TARGET_POWER returns 0x03 InvalidParameter indication.
    let _ = trainer.pop_indication();
    trainer
        .write_characteristic(UUID_FTMS_CONTROL_POINT, &[FTMS_OP_SET_TARGET_POWER], true)
        .unwrap();
    assert_eq!(
        trainer.pop_indication(),
        Some(vec![0x80, FTMS_OP_SET_TARGET_POWER, 0x03])
    );

    // Unknown read returns Err instead of bogus bytes.
    assert!(trainer
        .read_characteristic("0000ffff-0000-1000-8000-00805f9b34fb")
        .is_err());

    // NaN dt must not poison state.
    let (p, v, d) = trainer.step(&rider, 250.0, f64::NAN);
    assert!(p.is_finite() && v.is_finite() && d.is_finite());

    // Uncooled hard riding pushes core temperature above 39.0 C safety threshold.
    let mut sensors = VirtualSensorPack {
        ambient_temp_celsius: 30.0,
        ..Default::default()
    };
    for _ in 0..1200 {
        sensors.step(&rider, 300.0, 0.0, 1.0);
    }
    assert!(sensors.core_temp_celsius >= 39.0);
}
