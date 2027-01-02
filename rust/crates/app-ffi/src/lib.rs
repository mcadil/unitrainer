//! Minimal audited C-ABI boundary (`unitrainer_ffi`) exposing [`SessionEngine`]
//! over JSON commands and raw binary FIT/GPX exports.
//!
//! Safety contract:
//! - **Single-threaded / external synchronization**: `UniTrainerEngineHandle` is NOT
//!   internally locked. Callers MUST serialize concurrent access per handle with
//!   an external mutex or isolate each handle to a single thread/isolate.
//! - Every `extern "C"` function catches Rust panics with `std::panic::catch_unwind`.
//! - All input pointers are validated for nullness and valid UTF-8 before dereferencing.
//! - Strings returned by `unitrainer_*` MUST be freed with [`unitrainer_free_string`].
//! - Byte buffers returned by [`unitrainer_export_fit`] MUST be freed with [`unitrainer_free_bytes`].

use app_runtime::{validate_tick_input, SessionEngine, TickInput};
use core_domain::RiderProfile;
use physics_shaper::{FanMode, ShaperPreset, VirtualPartner, MAX_PHYSICS_DT_SECONDS};
use protocol_drivers::{DiscoveredTrainer, QuirkOverrides};
use route_engine::SmoothingConfig;
use serde::{Deserialize, Serialize};
use sim_harness::{VirtualSensorPack, VirtualTrainer};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;
use workout_engine::{builtin_workouts, Workout};

/// Opaque handle owning a session runtime plus embedded virtual simulation devices.
pub struct UniTrainerEngineHandle {
    engine: SessionEngine,
    virtual_trainer: VirtualTrainer,
    virtual_sensors: VirtualSensorPack,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
enum FfiCommand {
    GetStatus,
    ListWorkouts,
    SetRiderProfile {
        profile: RiderProfile,
    },
    LoadGpxRoute {
        name: String,
        gpx_xml: String,
        preset: String,
    },
    LoadWorkout {
        name: String,
    },
    LoadCustomWorkout {
        workout: Workout,
    },
    AddWattagePacer {
        name: String,
        power_watts: f64,
    },
    SetPaused {
        paused: bool,
    },
    SetDifficulty {
        uphill: f64,
        downhill: f64,
    },
    SetShaperPreset {
        preset: String,
    },
    SetFanMode {
        mode: String,
    },
    ShiftUp,
    ShiftDown,
    MarkLap {
        label: Option<String>,
    },
    ClearPartners,
    ResetSession,
    EstimateWorkout {
        workout: Workout,
    },
    TriggerRampFailure,
    Tick {
        input: TickInput,
    },
    StepSimulated {
        rider_power_watts: f64,
        dt_seconds: f64,
    },
    GetSummary,
    GetDebugInfo,
    ListQuirkProfiles,
    ConnectTrainer {
        discovered: DiscoveredTrainer,
        overrides: Option<QuirkOverrides>,
    },
    SetTrainerOverrides {
        overrides: QuirkOverrides,
    },
    IngestBleNotification {
        characteristic_uuid: String,
        bytes: Vec<u8>,
        now_ms: i64,
        #[serde(default)]
        from_trainer: bool,
    },
    StepLiveHardware {
        dt_seconds: f64,
        now_ms: i64,
    },
    PollOutboundGattWrites {
        now_ms: i64,
    },
    ReportGattWriteResult {
        characteristic_uuid: String,
        ok: bool,
        error: Option<String>,
        #[serde(default)]
        write_id: Option<u64>,
    },
    SetPowerMatchEnabled {
        enabled: bool,
    },
}

#[derive(Debug, Serialize)]
struct FfiResponse<T: Serialize> {
    ok: bool,
    data: Option<T>,
    error: Option<String>,
}

fn ok_json<T: Serialize>(data: T) -> String {
    serde_json::to_string(&FfiResponse {
        ok: true,
        data: Some(data),
        error: None,
    })
    .unwrap_or_else(|e| err_json(format!("serialization failure: {e}")))
}

fn err_json(msg: impl Into<String>) -> String {
    let escaped = msg.into();
    serde_json::to_string(&FfiResponse::<()> {
        ok: false,
        data: None,
        error: Some(escaped),
    })
    .unwrap_or_else(|_| "{\"ok\":false,\"data\":null,\"error\":\"serialization failure\"}".into())
}

fn into_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| {
            CString::new("{\"ok\":false,\"data\":null,\"error\":\"nul byte in response\"}")
                .expect("static literal")
        })
        .into_raw()
}

