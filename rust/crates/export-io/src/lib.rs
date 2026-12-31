//! Activity export writers for FIT 2.0 binary (including CORE developer fields)
//! and GPX 1.1 XML with Garmin `TrackPointExtension`.

pub mod fit_writer;
pub mod gpx_writer;

pub use fit_writer::{
    degrees_to_semicircles, encode_fit_activity, fit_crc16, unix_ms_to_fit_timestamp, ExportError,
    DEG_TO_SEMICIRCLES, FIT_EPOCH_OFFSET_SECONDS,
};
pub use gpx_writer::encode_gpx_str;
