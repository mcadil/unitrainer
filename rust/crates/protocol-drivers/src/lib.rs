//! BLE FTMS, Tacx FE-C, Wahoo Legacy, virtual power curves, device quirk
//! registry, universal trainer connector, sensor decoders, PowerMatch PI
//! control, and accessory encoders.

pub mod accessories;
pub mod ftms;
pub mod power_match;
pub mod quirk_registry;
pub mod sensors;
pub mod tacx_fec;
pub mod trainer_driver;
pub mod transport;
pub mod virtual_power;
pub mod wahoo_legacy;

pub use accessories::{
    encode_headwind_speed_percent, encode_mqtt_accessory_payload, encode_rizer_incline_command,
};
pub use ftms::{
    decode_control_point_response, decode_ftms_features, decode_indoor_bike_data,
    decode_machine_status, decode_supported_power_range, decode_supported_resistance_range,
    encode_request_control, encode_reset, encode_set_simulation_params, encode_set_target_power,
    encode_set_target_resistance, FtmsCommand, FtmsControlQueue, FtmsControlResponse, FtmsFeatures,
    FtmsMachineStatus, FtmsResultCode, IndoorBikeData, SupportedPowerRange,
    SupportedResistanceRange, FTMS_OP_REQUEST_CONTROL, FTMS_OP_RESET, FTMS_OP_RESPONSE_CODE,
    FTMS_OP_SET_SIMULATION_PARAMS, FTMS_OP_SET_TARGET_POWER, FTMS_OP_SET_TARGET_RESISTANCE,
    FTMS_STATUS_CONTROL_PERMISSION_LOST,
};
pub use power_match::PowerMatchController;
pub use quirk_registry::{
    DeviceQuirkProfile, DeviceQuirkRegistry, QuirkOverrides, QuirkRegistryError,
    TrainerProtocolPreference,
};
pub use sensors::{
    decode_core_custom_payload, decode_csc_measurement, decode_cycling_power_measurement,
    decode_health_thermometer, decode_heart_rate_measurement, decode_ieee11073_float,
    CoreThermalTelemetry, CscMeasurement, CscSample, CscTracker, CyclingPowerMeasurement,
    HeartRateMeasurement,
};
pub use tacx_fec::{
    decode_fec_frame, encode_fec_page49_target_power, encode_fec_page51_track_resistance, FecPage,
};
pub use trainer_driver::{
    fuse_telemetry, ConnectorDebugInfo, DiscoveredTrainer, FusedTelemetry, TelemetrySource,
    TrainerCapabilities, TrainerDriver, TrainerProtocol, UniversalTrainerConnector,
};
pub use transport::{
    GattTransport, ProtocolError, UUID_CSC_MEASUREMENT, UUID_CYCLING_POWER_MEASUREMENT,
    UUID_CYCLING_POWER_SERVICE, UUID_FTMS_CONTROL_POINT, UUID_FTMS_FEATURE, UUID_FTMS_SERVICE,
    UUID_FTMS_STATUS, UUID_HEALTH_THERMOMETER_MEASUREMENT, UUID_HEART_RATE_MEASUREMENT,
    UUID_INDOOR_BIKE_DATA, UUID_SUPPORTED_POWER_RANGE, UUID_SUPPORTED_RESISTANCE_RANGE,
    UUID_TACX_FEC_RX_NOTIFY, UUID_TACX_FEC_SERVICE, UUID_TACX_FEC_TX_WRITE,
    UUID_WAHOO_LEGACY_CONTROL,
};
pub use virtual_power::VirtualPowerCurve;
pub use wahoo_legacy::{
    decode_wahoo_legacy_command, encode_wahoo_set_erg_power, encode_wahoo_set_resistance_mode,
    encode_wahoo_set_sim_grade, encode_wahoo_set_sim_params, WahooLegacyCommand,
    WAHOO_OP_SET_ERG_POWER, WAHOO_OP_SET_RESISTANCE_MODE, WAHOO_OP_SET_SIM_GRADE,
    WAHOO_OP_SET_SIM_PARAMS,
};
