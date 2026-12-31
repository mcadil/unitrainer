//! Self-contained Garmin FIT 2.0 Activity binary encoder supporting developer
//! fields for greenTEG CORE thermal metrics (`core_temperature`,
//! `skin_temperature`, `heat_strain_index`).

use core_domain::{RecordedRide, RideLapSummary, TelemetrySample};
use thiserror::Error;

/// Difference between Unix epoch (1970-01-01T00:00:00Z) and Garmin FIT epoch
/// (1989-12-31T00:00:00Z), in seconds.
pub const FIT_EPOCH_OFFSET_SECONDS: i64 = 631_065_600;
/// Conversion factor from decimal degrees to FIT semicircles (`2^31 / 180.0`).
pub const DEG_TO_SEMICIRCLES: f64 = 2_147_483_648.0 / 180.0;

// FIT global message numbers.
const MESG_FILE_ID: u16 = 0;
const MESG_SESSION: u16 = 18;
const MESG_LAP: u16 = 19;
const MESG_RECORD: u16 = 20;
const MESG_EVENT: u16 = 21;
const MESG_ACTIVITY: u16 = 34;
const MESG_FIELD_DESCRIPTION: u16 = 206;
const MESG_DEVELOPER_DATA_ID: u16 = 207;

// FIT base type IDs (endian bit 0x80 set for multibyte types).
const TYPE_ENUM: u8 = 0x00;
const TYPE_UINT8: u8 = 0x02;
const TYPE_STRING: u8 = 0x07;
const TYPE_BYTE: u8 = 0x0D;
const TYPE_SINT16: u8 = 0x83;
const TYPE_UINT16: u8 = 0x84;
const TYPE_SINT32: u8 = 0x85;
const TYPE_UINT32: u8 = 0x86;
const TYPE_FLOAT32: u8 = 0x88;
const TYPE_UINT32Z: u8 = 0x8C;

// Invalid sentinel values per FIT 2.0 specification.
const INVALID_U8: u8 = 0xFF;
const INVALID_U16: u16 = 0xFFFF;
const INVALID_I16: i16 = 0x7FFF;
const INVALID_I32: i32 = 0x7FFF_FFFF;
const INVALID_U32: u32 = 0xFFFF_FFFF;
const INVALID_FLOAT32_BITS: u32 = 0xFFFF_FFFF;

// Developer field string buffer lengths.
const DEV_FIELD_NAME_LEN: usize = 24;
const DEV_FIELD_UNITS_LEN: usize = 8;

// Local message type assignments (0..=15).
const LOCAL_FILE_ID: u8 = 0;
const LOCAL_DEV_DATA_ID: u8 = 1;
const LOCAL_FIELD_DESC: u8 = 2;
const LOCAL_EVENT: u8 = 3;
const LOCAL_RECORD: u8 = 4;
const LOCAL_LAP: u8 = 5;
const LOCAL_SESSION: u8 = 6;
const LOCAL_ACTIVITY: u8 = 7;

// FIT sport/sub-sport enums (cycling / virtual_activity).
const SPORT_CYCLING: u8 = 2;
const SUB_SPORT_VIRTUAL_ACTIVITY: u8 = 58;

/// Errors raised when exporting a ride to FIT or GPX format.
#[derive(Debug, Error)]
pub enum ExportError {
    #[error("cannot export ride with zero telemetry samples")]
    EmptyRide,
    #[error("cannot export GPX without valid GPS coordinates")]
    NoGpsCoordinates,
    #[error("XML formatting error: {0}")]
    Xml(String),
}

/// Computes the standard Garmin FIT nibble-table CRC-16 checksum.
pub fn fit_crc16(bytes: &[u8]) -> u16 {
    const TABLE: [u16; 16] = [
        0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, 0xA001, 0x6C00, 0x7800,
        0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
    ];
    let mut crc = 0u16;
    for &b in bytes {
        let mut tmp = TABLE[(crc & 0x0F) as usize];
        crc = ((crc >> 4) & 0x0FFF) ^ tmp ^ TABLE[(b & 0x0F) as usize];
        tmp = TABLE[(crc & 0x0F) as usize];
        crc = ((crc >> 4) & 0x0FFF) ^ tmp ^ TABLE[((b >> 4) & 0xF) as usize];
    }
    crc
}

