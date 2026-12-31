use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Mean spherical Earth radius in meters (IUGG average).
const EARTH_RADIUS_METERS: f64 = 6_371_008.8;
/// Safety ceiling on resampled grid size to prevent runaway memory allocation.
const MAX_GRID_POINTS: usize = 250_000;
/// Safety ceiling on Gaussian kernel half-width taps per side.
const MAX_HALF_TAPS: isize = 500;

/// Errors produced during route import or conditioning.
#[derive(Debug, Error)]
pub enum RouteError {
    #[error("route requires at least 2 valid points, got {0}")]
    TooFewPoints(usize),
    #[error("route has zero horizontal length")]
    ZeroLengthTrack,
    #[error("invalid smoothing configuration: {0}")]
    InvalidConfig(String),
    #[error("invalid coordinate at point {index}: lat={lat_deg}, lon={lon_deg}")]
    InvalidCoordinate {
        index: usize,
        lat_deg: f64,
        lon_deg: f64,
    },
    #[error("GPX parse error: {0}")]
    GpxParse(String),
    #[error("FIT parse error: {0}")]
    FitParse(String),
    #[error("URL/KML parse error: {0}")]
    LinkParse(String),
}

/// Raw geospatial track point prior to uniform resampling and smoothing.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RawRoutePoint {
    pub latitude_deg: f64,
    pub longitude_deg: f64,
    pub elevation_meters: f64,
    /// Optional timestamp in Unix epoch milliseconds.
    pub timestamp_ms: Option<i64>,
    pub heart_rate_bpm: Option<u8>,
    pub cadence_rpm: Option<f64>,
    pub power_watts: Option<f64>,
}

/// Historical `(elapsed_seconds, distance_meters)` trace extracted from a FIT activity
/// to drive a `PastRideGhost` virtual partner.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PastRideGhostTrace {
    pub name: String,
    pub points: Vec<(f64, f64)>,
}

/// Stage 1 spatial conditioning parameters for turning noisy elevation tracks
/// into continuous, trainer-friendly grade profiles.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SmoothingConfig {
    /// Distance spacing for uniform spatial resampling, in meters.
    pub resample_step_meters: f64,
    /// Gaussian spatial smoothing radius / window scale, in meters.
    pub smoothing_window_meters: f64,
    /// Minimum allowed grade (steepest descent), in percent.
    pub min_grade_percent: f64,
    /// Maximum allowed grade (steepest climb), in percent.
    pub max_grade_percent: f64,
    /// Maximum allowed grade change per 100 m of travel (curvature clamp).
    pub max_grade_change_per_100m: f64,
}

impl Default for SmoothingConfig {
    fn default() -> Self {
        Self::natural()
    }
}

impl SmoothingConfig {
    /// Ultra-smooth profile for heavily noisy barometric/DEM tracks or relaxed rides.
    pub fn silk() -> Self {
        Self {
            resample_step_meters: 5.0,
            smoothing_window_meters: 80.0,
            min_grade_percent: -12.0,
            max_grade_percent: 20.0,
            max_grade_change_per_100m: 4.5,
        }
    }

    /// Balanced default preserving climb character while removing jitter.
    pub fn natural() -> Self {
        Self {
            resample_step_meters: 5.0,
            smoothing_window_meters: 50.0,
            min_grade_percent: -15.0,
            max_grade_percent: 25.0,
            max_grade_change_per_100m: 8.0,
        }
    }

    /// Responsive profile for high-precision routes and punchy rollers.
    pub fn crisp() -> Self {
        Self {
            resample_step_meters: 5.0,
            smoothing_window_meters: 25.0,
            min_grade_percent: -15.0,
            max_grade_percent: 25.0,
            max_grade_change_per_100m: 14.0,
        }
    }

    /// Validates that configuration values are finite and physically sensible.
    pub fn validate(&self) -> Result<(), RouteError> {
        if !self.resample_step_meters.is_finite() || self.resample_step_meters <= 0.0 {
            return Err(RouteError::InvalidConfig(
                "resample_step_meters must be positive".into(),
            ));
        }
        if !self.smoothing_window_meters.is_finite() || self.smoothing_window_meters < 0.0 {
            return Err(RouteError::InvalidConfig(
                "smoothing_window_meters must be non-negative".into(),
            ));
        }
        if !self.min_grade_percent.is_finite()
            || !self.max_grade_percent.is_finite()
            || self.min_grade_percent >= self.max_grade_percent
        {
            return Err(RouteError::InvalidConfig(
                "min_grade_percent must be strictly less than max_grade_percent".into(),
            ));
        }
        if !self.max_grade_change_per_100m.is_finite() || self.max_grade_change_per_100m <= 0.0 {
            return Err(RouteError::InvalidConfig(
                "max_grade_change_per_100m must be positive".into(),
            ));
        }
        Ok(())
    }
}