fn parse_smoothing_preset(preset: &str) -> Result<SmoothingConfig, String> {
    match preset.to_ascii_lowercase().as_str() {
        "silk" => Ok(SmoothingConfig::silk()),
        "natural" => Ok(SmoothingConfig::natural()),
        "crisp" => Ok(SmoothingConfig::crisp()),
        other => Err(format!(
            "unknown smoothing preset '{other}': expected silk, natural, or crisp"
        )),
    }
}

fn parse_shaper_preset(preset: &str) -> Result<ShaperPreset, String> {
    match preset.to_ascii_lowercase().as_str() {
        "silk" => Ok(ShaperPreset::Silk),
        "natural" => Ok(ShaperPreset::Natural),
        "crisp" => Ok(ShaperPreset::Crisp),
        other => Err(format!(
            "unknown shaper preset '{other}': expected silk, natural, or crisp"
        )),
    }
}

fn parse_fan_mode(mode: &str) -> Result<FanMode, String> {
    match mode.to_ascii_lowercase().as_str() {
        "cooling" => Ok(FanMode::Cooling),
        "heat_acclimation" => Ok(FanMode::HeatAcclimation),
        other => Err(format!(
            "unknown fan mode '{other}': expected cooling or heat_acclimation"
        )),
    }
}

fn dispatch_command(handle: &mut UniTrainerEngineHandle, raw_json: &str) -> String {
    let cmd: FfiCommand = match serde_json::from_str(raw_json) {
        Ok(c) => c,
        Err(err) => return err_json(format!("invalid command JSON: {err}")),
    };

    match cmd {
        FfiCommand::GetStatus => ok_json(serde_json::json!({
            "session_name": handle.engine.session_name,
            "elapsed_seconds": handle.engine.elapsed_seconds,
            "paused": handle.engine.paused,
            "distance_meters": handle.engine.physics.distance_meters,
            "speed_mps": handle.engine.physics.speed_mps,
            "sample_count": handle.engine.samples.len(),
            "lap_count": handle.engine.lap_count(),
            "current_gear": handle.engine.virtual_shifting.current_gear(),
            "ftp_watts": handle.engine.rider_profile.ftp_watts,
            "has_route": handle.engine.route.is_some(),
            "has_workout": handle.engine.workout_player.is_some(),
        })),
        FfiCommand::ListWorkouts => {
            let list: Vec<serde_json::Value> =
                builtin_workouts(handle.engine.rider_profile.ftp_watts)
                    .into_iter()
                    .map(|w| {
                        let est = w.estimate(handle.engine.rider_profile.ftp_watts);
                        serde_json::json!({
                            "name": w.name,
                            "description": w.description,
                            "protocol": w.protocol,
                            "duration_seconds": est.total_duration_seconds,
                            "estimated_tss": est.estimated_tss,
                            "estimated_if": est.estimated_if,
                            "estimated_work_kj": est.estimated_work_kj,
                        })
                    })
                    .collect();
            ok_json(list)
        }
        FfiCommand::SetRiderProfile { profile } => match profile.validate() {
            Ok(()) => {
                handle.engine.rider_profile = profile;
                ok_json(serde_json::json!({ "updated": true }))
            }
            Err(err) => err_json(err.to_string()),
        },
        FfiCommand::LoadGpxRoute {
            name,
            gpx_xml,
            preset,
        } => {
            let cfg = match parse_smoothing_preset(&preset) {
                Ok(c) => c,
                Err(err) => return err_json(err),
            };
            match handle.engine.load_gpx_route(&name, &gpx_xml, &cfg) {
                Ok(route) => {
                    const MAX_PREVIEW_POINTS: usize = 300;
                    let total = route.points.len();
                    let preview_points: Vec<_> = if total <= MAX_PREVIEW_POINTS {
                        route.points.clone()
                    } else {
                        let stride = (total - 1) as f64 / (MAX_PREVIEW_POINTS - 1) as f64;
                        (0..MAX_PREVIEW_POINTS)
                            .map(|i| route.points[(i as f64 * stride).round() as usize].clone())
                            .collect()
                    };
                    ok_json(serde_json::json!({
                        "name": route.name,
                        "total_distance_meters": route.total_distance_meters,
                        "total_ascent_meters": route.total_ascent_meters,
                        "total_descent_meters": route.total_descent_meters,
                        "min_elevation_meters": route.min_elevation_meters,
                        "max_elevation_meters": route.max_elevation_meters,
                        "climbs": route.climbs,
                        "point_count": total,
                        "points": preview_points,
                    }))
                }
                Err(err) => err_json(err.to_string()),
            }
        }
        FfiCommand::LoadWorkout { name } => {
            let maybe = builtin_workouts(handle.engine.rider_profile.ftp_watts)
                .into_iter()
                .find(|w| w.name == name);
            match maybe {
                Some(workout) => match handle.engine.load_workout(workout) {
                    Ok(()) => ok_json(serde_json::json!({ "loaded": name })),
                    Err(err) => err_json(err.to_string()),
                },
                None => err_json(format!("unknown built-in workout: {name}")),
            }
        }
        FfiCommand::LoadCustomWorkout { workout } => {
            let name = workout.name.clone();
            match handle.engine.load_workout(workout) {
                Ok(()) => ok_json(serde_json::json!({ "loaded": name })),
                Err(err) => err_json(err.to_string()),
            }
        }
        FfiCommand::AddWattagePacer { name, power_watts } => {
            if !power_watts.is_finite() || power_watts < 0.0 {
                return err_json(format!(
                    "power_watts must be finite and non-negative, got {power_watts}"
                ));
            }
            let profile = handle.engine.rider_profile.clone();
            handle.engine.add_partner(VirtualPartner::wattage_pacer(
                name.clone(),
                power_watts,
                profile,
            ));
            ok_json(serde_json::json!({ "added": name }))
        }
        FfiCommand::SetPaused { paused } => {
            handle.engine.paused = paused;
            ok_json(serde_json::json!({ "paused": paused }))
        }
        FfiCommand::SetDifficulty { uphill, downhill } => {
            if !uphill.is_finite() || !downhill.is_finite() {
                return err_json("difficulty values must be finite");
            }
            handle.engine.grade_shaper.set_difficulty(uphill, downhill);
            ok_json(serde_json::json!({
                "uphill": handle.engine.grade_shaper.uphill_difficulty,
                "downhill": handle.engine.grade_shaper.downhill_difficulty,
            }))
        }
        FfiCommand::SetShaperPreset { preset } => {
            let parsed = match parse_shaper_preset(&preset) {
                Ok(p) => p,
                Err(err) => return err_json(err),
            };
            handle.engine.set_shaper_preset(parsed);
            ok_json(serde_json::json!({ "preset": preset.to_ascii_lowercase() }))
        }
        FfiCommand::SetFanMode { mode } => {
            let parsed = match parse_fan_mode(&mode) {
                Ok(m) => m,
                Err(err) => return err_json(err),
            };
            handle.engine.set_fan_mode(parsed);
            ok_json(serde_json::json!({ "mode": parsed }))
        }
        FfiCommand::ShiftUp => {
            let gear = handle.engine.virtual_shifting.shift_up();
            ok_json(serde_json::json!({
                "gear": gear,
                "ratio": handle.engine.virtual_shifting.gear_ratio(),
            }))
        }
        FfiCommand::ShiftDown => {
            let gear = handle.engine.virtual_shifting.shift_down();
            ok_json(serde_json::json!({
                "gear": gear,
                "ratio": handle.engine.virtual_shifting.gear_ratio(),
            }))
        }
        FfiCommand::MarkLap { label } => {
            handle.engine.mark_lap(label);
            ok_json(serde_json::json!({ "lap_count": handle.engine.lap_count() }))
        }
        FfiCommand::ClearPartners => {
            handle.engine.partners.clear();
            ok_json(serde_json::json!({ "cleared": true }))
        }
        FfiCommand::ResetSession => {
            // Preserve user-configured rider profile, route, shaper settings, fan mode,
            // PowerMatch preference, and negotiated trainer profile/overrides.
            let profile = handle.engine.rider_profile.clone();
            let route = handle.engine.route.clone();
            let shaper = handle.engine.grade_shaper.clone();
            let fan_mode = handle.engine.fan_controller.mode;
            let registry = handle.engine.quirk_registry.clone();
            let overrides = handle.engine.trainer_overrides.clone();
            let discovered = handle.engine.trainer_connector.discovered.clone();
            let power_match_enabled = handle.engine.is_power_match_enabled();
            let mut next = SessionEngine::new(profile);
            next.quirk_registry = registry;
            next.connect_trainer(&discovered, Some(overrides));
            next.set_power_match_enabled(power_match_enabled);
            if let Some(r) = route {
                next.load_route(r);
            }
            next.grade_shaper = shaper;
            next.grade_shaper.reset(0.0);
            next.fan_controller.mode = fan_mode;
            handle.engine = next;
            handle.virtual_trainer = VirtualTrainer::default();
            handle.virtual_sensors = VirtualSensorPack::default();
            ok_json(serde_json::json!({ "reset": true }))
        }
        FfiCommand::EstimateWorkout { workout } => match workout.validate() {
            Ok(()) => ok_json(workout.estimate(handle.engine.rider_profile.ftp_watts)),
            Err(err) => err_json(err.to_string()),
        },
        FfiCommand::TriggerRampFailure => {
            handle.engine.trigger_ramp_failure();
            ok_json(serde_json::json!({ "triggered": true }))
        }
        FfiCommand::Tick { input } => match validate_tick_input(&input) {
            Ok(()) => ok_json(handle.engine.tick(input)),
            Err(err) => err_json(err.to_string()),
        },
        FfiCommand::StepSimulated {
            rider_power_watts,
            dt_seconds,
        } => {
            if !rider_power_watts.is_finite() || rider_power_watts < 0.0 {
                return err_json(format!(
                    "rider_power_watts must be finite and non-negative, got {rider_power_watts}"
                ));
            }
            if !dt_seconds.is_finite() || dt_seconds < 0.0 || dt_seconds > MAX_PHYSICS_DT_SECONDS {
                return err_json(format!(
                    "dt_seconds must be within 0..={MAX_PHYSICS_DT_SECONDS}, got {dt_seconds}"
                ));
            }
            let out = handle.engine.step_simulated(
                &mut handle.virtual_trainer,
                &mut handle.virtual_sensors,
                rider_power_watts,
                dt_seconds,
            );
            ok_json(out)
        }
        FfiCommand::GetSummary => match handle.engine.build_recorded_ride() {
            Ok(ride) => ok_json(ride.summary),
            Err(err) => err_json(err.to_string()),
        },
        FfiCommand::GetDebugInfo => ok_json(handle.engine.debug_snapshot()),
        FfiCommand::ListQuirkProfiles => ok_json(handle.engine.quirk_registry.profiles()),
        FfiCommand::ConnectTrainer {
            discovered,
            overrides,
        } => ok_json(handle.engine.connect_trainer(&discovered, overrides)),
        FfiCommand::SetTrainerOverrides { overrides } => {
            ok_json(handle.engine.update_trainer_overrides(overrides))
        }
        FfiCommand::IngestBleNotification {
            characteristic_uuid,
            bytes,
            now_ms,
            from_trainer,
        } => match handle.engine.ingest_ble_notification_with_source(
            &characteristic_uuid,
            &bytes,
            now_ms,
            from_trainer,
        ) {
            Ok(summary) => ok_json(summary),
            Err(err) => err_json(err.to_string()),
        },
        FfiCommand::StepLiveHardware { dt_seconds, now_ms } => {
            if !dt_seconds.is_finite() || dt_seconds < 0.0 || dt_seconds > MAX_PHYSICS_DT_SECONDS {
                return err_json(format!(
                    "dt_seconds must be within 0..={MAX_PHYSICS_DT_SECONDS}, got {dt_seconds}"
                ));
            }
            ok_json(handle.engine.step_live_hardware(dt_seconds, now_ms))
        }
        FfiCommand::PollOutboundGattWrites { now_ms } => {
            ok_json(handle.engine.poll_outbound_gatt_writes(now_ms))
        }
        FfiCommand::ReportGattWriteResult {
            characteristic_uuid,
            ok,
            error,
            write_id,
        } => {
            handle.engine.report_gatt_write_result_for_write(
                &characteristic_uuid,
                ok,
                error,
                write_id,
            );
            ok_json(serde_json::json!({ "recorded": true }))
        }
        FfiCommand::SetPowerMatchEnabled { enabled } => {
            handle.engine.set_power_match_enabled(enabled);
            ok_json(serde_json::json!({ "power_match_enabled": enabled }))
        }
    }
}

