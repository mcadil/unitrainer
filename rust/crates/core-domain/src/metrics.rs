use crate::telemetry::TelemetrySample;

/// Standard Coggan rolling window for Normalized Power (30 samples at 1 Hz).
pub const NP_ROLLING_WINDOW_SAMPLES: usize = 30;

/// Returned by [`compute_elevation_totals`] with positive climb and drop values.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ElevationTotals {
    pub ascent_meters: f64,
    pub descent_meters: f64,
}

/// Converts speed from meters per second to kilometers per hour.
pub fn mps_to_kmh(speed_mps: f64) -> f64 {
    speed_mps * 3.6
}

/// Converts speed from kilometers per hour to meters per second.
pub fn kmh_to_mps(speed_kmh: f64) -> f64 {
    speed_kmh / 3.6
}

/// Converts temperature from degrees Celsius to degrees Fahrenheit.
pub fn celsius_to_fahrenheit(temp_celsius: f64) -> f64 {
    temp_celsius * 9.0 / 5.0 + 32.0
}

/// Converts temperature from degrees Fahrenheit to degrees Celsius.
pub fn fahrenheit_to_celsius(temp_fahrenheit: f64) -> f64 {
    (temp_fahrenheit - 32.0) * 5.0 / 9.0
}

/// Computes Coggan Normalized Power (NP) in watts for a 1 Hz power series.
///
/// Algorithm:
/// 1. Calculate the 30-sample rolling arithmetic mean starting once a full
///    window is available (indices `29..len`).
/// 2. Raise each rolling mean to the 4th power and average across all windows.
/// 3. Take the 4th root of that average.
///
/// Returns `None` when fewer than 30 samples are provided or if any sample is
/// non-finite.
pub fn compute_normalized_power(power_samples_watts: &[f64]) -> Option<f64> {
    if power_samples_watts.len() < NP_ROLLING_WINDOW_SAMPLES {
        return None;
    }

    let mut window_sum = 0.0;
    for &p in &power_samples_watts[..NP_ROLLING_WINDOW_SAMPLES] {
        if !p.is_finite() {
            return None;
        }
        window_sum += p.max(0.0);
    }

    let inv_window = 1.0 / (NP_ROLLING_WINDOW_SAMPLES as f64);
    let mut fourth_power_sum = (window_sum * inv_window).powi(4);
    let mut window_count = 1usize;

    for i in NP_ROLLING_WINDOW_SAMPLES..power_samples_watts.len() {
        let entering = power_samples_watts[i];
        if !entering.is_finite() {
            return None;
        }
        let leaving = power_samples_watts[i - NP_ROLLING_WINDOW_SAMPLES];
        window_sum += entering.max(0.0) - leaving.max(0.0);
        // Clamp against tiny negative drift after long sequences of subtraction.
        let avg = (window_sum.max(0.0)) * inv_window;
        fourth_power_sum += avg.powi(4);
        window_count += 1;
    }

    Some((fourth_power_sum / (window_count as f64)).powf(0.25))
}

/// Computes Intensity Factor (`IF = NP / FTP`).
pub fn compute_intensity_factor(normalized_power_watts: f64, ftp_watts: f64) -> Option<f64> {
    if !normalized_power_watts.is_finite()
        || !ftp_watts.is_finite()
        || normalized_power_watts < 0.0
        || ftp_watts <= 0.0
    {
        return None;
    }
    Some(normalized_power_watts / ftp_watts)
}

/// Computes Training Stress Score: `TSS = (duration_s * NP * IF) / (FTP * 3600) * 100`.
pub fn compute_tss(
    duration_seconds: f64,
    normalized_power_watts: f64,
    intensity_factor: f64,
    ftp_watts: f64,
) -> Option<f64> {
    if !duration_seconds.is_finite()
        || !normalized_power_watts.is_finite()
        || !intensity_factor.is_finite()
        || !ftp_watts.is_finite()
        || duration_seconds < 0.0
        || normalized_power_watts < 0.0
        || intensity_factor < 0.0
        || ftp_watts <= 0.0
    {
        return None;
    }
    Some(
        (duration_seconds * normalized_power_watts * intensity_factor) / (ftp_watts * 3600.0)
            * 100.0,
    )
}

/// Sums positive elevation gain (ascent) and positive elevation loss (descent)
/// across an elevation profile in meters.
pub fn compute_elevation_totals(elevations_meters: &[f64]) -> ElevationTotals {
    let mut ascent_meters = 0.0;
    let mut descent_meters = 0.0;

    for pair in elevations_meters.windows(2) {
        let prev = pair[0];
        let next = pair[1];
        if !prev.is_finite() || !next.is_finite() {
            continue;
        }
        let delta = next - prev;
        if delta > 0.0 {
            ascent_meters += delta;
        } else if delta < 0.0 {
            descent_meters += -delta;
        }
    }

    ElevationTotals {
        ascent_meters,
        descent_meters,
    }
}

/// Maximum duration accepted by [`resample_power_1hz`] (48 hours) to prevent
/// unbounded allocations from corrupted or jumping timestamps.
pub const MAX_RESAMPLE_SECONDS: usize = 48 * 3600;