/// Uniformly resampled and smoothed point along a [`ConditionedRoute`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RoutePoint {
    pub distance_meters: f64,
    pub latitude_deg: f64,
    pub longitude_deg: f64,
    pub raw_elevation_meters: f64,
    pub smoothed_elevation_meters: f64,
    pub grade_percent: f64,
    pub heading_deg: f64,
}

/// Detected sustained climb segment along a route.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ClimbSegment {
    pub index: u16,
    pub start_distance_meters: f64,
    pub end_distance_meters: f64,
    pub length_meters: f64,
    pub elevation_gain_meters: f64,
    pub avg_grade_percent: f64,
    pub max_grade_percent: f64,
}

/// Fully conditioned cycling route ready for real-time sampling and map display.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ConditionedRoute {
    pub name: String,
    pub source: String,
    pub config: SmoothingConfig,
    pub points: Vec<RoutePoint>,
    pub total_distance_meters: f64,
    pub total_ascent_meters: f64,
    pub total_descent_meters: f64,
    pub min_elevation_meters: f64,
    pub max_elevation_meters: f64,
    pub climbs: Vec<ClimbSegment>,
}

/// Computes the great-circle distance in meters between two WGS-84 coordinates.
pub fn haversine_distance_meters(
    lat1_deg: f64,
    lon1_deg: f64,
    lat2_deg: f64,
    lon2_deg: f64,
) -> f64 {
    let lat1 = lat1_deg.to_radians();
    let lat2 = lat2_deg.to_radians();
    let dlat = (lat2_deg - lat1_deg).to_radians();
    let dlon = (lon2_deg - lon1_deg).to_radians();

    let sin_dlat = (dlat * 0.5).sin();
    let sin_dlon = (dlon * 0.5).sin();
    let a = sin_dlat * sin_dlat + lat1.cos() * lat2.cos() * sin_dlon * sin_dlon;
    let c = 2.0 * a.clamp(0.0, 1.0).sqrt().atan2((1.0 - a).max(0.0).sqrt());
    EARTH_RADIUS_METERS * c
}

/// Computes initial compass bearing from point 1 to point 2 in `[0.0, 360.0)` degrees.
pub fn bearing_deg(lat1_deg: f64, lon1_deg: f64, lat2_deg: f64, lon2_deg: f64) -> f64 {
    let lat1 = lat1_deg.to_radians();
    let lat2 = lat2_deg.to_radians();
    let dlon = (lon2_deg - lon1_deg).to_radians();

    let y = dlon.sin() * lat2.cos();
    let x = lat1.cos() * lat2.sin() - lat1.sin() * lat2.cos() * dlon.cos();
    let deg = y.atan2(x).to_degrees();
    (deg + 360.0) % 360.0
}