/// Returns the crate version string (free with [`unitrainer_free_string`]).
#[no_mangle]
pub extern "C" fn unitrainer_version() -> *mut c_char {
    catch_unwind(|| into_c_string(env!("CARGO_PKG_VERSION").to_string())).unwrap_or(ptr::null_mut())
}

/// Allocates and returns a new opaque [`UniTrainerEngineHandle`].
#[no_mangle]
pub extern "C" fn unitrainer_engine_create() -> *mut UniTrainerEngineHandle {
    catch_unwind(|| {
        let handle = UniTrainerEngineHandle {
            engine: SessionEngine::new(RiderProfile::default()),
            virtual_trainer: VirtualTrainer::default(),
            virtual_sensors: VirtualSensorPack::default(),
        };
        Box::into_raw(Box::new(handle))
    })
    .unwrap_or(ptr::null_mut())
}

/// Destroys a handle previously returned by [`unitrainer_engine_create`]. Safe on null.
///
/// # Safety
/// `handle` must be null or a valid pointer created by `unitrainer_engine_create` that
/// has not yet been freed, with no concurrent calls using it.
#[no_mangle]
pub unsafe extern "C" fn unitrainer_engine_destroy(handle: *mut UniTrainerEngineHandle) {
    if handle.is_null() {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        drop(unsafe { Box::from_raw(handle) });
    }));
}

