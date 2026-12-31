# UniTrainer

UniTrainer is a cross-platform indoor cycling trainer application engineered with a **Rust simulation and protocol core** and a **Flutter** UI shell (Wave 1B), targeting Linux, macOS, Windows, iOS, and Android.

Its design prioritizes realistic, nausea-free gradient transitions, strict cycling physics, self-contained protocol and file codecs (FTMS, Tacx FE-C, BLE sensors, FIT 2.0, GPX 1.1, `.zwo`, `.mrc`), structured workouts and FTP tests, and hardware extensibility (smart bike pitch actuators and closed-loop thermal fans).

## Architecture Overview

UniTrainer follows a hexagonal architecture:

- **Core Rust Workspace (`rust/`)**: Pure domain logic, route conditioning, physics, jerk-limited S-curve gradient shaping, workout/FTP test player, BLE/FTMS protocol codecs, FIT 2.0/GPX 1.1 exporters, cloud connector clients, virtual hardware harness, session runtime, and a panic-safe C-ABI boundary (`app-ffi`).
- **Platform Adapters (traits)**: `GattTransport` (plugged into `universal_ble` on Flutter or `VirtualTrainer` in tests) and `HttpClient` (plugged into platform HTTP or mock clients in tests).
- **Flutter Shell (`app/`)**: Connects to `unitrainer_ffi` via `dart:ffi`, uses custom high-contrast route/elevation/workout painters across 5 responsive tabs (`Ride`, `Workouts`, `Routes`, `Sync`, `Settings` — rider & bike weight/type/position, smart trainer connection & quirk overrides, and sensors), supports **English (`en`) and Czech (`cs`)** localization (`app/lib/l10n/`) with a live AppBar language switcher, and targets all 5 OS platforms (with `universal_ble` + `maplibre` planned for M2/M3).

See [`docs/DEVELOPMENT_PLAN.md`](docs/DEVELOPMENT_PLAN.md) for the complete M0–M7 architecture and roadmap.

## Crate Map

| Crate | Path | Purpose |
| --- | --- | --- |
| `core-domain` | `rust/crates/core-domain` | Rider profile, telemetry samples, laps/sessions, NP/IF/TSS, elevation totals, device capabilities, and actuator commands. |
| `route-engine` | `rust/crates/route-engine` | Haversine resampling, zero-phase Gaussian elevation denoising, forward/backward grade curvature clamping, climb detection, GPX/FIT import, and Mapy.com / OSM / Google Maps link helpers. |
| `physics-shaper` | `rust/crates/physics-shaper` | Road-load physics engine, 24-gear virtual shifting, Stage 3 acceleration-limited grade shaper, trainer/pitch deadband gates, closed-loop `SmartFanController`, and virtual partners (Ghost & Wattage Pacer). |
| `workout-engine` | `rust/crates/workout-engine` | Structured workouts, Ramp Test & Allen/Coggan 20-min FTP Test, smooth ERG slew, `.zwo` / `.mrc` import/export, and TSS/IF/kJ estimation. |
| `protocol-drivers` | `rust/crates/protocol-drivers` | FTMS (`0x2AD2`/`0x2ACC`/`0x2AD9`/`0x2ADA`) codecs & `FtmsControlQueue`, Tacx FE-C over BLE, Wahoo legacy (`0x40`/`0x42`/`0x43`/`0x46`), virtual power curves, JSON `DeviceQuirkRegistry`, `UniversalTrainerConnector`, HR/Power/CSC/CORE sensors, anti-windup `PowerMatchController`, and accessory encoders. |
| `export-io` | `rust/crates/export-io` | Self-contained FIT 2.0 Activity binary writer (with CRC-16 and CORE thermal developer fields) and GPX 1.1 writer with Garmin `TrackPointExtension`. |
| `cloud-connectors` | `rust/crates/cloud-connectors` | Trait-based HTTP clients for Strava API v3, Garmin Connect Personal API (read-only `.fit` pull + Starter push hook), and Intervals.icu. |
| `sim-harness` | `rust/crates/sim-harness` | Physics-based `VirtualTrainer` (inertia, actuation lag, fault injection) and `VirtualSensorPack` (including core temperature thermal rise). |
| `app-runtime` | `rust/crates/app-runtime` | Unified `SessionEngine` tying route conditioning, workouts, physics, shaping, virtual partners, accessories, recording, and export together. |
| `app-ffi` | `rust/crates/app-ffi` | Minimal audited C-ABI (`cdylib`, `staticlib`, `rlib`) named `unitrainer_ffi` with `catch_unwind` and explicit memory free functions. |

## Universal Build Script

Use the single cross-platform build tool (`tool/build.dart`) via the thin wrapper for your OS:

```bash
# Linux / macOS
./build.sh doctor
./build.sh check                                 # full Rust + Flutter CI gate
./build.sh build --target=linux                  # builds app-ffi + stages .so
./build.sh build --target=android-apk --release  # requires cargo-ndk
./build.sh run --device=linux
```

```powershell
# Windows (PowerShell)
.\build.ps1 doctor
.\build.ps1 check
.\build.ps1 ffi --release
.\build.ps1 build --target=windows --release     # builds app-ffi + stages .dll
.\build.ps1 build --target=android-apk --release # requires cargo-ndk
```

You can also invoke `dart run tool/build.dart <command> [flags]` directly. Add `--dry-run` to preview planned commands and library staging paths without executing them.

## Quick Start & Manual Commands

From `rust/`:

```bash
# Format check / apply
cargo fmt --all

# Lint strictly with zero warnings
cargo clippy --workspace --all-targets -- -D warnings

# Run all unit, round-trip, and headless end-to-end tests
cargo test --workspace

# Build C-ABI shared/static library for Flutter FFI
cargo build -p app-ffi
```

From `app/`:

```bash
flutter pub get
flutter analyze
flutter test
```

## Online Builds & Date-Based Releases (GitHub Actions)

- **CI ([`.github/workflows/build.yml`](.github/workflows/build.yml))**: Runs `dart run tool/build.dart check` and builds release bundles on `windows-latest` and `ubuntu-latest` for pushes to `main` and pull requests.
- **Releases ([`.github/workflows/release.yml`](.github/workflows/release.yml))**: Builds all **5 platforms** (Windows x64 zip, Linux x64 tarball, Android APK, macOS `.app` zip, unsigned iOS `.ipa`) — or a targeted subset via the `workflow_dispatch` `platforms` input — plus `SHA256SUMS.txt` and publishes a GitHub Release separated by channel:
  - **Alpha (prerelease):** `vYYYYMMDD-alpha` (e.g. `v20261231-alpha`)
  - **Beta (prerelease):** `vYYYYMMDD-beta`
  - **Release (stable latest):** `vYYYYMMDD-release` (optional same-day rebuild suffix: `.2`, `.3`, …)

## Status & License

- **Status**: Wave 1A (10-crate Rust workspace), Wave 1B (5-OS scaffolded Flutter app wired via `dart:ffi`), Wave 3 review hardening, Universal Trainer Connector (`wahoo_legacy`, `virtual_power`, `quirk_registry`, `trainer_driver`), GUI Debug Overlay (AppBar checkbox + simulated trainer switcher), English & Czech (`en`/`cs`) localization, Settings tab (rider/bike mass, bike type, riding position, trainer quirks, sensor UI previews), and 5-platform GitHub Actions release CI complete.
- **License**: Proprietary / internal development (license file to be finalized before public release).
