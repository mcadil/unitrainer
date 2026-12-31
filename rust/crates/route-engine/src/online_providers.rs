//! Request builders and share-URL parsers for compliant third-party routing
//! and elevation APIs.
//!
//! **Google Maps ToS Compliance**: `GoogleMapsLinkParser` only extracts user-provided
//! waypoint coordinates from pasted Google Maps URLs or exported KML `<coordinates>`
//! tags. Route geometry and elevation profiles are always requested from OpenStreetMap
//! (BRouter/Valhalla) or Mapy.com rather than scraping or storing restricted Google Maps
//! tiles or elevation data.

use crate::conditioning::RouteError;
use quick_xml::events::Event;
use quick_xml::Reader;
use serde::{Deserialize, Serialize};

/// Waypoint coordinate pair in WGS-84 decimal degrees.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Waypoint {
    pub latitude_deg: f64,
    pub longitude_deg: f64,
}

/// Cycling routing profiles supported by the Mapy.com REST API v1.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum MapyComProfile {
    RoadBike,
    MountainBike,
}

impl MapyComProfile {
    fn as_api_param(self) -> &'static str {
        match self {
            Self::RoadBike => "bike_road",
            Self::MountainBike => "bike_mountain",
        }
    }
}

/// Serializable HTTP request description produced by routing builders so any
/// platform HTTP client can execute it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProviderHttpRequest {
    pub method: String,
    pub url: String,
    pub headers: Vec<(String, String)>,
    pub body: Option<String>,
}

/// Request builder and share-URL parser for Mapy.com REST API v1.
pub struct MapyComRoutingRequest;

impl MapyComRoutingRequest {
    /// Maximum number of points allowed per Mapy.com `/v1/elevation` request.
    pub const MAX_ELEVATION_BATCH: usize = 256;

    /// Builds a `GET /v1/routing/route` request for road or MTB cycling.
    /// Passes the API key in the `X-Mapy-Api-Key` header rather than the query string.
    pub fn build_route_request(
        waypoints: &[Waypoint],
        profile: MapyComProfile,
        api_key: &str,
    ) -> Result<ProviderHttpRequest, RouteError> {
        if waypoints.len() < 2 {
            return Err(RouteError::TooFewPoints(waypoints.len()));
        }
        let start = waypoints[0];
        let end = waypoints[waypoints.len() - 1];
        let mut query = format!(
            "start={:.6},{:.6}&end={:.6},{:.6}&routeType={}&format=geojson",
            start.longitude_deg,
            start.latitude_deg,
            end.longitude_deg,
            end.latitude_deg,
            profile.as_api_param()
        );
        if waypoints.len() > 2 {
            let via: Vec<String> = waypoints[1..waypoints.len() - 1]
                .iter()
                .map(|w| format!("{:.6},{:.6}", w.longitude_deg, w.latitude_deg))
                .collect();
            query.push_str("&waypoints=");
            query.push_str(&via.join(";"));
        }

        Ok(ProviderHttpRequest {
            method: "GET".into(),
            url: format!("https://api.mapy.cz/v1/routing/route?{query}"),
            headers: vec![("X-Mapy-Api-Key".into(), api_key.into())],
            body: None,
        })
    }

    /// Splits an arbitrary slice of waypoints into batches of at most 256 points
    /// targeting `GET /v1/elevation`.
    pub fn build_elevation_batches(points: &[Waypoint], api_key: &str) -> Vec<ProviderHttpRequest> {
        points
            .chunks(Self::MAX_ELEVATION_BATCH)
            .map(|chunk| {
                let positions: Vec<String> = chunk
                    .iter()
                    .map(|p| format!("{:.6},{:.6}", p.longitude_deg, p.latitude_deg))
                    .collect();
                ProviderHttpRequest {
                    method: "GET".into(),
                    url: format!(
                        "https://api.mapy.cz/v1/elevation?positions={}",
                        positions.join(";")
                    ),
                    headers: vec![("X-Mapy-Api-Key".into(), api_key.into())],
                    body: None,
                }
            })
            .collect()
    }