/// Runs Stage 1 route conditioning:
/// 1. Filter invalid/non-finite points and compute Haversine cumulative distance.
/// 2. Resample uniformly every `config.resample_step_meters`.
/// 3. Smooth elevations via a zero-phase symmetric Gaussian spatial filter with
///    point-symmetric endpoint reflection so start/end elevations and linear slopes
///    stay anchored with zero phase shift.
/// 4. Compute central-difference grade, clamp to `[min_grade, max_grade]`, then
///    apply symmetric forward + backward curvature clamping.
/// 5. Compute bearings and detect sustained climbs.
pub fn condition_route(
    name: impl Into<String>,
    source: impl Into<String>,
    raw_points: &[RawRoutePoint],
    config: &SmoothingConfig,
) -> Result<ConditionedRoute, RouteError> {
    config.validate()?;

    let mut valid_points: Vec<&RawRoutePoint> = Vec::with_capacity(raw_points.len());
    for (idx, p) in raw_points.iter().enumerate() {
        if !p.latitude_deg.is_finite()
            || !p.longitude_deg.is_finite()
            || !p.elevation_meters.is_finite()
        {
            continue;
        }
        if !(-90.0..=90.0).contains(&p.latitude_deg) || !(-180.0..=180.0).contains(&p.longitude_deg)
        {
            return Err(RouteError::InvalidCoordinate {
                index: idx,
                lat_deg: p.latitude_deg,
                lon_deg: p.longitude_deg,
            });
        }
        valid_points.push(p);
    }

    if valid_points.len() < 2 {
        return Err(RouteError::TooFewPoints(valid_points.len()));
    }

    let mut cum_distances = Vec::with_capacity(valid_points.len());
    cum_distances.push(0.0);
    for pair in valid_points.windows(2) {
        let seg = haversine_distance_meters(
            pair[0].latitude_deg,
            pair[0].longitude_deg,
            pair[1].latitude_deg,
            pair[1].longitude_deg,
        );
        let prev = *cum_distances.last().unwrap_or(&0.0);
        cum_distances.push(prev + seg);
    }

    let total_distance_meters = *cum_distances.last().unwrap_or(&0.0);
    if total_distance_meters <= 1e-6 {
        return Err(RouteError::ZeroLengthTrack);
    }

    // Step 2: Uniform spatial resampling (always include exact final distance).
    let step = config.resample_step_meters;
    let estimated_points = (total_distance_meters / step).ceil() + 2.0;
    if !estimated_points.is_finite() || estimated_points > MAX_GRID_POINTS as f64 {
        return Err(RouteError::InvalidConfig(format!(
            "resampled route exceeds maximum {MAX_GRID_POINTS} points (increase resample_step_meters)"
        )));
    }
    let mut grid_distances = Vec::new();
    let mut s = 0.0;
    while s < total_distance_meters - 1e-6 {
        grid_distances.push(s);
        s += step;
    }
    grid_distances.push(total_distance_meters);

    let mut resampled_lat = Vec::with_capacity(grid_distances.len());
    let mut resampled_lon = Vec::with_capacity(grid_distances.len());
    let mut resampled_ele = Vec::with_capacity(grid_distances.len());

    let mut cursor = 0usize;
    for &target_s in &grid_distances {
        while cursor + 1 < cum_distances.len() && cum_distances[cursor + 1] < target_s {
            cursor += 1;
        }
        if cursor + 1 >= cum_distances.len() {
            let last = valid_points[valid_points.len() - 1];
            resampled_lat.push(last.latitude_deg);
            resampled_lon.push(last.longitude_deg);
            resampled_ele.push(last.elevation_meters);
        } else {
            let d0 = cum_distances[cursor];
            let d1 = cum_distances[cursor + 1];
            let p0 = valid_points[cursor];
            let p1 = valid_points[cursor + 1];
            let t = if d1 - d0 <= 1e-9 {
                0.0
            } else {
                ((target_s - d0) / (d1 - d0)).clamp(0.0, 1.0)
            };
            resampled_lat.push(p0.latitude_deg + t * (p1.latitude_deg - p0.latitude_deg));
            resampled_lon.push(lerp_longitude_deg(p0.longitude_deg, p1.longitude_deg, t));
            resampled_ele
                .push(p0.elevation_meters + t * (p1.elevation_meters - p0.elevation_meters));
        }
    }

    // Step 3: Zero-phase symmetric Gaussian spatial smoothing.
    let smoothed_ele = gaussian_smooth_spatial(
        &grid_distances,
        &resampled_ele,
        config.smoothing_window_meters,
    );

    // Step 4: Central-difference grade + hard limits + symmetric forward/backward curvature clamp.
    let n = grid_distances.len();
    let mut raw_grades = Vec::with_capacity(n);
    for i in 0..n {
        let grade = if i == 0 {
            let ds = (grid_distances[1] - grid_distances[0]).max(1e-6);
            (smoothed_ele[1] - smoothed_ele[0]) / ds * 100.0
        } else if i == n - 1 {
            let ds = (grid_distances[n - 1] - grid_distances[n - 2]).max(1e-6);
            (smoothed_ele[n - 1] - smoothed_ele[n - 2]) / ds * 100.0
        } else {
            let ds = (grid_distances[i + 1] - grid_distances[i - 1]).max(1e-6);
            (smoothed_ele[i + 1] - smoothed_ele[i - 1]) / ds * 100.0
        };
        raw_grades.push(grade.clamp(config.min_grade_percent, config.max_grade_percent));
    }

    let clamped_grades = symmetric_curvature_clamp(
        &grid_distances,
        &raw_grades,
        config.max_grade_change_per_100m,
    );

    // Step 5: Bearings and output point construction.
    let mut points = Vec::with_capacity(n);
    for i in 0..n {
        let heading_deg = if i + 1 < n {
            bearing_deg(
                resampled_lat[i],
                resampled_lon[i],
                resampled_lat[i + 1],
                resampled_lon[i + 1],
            )
        } else if n >= 2 {
            bearing_deg(
                resampled_lat[n - 2],
                resampled_lon[n - 2],
                resampled_lat[n - 1],
                resampled_lon[n - 1],
            )
        } else {
            0.0
        };

        points.push(RoutePoint {
            distance_meters: grid_distances[i],
            latitude_deg: resampled_lat[i],
            longitude_deg: resampled_lon[i],
            raw_elevation_meters: resampled_ele[i],
            smoothed_elevation_meters: smoothed_ele[i],
            grade_percent: clamped_grades[i]
                .clamp(config.min_grade_percent, config.max_grade_percent),
            heading_deg,
        });
    }

    let elev_totals = core_domain::compute_elevation_totals(&smoothed_ele);
    let min_elevation_meters = smoothed_ele.iter().copied().fold(f64::INFINITY, f64::min);
    let max_elevation_meters = smoothed_ele
        .iter()
        .copied()
        .fold(f64::NEG_INFINITY, f64::max);

    let climbs = detect_climbs(&points);

    Ok(ConditionedRoute {
        name: name.into(),
        source: source.into(),
        config: config.clone(),
        points,
        total_distance_meters,
        total_ascent_meters: elev_totals.ascent_meters,
        total_descent_meters: elev_totals.descent_meters,
        min_elevation_meters,
        max_elevation_meters,
        climbs,
    })
}