/// Executes a JSON command against the engine handle and returns a newly allocated
/// JSON response C string (free with [`unitrainer_free_string`]).
///
/// # Safety
/// `handle` must be a valid live pointer from `unitrainer_engine_create` with exclusive
/// (single-threaded / externally locked) access, and `command_json` must be a valid
/// NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn unitrainer_execute_json(
    handle: *mut UniTrainerEngineHandle,
    command_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if handle.is_null() {
            return into_c_string(err_json("null engine handle"));
        }
        if command_json.is_null() {
            return into_c_string(err_json("null command JSON pointer"));
        }
        let cstr = unsafe { CStr::from_ptr(command_json) };
        let raw_json = match cstr.to_str() {
            Ok(s) => s,
            Err(err) => return into_c_string(err_json(format!("invalid UTF-8 command: {err}"))),
        };
        let engine_handle = unsafe { &mut *handle };
        into_c_string(dispatch_command(engine_handle, raw_json))
    }))
    .unwrap_or_else(|_| into_c_string(err_json("panic trapped in unitrainer_execute_json")))
}

/// Exports the current recorded ride as raw FIT 2.0 binary bytes.
/// Returns null and writes `0` to `*out_len` on error or empty recording.
/// Free non-null results with [`unitrainer_free_bytes`].
///
/// # Safety
/// `handle` must be null or a valid live pointer from `unitrainer_engine_create` with
/// synchronized access, and `out_len` must be null or a valid writable pointer to `usize`.
#[no_mangle]
pub unsafe extern "C" fn unitrainer_export_fit(
    handle: *const UniTrainerEngineHandle,
    out_len: *mut usize,
) -> *mut u8 {
    catch_unwind(AssertUnwindSafe(|| {
        if !out_len.is_null() {
            unsafe { *out_len = 0 };
        }
        if handle.is_null() || out_len.is_null() {
            return ptr::null_mut();
        }
        let engine_handle = unsafe { &*handle };
        match engine_handle.engine.export_fit() {
            Ok(bytes) if !bytes.is_empty() => {
                let mut boxed = bytes.into_boxed_slice();
                let len = boxed.len();
                let ptr = boxed.as_mut_ptr();
                std::mem::forget(boxed);
                unsafe { *out_len = len };
                ptr
            }
            _ => ptr::null_mut(),
        }
    }))
    .unwrap_or(ptr::null_mut())
}

