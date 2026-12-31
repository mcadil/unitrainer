//! Route conditioning, climb detection, GPX/FIT import, and compliant external
//! routing request builders.

pub mod conditioning;
pub mod import_fit;
pub mod import_gpx;
pub mod online_providers;

pub use conditioning::{
    bearing_deg, condition_route, detect_climbs, haversine_distance_meters, ClimbSegment,
    ConditionedRoute, PastRideGhostTrace, RawRoutePoint, RouteError, RoutePoint, SmoothingConfig,
};
pub use import_fit::{import_fit_bytes, semicircles_to_degrees, ImportedFit, SEMICIRCLES_TO_DEG};
pub use import_gpx::{import_gpx_str, ImportedGpx};
pub use online_providers::{
    GoogleMapsLinkParser, MapyComProfile, MapyComRoutingRequest, OsmRouterBackend,
    OsmRouterRequest, ProviderHttpRequest, Waypoint,
};
