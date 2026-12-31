use route_engine::{
    condition_route, haversine_distance_meters, import_fit_bytes, import_gpx_str,
    semicircles_to_degrees, GoogleMapsLinkParser, MapyComProfile, MapyComRoutingRequest,
    OsmRouterBackend, OsmRouterRequest, RawRoutePoint, SmoothingConfig, Waypoint,
};

fn make_mountain_with_sawtooth_noise() -> Vec<RawRoutePoint> {
    let step_m = 10.0;
    let deg_per_m = 1.0 / 111_195.0;
    let base_lat = 50.0;
    let base_lon = 14.4;
    let mut points = Vec::new();

    for i in 0..=200 {
        let s = i as f64 * step_m;
        let true_ele = if s <= 400.0 {
            300.0
        } else if s <= 1400.0 {
            300.0 + (s - 400.0) * 0.06
        } else {
            360.0 - (s - 1400.0) * 0.05
        };
        let noise = if i % 2 == 0 { 2.5 } else { -2.5 };
        points.push(RawRoutePoint {
            latitude_deg: base_lat + s * deg_per_m,
            longitude_deg: base_lon,
            elevation_meters: true_ele + noise,
            timestamp_ms: Some(1_700_000_000_000 + (i as i64) * 2_000),
            heart_rate_bpm: None,
            cadence_rpm: None,
            power_watts: None,
        });
    }
    points
}

#[test]
fn denoising_sawtooth_bounds_curvature_preserves_peak_and_denoises_endpoints() {
    let mut raw = make_mountain_with_sawtooth_noise();
    // Inject an obvious 20 m GPS spike right on the first point.
    raw[0].elevation_meters = 320.0;
    let cfg = SmoothingConfig::natural();
    let route = condition_route("Sawtooth Pass", "synthetic", &raw, &cfg).expect("valid route");

    // Endpoint spike must be smoothed down instead of pinned to 320 m.
    assert!(
        route.points[0].smoothed_elevation_meters < 312.0,
        "expected denoised start < 312 m, got {}",
        route.points[0].smoothed_elevation_meters
    );

    assert!((route.total_distance_meters - 2000.0).abs() < 5.0);
    for pair in route.points.windows(2) {
        let ds = pair[1].distance_meters - pair[0].distance_meters;
        let max_dg = cfg.max_grade_change_per_100m * (ds / 100.0) + 1e-6;
        let actual_dg = (pair[1].grade_percent - pair[0].grade_percent).abs();
        assert!(actual_dg <= max_dg);
    }

    let peak = route
        .points
        .iter()
        .max_by(|a, b| {
            a.smoothed_elevation_meters
                .total_cmp(&b.smoothed_elevation_meters)
        })
        .expect("non-empty route");
    assert!((peak.distance_meters - 1400.0).abs() <= 25.0);

    // NaN distance/lookahead inputs must never panic.
    let nan_pt = route.sample_at_distance(f64::NAN);
    assert!(nan_pt.distance_meters.is_finite());
    let nan_ahead = route.sample_lookahead_grade(f64::NAN, f64::NAN, f64::NAN);
    assert!(nan_ahead.is_finite());
}

#[test]
fn antimeridian_longitude_interpolation_stays_near_180() {
    let raw = vec![
        RawRoutePoint {
            latitude_deg: 0.0,
            longitude_deg: 179.99,
            elevation_meters: 10.0,
            timestamp_ms: None,
            heart_rate_bpm: None,
            cadence_rpm: None,
            power_watts: None,
        },
        RawRoutePoint {
            latitude_deg: 0.0,
            longitude_deg: -179.99,
            elevation_meters: 10.0,
            timestamp_ms: None,
            heart_rate_bpm: None,
            cadence_rpm: None,
            power_watts: None,
        },
    ];
    let route = condition_route("Dateline", "test", &raw, &SmoothingConfig::natural()).unwrap();
    let mid = route.sample_at_distance(route.total_distance_meters * 0.5);
    assert!(
        mid.longitude_deg.abs() > 179.9,
        "antimeridian midpoint wrapped wrongly to {}",
        mid.longitude_deg
    );
}

