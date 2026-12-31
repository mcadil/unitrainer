use crate::conditioning::{RawRoutePoint, RouteError};
use chrono::DateTime;
use quick_xml::events::{BytesStart, Event};
use quick_xml::Reader;

/// Imported GPX document containing route metadata and raw track/route points.
#[derive(Debug, Clone, PartialEq)]
pub struct ImportedGpx {
    pub name: String,
    pub points: Vec<RawRoutePoint>,
}

/// Parses a GPX 1.0/1.1 document string, supporting both `<trkpt>` and `<rtept>`
/// elements along with `<power>` directly under `<extensions>` and Garmin
/// `<gpxtpx:TrackPointExtension>` fields (`hr`, `cad`, and legacy `power`).
///
/// Tracks the XML element stack so `<metadata><author><name>` or `<wpt><name>`
/// never overwrite the `<trk>/<rte>` name, handles `Event::CData`, checks
/// `.is_finite()` on all numeric fields, and validates WGS-84 coordinate bounds.
pub fn import_gpx_str(xml: &str) -> Result<ImportedGpx, RouteError> {
    let mut reader = Reader::from_str(xml);

    let mut name: Option<String> = None;
    let mut metadata_name: Option<String> = None;
    let mut points: Vec<RawRoutePoint> = Vec::new();
    let mut current_point: Option<RawRoutePoint> = None;
    let mut element_stack: Vec<String> = Vec::new();
    let mut text_buf = String::new();

    loop {
        match reader.read_event() {
            Ok(Event::Start(ref e)) => {
                let local = e.local_name();
                let tag = local.as_ref().to_string();
                if matches!(tag.as_str(), "trkpt" | "rtept") {
                    current_point = Some(parse_point_attrs(e)?);
                }
                if matches!(
                    tag.as_str(),
                    "name" | "ele" | "time" | "hr" | "cad" | "power"
                ) {
                    text_buf.clear();
                }
                element_stack.push(tag);
            }
            Ok(Event::Empty(ref e)) => {
                let local = e.local_name();
                if matches!(local.as_ref(), "trkpt" | "rtept") {
                    points.push(parse_point_attrs(e)?);
                }
            }
            Ok(Event::Text(e)) => {
                if element_stack.last().is_some_and(|t| {
                    matches!(t.as_str(), "name" | "ele" | "time" | "hr" | "cad" | "power")
                }) {
                    text_buf.push_str(&e.xml10_content());
                }
            }
            Ok(Event::CData(e)) => {
                if element_stack.last().is_some_and(|t| {
                    matches!(t.as_str(), "name" | "ele" | "time" | "hr" | "cad" | "power")
                }) {
                    text_buf.push_str(&e.xml10_content());
                }
            }
            Ok(Event::GeneralRef(e)) => {
                if element_stack.last().is_some_and(|t| {
                    matches!(t.as_str(), "name" | "ele" | "time" | "hr" | "cad" | "power")
                }) {
                    let entity = format!("&{};", e.xml10_content());
                    let unescaped = quick_xml::escape::unescape(&entity)
                        .map_err(|err| RouteError::GpxParse(err.to_string()))?;
                    text_buf.push_str(&unescaped);
                }
            }
            Ok(Event::End(ref e)) => {
                let local = e.local_name();
                let tag = local.as_ref();
                let parent = if element_stack.len() >= 2 {
                    element_stack
                        .get(element_stack.len() - 2)
                        .map(String::as_str)
                } else {
                    None
                };

                match tag {
                    "trkpt" | "rtept" => {
                        if let Some(pt) = current_point.take() {
                            points.push(pt);
                        }
                    }
                    "name" => {
                        let value = text_buf.trim();
                        if !value.is_empty() {
                            if matches!(parent, Some("trk" | "rte")) && name.is_none() {
                                name = Some(value.to_string());
                            } else if parent == Some("metadata") && metadata_name.is_none() {
                                metadata_name = Some(value.to_string());
                            }
                        }
                        text_buf.clear();
                    }
                    "ele" | "time" | "hr" | "cad" | "power" => {
                        let value = text_buf.trim();
                        if let Some(pt) = current_point.as_mut() {
                            apply_point_field(pt, tag, value);
                        }
                        text_buf.clear();
                    }
                    _ => {}
                }

                if element_stack.last().map(String::as_str) == Some(tag) {
                    element_stack.pop();
                }
            }
            Ok(Event::Eof) => break,
            Err(err) => return Err(RouteError::GpxParse(err.to_string())),
            _ => {}
        }
    }

    if points.is_empty() {
        return Err(RouteError::GpxParse(
            "GPX document contains no <trkpt> or <rtept> points".into(),
        ));
    }

    Ok(ImportedGpx {
        name: name
            .or(metadata_name)
            .unwrap_or_else(|| "Imported GPX Route".into()),
        points,
    })
}

