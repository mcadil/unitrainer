use cloud_connectors::{
    build_multipart_body, ConnectorError, GarminPersonalConnector, HttpClient, HttpRequest,
    HttpResponse, IntervalsAuth, IntervalsIcuConnector, StravaConnector,
};
use std::cell::RefCell;

struct MockHttpClient {
    captured: RefCell<Vec<HttpRequest>>,
    responses: RefCell<Vec<HttpResponse>>,
}

impl MockHttpClient {
    fn new(responses: Vec<HttpResponse>) -> Self {
        Self {
            captured: RefCell::new(Vec::new()),
            responses: RefCell::new(responses),
        }
    }

    fn take_captured(&self) -> Vec<HttpRequest> {
        self.captured.borrow_mut().drain(..).collect()
    }
}

impl HttpClient for MockHttpClient {
    fn send(&self, request: HttpRequest) -> Result<HttpResponse, ConnectorError> {
        self.captured.borrow_mut().push(request);
        let mut queue = self.responses.borrow_mut();
        if queue.is_empty() {
            return Err(ConnectorError::Transport("no mocked response left".into()));
        }
        Ok(queue.remove(0))
    }
}

#[test]
fn multipart_sanitizes_crlf_quotes_and_avoids_boundary_collision() {
    let payload = b"----B\r\nmalicious";
    let (boundary, body) = build_multipart_body(
        "----B",
        &[("name\"evil\r\n", "ok")],
        "file",
        "ride\"\r\n.fit",
        "application/octet-stream",
        payload,
    );
    assert_ne!(boundary, "----B");
    let text = String::from_utf8_lossy(&body);
    assert!(!text.contains("name=\"name\"evil"));
    assert!(!text.contains("filename=\"ride\"\r\n"));
}

#[test]
fn strava_oauth_refresh_body_redacted_debug_and_trainer_flag() {
    let mock = MockHttpClient::new(vec![
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: br#"{"access_token":"secret-acc1","refresh_token":"secret-ref1","expires_at":999999,"token_type":"Bearer"}"#.to_vec(),
        },
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: br#"{"access_token":"secret-acc2","refresh_token":"secret-ref2","expires_at":1000000,"token_type":"Bearer"}"#.to_vec(),
        },
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: vec![],
        },
        HttpResponse {
            status_code: 201,
            headers: vec![],
            body: br#"{"id":42,"status":"processing","error":null,"activity_id":null}"#.to_vec(),
        },
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: br#"{"id":42,"status":"ready","error":null,"activity_id":9001}"#.to_vec(),
        },
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: b"<gpx version=\"1.1\"></gpx>".to_vec(),
        },
    ]);

    let strava = StravaConnector::new("1234", "super-secret");
    assert!(!format!("{strava:?}").contains("super-secret"));

    let tok1 = strava.exchange_code_for_token(&mock, "code-abc").unwrap();
    assert!(!format!("{tok1:?}").contains("secret-acc1"));
    assert!(!format!("{tok1:?}").contains("secret-ref1"));

    let tok2 = strava.refresh_token(&mock, &tok1.refresh_token).unwrap();
    strava.revoke_token(&mock, &tok2.access_token).unwrap();
    strava
        .upload_activity(&mock, "secret-acc2", "Test Ride", "fit", "ride.fit", b"FIT")
        .unwrap();
    strava.poll_upload_status(&mock, "secret-acc2", 42).unwrap();
    let gpx = strava.download_route_gpx(&mock, "secret-acc2", 77).unwrap();
    assert!(gpx.contains("<gpx"));

    let reqs = mock.take_captured();
    assert!(!reqs[1].url.contains("secret-ref1"));
    assert!(reqs[1]
        .headers
        .contains(&("Authorization".into(), "Bearer secret-ref1".into())));
    assert!(String::from_utf8_lossy(&reqs[1].body).contains("refresh_token=secret-ref1"));
    let upload_body = String::from_utf8_lossy(&reqs[3].body);
    assert!(upload_body.contains("name=\"trainer\"\r\n\r\n1\r\n"));
}

#[test]
fn garmin_personal_url_encodes_id_and_redacts_token() {
    let mock = MockHttpClient::new(vec![
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: br#"{"access_token":"g-secret","expires_in_seconds":86400}"#.to_vec(),
        },
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: vec![0x0E, 0x20, 0x01, 0x02],
        },
    ]);

    let garmin = GarminPersonalConnector::default();
    let tok = garmin.exchange_api_key_for_token(&mock, "pk-123").unwrap();
    assert!(!format!("{tok:?}").contains("g-secret"));

    let fit = garmin
        .download_activity_fit(&mock, &tok.access_token, "a/b c")
        .unwrap();
    assert_eq!(fit.len(), 4);
    let reqs = mock.take_captured();
    assert!(reqs[1].url.contains("/activities/a%2Fb%20c/fit"));
    assert_eq!(
        garmin.upload_activity_fit(&fit),
        Err(ConnectorError::GarminPushUnsupportedOnPersonalTier)
    );
}

#[test]
fn intervals_icu_uses_basic_api_key_and_url_encodes_params() {
    let mock = MockHttpClient::new(vec![
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: br#"{"id":"i99","name":"Threshold"}"#.to_vec(),
        },
        HttpResponse {
            status_code: 200,
            headers: vec![],
            body: br#"[{"id":7,"name":"VO2max 5x4","start_date_local":"2026-10-05","description":"Hard"}]"#.to_vec(),
        },
    ]);

    let intervals = IntervalsIcuConnector::new("i12345");
    intervals
        .upload_fit_activity(&mock, "mykey", "ride.fit", b"BYTES")
        .unwrap();
    intervals
        .fetch_planned_workouts_with_auth(
            &mock,
            IntervalsAuth::Bearer("oauth-tok"),
            "2026-10-01&x=1",
            "2026-10-07",
        )
        .unwrap();

    let reqs = mock.take_captured();
    // Basic base64("API_KEY:mykey") = "QVBJX0tFWTpteWtleQ=="
    assert!(reqs[0]
        .headers
        .contains(&("Authorization".into(), "Basic QVBJX0tFWTpteWtleQ==".into())));
    assert!(reqs[1].url.contains("oldest=2026-10-01%26x%3D1"));
    assert!(reqs[1]
        .headers
        .contains(&("Authorization".into(), "Bearer oauth-tok".into())));
}