    /// Extracts waypoints from a Mapy.com share URL containing `x`/`y` parameters
    /// (e.g., `https://mapy.com/en/turisticka?x=14.4378&y=50.0755&z=13`) or `start`/`end`.
    pub fn parse_share_url(url: &str) -> Result<Vec<Waypoint>, RouteError> {
        let query = url.split('?').nth(1).unwrap_or("");
        let query = query.split('#').next().unwrap_or("");
        let mut x: Option<f64> = None;
        let mut y: Option<f64> = None;
        let mut points = Vec::new();

        for pair in query.split('&') {
            let Some((key, val)) = pair.split_once('=') else {
                continue;
            };
            let decoded = percent_decode(val);
            match key {
                "x" => x = decoded.parse::<f64>().ok(),
                "y" => y = decoded.parse::<f64>().ok(),
                "start" | "end" | "rc" => {
                    if let Some((lon_s, lat_s)) = decoded.split_once(',') {
                        if let (Ok(lon), Ok(lat)) = (lon_s.parse::<f64>(), lat_s.parse::<f64>()) {
                            if is_valid_lat_lon(lat, lon) {
                                points.push(Waypoint {
                                    latitude_deg: lat,
                                    longitude_deg: lon,
                                });
                            }
                        }
                    }
                }
                _ => {}
            }
        }

        if points.is_empty() {
            if let (Some(lon), Some(lat)) = (x, y) {
                if is_valid_lat_lon(lat, lon) {
                    points.push(Waypoint {
                        latitude_deg: lat,
                        longitude_deg: lon,
                    });
                }
            }
        }

        if points.is_empty() {
            return Err(RouteError::LinkParse(
                "no valid coordinates found in Mapy.com URL".into(),
            ));
        }
        Ok(points)
    }
}

/// Supported OpenStreetMap cycling routing engines.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum OsmRouterBackend {
    BRouter,
    Valhalla,
}

/// Request builder for BRouter and Valhalla OpenStreetMap cycling profiles.
pub struct OsmRouterRequest;

impl OsmRouterRequest {
    /// Builds a cycling route HTTP request for BRouter (GET GeoJSON) or Valhalla (POST JSON).
    pub fn build(
        backend: OsmRouterBackend,
        base_url: &str,
        waypoints: &[Waypoint],
        profile: &str,
    ) -> Result<ProviderHttpRequest, RouteError> {
        if waypoints.len() < 2 {
            return Err(RouteError::TooFewPoints(waypoints.len()));
        }
        let base = base_url.trim_end_matches('/');
        match backend {
            OsmRouterBackend::BRouter => {
                let lonlats: Vec<String> = waypoints
                    .iter()
                    .map(|w| format!("{:.6},{:.6}", w.longitude_deg, w.latitude_deg))
                    .collect();
                let encoded_profile = percent_encode(profile);
                Ok(ProviderHttpRequest {
                    method: "GET".into(),
                    url: format!(
                        "{base}/brouter?lonlats={}&profile={encoded_profile}&alternativeidx=0&format=geojson",
                        lonlats.join("|")
                    ),
                    headers: Vec::new(),
                    body: None,
                })
            }
            OsmRouterBackend::Valhalla => {
                let locations: Vec<serde_json::Value> = waypoints
                    .iter()
                    .map(|w| {
                        serde_json::json!({
                            "lat": w.latitude_deg,
                            "lon": w.longitude_deg,
                        })
                    })
                    .collect();
                let payload = serde_json::json!({
                    "locations": locations,
                    "costing": profile,
                    "costing_options": {
                        "bicycle": {
                            "bicycle_type": "Road"
                        }
                    },
                    "units": "kilometers"
                });
                Ok(ProviderHttpRequest {
                    method: "POST".into(),
                    url: format!("{base}/route"),
                    headers: vec![("Content-Type".into(), "application/json".into())],
                    body: Some(payload.to_string()),
                })
            }
        }
    }
}