fn parse_point_attrs(element: &BytesStart<'_>) -> Result<RawRoutePoint, RouteError> {
    let mut lat_deg: Option<f64> = None;
    let mut lon_deg: Option<f64> = None;

    for attr in element.attributes() {
        let attr = attr.map_err(|err| RouteError::GpxParse(err.to_string()))?;
        let val = attr
            .normalized_value(quick_xml::XmlVersion::Implicit1_0)
            .map_err(|err| RouteError::GpxParse(err.to_string()))?;
        match attr.key.as_ref() {
            "lat" => {
                lat_deg =
                    Some(val.trim().parse::<f64>().map_err(|err| {
                        RouteError::GpxParse(format!("invalid lat '{val}': {err}"))
                    })?);
            }
            "lon" => {
                lon_deg =
                    Some(val.trim().parse::<f64>().map_err(|err| {
                        RouteError::GpxParse(format!("invalid lon '{val}': {err}"))
                    })?);
            }
            _ => {}
        }
    }

    let latitude_deg =
        lat_deg.ok_or_else(|| RouteError::GpxParse("track point missing lat attribute".into()))?;
    let longitude_deg =
        lon_deg.ok_or_else(|| RouteError::GpxParse("track point missing lon attribute".into()))?;

    if !latitude_deg.is_finite()
        || !longitude_deg.is_finite()
        || !(-90.0..=90.0).contains(&latitude_deg)
        || !(-180.0..=180.0).contains(&longitude_deg)
    {
        return Err(RouteError::GpxParse(format!(
            "track point coordinates out of range: lat={latitude_deg}, lon={longitude_deg}"
        )));
    }

    Ok(RawRoutePoint {
        latitude_deg,
        longitude_deg,
        elevation_meters: 0.0,
        timestamp_ms: None,
        heart_rate_bpm: None,
        cadence_rpm: None,
        power_watts: None,
    })
}

fn apply_point_field(pt: &mut RawRoutePoint, tag: &str, value: &str) {
    match tag {
        "ele" => {
            if let Ok(ele) = value.parse::<f64>() {
                if ele.is_finite() {
                    pt.elevation_meters = ele;
                }
            }
        }
        "time" => {
            if let Ok(dt) = DateTime::parse_from_rfc3339(value) {
                pt.timestamp_ms = Some(dt.timestamp_millis());
            }
        }
        "hr" => {
            if let Ok(hr) = value.parse::<f64>() {
                if hr.is_finite() && (0.0..=255.0).contains(&hr) {
                    pt.heart_rate_bpm = Some(hr.round() as u8);
                }
            }
        }
        "cad" => {
            if let Ok(cad) = value.parse::<f64>() {
                if cad.is_finite() && cad >= 0.0 {
                    pt.cadence_rpm = Some(cad);
                }
            }
        }
        "power" => {
            if let Ok(watts) = value.parse::<f64>() {
                if watts.is_finite() && watts >= 0.0 {
                    pt.power_watts = Some(watts);
                }
            }
        }
        _ => {}
    }
}
