use thiserror::Error;

/// Standard Bluetooth SIG GATT UUID constants (16-bit expanded to 128-bit lowercase).
pub const UUID_FTMS_SERVICE: &str = "00001826-0000-1000-8000-00805f9b34fb";
pub const UUID_FTMS_FEATURE: &str = "00002acc-0000-1000-8000-00805f9b34fb";
pub const UUID_INDOOR_BIKE_DATA: &str = "00002ad2-0000-1000-8000-00805f9b34fb";
pub const UUID_SUPPORTED_RESISTANCE_RANGE: &str = "00002ad6-0000-1000-8000-00805f9b34fb";
pub const UUID_SUPPORTED_POWER_RANGE: &str = "00002ad8-0000-1000-8000-00805f9b34fb";
pub const UUID_FTMS_CONTROL_POINT: &str = "00002ad9-0000-1000-8000-00805f9b34fb";
pub const UUID_FTMS_STATUS: &str = "00002ada-0000-1000-8000-00805f9b34fb";

pub const UUID_HEART_RATE_MEASUREMENT: &str = "00002a37-0000-1000-8000-00805f9b34fb";
pub const UUID_CYCLING_POWER_SERVICE: &str = "00001818-0000-1000-8000-00805f9b34fb";
pub const UUID_CYCLING_POWER_MEASUREMENT: &str = "00002a63-0000-1000-8000-00805f9b34fb";
pub const UUID_CSC_MEASUREMENT: &str = "00002a5b-0000-1000-8000-00805f9b34fb";
pub const UUID_HEALTH_THERMOMETER_MEASUREMENT: &str = "00002a1c-0000-1000-8000-00805f9b34fb";

/// Tacx FE-C over BLE Nordic UART-style service and characteristics.
pub const UUID_TACX_FEC_SERVICE: &str = "6e40fec1-b5a3-f393-e0a9-e50e24dcca9e";
pub const UUID_TACX_FEC_RX_NOTIFY: &str = "6e40fec2-b5a3-f393-e0a9-e50e24dcca9e";
pub const UUID_TACX_FEC_TX_WRITE: &str = "6e40fec3-b5a3-f393-e0a9-e50e24dcca9e";

/// Legacy pre-FTMS Wahoo KICKR / KICKR SNAP control point characteristic.
pub const UUID_WAHOO_LEGACY_CONTROL: &str = "a026e005-0a7d-4ab3-97fa-f1500f9feb8b";

/// Re-export [`DeviceQuirkProfile`] for backward compatibility with callers
/// importing it from `protocol_drivers::transport`.
pub use crate::quirk_registry::DeviceQuirkProfile;

/// Errors produced when decoding BLE frames or dispatching over [`GattTransport`].
#[derive(Debug, Error, PartialEq)]
pub enum ProtocolError {
    #[error("packet too short: expected at least {expected} bytes, got {actual}")]
    PacketTooShort { expected: usize, actual: usize },
    #[error("unexpected opcode/header 0x{0:02X}")]
    UnexpectedOpcode(u8),
    #[error("invalid checksum: expected 0x{expected:02X}, got 0x{actual:02X}")]
    InvalidChecksum { expected: u8, actual: u8 },
    #[error("unsupported or invalid payload: {0}")]
    InvalidPayload(String),
    #[error("GATT transport error: {0}")]
    Transport(String),
}

/// Platform-agnostic BLE GATT transport implemented by Flutter `universal_ble`
/// in production and by `sim-harness::VirtualTrainer` in headless tests.
pub trait GattTransport {
    fn write_characteristic(
        &mut self,
        characteristic_uuid: &str,
        data: &[u8],
        with_response: bool,
    ) -> Result<(), ProtocolError>;

    fn read_characteristic(&mut self, characteristic_uuid: &str) -> Result<Vec<u8>, ProtocolError>;
}