/// Computes a 1 Hz resampled power series from telemetry samples for NP calculation.
/// Non-finite power readings are preserved as `NaN` so [`compute_normalized_power`]
/// rejects corrupted streams rather than silently masking them as `0 W`.
pub fn resample_power_1hz(samples: &[TelemetrySample]) -> Vec<f64> {
    if samples.is_empty() {
        return Vec::new();
    }
    let clean_power = |p: f64| if p.is_finite() { p.max(0.0) } else { f64::NAN };
    if samples.len() == 1 {
        return vec![clean_power(samples[0].power_watts)];
    }

    let start_s = samples[0].elapsed_seconds;
    let end_s = samples[samples.len() - 1].elapsed_seconds;
    if !start_s.is_finite() || !end_s.is_finite() || end_s < start_s {
        return Vec::new();
    }
    let total_seconds = ((end_s - start_s).floor() as usize).min(MAX_RESAMPLE_SECONDS);
    let mut resampled = Vec::with_capacity(total_seconds + 1);

    let mut cursor = 0usize;
    for sec in 0..=total_seconds {
        let target_s = start_s + sec as f64;
        while cursor + 1 < samples.len() && samples[cursor + 1].elapsed_seconds < target_s {
            cursor += 1;
        }
        if cursor + 1 >= samples.len() {
            resampled.push(clean_power(samples[cursor].power_watts));
        } else {
            let s0 = &samples[cursor];
            let s1 = &samples[cursor + 1];
            let dt = s1.elapsed_seconds - s0.elapsed_seconds;
            if !s0.power_watts.is_finite() || !s1.power_watts.is_finite() {
                resampled.push(f64::NAN);
            } else if !dt.is_finite() || dt <= f64::EPSILON {
                resampled.push(clean_power(s1.power_watts));
            } else {
                let frac = ((target_s - s0.elapsed_seconds) / dt).clamp(0.0, 1.0);
                let p = s0.power_watts + frac * (s1.power_watts - s0.power_watts);
                resampled.push(p.max(0.0));
            }
        }
    }

    resampled
}

/// Aggregates total mechanical work in joules using trapezoidal integration.
/// Includes the initial interval from `t = 0` to `samples[0].elapsed_seconds`
/// when the first sample arrives after a positive `dt`.
pub fn integrate_work_joules(samples: &[TelemetrySample]) -> f64 {
    let Some(first) = samples.first() else {
        return 0.0;
    };
    let mut work_j = 0.0;
    if first.elapsed_seconds.is_finite()
        && first.elapsed_seconds > 0.0
        && first.power_watts.is_finite()
    {
        work_j += first.power_watts.max(0.0) * first.elapsed_seconds;
    }

    for w in samples.windows(2) {
        let dt = w[1].elapsed_seconds - w[0].elapsed_seconds;
        if !dt.is_finite() || dt <= 0.0 {
            continue;
        }
        if !w[0].power_watts.is_finite() || !w[1].power_watts.is_finite() {
            continue;
        }
        work_j += 0.5 * (w[0].power_watts.max(0.0) + w[1].power_watts.max(0.0)) * dt;
    }
    work_j
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unit_conversions_round_trip() {
        assert!((mps_to_kmh(10.0) - 36.0).abs() < 1e-9);
        assert!((kmh_to_mps(36.0) - 10.0).abs() < 1e-9);
        assert!((celsius_to_fahrenheit(37.0) - 98.6).abs() < 1e-9);
        assert!((fahrenheit_to_celsius(98.6) - 37.0).abs() < 1e-9);
        assert!((fahrenheit_to_celsius(celsius_to_fahrenheit(39.0)) - 39.0).abs() < 1e-9);
    }

    #[test]
    fn normalized_power_constant_series_equals_constant() {
        let power = vec![200.0; 120];
        let np = compute_normalized_power(&power).expect("120 samples >= 30");
        assert!((np - 200.0).abs() < 1e-9);

        let intensity = compute_intensity_factor(np, 250.0).expect("valid FTP");
        assert!((intensity - 0.8).abs() < 1e-9);

        let tss = compute_tss(3600.0, 250.0, 1.0, 250.0).expect("valid TSS inputs");
        assert!((tss - 100.0).abs() < 1e-9);
    }

    #[test]
    fn normalized_power_alternating_blocks_exceeds_average() {
        // 30s at 300 W alternating with 30s at 100 W has an average of 200 W,
        // while the 4th-power weighting yields NP strictly above 200 W.
        let mut power = Vec::with_capacity(600);
        for block in 0..10 {
            let watts = if block % 2 == 0 { 300.0 } else { 100.0 };
            power.extend(std::iter::repeat_n(watts, 30));
        }
        let avg: f64 = power.iter().sum::<f64>() / power.len() as f64;
        let np = compute_normalized_power(&power).expect("600 samples >= 30");

        assert!((avg - 200.0).abs() < 1e-9);
        assert!(
            np > avg + 10.0,
            "expected NP ({np:.2}) well above avg ({avg:.2})"
        );
    }

    #[test]
    fn normalized_power_rejects_short_or_nan_input() {
        assert!(compute_normalized_power(&[200.0; 29]).is_none());
        let mut bad = vec![200.0; 40];
        bad[15] = f64::NAN;
        assert!(compute_normalized_power(&bad).is_none());
        assert!(compute_intensity_factor(200.0, 0.0).is_none());
        assert!(compute_tss(600.0, 200.0, 0.8, -1.0).is_none());
    }

    #[test]
    fn elevation_totals_split_ascent_and_descent() {
        let profile = [100.0, 120.5, 115.5, 140.5, 130.0, 130.0];
        let totals = compute_elevation_totals(&profile);
        assert!((totals.ascent_meters - 45.5).abs() < 1e-9);
        assert!((totals.descent_meters - 15.5).abs() < 1e-9);
    }

    #[test]
    fn elevation_totals_handles_empty_and_single_point() {
        assert_eq!(
            compute_elevation_totals(&[]),
            ElevationTotals {
                ascent_meters: 0.0,
                descent_meters: 0.0
            }
        );
        assert_eq!(
            compute_elevation_totals(&[250.0]),
            ElevationTotals {
                ascent_meters: 0.0,
                descent_meters: 0.0
            }
        );
    }
}