/// Converts Unix epoch milliseconds to FIT timestamp seconds since
/// `1989-12-31T00:00:00Z`, clamped to `0..=(u32::MAX - 1)` to avoid the invalid sentinel.
pub fn unix_ms_to_fit_timestamp(timestamp_ms: i64) -> u32 {
    let unix_secs = timestamp_ms.div_euclid(1000);
    let fit_secs = unix_secs.saturating_sub(FIT_EPOCH_OFFSET_SECONDS);
    fit_secs.clamp(0, i64::from(INVALID_U32 - 1)) as u32
}

/// Converts WGS-84 decimal degrees to Garmin FIT semicircles.
/// Non-finite inputs return `INVALID_I32` (`0x7FFF_FFFF`), and `+180.0°` wraps to
/// `-180.0°` (`i32::MIN`) so it never collides with `INVALID_I32` (`i32::MAX`).
pub fn degrees_to_semicircles(degrees: f64) -> i32 {
    if !degrees.is_finite() {
        return INVALID_I32;
    }
    let raw = (degrees * DEG_TO_SEMICIRCLES).round();
    if raw >= f64::from(INVALID_I32) {
        // +180.0 deg equals -180.0 deg on the WGS-84 sphere.
        i32::MIN
    } else if raw <= f64::from(i32::MIN) {
        i32::MIN
    } else {
        raw as i32
    }
}

