# Cyklotrenazer Development Plan (M0–M7)

## 1. Architecture Strategy

Cyklotrenazer uses a **hexagonal (ports-and-adapters) architecture** combining a **Rust core** with a **Flutter UI shell**:

```text
+-------------------------------------------------------------------+
|                   Flutter UI Shell (5 OS Targets)                 |
|  Linux | macOS | Windows | iOS | Android                          |
|  - universal_ble (BLE Central adapter -> GattTransport)           |
|  - maplibre (Vector/terrain route maps & live rider marker)       |
|  - Platform HTTP client (-> HttpClient)                           |
|  - dart:ffi bindings to libcyklotrenazer_ffi                      |
+-----------------------------+-------------------------------------+
                              | C-ABI JSON commands & binary exports
                              | (optional flutter_rust_bridge upgrade path)
+-----------------------------v-------------------------------------+
|                    app-ffi (cyklotrenazer_ffi)                    |
|  Panic-safe extern "C" boundary, UTF-8 validation, explicit free  |
+-----------------------------+-------------------------------------+
                              |
+-----------------------------v-------------------------------------+
|                        app-runtime                                |
|                      SessionEngine                                |
+----------+------------------+-------------------+-----------------+
           |                  |                   |
+----------v------+  +--------v--------+  +-------v-----------------+
| core-domain     |  | physics-shaper  |  | workout-engine          |
| route-engine    |  | (S-curve, fan,  |  | (Ramp & 20-min FTP,     |
|                 |  |  pitch, pacer)  |  |  .zwo/.mrc, ERG slew)   |
+-----------------+  +-----------------+  +-------------------------+
           |                  |                   |
+----------v------+  +--------v--------+  +-------v-----------------+
| protocol-drivers|  | export-io       |  | cloud-connectors        |
| (FTMS, FE-C,    |  | (FIT 2.0 w/ dev |  | (Strava, Garmin         |
|  sensors, PI)   |  |  fields, GPX1.1)|  |  Personal, Intervals)   |
+-----------------+  +-----------------+  +-------------------------+
```

### Cross-Platform 5-OS Decisions
- **BLE (`universal_ble`)**: Single Dart plugin covering Android, iOS, macOS, Windows, and Linux (BlueZ). All GATT packet decoding, framing, quirk handling, and FTMS command sequencing live inside Rust (`protocol-drivers`) so platform BLE bugs never leak into domain logic.
- **Mapping (`maplibre`)**: Open vector/raster tile rendering without proprietary vendor lock-in; consumes conditioned polylines, climbs, and live GPS/distance cursor coordinates emitted by `route-engine` and `app-runtime`.
- **FFI Boundary (`dart:ffi` -> optional `flutter_rust_bridge`)**: Wave 1 uses a minimal, zero-codegen, audited C-ABI JSON + raw-byte API (`app-ffi`). If high-frequency typed Dart streams or generated DTOs become beneficial in later milestones, `flutter_rust_bridge` can wrap `app-runtime` cleanly without modifying any engine crate.

---

## 2. Three-Stage Smooth Gradient Pipeline

Raw GPS/barometric elevation profiles contain high-frequency noise, spikes, and quantization steps that feel jarring on direct-drive trainers and pitch tables. Cyklotrenazer processes gradients through three decoupled stages:

1. **Stage 1 — Import Conditioning (`route-engine::condition_route`)**:
   - Haversine cumulative distance computation (rejecting degenerate < 2 point or zero-length tracks).
   - Uniform spatial resampling every `resample_step_meters` (default `5.0 m`).
   - Zero-phase symmetric Gaussian-kernel spatial filter (distance-domain kernel with boundary weight renormalization so start/end elevations stay anchored and climb peaks never shift).
   - Central-difference slope `g(s) = (z[i+1] - z[i-1]) / (2 * ds) * 100%`, hard clamping to `[min_grade, max_grade]`, and **symmetric forward + backward curvature clamping** (`|g[i] - g[i-1]| <= max_grade_change_per_100m * ds / 100`).
   - Presets: `silk()`, `natural()`, `crisp()`.
2. **Stage 2 — Speed-Adaptive Spatial Lookahead (`ConditionedRoute::sample_lookahead_grade`)**:
   - Samples a cosine-weighted spatial window ahead of the rider scaled to rider speed and hardware lag so resistance arrives smoothly at the visual start of a hill rather than lagging behind it.
