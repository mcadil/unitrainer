//! GPX 1.1 XML writer with Garmin `TrackPointExtension` (`hr`, `cad`) and
//! top-level `<power>` under `<extensions>`.

use crate::fit_writer::ExportError;
use chrono::{DateTime, Utc};
use core_domain::RecordedRide;

/// Exports a [`RecordedRide`] to valid GPX 1.1 XML.
///
/// Samples missing finite GPS coordinates are skipped instead of fabricating
/// `(0, 0)` Null Island points; if zero valid GPS trackpoints exist, returns
/// [`ExportError::NoGpsCoordinates`].
///
/// Power is emitted directly under `<extensions>` (per GPX 1.1 / Strava
/// convention) rather than inside Garmin's `TrackPointExtension/v1` schema.
pub fn encode_gpx_str(ride: &RecordedRide) -> Result<String, ExportError> {
    if ride.samples.is_empty() {
        return Err(ExportError::EmptyRide);
    }

    let valid_samples: Vec<_> = ride
        .samples
        .iter()
        .filter(|s| {
            matches!(
                (s.latitude_deg, s.longitude_deg),
                (Some(lat), Some(lon))
                    if lat.is_finite()
                        && lon.is_finite()
                        && (-90.0..=90.0).contains(&lat)
                        && (-180.0..=180.0).contains(&lon)
            )
        })
        .collect();

    if valid_samples.is_empty() {
        return Err(ExportError::NoGpsCoordinates);
    }

    let mut xml = String::with_capacity(512 + valid_samples.len() * 190);
    let escaped_name = quick_xml::escape::escape(&ride.name);
    let start_iso = format_rfc3339(ride.summary.start_timestamp_ms);

    xml.push_str("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
    xml.push_str(
        "<gpx version=\"1.1\" creator=\"Cyklotrenazer\" \
         xmlns=\"http://www.topografix.com/GPX/1/1\" \
         xmlns:gpxtpx=\"http://www.garmin.com/xmlschemas/TrackPointExtension/v1\">\n",
    );
    xml.push_str("  <metadata>\n");
    xml.push_str(&format!("    <name>{escaped_name}</name>\n"));
    xml.push_str(&format!("    <time>{start_iso}</time>\n"));
    xml.push_str("  </metadata>\n");
    xml.push_str("  <trk>\n");
    xml.push_str(&format!("    <name>{escaped_name}</name>\n"));
    xml.push_str("    <type>cycling</type>\n");
    xml.push_str("    <trkseg>\n");

    for sample in valid_samples {
        let lat = sample.latitude_deg.unwrap_or_default();
        let lon = sample.longitude_deg.unwrap_or_default();
        let ts_iso = format_rfc3339(sample.timestamp_ms);

        xml.push_str(&format!(
            "      <trkpt lat=\"{lat:.7}\" lon=\"{lon:.7}\">\n"
        ));
        if sample.elevation_meters.is_finite() {
            xml.push_str(&format!(
                "        <ele>{:.2}</ele>\n",
                sample.elevation_meters
            ));
        }
        xml.push_str(&format!("        <time>{ts_iso}</time>\n"));

        let has_power = sample.power_watts.is_finite() && sample.power_watts >= 0.0;
        let valid_cad = sample.cadence_rpm.filter(|c| c.is_finite() && *c >= 0.0);
        let has_tpx = sample.heart_rate_bpm.is_some() || valid_cad.is_some();

        if has_power || has_tpx {
            xml.push_str("        <extensions>\n");
            if has_power {
                xml.push_str(&format!(
                    "          <power>{:.0}</power>\n",
                    sample.power_watts
                ));
            }
            if has_tpx {
                xml.push_str("          <gpxtpx:TrackPointExtension>\n");
                if let Some(hr) = sample.heart_rate_bpm {
                    xml.push_str(&format!("            <gpxtpx:hr>{hr}</gpxtpx:hr>\n"));
                }
                if let Some(cad) = valid_cad {
                    xml.push_str(&format!("            <gpxtpx:cad>{cad:.0}</gpxtpx:cad>\n"));
                }
                xml.push_str("          </gpxtpx:TrackPointExtension>\n");
            }
            xml.push_str("        </extensions>\n");
        }

        xml.push_str("      </trkpt>\n");
    }

    xml.push_str("    </trkseg>\n");
    xml.push_str("  </trk>\n");
    xml.push_str("</gpx>\n");
    Ok(xml)
}

fn format_rfc3339(timestamp_ms: i64) -> String {
    DateTime::<Utc>::from_timestamp_millis(timestamp_ms)
        .unwrap_or(DateTime::<Utc>::UNIX_EPOCH)
        .to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
}