/// Encodes a [`RecordedRide`] into a self-contained FIT 2.0 Activity binary.
///
/// Header CRC covers bytes `0..12`, and the trailing 2-byte CRC covers the data
/// section (`14..end-2`), matching the FIT 2.0 specification when a 14-byte
/// header carries its own header CRC.
pub fn encode_fit_activity(ride: &RecordedRide) -> Result<Vec<u8>, ExportError> {
    if ride.samples.is_empty() {
        return Err(ExportError::EmptyRide);
    }

    let mut data = Vec::with_capacity(512 + ride.samples.len() * 40);
    let start_ts = unix_ms_to_fit_timestamp(ride.summary.start_timestamp_ms);
    let end_ts = unix_ms_to_fit_timestamp(ride.summary.end_timestamp_ms);

    // 1. file_id (mesg 0): serial_number uses uint32z (0x8C) per FIT profile.
    write_def_msg(
        &mut data,
        LOCAL_FILE_ID,
        MESG_FILE_ID,
        &[
            (0, 1, TYPE_ENUM),    // type
            (1, 2, TYPE_UINT16),  // manufacturer
            (2, 2, TYPE_UINT16),  // product
            (3, 4, TYPE_UINT32Z), // serial_number
            (4, 4, TYPE_UINT32),  // time_created
        ],
        &[],
    );
    data.push(LOCAL_FILE_ID);
    data.push(4); // activity
    data.extend_from_slice(&255u16.to_le_bytes()); // development manufacturer ID
    data.extend_from_slice(&1u16.to_le_bytes()); // Cyklotrenazer product ID
    data.extend_from_slice(&1_234_567u32.to_le_bytes());
    data.extend_from_slice(&start_ts.to_le_bytes());

    // 2. developer_data_id (mesg 207) registering index 0 for CORE thermal fields.
    write_def_msg(
        &mut data,
        LOCAL_DEV_DATA_ID,
        MESG_DEVELOPER_DATA_ID,
        &[
            (1, 16, TYPE_BYTE),  // application_id (16-byte UUID)
            (2, 2, TYPE_UINT16), // manufacturer_id
            (3, 1, TYPE_UINT8),  // developer_data_index
            (4, 4, TYPE_UINT32), // application_version
        ],
        &[],
    );
    data.push(LOCAL_DEV_DATA_ID);
    data.extend_from_slice(&[
        0xC7, 0x4B, 0x10, 0x20, 0x33, 0x44, 0x4A, 0x55, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x01,
        0x01,
    ]);
    data.extend_from_slice(&255u16.to_le_bytes());
    data.push(0); // developer_data_index = 0
    data.extend_from_slice(&100u32.to_le_bytes()); // v1.0.0

    // 3. field_description (mesg 206) defining 3 float32 dev fields on `record` (20).
    write_def_msg(
        &mut data,
        LOCAL_FIELD_DESC,
        MESG_FIELD_DESCRIPTION,
        &[
            (0, 1, TYPE_UINT8),                          // developer_data_index
            (1, 1, TYPE_UINT8),                          // field_definition_number
            (2, 1, TYPE_UINT8),                          // fit_base_type_id
            (3, DEV_FIELD_NAME_LEN as u8, TYPE_STRING),  // field_name
            (8, DEV_FIELD_UNITS_LEN as u8, TYPE_STRING), // units
            (14, 2, TYPE_UINT16),                        // native_mesg_num
        ],
        &[],
    );
    write_dev_field_desc(&mut data, 0, "core_temperature", "C", MESG_RECORD);
    write_dev_field_desc(&mut data, 1, "skin_temperature", "C", MESG_RECORD);
    write_dev_field_desc(&mut data, 2, "heat_strain_index", "idx", MESG_RECORD);

    // 4. event (mesg 21): timer start.
    write_def_msg(
        &mut data,
        LOCAL_EVENT,
        MESG_EVENT,
        &[
            (253, 4, TYPE_UINT32), // timestamp
            (0, 1, TYPE_ENUM),     // event (0 = timer)
            (1, 1, TYPE_ENUM),     // event_type (0 = start, 4 = stop_all)
        ],
        &[],
    );
    write_timer_event(&mut data, start_ts, 0);

    // 5. record (mesg 20) with developer-data bit (0x20) set => definition header 0x60 | local.
    write_def_msg(
        &mut data,
        LOCAL_RECORD,
        MESG_RECORD,
        &[
            (253, 4, TYPE_UINT32), // timestamp
            (0, 4, TYPE_SINT32),   // position_lat (semicircles)
            (1, 4, TYPE_SINT32),   // position_long (semicircles)
            (3, 1, TYPE_UINT8),    // heart_rate (bpm)
            (4, 1, TYPE_UINT8),    // cadence (rpm)
            (5, 4, TYPE_UINT32),   // distance (m * 100)
            (7, 2, TYPE_UINT16),   // power (W)
            (9, 2, TYPE_SINT16),   // grade (% * 100)
            (73, 4, TYPE_UINT32),  // enhanced_speed (m/s * 1000)
            (78, 4, TYPE_UINT32),  // enhanced_altitude ((m + 500) * 5)
        ],
        &[
            (0, 4, 0), // core_temperature (float32, dev idx 0)
            (1, 4, 0), // skin_temperature (float32, dev idx 0)
            (2, 4, 0), // heat_strain_index (float32, dev idx 0)
        ],
    );
    for sample in &ride.samples {
        write_record(&mut data, sample);
    }

    // 6. event (mesg 21): timer stop_all (4).
    write_timer_event(&mut data, end_ts, 4);

    // 7. lap (mesg 19).
    let laps: Vec<RideLapSummary> = if ride.laps.is_empty() {
        vec![fallback_lap(ride)]
    } else {
        ride.laps.clone()
    };
    write_def_msg(
        &mut data,
        LOCAL_LAP,
        MESG_LAP,
        &[
            (254, 2, TYPE_UINT16), // message_index
            (253, 4, TYPE_UINT32), // timestamp
            (0, 1, TYPE_ENUM),     // event (9 = lap)
            (1, 1, TYPE_ENUM),     // event_type (1 = stop)
            (2, 4, TYPE_UINT32),   // start_time
            (7, 4, TYPE_UINT32),   // total_elapsed_time (ms, wall-clock)
            (8, 4, TYPE_UINT32),   // total_timer_time (ms, active)
            (9, 4, TYPE_UINT32),   // total_distance (cm)
            (15, 1, TYPE_UINT8),   // avg_heart_rate
            (16, 1, TYPE_UINT8),   // max_heart_rate
            (17, 1, TYPE_UINT8),   // avg_cadence
            (19, 2, TYPE_UINT16),  // avg_power
            (20, 2, TYPE_UINT16),  // max_power
            (21, 2, TYPE_UINT16),  // total_ascent (m)
            (22, 2, TYPE_UINT16),  // total_descent (m)
            (33, 2, TYPE_UINT16),  // normalized_power
            (110, 4, TYPE_UINT32), // enhanced_avg_speed (mm/s)
        ],
        &[],
    );
    for (idx, lap) in laps.iter().enumerate() {
        write_lap(&mut data, idx as u16, lap);
    }

    // 8. session (mesg 18): sport=cycling(2), sub_sport=virtual_activity(58).
    let s = &ride.summary;
    write_def_msg(
        &mut data,
        LOCAL_SESSION,
        MESG_SESSION,
        &[
            (253, 4, TYPE_UINT32), // timestamp
            (0, 1, TYPE_ENUM),     // event (8 = session)
            (1, 1, TYPE_ENUM),     // event_type (1 = stop)
            (2, 4, TYPE_UINT32),   // start_time
            (5, 1, TYPE_ENUM),     // sport
            (6, 1, TYPE_ENUM),     // sub_sport
            (7, 4, TYPE_UINT32),   // total_elapsed_time (ms)
            (8, 4, TYPE_UINT32),   // total_timer_time (ms)
            (9, 4, TYPE_UINT32),   // total_distance (cm)
            (16, 1, TYPE_UINT8),   // avg_heart_rate
            (17, 1, TYPE_UINT8),   // max_heart_rate
            (18, 1, TYPE_UINT8),   // avg_cadence
            (20, 2, TYPE_UINT16),  // avg_power
            (21, 2, TYPE_UINT16),  // max_power
            (22, 2, TYPE_UINT16),  // total_ascent (m)
            (23, 2, TYPE_UINT16),  // total_descent (m)
            (25, 2, TYPE_UINT16),  // first_lap_index
            (26, 2, TYPE_UINT16),  // num_laps
            (34, 2, TYPE_UINT16),  // normalized_power
            (35, 2, TYPE_UINT16),  // training_stress_score (x10)
            (36, 2, TYPE_UINT16),  // intensity_factor (x1000)
            (48, 4, TYPE_UINT32),  // total_work (J)
            (124, 4, TYPE_UINT32), // enhanced_avg_speed (mm/s)
            (125, 4, TYPE_UINT32), // enhanced_max_speed (mm/s)
        ],
        &[],
    );
    data.push(LOCAL_SESSION);
    data.extend_from_slice(&end_ts.to_le_bytes());
    data.push(8); // session event
    data.push(1); // stop
    data.extend_from_slice(&start_ts.to_le_bytes());
    data.push(SPORT_CYCLING);
    data.push(SUB_SPORT_VIRTUAL_ACTIVITY);
    data.extend_from_slice(&scale_u32(s.total_elapsed_seconds, 1000.0).to_le_bytes());
    data.extend_from_slice(&scale_u32(s.total_timer_seconds, 1000.0).to_le_bytes());
    data.extend_from_slice(&scale_u32(s.total_distance_meters, 100.0).to_le_bytes());
    data.push(s.avg_heart_rate_bpm.unwrap_or(INVALID_U8));
    data.push(s.max_heart_rate_bpm.unwrap_or(INVALID_U8));
    data.push(opt_cadence_u8(s.avg_cadence_rpm));
    data.extend_from_slice(&round_u16(s.avg_power_watts).to_le_bytes());
    data.extend_from_slice(&round_u16(s.max_power_watts).to_le_bytes());
    data.extend_from_slice(&round_u16(s.total_ascent_meters).to_le_bytes());
    data.extend_from_slice(&round_u16(s.total_descent_meters).to_le_bytes());
    data.extend_from_slice(&0u16.to_le_bytes()); // first_lap_index
    data.extend_from_slice(&(laps.len() as u16).to_le_bytes());
    data.extend_from_slice(
        &s.normalized_power_watts
            .map(round_u16)
            .unwrap_or(INVALID_U16)
            .to_le_bytes(),
    );
    data.extend_from_slice(
        &s.tss
            .map(|v| scale_u16(v, 10.0))
            .unwrap_or(INVALID_U16)
            .to_le_bytes(),
    );
    data.extend_from_slice(
        &s.intensity_factor
            .map(|v| scale_u16(v, 1000.0))
            .unwrap_or(INVALID_U16)
            .to_le_bytes(),
    );
    data.extend_from_slice(&scale_u32(s.total_work_joules, 1.0).to_le_bytes());
    data.extend_from_slice(&scale_u32(s.avg_speed_mps, 1000.0).to_le_bytes());
    data.extend_from_slice(&scale_u32(s.max_speed_mps, 1000.0).to_le_bytes());

    // 9. activity (mesg 34).
    write_def_msg(
        &mut data,
        LOCAL_ACTIVITY,
        MESG_ACTIVITY,
        &[
            (253, 4, TYPE_UINT32), // timestamp
            (0, 4, TYPE_UINT32),   // total_timer_time (ms)
            (1, 2, TYPE_UINT16),   // num_sessions
            (2, 1, TYPE_ENUM),     // type (0 = manual)
            (3, 1, TYPE_ENUM),     // event (26 = activity)
            (4, 1, TYPE_ENUM),     // event_type (1 = stop)
            (5, 4, TYPE_UINT32),   // local_timestamp
        ],
        &[],
    );
    data.push(LOCAL_ACTIVITY);
    data.extend_from_slice(&end_ts.to_le_bytes());
    data.extend_from_slice(&scale_u32(s.total_timer_seconds, 1000.0).to_le_bytes());
    data.extend_from_slice(&1u16.to_le_bytes());
    data.push(0); // manual
    data.push(26); // activity
    data.push(1); // stop
    data.extend_from_slice(&end_ts.to_le_bytes());

    // Build 14-byte FIT 2.0 header + data + trailing 2-byte CRC.
    let mut file = Vec::with_capacity(14 + data.len() + 2);
    file.push(14); // header_size
    file.push(0x20); // protocol_version 2.0
    file.extend_from_slice(&2141u16.to_le_bytes()); // profile_version 21.41
    file.extend_from_slice(&(data.len() as u32).to_le_bytes()); // data_size
    file.extend_from_slice(b".FIT");
    let header_crc = fit_crc16(&file);
    file.extend_from_slice(&header_crc.to_le_bytes());

    let data_crc = fit_crc16(&data);
    file.extend_from_slice(&data);
    file.extend_from_slice(&data_crc.to_le_bytes());
    Ok(file)
}