/// Exports the current recorded ride as a GPX 1.1 XML C string.
/// Returns null if empty, GPS-less, or on error. Free non-null results with [`unitrainer_free_string`].
///
/// # Safety
/// `handle` must be null or a valid live pointer from `unitrainer_engine_create` with
/// synchronized access.
#[no_mangle]
pub unsafe extern "C" fn unitrainer_export_gpx(
    handle: *const UniTrainerEngineHandle,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if handle.is_null() {
            return ptr::null_mut();
        }
        let engine_handle = unsafe { &*handle };
        match engine_handle.engine.export_gpx() {
            Ok(xml) if !xml.is_empty() => into_c_string(xml),
            _ => ptr::null_mut(),
        }
    }))
    .unwrap_or(ptr::null_mut())
}

/// Frees a C string previously allocated by `unitrainer_ffi`. Safe on null.
///
/// # Safety
/// `ptr` must be null or a pointer previously returned by this library and not yet freed.
#[no_mangle]
pub unsafe extern "C" fn unitrainer_free_string(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        drop(unsafe { CString::from_raw(ptr) });
    }));
}

/// Frees a byte buffer previously returned by [`unitrainer_export_fit`]. Safe on null.
///
/// # Safety
/// `ptr` and `len` must exactly match a buffer returned by `unitrainer_export_fit`
/// that has not yet been freed.
#[no_mangle]
pub unsafe extern "C" fn unitrainer_free_bytes(ptr: *mut u8, len: usize) {
    if ptr.is_null() || len == 0 {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let slice_ptr = ptr::slice_from_raw_parts_mut(ptr, len);
        drop(unsafe { Box::from_raw(slice_ptr) });
    }));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ffi_lifecycle_validation_reset_preservation_and_exports() {
        let ver_ptr = unitrainer_version();
        assert!(!ver_ptr.is_null());
        unsafe {
            assert_eq!(CStr::from_ptr(ver_ptr).to_str().unwrap(), "0.1.0");
            unitrainer_free_string(ver_ptr);
            unitrainer_free_string(ptr::null_mut());
            unitrainer_free_bytes(ptr::null_mut(), 0);
            unitrainer_engine_destroy(ptr::null_mut());
        }

        let null_resp = unsafe { unitrainer_execute_json(ptr::null_mut(), ptr::null()) };
        unsafe {
            let text = CStr::from_ptr(null_resp).to_str().unwrap();
            assert!(text.contains("\"ok\":false"));
            unitrainer_free_string(null_resp);
        }

        let handle = unitrainer_engine_create();
        assert!(!handle.is_null());

        let run = |json: &str| -> String {
            let c_in = CString::new(json).unwrap();
            let c_out = unsafe { unitrainer_execute_json(handle, c_in.as_ptr()) };
            assert!(!c_out.is_null());
            let s = unsafe { CStr::from_ptr(c_out).to_str().unwrap().to_owned() };
            unsafe { unitrainer_free_string(c_out) };
            s
        };

        // Unknown enums and invalid dt must return structured JSON errors.
        assert!(run(r#"{"cmd":"set_shaper_preset","preset":"ultra"}"#).contains("\"ok\":false"));
        assert!(run(r#"{"cmd":"set_fan_mode","mode":"turbo"}"#).contains("\"ok\":false"));
        assert!(
            run(r#"{"cmd":"step_simulated","rider_power_watts":200.0,"dt_seconds":999.0}"#)
                .contains("\"ok\":false")
        );

        // Configure preset, difficulty, fan mode; verify ResetSession preserves them.
        assert!(run(r#"{"cmd":"set_shaper_preset","preset":"silk"}"#).contains("\"ok\":true"));
        assert!(
            run(r#"{"cmd":"set_difficulty","uphill":0.7,"downhill":0.3}"#).contains("\"ok\":true")
        );
        assert!(run(r#"{"cmd":"set_fan_mode","mode":"heat_acclimation"}"#).contains("\"ok\":true"));
        assert!(run(r#"{"cmd":"reset_session"}"#).contains("\"ok\":true"));
        unsafe {
            let eng = &(*handle).engine;
            assert!((eng.grade_shaper.max_rate_pct_per_s - 0.5).abs() < 1e-9);
            assert!((eng.grade_shaper.uphill_difficulty - 0.7).abs() < 1e-9);
            assert_eq!(eng.fan_controller.mode, FanMode::HeatAcclimation);
        }

        // Load a GPX route so GPX export has real coordinates (no Null Island!).
        let gpx_load = run(
            r#"{"cmd":"load_gpx_route","name":"FFI Hill","preset":"natural","gpx_xml":"<gpx version='1.1'><trk><trkseg><trkpt lat='50.0' lon='14.4'><ele>200</ele></trkpt><trkpt lat='50.01' lon='14.4'><ele>250</ele></trkpt></trkseg></trk></gpx>"}"#,
        );
        assert!(gpx_load.contains("\"ok\":true"));
        assert!(gpx_load.contains("\"points\""));

        assert!(run(r#"{"cmd":"shift_up"}"#).contains("\"gear\":13"));
        for _ in 0..5 {
            assert!(
                run(r#"{"cmd":"step_simulated","rider_power_watts":240.0,"dt_seconds":1.0}"#)
                    .contains("\"ok\":true")
            );
        }

        // Null out_len returns null safely.
        assert!(unsafe { unitrainer_export_fit(handle, ptr::null_mut()) }.is_null());

        let mut fit_len = 0usize;
        let fit_ptr = unsafe { unitrainer_export_fit(handle, &mut fit_len) };
        assert!(!fit_ptr.is_null());
        assert!(fit_len > 100);
        unsafe {
            let slice = std::slice::from_raw_parts(fit_ptr, fit_len);
            assert_eq!(&slice[8..12], b".FIT");
            unitrainer_free_bytes(fit_ptr, fit_len);
        }

        let gpx_ptr = unsafe { unitrainer_export_gpx(handle) };
        assert!(!gpx_ptr.is_null());
        unsafe {
            let xml = CStr::from_ptr(gpx_ptr).to_str().unwrap();
            assert!(xml.contains("<gpx"));
            assert!(xml.contains("<power>"));
            unitrainer_free_string(gpx_ptr);
        }

        // Quirk profiles, universal connector negotiation, overrides, and live debug snapshot.
        let profiles = run(r#"{"cmd":"list_quirk_profiles"}"#);
        assert!(profiles.contains("tacx-neo-2t"));
        assert!(profiles.contains("classic-fluid-virtual-power"));

        let connected = run(
            r#"{"cmd":"connect_trainer","discovered":{"device_name":"Tacx Vortex","manufacturer":"Tacx","advertised_service_uuids":["6e40fec1-b5a3-f393-e0a9-e50e24dcca9e"],"characteristic_uuids":[]},"overrides":null}"#,
        );
        assert!(connected.contains("\"active_protocol\":\"TacxFec\""));

        let updated_ov = run(
            r#"{"cmd":"set_trainer_overrides","overrides":{"min_command_period_ms":600,"grade_scale_bias":1.05}}"#,
        );
        assert!(updated_ov.contains("\"min_command_period_ms\":600"));

        let debug_json = run(r#"{"cmd":"get_debug_info"}"#);
        assert!(debug_json.contains("\"active_protocol\":\"TacxFec\""));
        assert!(debug_json.contains("\"recent_events\""));

        unsafe {
            unitrainer_engine_destroy(handle);
        }
    }
}
