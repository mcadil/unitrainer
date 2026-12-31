//! Intervals.icu open API connector for immediate `.fit` activity upload and
//! planned workout sync.

use crate::http::{
    base64_encode, build_multipart_body, ensure_success, form_urlencode, ConnectorError,
    HttpClient, HttpRequest,
};
use serde::{Deserialize, Serialize};

/// Planned workout event retrieved from Intervals.icu.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IntervalsPlannedWorkout {
    pub id: i64,
    pub name: String,
    pub start_date_local: String,
    pub description: Option<String>,
}

/// Upload receipt returned by Intervals.icu activity import.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IntervalsUploadResult {
    pub id: String,
    pub name: Option<String>,
}

/// Authentication mode supported by Intervals.icu REST API.
#[derive(Clone)]
pub enum IntervalsAuth<'a> {
    /// Personal API key encoded as HTTP Basic `API_KEY:<key>`.
    ApiKey(&'a str),
    /// OAuth2 access token sent as `Authorization: Bearer <token>`.
    Bearer(&'a str),
}

impl IntervalsAuth<'_> {
    fn to_header_value(&self) -> String {
        match self {
            Self::ApiKey(key) => {
                let creds = format!("API_KEY:{key}");
                format!("Basic {}", base64_encode(creds.as_bytes()))
            }
            Self::Bearer(token) => format!("Bearer {token}"),
        }
    }
}

/// Client for Intervals.icu REST API (`https://intervals.icu/api/v1`).
pub struct IntervalsIcuConnector {
    pub base_url: String,
    pub athlete_id: String,
}

impl IntervalsIcuConnector {
    pub fn new(athlete_id: impl Into<String>) -> Self {
        Self {
            base_url: "https://intervals.icu/api/v1".into(),
            athlete_id: athlete_id.into(),
        }
    }

    /// Uploads a `.fit` activity using personal API key Basic auth (`API_KEY:<key>`).
    pub fn upload_fit_activity(
        &self,
        http: &dyn HttpClient,
        api_key: &str,
        filename: &str,
        fit_bytes: &[u8],
    ) -> Result<IntervalsUploadResult, ConnectorError> {
        self.upload_fit_activity_with_auth(
            http,
            IntervalsAuth::ApiKey(api_key),
            filename,
            fit_bytes,
        )
    }

    /// Uploads a `.fit` activity via multipart POST using either Basic API key or OAuth Bearer auth.
    pub fn upload_fit_activity_with_auth(
        &self,
        http: &dyn HttpClient,
        auth: IntervalsAuth<'_>,
        filename: &str,
        fit_bytes: &[u8],
    ) -> Result<IntervalsUploadResult, ConnectorError> {
        let (boundary, body) = build_multipart_body(
            "----CyklotrenazerIntervalsBoundary",
            &[],
            "file",
            filename,
            "application/octet-stream",
            fit_bytes,
        );
        let req = HttpRequest {
            method: "POST".into(),
            url: format!(
                "{}/athlete/{}/activities",
                self.base_url.trim_end_matches('/'),
                form_urlencode(&self.athlete_id)
            ),
            headers: vec![
                ("Authorization".into(), auth.to_header_value()),
                (
                    "Content-Type".into(),
                    format!("multipart/form-data; boundary={boundary}"),
                ),
            ],
            body,
        };
        let resp = ensure_success(http.send(req)?)?;
        serde_json::from_slice(&resp.body)
            .map_err(|err| ConnectorError::ResponseParse(err.to_string()))
    }

    /// Fetches planned workout calendar events using personal API key Basic auth (`API_KEY:<key>`).
    pub fn fetch_planned_workouts(
        &self,
        http: &dyn HttpClient,
        api_key: &str,
        oldest_iso: &str,
        newest_iso: &str,
    ) -> Result<Vec<IntervalsPlannedWorkout>, ConnectorError> {
        self.fetch_planned_workouts_with_auth(
            http,
            IntervalsAuth::ApiKey(api_key),
            oldest_iso,
            newest_iso,
        )
    }

    /// Fetches planned workout calendar events between `oldest_iso` and `newest_iso` (`YYYY-MM-DD`).
    pub fn fetch_planned_workouts_with_auth(
        &self,
        http: &dyn HttpClient,
        auth: IntervalsAuth<'_>,
        oldest_iso: &str,
        newest_iso: &str,
    ) -> Result<Vec<IntervalsPlannedWorkout>, ConnectorError> {
        let req = HttpRequest {
            method: "GET".into(),
            url: format!(
                "{}/athlete/{}/events?oldest={}&newest={}&category=WORKOUT",
                self.base_url.trim_end_matches('/'),
                form_urlencode(&self.athlete_id),
                form_urlencode(oldest_iso),
                form_urlencode(newest_iso)
            ),
            headers: vec![("Authorization".into(), auth.to_header_value())],
            body: Vec::new(),
        };
        let resp = ensure_success(http.send(req)?)?;
        serde_json::from_slice(&resp.body)
            .map_err(|err| ConnectorError::ResponseParse(err.to_string()))
    }
}