fn write_def_msg(
    buf: &mut Vec<u8>,
    local_num: u8,
    global_num: u16,
    fields: &[(u8, u8, u8)],
    dev_fields: &[(u8, u8, u8)],
) {
    let header = if dev_fields.is_empty() {
        0x40 | (local_num & 0x0F)
    } else {
        0x60 | (local_num & 0x0F)
    };
    buf.push(header);
    buf.push(0x00); // reserved
    buf.push(0x00); // little-endian architecture
    buf.extend_from_slice(&global_num.to_le_bytes());
    buf.push(fields.len() as u8);
    for &(field_num, size, base_type) in fields {
        buf.push(field_num);
        buf.push(size);
        buf.push(base_type);
    }
    if !dev_fields.is_empty() {
        buf.push(dev_fields.len() as u8);
        for &(field_def_num, size, dev_data_idx) in dev_fields {
            buf.push(field_def_num);
            buf.push(size);
            buf.push(dev_data_idx);
        }
    }
}

fn write_dev_field_desc(
    buf: &mut Vec<u8>,
    field_def_num: u8,
    name: &str,
    units: &str,
    native_mesg_num: u16,
) {
    buf.push(LOCAL_FIELD_DESC);
    buf.push(0); // developer_data_index
    buf.push(field_def_num);
    buf.push(TYPE_FLOAT32);
    write_fixed_cstr(buf, name, DEV_FIELD_NAME_LEN);
    write_fixed_cstr(buf, units, DEV_FIELD_UNITS_LEN);
    buf.extend_from_slice(&native_mesg_num.to_le_bytes());
}