#[test]
fn rejects_too_few_points_and_zero_length() {
    let cfg = SmoothingConfig::default();
    assert!(condition_route("Empty", "test", &[], &cfg).is_err());

    let p = RawRoutePoint {
        latitude_deg: 50.0,
        longitude_deg: 14.0,
        elevation_meters: 200.0,
        timestamp_ms: None,
        heart_rate_bpm: None,
        cadence_rpm: None,
        power_watts: None,
    };
    assert!(condition_route("One", "test", std::slice::from_ref(&p), &cfg).is_err());
    assert!(condition_route("ZeroLen", "test", &[p.clone(), p], &cfg).is_err());
}

#[test]
fn parses_gpx_respecting_element_stack_cdata_power_and_inf() {
    let gpx_trk = r#"<?xml version="1.0" encoding="UTF-8"?>
    <gpx version="1.1" creator="Test">
      <metadata><author><name>Should Not Win</name></author></metadata>
      <wpt lat="50.0" lon="14.0"><name>Cafe Stop</name></wpt>
      <trk>
        <name><![CDATA[Alpine & Valley Loop]]></name>
        <trkseg>
          <trkpt lat="50.0755" lon="14.4378">
            <ele>210.5</ele>
            <time>2026-06-01T08:00:00Z</time>
            <extensions>
              <power>245</power>
              <gpxtpx:TrackPointExtension>
                <gpxtpx:hr>142</gpxtpx:hr>
                <gpxtpx:cad>88</gpxtpx:cad>
              </gpxtpx:TrackPointExtension>
            </extensions>
          </trkpt>
          <trkpt lat="50.0855" lon="14.4378">
            <ele>inf</ele>
            <extensions><power>nan</power></extensions>
          </trkpt>
        </trkseg>
      </trk>
    </gpx>"#;

    let imported = import_gpx_str(gpx_trk).expect("valid trk GPX");
    assert_eq!(imported.name, "Alpine & Valley Loop");
    assert_eq!(imported.points.len(), 2);
    assert_eq!(imported.points[0].heart_rate_bpm, Some(142));
    assert_eq!(imported.points[0].cadence_rpm, Some(88.0));
    assert_eq!(imported.points[0].power_watts, Some(245.0));
    // Non-finite elevation/power ignored instead of poisoning route conditioning.
    assert_eq!(imported.points[1].elevation_meters, 0.0);
    assert_eq!(imported.points[1].power_watts, None);

    // Out-of-bounds lat/lon rejected.
    let bad = r#"<gpx><trk><trkseg><trkpt lat="99.0" lon="14.0"/></trkseg></trk></gpx>"#;
    assert!(import_gpx_str(bad).is_err());

    let gpx_rte = r#"<gpx version="1.1"><rte><name>Planned</name>
      <rtept lat="49.1" lon="16.6"><ele>300</ele></rtept>
      <rtept lat="49.2" lon="16.6"><ele>350</ele></rtept>
    </rte></gpx>"#;
    let imported_rte = import_gpx_str(gpx_rte).expect("valid rte GPX");
    assert_eq!(imported_rte.name, "Planned");
    assert!(haversine_distance_meters(49.1, 16.6, 49.2, 16.6) > 10_000.0);
}