/// Zero-phase distance-domain Gaussian kernel with interior boundary
/// renormalization (`sum(w * z) / sum(w)` over `s in [0, L]`). Interior samples
/// use the full symmetric kernel (zero phase shift on climb peaks), while
/// endpoint GPS/barometric spikes are smoothed against neighboring road samples
/// rather than preserved via odd reflection.
fn gaussian_smooth_spatial(distances: &[f64], elevations: &[f64], window_meters: f64) -> Vec<f64> {
    let n = distances.len();
    if n <= 2 || window_meters <= 1e-6 {
        return elevations.to_vec();
    }

    let sigma = (window_meters / 3.0).max(1e-3);
    let inv_two_sigma_sq = 1.0 / (2.0 * sigma * sigma);
    let radius = window_meters;
    let total_dist = distances[n - 1];

    let step = if n >= 2 {
        (distances[1] - distances[0]).max(0.5)
    } else {
        1.0
    };
    let half_taps = ((radius / step).ceil() as isize).min(MAX_HALF_TAPS);
    let mut out = Vec::with_capacity(n);

    for &center_s in distances {
        let mut weight_sum = 0.0;
        let mut value_sum = 0.0;
        for k in -half_taps..=half_taps {
            let offset = k as f64 * step;
            let sample_s = center_s + offset;
            if sample_s < 0.0 || sample_s > total_dist {
                continue;
            }
            let weight = (-(offset * offset) * inv_two_sigma_sq).exp();
            weight_sum += weight;
            value_sum += weight * interp_series(distances, elevations, sample_s);
        }
        if weight_sum > 0.0 {
            out.push(value_sum / weight_sum);
        } else {
            out.push(interp_series(distances, elevations, center_s));
        }
    }

    out
}

/// Interpolates longitude along the shortest arc across the ±180° antimeridian.
fn lerp_longitude_deg(lon0_deg: f64, lon1_deg: f64, t: f64) -> f64 {
    let mut delta = lon1_deg - lon0_deg;
    if delta > 180.0 {
        delta -= 360.0;
    } else if delta < -180.0 {
        delta += 360.0;
    }
    let mut lon = lon0_deg + t * delta;
    if lon > 180.0 {
        lon -= 360.0;
    } else if lon < -180.0 {
        lon += 360.0;
    }
    lon
}