fn write_fixed_cstr(buf: &mut Vec<u8>, text: &str, len: usize) {
    let bytes = text.as_bytes();
    let copy_len = bytes.len().min(len.saturating_sub(1));
    buf.extend_from_slice(&bytes[..copy_len]);
    buf.resize(buf.len() + (len - copy_len), 0);
}

fn write_timer_event(buf: &mut Vec<u8>, ts: u32, event_type: u8) {
    buf.push(LOCAL_EVENT);
    buf.extend_from_slice(&ts.to_le_bytes());
    buf.push(0); // timer
    buf.push(event_type);
}

fn write_record(buf: &mut Vec<u8>, sample: &TelemetrySample) {
    let ts = unix_ms_to_fit_timestamp(sample.timestamp_ms);
    let lat = sample
        .latitude_deg
        .map(degrees_to_semicircles)
        .unwrap_or(INVALID_I32);
    let lon = sample
        .longitude_deg
        .map(degrees_to_semicircles)
        .unwrap_or(INVALID_I32);
    let hr = sample.heart_rate_bpm.unwrap_or(INVALID_U8);
    let cad = opt_cadence_u8(sample.cadence_rpm);
    let dist = scale_u32(sample.distance_meters, 100.0);
    let power = round_u16(sample.power_watts);
    let grade = if sample.smoothed_grade_percent.is_finite() {
        (sample.smoothed_grade_percent * 100.0)
            .round()
            .clamp(-32768.0, 32766.0) as i16
    } else {
        INVALID_I16
    };
    let speed = scale_u32(sample.speed_mps, 1000.0);
    let enh_alt = if sample.elevation_meters.is_finite() {
        ((sample.elevation_meters + 500.0) * 5.0)
            .round()
            .clamp(0.0, f64::from(INVALID_U32 - 1)) as u32
    } else {
        INVALID_U32
    };

    buf.push(LOCAL_RECORD);
    buf.extend_from_slice(&ts.to_le_bytes());
    buf.extend_from_slice(&lat.to_le_bytes());
    buf.extend_from_slice(&lon.to_le_bytes());
    buf.push(hr);
    buf.push(cad);
    buf.extend_from_slice(&dist.to_le_bytes());
    buf.extend_from_slice(&power.to_le_bytes());
    buf.extend_from_slice(&grade.to_le_bytes());
    buf.extend_from_slice(&speed.to_le_bytes());
    buf.extend_from_slice(&enh_alt.to_le_bytes());

    write_opt_f32(buf, sample.core_temp_celsius);
    write_opt_f32(buf, sample.skin_temp_celsius);
    write_opt_f32(buf, sample.heat_strain_index);
}