#[test]
fn online_providers_and_google_maps_parser_encoded_delimiters_and_kml_attrs() {
    let wps = vec![
        Waypoint {
            latitude_deg: 50.0755,
            longitude_deg: 14.4378,
        },
        Waypoint {
            latitude_deg: 50.0890,
            longitude_deg: 14.4500,
        },
    ];
    let mapy_req = MapyComRoutingRequest::build_route_request(
        &wps,
        MapyComProfile::MountainBike,
        "secret-key",
    )
    .expect("mapy request");
    assert!(mapy_req.url.contains("routeType=bike_mountain"));

    let many: Vec<Waypoint> = (0..300)
        .map(|i| Waypoint {
            latitude_deg: 50.0 + i as f64 * 0.001,
            longitude_deg: 14.0,
        })
        .collect();
    assert_eq!(
        MapyComRoutingRequest::build_elevation_batches(&many, "secret-key").len(),
        2
    );

    let parsed_mapy = MapyComRoutingRequest::parse_share_url(
        "https://mapy.com/en/turisticka?x=14.4378&y=50.0755&z=13",
    )
    .expect("mapy share url");
    assert!((parsed_mapy[0].latitude_deg - 50.0755).abs() < 1e-6);

    let brouter = OsmRouterRequest::build(
        OsmRouterBackend::BRouter,
        "https://brouter.example",
        &wps,
        "fastbike&alt=1",
    )
    .expect("brouter request");
    assert!(brouter.url.contains("profile=fastbike%26alt%3D1"));

    let valhalla = OsmRouterRequest::build(
        OsmRouterBackend::Valhalla,
        "https://valhalla.example/",
        &wps,
        "bicycle",
    )
    .expect("valhalla request");
    assert_eq!(valhalla.method, "POST");

    // Encoded delimiters (%2F) inside query must not break path splitting.
    let gmaps = GoogleMapsLinkParser::parse_url(
        "https://www.google.com/maps/dir/50.0755%2C14.4378/50.0900%2C14.4800?entry=foo%2Fdir%2F0,0",
    )
    .expect("google maps dir url");
    assert_eq!(gmaps.len(), 2);
    assert!((gmaps[0].latitude_deg - 50.0755).abs() < 1e-6);

    let kml = r#"<kml><Placemark><LineString><coordinates id="c1">14.4378,50.0755,210 14.4500,50.0890,250</coordinates></LineString></Placemark></kml>"#;
    let kml_wps = GoogleMapsLinkParser::parse_kml_coordinates(kml).expect("kml coords");
    assert_eq!(kml_wps.len(), 2);
    assert!((kml_wps[0].latitude_deg - 50.0755).abs() < 1e-6);
}

#[test]
fn imports_minimal_fit_activity_with_ghost_trace() {
    let fit_bytes = build_minimal_fit_bytes();
    let imported = import_fit_bytes(&fit_bytes).expect("valid FIT bytes");
    assert_eq!(imported.points.len(), 2);
    assert!((imported.points[0].latitude_deg - semicircles_to_degrees(597_280_000)).abs() < 1e-6);
    assert!((imported.points[1].elevation_meters - 250.0).abs() < 0.5);
    let ghost = imported.ghost_trace.expect("ghost trace extracted");
    assert_eq!(ghost.points.len(), 2);
}

fn fit_crc16(bytes: &[u8]) -> u16 {
    const TABLE: [u16; 16] = [
        0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, 0xA001, 0x6C00, 0x7800,
        0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
    ];
    let mut crc = 0u16;
    for &b in bytes {
        let mut tmp = TABLE[(crc & 0xF) as usize];
        crc = ((crc >> 4) & 0x0FFF) ^ tmp ^ TABLE[(b & 0xF) as usize];
        tmp = TABLE[(crc & 0xF) as usize];
        crc = ((crc >> 4) & 0x0FFF) ^ tmp ^ TABLE[((b >> 4) & 0xF) as usize];
    }
    crc
}

fn build_minimal_fit_bytes() -> Vec<u8> {
    let mut data = Vec::new();
    data.extend_from_slice(&[
        0x40, 0x00, 0x00, 20, 0x00, 0x05, 253, 4, 0x86, 0, 4, 0x85, 1, 4, 0x85, 5, 4, 0x86, 78, 4,
        0x86,
    ]);
    data.push(0x00);
    data.extend_from_slice(&1_000_000_000u32.to_le_bytes());
    data.extend_from_slice(&597_280_000i32.to_le_bytes());
    data.extend_from_slice(&172_000_000i32.to_le_bytes());
    data.extend_from_slice(&0u32.to_le_bytes());
    data.extend_from_slice(&3500u32.to_le_bytes());

    data.push(0x00);
    data.extend_from_slice(&1_000_000_010u32.to_le_bytes());
    data.extend_from_slice(&597_290_000i32.to_le_bytes());
    data.extend_from_slice(&172_000_000i32.to_le_bytes());
    data.extend_from_slice(&8000u32.to_le_bytes());
    data.extend_from_slice(&3750u32.to_le_bytes());

    let mut file = Vec::with_capacity(14 + data.len() + 2);
    file.push(14);
    file.push(0x20);
    file.extend_from_slice(&2141u16.to_le_bytes());
    file.extend_from_slice(&(data.len() as u32).to_le_bytes());
    file.extend_from_slice(b".FIT");
    let hcrc = fit_crc16(&file);
    file.extend_from_slice(&hcrc.to_le_bytes());
    file.extend_from_slice(&data);
    let dcrc = fit_crc16(&data);
    file.extend_from_slice(&dcrc.to_le_bytes());
    file
}