/// Extracts user-supplied waypoint coordinates from Google Maps URLs or KML
/// `<coordinates>` elements so routes can be legally re-routed and elevated via
/// OSM (BRouter/Valhalla) or Mapy.com.
pub struct GoogleMapsLinkParser;

impl GoogleMapsLinkParser {
    /// Parses coordinates from common Google Maps URL formats:
    /// - `/maps/dir/lat1,lon1/lat2,lon2/...`
    /// - `@lat,lon,zoomz`
    /// - `!3dLAT!4dLON` place pins
    /// - `q=lat,lon` or `destination=lat,lon`
    ///
    /// Splits URL components **before** percent-decoding individual values so
    /// encoded delimiters (`%2F`, `%26`, `%3D`) cannot alter structural parsing.
    pub fn parse_url(url: &str) -> Result<Vec<Waypoint>, RouteError> {
        let mut points = Vec::new();
        let without_fragment = url.split('#').next().unwrap_or(url);
        let (path_part, query_part) = match without_fragment.split_once('?') {
            Some((p, q)) => (p, Some(q)),
            None => (without_fragment, None),
        };

        // 1. Directions path segments: /dir/lat,lon/lat,lon/...
        if let Some(after_dir) = path_part.split("/dir/").nth(1) {
            for raw_segment in after_dir.split('/') {
                let segment = percent_decode(raw_segment);
                if segment.starts_with('@') || segment.starts_with("data=") || segment.is_empty() {
                    continue;
                }
                if let Some(wp) = parse_lat_lon_pair(&segment) {
                    points.push(wp);
                }
            }
        }

        // 2. Embedded place markers (!3dLAT!4dLON) inside the path/data segment.
        if points.is_empty() {
            let decoded_path = percent_decode(path_part);
            let mut rest = decoded_path.as_str();
            while let Some(pos) = rest.find("!3d") {
                let after_lat = &rest[pos + 3..];
                if let Some(d4) = after_lat.find("!4d") {
                    let lat_str = &after_lat[..d4];
                    let after_lon = &after_lat[d4 + 3..];
                    let lon_str: String = after_lon
                        .chars()
                        .take_while(|c| c.is_ascii_digit() || *c == '-' || *c == '.')
                        .collect();
                    if let (Ok(lat), Ok(lon)) = (lat_str.parse::<f64>(), lon_str.parse::<f64>()) {
                        if is_valid_lat_lon(lat, lon) {
                            points.push(Waypoint {
                                latitude_deg: lat,
                                longitude_deg: lon,
                            });
                        }
                    }
                    rest = &after_lon[lon_str.len()..];
                } else {
                    break;
                }
            }
        }

        // 3. Query params (q=, destination=, origin=, waypoints=).
        if points.is_empty() {
            if let Some(query) = query_part {
                for pair in query.split('&') {
                    let Some((raw_key, raw_val)) = pair.split_once('=') else {
                        continue;
                    };
                    let key = percent_decode(raw_key);
                    if matches!(
                        key.as_str(),
                        "q" | "ll" | "origin" | "destination" | "waypoints"
                    ) {
                        let val = percent_decode(raw_val);
                        for chunk in val.split('|') {
                            if let Some(wp) = parse_lat_lon_pair(chunk) {
                                points.push(wp);
                            }
                        }
                    }
                }
            }
        }

        // 4. Fallback map center (@lat,lon,zoomz).
        if points.is_empty() {
            if let Some(at) = path_part.split('@').nth(1) {
                let decoded_at = percent_decode(at);
                let parts: Vec<&str> = decoded_at.split(',').collect();
                if parts.len() >= 2 {
                    if let (Ok(lat), Ok(lon)) = (parts[0].parse::<f64>(), parts[1].parse::<f64>()) {
                        if is_valid_lat_lon(lat, lon) {
                            points.push(Waypoint {
                                latitude_deg: lat,
                                longitude_deg: lon,
                            });
                        }
                    }
                }
            }
        }

        if points.is_empty() {
            return Err(RouteError::LinkParse(
                "no valid waypoints found in Google Maps URL".into(),
            ));
        }
        Ok(points)
    }

