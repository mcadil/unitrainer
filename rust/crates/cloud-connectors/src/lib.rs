//! Trait-based HTTP cloud connectors for Strava API v3, Garmin Connect Personal
//! API (read-only), and Intervals.icu.

pub mod garmin;
pub mod http;
pub mod intervals;
pub mod strava;

pub use garmin::{
    GarminActivitySummary, GarminPersonalConnector, GarminPersonalToken, GarminStarterPushPlan,
};
pub use http::{
    build_multipart_body, sanitize_multipart_token, ConnectorError, HttpClient, HttpRequest,
    HttpResponse,
};
pub use intervals::{
    IntervalsAuth, IntervalsIcuConnector, IntervalsPlannedWorkout, IntervalsUploadResult,
};
pub use strava::{StravaConnector, StravaTokenSet, StravaUploadStatus};
