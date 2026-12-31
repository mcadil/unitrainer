//! Strava API v3 connector aligned with 2026 developer subscription / athlete-tier
//! policies and 2027 header-token authentication rules (no tokens in query strings).

use crate::http::{
    build_multipart_body, ensure_success, form_urlencode, ConnectorError, HttpClient, HttpRequest,
};
use serde::{Deserialize, Serialize};
use std::fmt;

/// OAuth2 token bundle returned by Strava token exchange and refresh endpoints.
/// Implements redacted `Debug` so secrets are never written to logs.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StravaTokenSet {
    pub access_token: String,
    pub refresh_token: String,
    pub expires_at: i64,
    #[serde(default)]
    pub token_type: String,
}

impl fmt::Debug for StravaTokenSet {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("StravaTokenSet")
            .field("access_token", &"[REDACTED]")
            .field("refresh_token", &"[REDACTED]")
            .field("expires_at", &self.expires_at)
            .field("token_type", &self.token_type)
            .finish()
    }
}

/// Upload status payload returned by `/api/v3/uploads` and polling endpoints.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StravaUploadStatus {
    pub id: i64,
    pub status: String,
    pub error: Option<String>,
    pub activity_id: Option<i64>,
}

/// Strava API v3 client using strict `Authorization: Bearer` headers and RFC 6749 bodies.
pub struct StravaConnector {
    pub base_url: String,
    pub client_id: String,
    pub client_secret: String,
}

impl fmt::Debug for StravaConnector {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("StravaConnector")
            .field("base_url", &self.base_url)
            .field("client_id", &self.client_id)
            .field("client_secret", &"[REDACTED]")
            .finish()
    }
}

impl StravaConnector {
    pub fn new(client_id: impl Into<String>, client_secret: impl Into<String>) -> Self {
        Self {
            base_url: "https://www.strava.com".into(),
            client_id: client_id.into(),
            client_secret: client_secret.into(),
        }
    }

    /// Builds the browser OAuth2 authorization URL.
    pub fn authorization_url(&self, redirect_uri: &str, state: &str) -> String {
        format!(
            "{}/oauth/authorize?client_id={}&response_type=code&redirect_uri={}&approval_prompt=auto&scope=read,activity:read_all,activity:write&state={}",
            self.base_url.trim_end_matches('/'),
            form_urlencode(&self.client_id),
            form_urlencode(redirect_uri),
            form_urlencode(state)
        )
    }

    /// Exchanges an authorization code for access + refresh tokens using form body.
    pub fn exchange_code_for_token(
        &self,
        http: &dyn HttpClient,
        code: &str,
    ) -> Result<StravaTokenSet, ConnectorError> {
        let body = format!(
            "client_id={}&client_secret={}&code={}&grant_type=authorization_code",
            form_urlencode(&self.client_id),
            form_urlencode(&self.client_secret),
            form_urlencode(code),
        );
        let req = HttpRequest {
            method: "POST".into(),
            url: format!("{}/oauth/token", self.base_url.trim_end_matches('/')),
            headers: vec![(
                "Content-Type".into(),
                "application/x-www-form-urlencoded".into(),
            )],
            body: body.into_bytes(),
        };
        let resp = ensure_success(http.send(req)?)?;
        serde_json::from_slice(&resp.body)
            .map_err(|err| ConnectorError::ResponseParse(err.to_string()))
    }

    /// Refreshes an expired access token. Includes `refresh_token` in the RFC 6749
    /// form body AND in the `Authorization: Bearer` header (zero tokens in query URL).
    pub fn refresh_token(
        &self,
        http: &dyn HttpClient,
        refresh_token: &str,
    ) -> Result<StravaTokenSet, ConnectorError> {
        let body = format!(
            "client_id={}&client_secret={}&refresh_token={}&grant_type=refresh_token",
            form_urlencode(&self.client_id),
            form_urlencode(&self.client_secret),
            form_urlencode(refresh_token),
        );
        let req = HttpRequest {
            method: "POST".into(),
            url: format!("{}/oauth/token", self.base_url.trim_end_matches('/')),
            headers: vec![
                ("Authorization".into(), format!("Bearer {refresh_token}")),
                (
                    "Content-Type".into(),
                    "application/x-www-form-urlencoded".into(),
                ),
            ],
            body: body.into_bytes(),
        };
        let resp = ensure_success(http.send(req)?)?;
        serde_json::from_slice(&resp.body)
            .map_err(|err| ConnectorError::ResponseParse(err.to_string()))
    }

    /// Revokes app access (`POST /oauth/deauthorize`) with bearer header auth.
    pub fn revoke_token(
        &self,
        http: &dyn HttpClient,
        access_token: &str,
    ) -> Result<(), ConnectorError> {
        let req = HttpRequest {
            method: "POST".into(),
            url: format!("{}/oauth/deauthorize", self.base_url.trim_end_matches('/')),
            headers: vec![("Authorization".into(), format!("Bearer {access_token}"))],
            body: Vec::new(),
        };
        let _ = ensure_success(http.send(req)?)?;
        Ok(())
    }

    /// Uploads a `.fit` or `.gpx` activity via multipart `POST /api/v3/uploads`,
    /// tagging `trainer=1` so indoor rides classify properly on Strava.
    pub fn upload_activity(
        &self,
        http: &dyn HttpClient,
        access_token: &str,
        name: &str,
        data_type: &str,
        filename: &str,
        file_bytes: &[u8],
    ) -> Result<StravaUploadStatus, ConnectorError> {
        let (boundary, body) = build_multipart_body(
            "----CyklotrenazerStravaBoundary",
            &[
                ("data_type", data_type),
                ("name", name),
                ("sport_type", "VirtualRide"),
                ("trainer", "1"),
            ],
            "file",
            filename,
            "application/octet-stream",
            file_bytes,
        );
        let req = HttpRequest {
            method: "POST".into(),
            url: format!("{}/api/v3/uploads", self.base_url.trim_end_matches('/')),
            headers: vec![
                ("Authorization".into(), format!("Bearer {access_token}")),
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

    /// Polls upload processing state (`GET /api/v3/uploads/{upload_id}`).
    pub fn poll_upload_status(
        &self,
        http: &dyn HttpClient,
        access_token: &str,
        upload_id: i64,
    ) -> Result<StravaUploadStatus, ConnectorError> {
        let req = HttpRequest {
            method: "GET".into(),
            url: format!(
                "{}/api/v3/uploads/{upload_id}",
                self.base_url.trim_end_matches('/')
            ),
            headers: vec![("Authorization".into(), format!("Bearer {access_token}"))],
            body: Vec::new(),
        };
        let resp = ensure_success(http.send(req)?)?;
        serde_json::from_slice(&resp.body)
            .map_err(|err| ConnectorError::ResponseParse(err.to_string()))
    }

    /// Downloads a saved Strava route as GPX XML (`GET /api/v3/routes/{route_id}/export_gpx`).
    pub fn download_route_gpx(
        &self,
        http: &dyn HttpClient,
        access_token: &str,
        route_id: u64,
    ) -> Result<String, ConnectorError> {
        let req = HttpRequest {
            method: "GET".into(),
            url: format!(
                "{}/api/v3/routes/{route_id}/export_gpx",
                self.base_url.trim_end_matches('/')
            ),
            headers: vec![("Authorization".into(), format!("Bearer {access_token}"))],
            body: Vec::new(),
        };
        let resp = ensure_success(http.send(req)?)?;
        resp.text()
    }
}
