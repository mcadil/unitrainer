//! Garmin Connect Personal API (Oct 2026 read-only self-service tier) connector
//! plus Starter Tier partner push upgrade hook.

use crate::http::{ensure_success, form_urlencode, ConnectorError, HttpClient, HttpRequest};
use serde::{Deserialize, Serialize};
use std::fmt;

/// 24-hour bearer session token returned when exchanging a Garmin Personal API Key.
/// Implements redacted `Debug` so tokens are never logged.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GarminPersonalToken {
    pub access_token: String,
    pub expires_in_seconds: u64,
}

impl fmt::Debug for GarminPersonalToken {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("GarminPersonalToken")
            .field("access_token", &"[REDACTED]")
            .field("expires_in_seconds", &self.expires_in_seconds)
            .finish()
    }
}

/// Summary metadata for a historical activity returned by Garmin Personal API.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct GarminActivitySummary {
    pub activity_id: String,
    pub name: String,
    pub start_time_iso: String,
    pub distance_meters: f64,
}

/// Upgrade hook documenting the future direct-upload contract once a Starter Tier
/// Garmin Health/Activity partner application is approved.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GarminStarterPushPlan {
    pub partner_tier_approved: bool,
    pub upload_endpoint: String,
    pub required_scope: String,
    pub fallback_ux: String,
}

impl Default for GarminStarterPushPlan {
    fn default() -> Self {
        Self {
            partner_tier_approved: false,
            upload_endpoint: "https://apis.garmin.com/wellness-api/rest/activities/upload".into(),
            required_scope: "ACTIVITY_WRITE".into(),
            fallback_ux: "1-click .fit share/export".into(),
        }
    }
}

/// Client for Garmin Connect Personal API (read-only `.fit` pulls).
pub struct GarminPersonalConnector {
    pub base_url: String,
    pub starter_push_plan: GarminStarterPushPlan,
}

impl Default for GarminPersonalConnector {
    fn default() -> Self {
        Self {
            base_url: "https://apis.garmin.com/personal-api/v1".into(),
            starter_push_plan: GarminStarterPushPlan::default(),
        }
    }
}

impl GarminPersonalConnector {
    /// Exchanges a user's self-service Personal API key for a 24-hour bearer token.
    pub fn exchange_api_key_for_token(
        &self,
        http: &dyn HttpClient,
        api_key: &str,
    ) -> Result<GarminPersonalToken, ConnectorError> {
        let req = HttpRequest {
            method: "POST".into(),
            url: format!("{}/auth/token", self.base_url.trim_end_matches('/')),
            headers: vec![
                ("X-Garmin-Api-Key".into(), api_key.into()),
                ("Content-Type".into(), "application/json".into()),
            ],
            body: Vec::new(),
        };
        let resp = ensure_success(http.send(req)?)?;
        serde_json::from_slice(&resp.body)
            .map_err(|err| ConnectorError::ResponseParse(err.to_string()))
    }

    /// Lists recent activities accessible via the Personal API token.
    pub fn list_activities(
        &self,
        http: &dyn HttpClient,
        bearer_token: &str,
        limit: usize,
    ) -> Result<Vec<GarminActivitySummary>, ConnectorError> {
        let req = HttpRequest {
            method: "GET".into(),
            url: format!(
                "{}/activities?limit={limit}",
                self.base_url.trim_end_matches('/')
            ),
            headers: vec![("Authorization".into(), format!("Bearer {bearer_token}"))],
            body: Vec::new(),
        };
        let resp = ensure_success(http.send(req)?)?;
        serde_json::from_slice(&resp.body)
            .map_err(|err| ConnectorError::ResponseParse(err.to_string()))
    }

    /// Downloads raw `.fit` bytes for a single activity (URL-encoding `activity_id`).
    pub fn download_activity_fit(
        &self,
        http: &dyn HttpClient,
        bearer_token: &str,
        activity_id: &str,
    ) -> Result<Vec<u8>, ConnectorError> {
        let req = HttpRequest {
            method: "GET".into(),
            url: format!(
                "{}/activities/{}/fit",
                self.base_url.trim_end_matches('/'),
                form_urlencode(activity_id)
            ),
            headers: vec![("Authorization".into(), format!("Bearer {bearer_token}"))],
            body: Vec::new(),
        };
        Ok(ensure_success(http.send(req)?)?.body)
    }

    /// Always returns [`ConnectorError::GarminPushUnsupportedOnPersonalTier`] until
    /// Starter Tier partner push access is enabled.
    pub fn upload_activity_fit(&self, _fit_bytes: &[u8]) -> Result<(), ConnectorError> {
        Err(ConnectorError::GarminPushUnsupportedOnPersonalTier)
    }
}