3. **Stage 3 — Time-Domain Jerk-Limited S-Curve & Per-Actuator Deadbands (`physics-shaper`)**:
   - `GradeShaper` bounds both slope velocity (`max_rate_pct_per_s`) and slope acceleration (`max_accel_pct_per_s2`) using the exact kinematic braking distance `d_stop = rate^2 / (2 * max_accel)`. Output transitions monotonically with continuous first derivative and zero overshoot.
   - Asymmetric `uphill_difficulty` (`0.0..=1.5`) and `downhill_difficulty` (`0.0..=1.0`) scaling mimics trainer difficulty while keeping physics speed faithful.
   - `TrainerWriteGate` limits BLE writes to `<= 3 Hz` (`>= 333 ms`) with `0.05%` deadband.
   - `PitchActuatorShaper` adds a slower rate limit, `0.4%` deadband, `1.5 s` minimum dwell, and `erg_pitch_lock` so motorized bike-tilt stands do not hunt or buzz.

---

## 3. Power Tests & Structured Workouts

`workout-engine` supports both ERG-controlled workouts and open-road/SIM-slope blocks inside a single timeline:

- **Ramp Test** (`PowerTestProtocol::RampTest`):
  - 5 min progressive warmup -> 1 min steps starting at `max(100 W, 0.46 * est_ftp)` increasing `+20 W/min` until failure -> 10 min cooldown.
  - Exact 60-second rolling power deque. Automatically triggers failure if `cadence_rpm < 45` continuously for `5.0 s` during a ramp step (or via manual `trigger_ramp_failure()`), jumps directly to cooldown, and computes `FTP = round(best_60s_avg_w * 0.75)`.
- **Allen & Coggan 20-Minute FTP Test** (`PowerTestProtocol::Ftp20Min`):
  - 15 min warmup + 3×1 min spin-up openers (ERG) -> 5 min recovery (ERG) -> 5 min all-out blowout (`FreeRideSlope { 1.5% }`) -> 10 min easy recovery (ERG) -> 20 min FTP test block (`FreeRideSlope { 1.5% }`) -> 10 min cooldown (ERG).
  - Automatically switches between `TrainerTarget::Erg` and `TrainerTarget::SimSlope`, integrates the 20-minute block, and computes `FTP = round(avg_20min_w * 0.95)`.
- **Built-In Library & Custom Formats**:
  - 8 structured workouts: Zone 2 Endurance (60m), Tempo (3×12m), Sweet Spot (3×15m), Threshold (2×20m), Over-Unders (3×12m), VO2max (5×4m), Micro-bursts (30/15s), and Active Recovery (30m).
  - Smooth `12 W/s` ERG slew rate to prevent abrupt torque spikes.
  - Round-trip `.zwo` (XML) and `.mrc` (text) import/export plus TSS, IF, and kJ estimation.

---

## 4. 2026 Cloud Connector Strategy

All connectors depend only on the `HttpClient` trait and keep tokens strictly out of URL query strings:

- **Strava API v3 (`StravaConnector`)**:
  - Accounts for the June 2026 Strava developer subscription & 1 -> 10 athlete tier progression and upcoming 2027 header-token enforcement (`Authorization: Bearer <token>` on refresh/upload/route requests).
  - Supports OAuth2 authorization URL, code-to-token exchange, token refresh, `revoke_token`, multipart `/api/v3/uploads`, status polling, and route GPX download.
- **Garmin Connect (`GarminPersonalConnector`)**:
  - Targets the October 2026 self-service Personal API for **read-only `.fit` activity pulls** (API key -> 24 h bearer token, `list_activities`, `download_activity_fit`).
  - Direct cloud upload from Personal tier intentionally returns `GarminPushUnsupportedOnPersonalTier`; immediate UX uses **1-click `.fit` share/export**, with `GarminStarterPushPlan` capturing the upgrade hook once Starter Tier partner approval is granted.
- **Intervals.icu (`IntervalsIcuConnector`)**:
  - Free open API supporting direct `.fit` activity upload and planned workout sync right away.

---

## 5. Route Providers & Mapping Compliance