fn write_lap(buf: &mut Vec<u8>, message_index: u16, lap: &RideLapSummary) {
    let start_ts = unix_ms_to_fit_timestamp(lap.start_timestamp_ms);
    let end_ts = unix_ms_to_fit_timestamp(lap.end_timestamp_ms);
    buf.push(LOCAL_LAP);
    buf.extend_from_slice(&message_index.to_le_bytes());
    buf.extend_from_slice(&end_ts.to_le_bytes());
    buf.push(9); // lap event
    buf.push(1); // stop
    buf.extend_from_slice(&start_ts.to_le_bytes());
    buf.extend_from_slice(&scale_u32(lap.elapsed_seconds, 1000.0).to_le_bytes());
    buf.extend_from_slice(&scale_u32(lap.duration_seconds, 1000.0).to_le_bytes());
    buf.extend_from_slice(&scale_u32(lap.distance_meters, 100.0).to_le_bytes());
    buf.push(lap.avg_heart_rate_bpm.unwrap_or(INVALID_U8));
    buf.push(lap.max_heart_rate_bpm.unwrap_or(INVALID_U8));
    buf.push(opt_cadence_u8(lap.avg_cadence_rpm));
    buf.extend_from_slice(&round_u16(lap.avg_power_watts).to_le_bytes());
    buf.extend_from_slice(&round_u16(lap.max_power_watts).to_le_bytes());
    buf.extend_from_slice(&round_u16(lap.total_ascent_meters).to_le_bytes());
    buf.extend_from_slice(&round_u16(lap.total_descent_meters).to_le_bytes());
    buf.extend_from_slice(
        &lap.normalized_power_watts
            .map(round_u16)
            .unwrap_or(INVALID_U16)
            .to_le_bytes(),
    );
    buf.extend_from_slice(&scale_u32(lap.avg_speed_mps, 1000.0).to_le_bytes());
}