fn interp_series(distances: &[f64], values: &[f64], target_s: f64) -> f64 {
    if distances.is_empty() || values.is_empty() {
        return 0.0;
    }
    if !target_s.is_finite() || target_s <= distances[0] {
        return values[0];
    }
    let last = distances.len() - 1;
    if target_s >= distances[last] {
        return values[last];
    }
    let idx = distances.partition_point(|&d| d < target_s);
    let i0 = idx.saturating_sub(1);
    let i1 = idx.min(last);
    let ds = distances[i1] - distances[i0];
    if ds <= 1e-9 {
        return values[i1];
    }
    let t = ((target_s - distances[i0]) / ds).clamp(0.0, 1.0);
    values[i0] + t * (values[i1] - values[i0])
}

/// Applies forward and backward Lipschitz grade-rate clamping and averages the
/// two passes. Because the average of two L-Lipschitz sequences remains
/// L-Lipschitz by the triangle inequality, the output strictly satisfies
/// `|g[i] - g[i-1]| <= max_grade_change_per_100m * ds / 100` with zero phase shift.
fn symmetric_curvature_clamp(
    distances: &[f64],
    grades: &[f64],
    max_grade_change_per_100m: f64,
) -> Vec<f64> {
    let n = grades.len();
    if n <= 1 {
        return grades.to_vec();
    }

    let mut forward = grades.to_vec();
    for i in 1..n {
        let ds = (distances[i] - distances[i - 1]).max(0.0);
        let max_delta = max_grade_change_per_100m * (ds / 100.0);
        let min_allowed = forward[i - 1] - max_delta;
        let max_allowed = forward[i - 1] + max_delta;
        forward[i] = forward[i].clamp(min_allowed, max_allowed);
    }

    let mut backward = grades.to_vec();
    for i in (0..n - 1).rev() {
        let ds = (distances[i + 1] - distances[i]).max(0.0);
        let max_delta = max_grade_change_per_100m * (ds / 100.0);
        let min_allowed = backward[i + 1] - max_delta;
        let max_allowed = backward[i + 1] + max_delta;
        backward[i] = backward[i].clamp(min_allowed, max_allowed);
    }

    forward
        .into_iter()
        .zip(backward)
        .map(|(f, b)| 0.5 * (f + b))
        .collect()
}

/// Detects sustained climbs averaging >= 3.0% over at least 300 m, tolerating
/// brief flat/rolling transitions up to 100 m before ending the climb at its crest.
pub fn detect_climbs(points: &[RoutePoint]) -> Vec<ClimbSegment> {
    const MIN_START_GRADE_PCT: f64 = 2.0;
    const MIN_AVG_GRADE_PCT: f64 = 3.0;
    const MIN_LENGTH_METERS: f64 = 300.0;
    const MAX_FLAT_GAP_METERS: f64 = 100.0;

    let mut climbs = Vec::new();
    let mut in_climb = false;
    let mut start_idx = 0usize;
    let mut last_steep_idx = 0usize;

    let maybe_emit = |climbs: &mut Vec<ClimbSegment>, s_idx: usize, e_idx: usize| {
        if e_idx <= s_idx {
            return;
        }
        let start_d = points[s_idx].distance_meters;
        let end_d = points[e_idx].distance_meters;
        let length_meters = end_d - start_d;
        if length_meters < MIN_LENGTH_METERS {
            return;
        }
        let elev_gain =
            points[e_idx].smoothed_elevation_meters - points[s_idx].smoothed_elevation_meters;
        let avg_grade_percent = (elev_gain / length_meters) * 100.0;
        if avg_grade_percent < MIN_AVG_GRADE_PCT {
            return;
        }
        let max_grade_percent = points[s_idx..=e_idx]
            .iter()
            .map(|p| p.grade_percent)
            .fold(f64::NEG_INFINITY, f64::max);

        climbs.push(ClimbSegment {
            index: (climbs.len() + 1) as u16,
            start_distance_meters: start_d,
            end_distance_meters: end_d,
            length_meters,
            elevation_gain_meters: elev_gain,
            avg_grade_percent,
            max_grade_percent,
        });
    };

    for (i, pt) in points.iter().enumerate() {
        let is_climbing = pt.grade_percent >= MIN_START_GRADE_PCT;
        if !in_climb {
            if is_climbing {
                in_climb = true;
                start_idx = i;
                last_steep_idx = i;
            }
        } else if is_climbing {
            last_steep_idx = i;
        } else if pt.distance_meters - points[last_steep_idx].distance_meters > MAX_FLAT_GAP_METERS
        {
            maybe_emit(&mut climbs, start_idx, last_steep_idx);
            in_climb = false;
        }
    }

    if in_climb {
        maybe_emit(&mut climbs, start_idx, last_steep_idx);
    }

    climbs
}