- **Mapy.com REST API (`MapyComRoutingRequest`)**: Supports `/v1/routing/route` (road/MTB profiles) and `/v1/elevation` batched in chunks up to 256 points, plus Mapy.com share-URL parsing.
- **OpenStreetMap Routing (`OsmRouterRequest`)**: Builds cycling profile requests compatible with self-hosted or public BRouter and Valhalla instances.
- **Google Maps Link Parser (`GoogleMapsLinkParser`)**: Extracts waypoint coordinates strictly from user-pasted Google Maps URLs or exported KML `<coordinates>` so geometry and elevation are always fetched from compliant OSM or Mapy.com providers (avoiding scraping or storing restricted Google Maps tile/elevation data).

---

## 6. Extensibility Roadmap

- **Bike Pitch (`PitchActuator`)**: Support for Elite Rizer, Wahoo KICKR CLIMB, and DIY linear-actuator bridges via `PitchActuatorShaper` and `encode_rizer_incline_command`.
- **Smart Fan (`FanActuator`)**: Support for Wahoo Headwind, Elite Aria, and MQTT/ESPHome controllers via `SmartFanController` (`Cooling` and `HeatAcclimation` modes blending CORE temp, HR, power, and virtual speed, with a hard `>= 39.0 °C` -> `100%` core-temp safety override).
- **Wi-Fi Direct Connect (DirCon)**: 10 Hz low-latency TCP/mDNS transport implementing the same `GattTransport` framing layer as BLE FTMS.
- **ANT+ USB**: Optional desktop sidecar adapter for legacy trainers, power meters, and HR straps.
- **Community Rides & Multi-Ghost Drafting**: Extend `VirtualPartner` into N-rider pack physics using the existing `draft_factor` aerodynamic term in `CyclingPhysicsEngine`.

---

## 7. Milestones (M0–M7)

| Milestone | Scope | Exit Criteria |
| --- | --- | --- |
| **M0 — Foundation (Wave 1A)** | Repo docs, 10-crate Rust workspace, core physics, route smoothing, workouts, FTMS/sensor codecs, FIT 2.0/GPX 1.1 writers, connectors, sim harness, `SessionEngine`, `app-ffi`. | `cargo fmt`, `clippy -D warnings`, `cargo test --workspace`, `cargo build -p app-ffi` all pass with zero warnings. |
| **M1 — Flutter Shell (Wave 1B + Connector/Debug)** | `dart:ffi` loader, home/ride/workout/settings screens, live simulation mode backed by `VirtualTrainer`, elevation/power/HR charts, universal trainer connector (`wahoo_legacy`, `virtual_power`, `quirk_registry`, `trainer_driver`), and AppBar Debug Info overlay with simulated trainer switching. | `flutter analyze` and `flutter test` pass cleanly; full simulated ride and debug overlay run end-to-end on desktop and mobile viewports. |
| **M2 — Real BLE Integration** | `universal_ble` central adapter implementing `GattTransport`, trainer/sensor pairing wizard wired to `UniversalTrainerConnector`, custom quirk overrides UI, PowerMatch calibration. | Hardware verification on Tacx NEO 2T / Flux, Elite Justo 2 / Direto XR, Wahoo KICKR, HR, power meter, and CORE sensor. |
| **M3 — Maps & Route Planning** | `maplibre` route preview & live tracking, Mapy.com / OSM import, Google Maps URL import helper, climb HUD, route library storage. | Import 100 km mountain GPX/FIT/URL, smooth preview, and complete simulated climb with accurate climb segments. |
| **M4 — Workouts & FTP UX** | Interactive workout builder, `.zwo`/`.mrc` file picker, live Ramp & 20-min FTP test HUD, FTP history & zone recalculation. | Complete Ramp and 20-min tests on real/virtual trainer with automatic FTP scoring and `.fit` export. |
| **M5 — Cloud Sync & History** | Ride history database, 1-click `.fit`/`.gpx` share, Strava OAuth2 upload, Intervals.icu two-way sync, Garmin Personal pull. | Verified upload/pull cycles with mocked & sandbox credentials; zero tokens stored in query params. |
| **M6 — Accessories & Thermal** | Bike pitch actuators (Rizer/KICKR CLIMB/DIY), smart fan closed-loop (Headwind/MQTT), CORE thermal HUD & safety alerts. | Deadband silence verified; `>= 39.0 °C` fan override verified end-to-end. |
| **M7 — Transport & Community** | Wi-Fi DirCon 10 Hz transport, ANT+ USB desktop bridge, multi-ghost peloton drafting, packaged installers (AppImage/DMG/MSIX/IPA/APK). | Latency telemetry < 50 ms on DirCon; signed beta builds across all 5 OS targets. |