fn fallback_lap(ride: &RecordedRide) -> RideLapSummary {
    let s = &ride.summary;
    RideLapSummary {
        lap_index: 0,
        start_timestamp_ms: s.start_timestamp_ms,
        end_timestamp_ms: s.end_timestamp_ms,
        elapsed_seconds: s.total_elapsed_seconds,
        duration_seconds: s.total_timer_seconds,
        distance_meters: s.total_distance_meters,
        avg_power_watts: s.avg_power_watts,
        max_power_watts: s.max_power_watts,
        normalized_power_watts: s.normalized_power_watts,
        avg_speed_mps: s.avg_speed_mps,
        avg_heart_rate_bpm: s.avg_heart_rate_bpm,
        max_heart_rate_bpm: s.max_heart_rate_bpm,
        avg_cadence_rpm: s.avg_cadence_rpm,
        total_ascent_meters: s.total_ascent_meters,
        total_descent_meters: s.total_descent_meters,
        label: Some(ride.name.clone()),
    }
}

/// FIT 2.0 `float32` invalid sentinel is `0xFFFF_FFFF` (not IEEE quiet NaN `0x7FC0_0000`).
fn write_opt_f32(buf: &mut Vec<u8>, value: Option<f64>) {
    match value {
        Some(v) if v.is_finite() => buf.extend_from_slice(&(v as f32).to_le_bytes()),
        _ => buf.extend_from_slice(&INVALID_FLOAT32_BITS.to_le_bytes()),
    }
}

fn opt_cadence_u8(value: Option<f64>) -> u8 {
    match value {
        Some(c) if c.is_finite() => c.round().clamp(0.0, 254.0) as u8,
        _ => INVALID_U8,
    }
}

fn round_u16(val: f64) -> u16 {
    if !val.is_finite() || val < 0.0 {
        INVALID_U16
    } else {
        val.round().clamp(0.0, f64::from(INVALID_U16 - 1)) as u16
    }
}

fn scale_u16(val: f64, scale: f64) -> u16 {
    round_u16(val * scale)
}

fn scale_u32(val: f64, scale: f64) -> u32 {
    if !val.is_finite() || val < 0.0 {
        INVALID_U32
    } else {
        (val * scale).round().clamp(0.0, f64::from(INVALID_U32 - 1)) as u32
    }
}