impl ConditionedRoute {
    /// Binary-search + linear interpolation of route state at `distance_meters`
    /// (clamped to `[0, total_distance_meters]`). Non-finite inputs safely fall
    /// back to the route start.
    pub fn sample_at_distance(&self, distance_meters: f64) -> RoutePoint {
        if self.points.is_empty() {
            return RoutePoint {
                distance_meters: 0.0,
                latitude_deg: 0.0,
                longitude_deg: 0.0,
                raw_elevation_meters: 0.0,
                smoothed_elevation_meters: 0.0,
                grade_percent: 0.0,
                heading_deg: 0.0,
            };
        }
        let safe_distance = if distance_meters.is_finite() {
            distance_meters
        } else {
            0.0
        };
        let clamped = safe_distance.clamp(0.0, self.total_distance_meters.max(0.0));
        if self.points.len() == 1 || clamped <= self.points[0].distance_meters {
            return self.points[0].clone();
        }
        let last_idx = self.points.len() - 1;
        if clamped >= self.points[last_idx].distance_meters {
            return self.points[last_idx].clone();
        }

        let idx = self.points.partition_point(|p| p.distance_meters < clamped);
        let i0 = idx.saturating_sub(1);
        let i1 = idx.min(last_idx);
        let p0 = &self.points[i0];
        let p1 = &self.points[i1];
        let ds = p1.distance_meters - p0.distance_meters;
        let t = if ds <= 1e-9 {
            0.0
        } else {
            ((clamped - p0.distance_meters) / ds).clamp(0.0, 1.0)
        };

        // Shortest-arc heading interpolation across the 359 -> 1 degree wrap.
        let mut d_heading = p1.heading_deg - p0.heading_deg;
        if d_heading > 180.0 {
            d_heading -= 360.0;
        } else if d_heading < -180.0 {
            d_heading += 360.0;
        }
        let heading_deg = (p0.heading_deg + t * d_heading + 360.0) % 360.0;

        RoutePoint {
            distance_meters: clamped,
            latitude_deg: p0.latitude_deg + t * (p1.latitude_deg - p0.latitude_deg),
            longitude_deg: lerp_longitude_deg(p0.longitude_deg, p1.longitude_deg, t),
            raw_elevation_meters: p0.raw_elevation_meters
                + t * (p1.raw_elevation_meters - p0.raw_elevation_meters),
            smoothed_elevation_meters: p0.smoothed_elevation_meters
                + t * (p1.smoothed_elevation_meters - p0.smoothed_elevation_meters),
            grade_percent: p0.grade_percent + t * (p1.grade_percent - p0.grade_percent),
            heading_deg,
        }
    }

    /// Stage 2 spatial lookahead: cosine-weighted (Hann-window) average grade
    /// centered at `distance_meters + lookahead_meters` across `±window_half_meters`.
    pub fn sample_lookahead_grade(
        &self,
        distance_meters: f64,
        lookahead_meters: f64,
        window_half_meters: f64,
    ) -> f64 {
        let base_d = if distance_meters.is_finite() {
            distance_meters
        } else {
            0.0
        };
        let ahead = if lookahead_meters.is_finite() {
            lookahead_meters.max(0.0)
        } else {
            0.0
        };
        let half_w = if window_half_meters.is_finite() {
            window_half_meters.max(0.0)
        } else {
            0.0
        };
        let center = (base_d + ahead).clamp(0.0, self.total_distance_meters.max(0.0));
        if half_w <= 1e-6 {
            return self.sample_at_distance(center).grade_percent;
        }

        const NUM_SAMPLES: usize = 9;
        let mut weight_sum = 0.0;
        let mut grade_sum = 0.0;
        for i in 0..NUM_SAMPLES {
            let u = -1.0 + 2.0 * (i as f64) / ((NUM_SAMPLES - 1) as f64); // [-1, 1]
            let weight = 0.5 * (1.0 + (std::f64::consts::PI * u).cos());
            if weight <= 1e-9 {
                continue;
            }
            let s = (center + u * half_w).clamp(0.0, self.total_distance_meters.max(0.0));
            grade_sum += weight * self.sample_at_distance(s).grade_percent;
            weight_sum += weight;
        }

        if weight_sum <= 1e-9 {
            self.sample_at_distance(center).grade_percent
        } else {
            grade_sum / weight_sum
        }
    }
}