    /// Parses KML `<coordinates>lon,lat[,ele] ...</coordinates>` tuples using
    /// `quick-xml` so attributes, namespaces, CDATA, and XML entities work cleanly.
    /// (KML uses longitude-first ordering.)
    pub fn parse_kml_coordinates(kml: &str) -> Result<Vec<Waypoint>, RouteError> {
        let mut reader = Reader::from_str(kml);
        let mut points = Vec::new();
        let mut in_coordinates = false;
        let mut buf = String::new();

        loop {
            match reader.read_event() {
                Ok(Event::Start(ref e)) => {
                    if e.local_name().as_ref() == "coordinates" {
                        in_coordinates = true;
                        buf.clear();
                    }
                }
                Ok(Event::Text(e)) if in_coordinates => {
                    buf.push_str(&e.xml10_content());
                }
                Ok(Event::CData(e)) if in_coordinates => {
                    buf.push_str(&e.xml10_content());
                }
                Ok(Event::GeneralRef(e)) if in_coordinates => {
                    let entity = format!("&{};", e.xml10_content());
                    let decoded = quick_xml::escape::unescape(&entity)
                        .map_err(|err| RouteError::LinkParse(err.to_string()))?;
                    buf.push_str(&decoded);
                }
                Ok(Event::End(ref e)) => {
                    if e.local_name().as_ref() == "coordinates" && in_coordinates {
                        in_coordinates = false;
                        for token in buf.split_whitespace() {
                            let mut parts = token.split(',');
                            let (Some(lon_s), Some(lat_s)) = (parts.next(), parts.next()) else {
                                continue;
                            };
                            if let (Ok(lon), Ok(lat)) = (lon_s.parse::<f64>(), lat_s.parse::<f64>())
                            {
                                if is_valid_lat_lon(lat, lon) {
                                    points.push(Waypoint {
                                        latitude_deg: lat,
                                        longitude_deg: lon,
                                    });
                                }
                            }
                        }
                        buf.clear();
                    }
                }
                Ok(Event::Eof) => break,
                Err(err) => return Err(RouteError::LinkParse(err.to_string())),
                _ => {}
            }
        }

        if in_coordinates {
            return Err(RouteError::LinkParse(
                "unclosed <coordinates> tag in KML".into(),
            ));
        }
        if points.is_empty() {
            return Err(RouteError::LinkParse(
                "no valid coordinates found in KML".into(),
            ));
        }
        Ok(points)
    }
}

fn is_valid_lat_lon(lat_deg: f64, lon_deg: f64) -> bool {
    lat_deg.is_finite()
        && lon_deg.is_finite()
        && (-90.0..=90.0).contains(&lat_deg)
        && (-180.0..=180.0).contains(&lon_deg)
}

fn parse_lat_lon_pair(segment: &str) -> Option<Waypoint> {
    let (lat_s, lon_s) = segment.trim().split_once(',')?;
    let lat = lat_s.trim().parse::<f64>().ok()?;
    let lon = lon_s.trim().parse::<f64>().ok()?;
    is_valid_lat_lon(lat, lon).then_some(Waypoint {
        latitude_deg: lat,
        longitude_deg: lon,
    })
}

fn percent_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for byte in input.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(byte as char);
            }
            _ => out.push_str(&format!("%{byte:02X}")),
        }
    }
    out
}

fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(hi), Some(lo)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                out.push((hi << 4) | lo);
                i += 3;
                continue;
            }
        }
        out.push(if bytes[i] == b'+' { b' ' } else { bytes[i] });
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}
