use crate::model::{FlattenedSegmentKind, PowerTarget, Workout, WorkoutBlock, WorkoutError};
use quick_xml::events::Event;
use quick_xml::Reader;

/// Exports a [`Workout`] to Zwift `.zwo` XML format.
pub fn export_zwo_str(workout: &Workout, ftp_watts: f64) -> Result<String, WorkoutError> {
    if !ftp_watts.is_finite() || ftp_watts <= 0.0 {
        return Err(WorkoutError::InvalidWorkout(format!(
            "ftp_watts must be positive and finite for ZWO export, got {ftp_watts}"
        )));
    }
    workout.validate()?;
    let mut xml = String::new();
    xml.push_str("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
    xml.push_str("<workout_file>\n");
    xml.push_str(&format!("  <name>{}</name>\n", xml_escape(&workout.name)));
    xml.push_str(&format!(
        "  <description>{}</description>\n",
        xml_escape(&workout.description)
    ));
    xml.push_str("  <sportType>bike</sportType>\n");
    xml.push_str("  <workout>\n");

    for seg in workout.flatten() {
        let dur = seg.duration_seconds.round() as u64;
        match seg.kind {
            FlattenedSegmentKind::ErgRamp {
                start_power,
                end_power,
            } => {
                xml.push_str(&format!(
                    "    <Warmup Duration=\"{dur}\" PowerLow=\"{:.4}\" PowerHigh=\"{:.4}\"/>\n",
                    start_power.to_ftp_fraction(ftp_watts),
                    end_power.to_ftp_fraction(ftp_watts)
                ));
            }
            FlattenedSegmentKind::CooldownRamp {
                start_power,
                end_power,
            } => {
                xml.push_str(&format!(
                    "    <Cooldown Duration=\"{dur}\" PowerLow=\"{:.4}\" PowerHigh=\"{:.4}\"/>\n",
                    start_power.to_ftp_fraction(ftp_watts),
                    end_power.to_ftp_fraction(ftp_watts)
                ));
            }
            FlattenedSegmentKind::ErgSteady { power } => {
                let cad_attr = seg
                    .cadence_target_rpm
                    .map(|c| format!(" Cadence=\"{:.0}\"", c))
                    .unwrap_or_default();
                xml.push_str(&format!(
                    "    <SteadyState Duration=\"{dur}\" Power=\"{:.4}\"{cad_attr}/>\n",
                    power.to_ftp_fraction(ftp_watts)
                ));
            }
            FlattenedSegmentKind::RampTestStep { power_watts, .. } => {
                let frac = power_watts / ftp_watts;
                xml.push_str(&format!(
                    "    <SteadyState Duration=\"{dur}\" Power=\"{frac:.4}\"/>\n"
                ));
            }
            FlattenedSegmentKind::FreeRideSlope {
                grade_percent,
                is_ftp_test_block,
            } => {
                let flat_road = if is_ftp_test_block { "0" } else { "1" };
                xml.push_str(&format!(
                    "    <FreeRide Duration=\"{dur}\" FlatRoad=\"{flat_road}\" Grade=\"{grade_percent:.2}\"/>\n"
                ));
            }
        }
    }

    xml.push_str("  </workout>\n");
    xml.push_str("</workout_file>\n");
    Ok(xml)
}

/// Imports a Zwift `.zwo` XML workout string, supporting `Event::CData` and
/// scoping metadata tags to `<workout_file>` and blocks to `<workout>`.
pub fn import_zwo_str(xml: &str) -> Result<Workout, WorkoutError> {
    let mut reader = Reader::from_str(xml);

    let mut name = String::from("Imported ZWO Workout");
    let mut description = String::new();
    let mut blocks = Vec::new();
    let mut stack: Vec<String> = Vec::new();
    let mut text_buf = String::new();

    loop {
        match reader.read_event() {
            Ok(Event::Start(ref e)) => {
                let local = e.local_name();
                let tag = local.as_ref().to_string();
                let in_workout = stack.iter().any(|t| t == "workout");
                if matches!(tag.as_str(), "name" | "description") {
                    text_buf.clear();
                } else if in_workout
                    && matches!(
                        tag.as_str(),
                        "Warmup" | "Cooldown" | "SteadyState" | "FreeRide" | "IntervalsT"
                    )
                {
                    parse_zwo_element(tag.as_str(), e, &mut blocks)?;
                }
                stack.push(tag);
            }
            Ok(Event::Empty(ref e)) => {
                let local = e.local_name();
                let in_workout = stack.iter().any(|t| t == "workout");
                if in_workout
                    && matches!(
                        local.as_ref(),
                        "Warmup" | "Cooldown" | "SteadyState" | "FreeRide" | "IntervalsT"
                    )
                {
                    parse_zwo_element(local.as_ref(), e, &mut blocks)?;
                }
            }
            Ok(Event::Text(e)) => {
                if stack
                    .last()
                    .is_some_and(|t| matches!(t.as_str(), "name" | "description"))
                {
                    text_buf.push_str(&e.xml10_content());
                }
            }
            Ok(Event::CData(e)) => {
                if stack
                    .last()
                    .is_some_and(|t| matches!(t.as_str(), "name" | "description"))
                {
                    text_buf.push_str(&e.xml10_content());
                }
            }
            Ok(Event::GeneralRef(e)) => {
                if stack
                    .last()
                    .is_some_and(|t| matches!(t.as_str(), "name" | "description"))
                {
                    let entity = format!("&{};", e.xml10_content());
                    let decoded = quick_xml::escape::unescape(&entity)
                        .map_err(|err| WorkoutError::ZwoParse(err.to_string()))?;
                    text_buf.push_str(&decoded);
                }
            }
            Ok(Event::End(ref e)) => {
                let local = e.local_name();
                let tag = local.as_ref();
                let parent = if stack.len() >= 2 {
                    stack.get(stack.len() - 2).map(String::as_str)
                } else {
                    None
                };
                if parent == Some("workout_file") {
                    match tag {
                        "name" => name = text_buf.trim().to_string(),
                        "description" => description = text_buf.trim().to_string(),
                        _ => {}
                    }
                }
                if matches!(tag, "name" | "description") {
                    text_buf.clear();
                }
                if stack.last().map(String::as_str) == Some(tag) {
                    stack.pop();
                }
            }
            Ok(Event::Eof) => break,
            Err(err) => return Err(WorkoutError::ZwoParse(err.to_string())),
            _ => {}
        }
    }

    let workout = Workout {
        name,
        description,
        protocol: None,
        blocks,
    };
    workout.validate()?;
    Ok(workout)
}

fn parse_zwo_element(
    tag: &str,
    element: &quick_xml::events::BytesStart<'_>,
    blocks: &mut Vec<WorkoutBlock>,
) -> Result<(), WorkoutError> {
    let mut duration = 0.0f64;
    let mut power = 0.0f64;
    let mut power_low = 0.0f64;
    let mut power_high = 0.0f64;
    let mut on_dur = 0.0f64;
    let mut off_dur = 0.0f64;
    let mut on_power = 0.0f64;
    let mut off_power = 0.0f64;
    let mut repeat = 1u16;
    let mut cadence: Option<f64> = None;
    let mut grade = 0.0f64;

    for attr in element.attributes() {
        let attr = attr.map_err(|err| WorkoutError::ZwoParse(err.to_string()))?;
        let val = attr
            .normalized_value(quick_xml::XmlVersion::Implicit1_0)
            .map_err(|err| WorkoutError::ZwoParse(err.to_string()))?;
        let parse_f = |s: &str| {
            s.trim()
                .parse::<f64>()
                .map_err(|e| WorkoutError::ZwoParse(format!("invalid number '{s}': {e}")))
        };
        match attr.key.as_ref() {
            "Duration" => duration = parse_f(&val)?,
            "Power" => power = parse_f(&val)?,
            "PowerLow" => power_low = parse_f(&val)?,
            "PowerHigh" => power_high = parse_f(&val)?,
            "OnDuration" => on_dur = parse_f(&val)?,
            "OffDuration" => off_dur = parse_f(&val)?,
            "OnPower" => on_power = parse_f(&val)?,
            "OffPower" => off_power = parse_f(&val)?,
            "Repeat" => {
                repeat = val
                    .trim()
                    .parse::<u16>()
                    .map_err(|e| WorkoutError::ZwoParse(format!("invalid Repeat '{val}': {e}")))?;
            }
            "Cadence" => cadence = Some(parse_f(&val)?),
            "Grade" => grade = parse_f(&val)?,
            _ => {}
        }
    }

    match tag {
        "Warmup" => blocks.push(WorkoutBlock::WarmupRamp {
            duration_seconds: duration,
            start_power: PowerTarget::PercentFtp(power_low),
            end_power: PowerTarget::PercentFtp(power_high),
            label: Some("Warmup".into()),
        }),
        "Cooldown" => blocks.push(WorkoutBlock::CooldownRamp {
            duration_seconds: duration,
            start_power: PowerTarget::PercentFtp(power_low),
            end_power: PowerTarget::PercentFtp(power_high),
            label: Some("Cooldown".into()),
        }),
        "SteadyState" => blocks.push(WorkoutBlock::Steady {
            duration_seconds: duration,
            power: PowerTarget::PercentFtp(power),
            cadence_target_rpm: cadence,
            label: None,
        }),
        "FreeRide" => blocks.push(WorkoutBlock::FreeRideSlope {
            duration_seconds: duration,
            grade_percent: grade,
            is_ftp_test_block: false,
            label: Some("Free Ride".into()),
        }),
        "IntervalsT" => blocks.push(WorkoutBlock::Repeat {
            count: repeat,
            blocks: vec![
                WorkoutBlock::Steady {
                    duration_seconds: on_dur,
                    power: PowerTarget::PercentFtp(on_power),
                    cadence_target_rpm: None,
                    label: Some("Interval On".into()),
                },
                WorkoutBlock::Steady {
                    duration_seconds: off_dur,
                    power: PowerTarget::PercentFtp(off_power),
                    cadence_target_rpm: None,
                    label: Some("Interval Off".into()),
                },
            ],
        }),
        _ => {}
    }

    Ok(())
}

/// Exports a [`Workout`] to TrainerRoad/ErgVideo `.mrc` text format (`MINUTES PERCENT`).
pub fn export_mrc_str(workout: &Workout, ftp_watts: f64) -> Result<String, WorkoutError> {
    if !ftp_watts.is_finite() || ftp_watts <= 0.0 {
        return Err(WorkoutError::InvalidWorkout(format!(
            "ftp_watts must be positive and finite for MRC export, got {ftp_watts}"
        )));
    }
    workout.validate()?;
    let mut out = String::new();
    out.push_str("[COURSE HEADER]\n");
    out.push_str("VERSION = 2\n");
    out.push_str("UNITS = ENGLISH\n");
    out.push_str(&format!(
        "DESCRIPTION = {}\n",
        workout.description.replace(['\r', '\n'], " ")
    ));
    out.push_str(&format!(
        "FILE NAME = {}\n",
        workout.name.replace(['\r', '\n'], " ")
    ));
    out.push_str("MINUTES PERCENT\n");
    out.push_str("[END COURSE HEADER]\n");
    out.push_str("[COURSE DATA]\n");

    let mut elapsed_min = 0.0;
    for seg in workout.flatten() {
        let dur_min = seg.duration_seconds / 60.0;
        let (p0, p1) = match seg.kind {
            FlattenedSegmentKind::ErgRamp {
                start_power,
                end_power,
            }
            | FlattenedSegmentKind::CooldownRamp {
                start_power,
                end_power,
            } => (
                start_power.to_ftp_fraction(ftp_watts) * 100.0,
                end_power.to_ftp_fraction(ftp_watts) * 100.0,
            ),
            FlattenedSegmentKind::ErgSteady { power } => {
                let pct = power.to_ftp_fraction(ftp_watts) * 100.0;
                (pct, pct)
            }
            FlattenedSegmentKind::RampTestStep { power_watts, .. } => {
                let pct = (power_watts / ftp_watts) * 100.0;
                (pct, pct)
            }
            FlattenedSegmentKind::FreeRideSlope { .. } => (70.0, 70.0),
        };
        out.push_str(&format!("{elapsed_min:.4}\t{p0:.2}\n"));
        elapsed_min += dur_min;
        out.push_str(&format!("{elapsed_min:.4}\t{p1:.2}\n"));
    }

    out.push_str("[END COURSE DATA]\n");
    Ok(out)
}

/// Imports a `.mrc` / `.erg` course string supporting both `MINUTES PERCENT`
/// and `MINUTES WATTS`, stripping `\r`, and emitting `CooldownRamp` when power ramps down.
pub fn import_mrc_str(mrc: &str) -> Result<Workout, WorkoutError> {
    let mut name = String::from("Imported MRC Workout");
    let mut description = String::new();
    let mut uses_watts = false;
    let mut in_data = false;
    let mut points: Vec<(f64, f64)> = Vec::new();

    for raw_line in mrc.lines() {
        let line = raw_line.trim_end_matches('\r').trim();
        if line.is_empty() {
            continue;
        }
        if line.eq_ignore_ascii_case("[COURSE DATA]") {
            in_data = true;
            continue;
        }
        if line.eq_ignore_ascii_case("[END COURSE DATA]") {
            in_data = false;
            continue;
        }

        if !in_data {
            if let Some(val) = line.strip_prefix("FILE NAME =") {
                name = val.trim().to_string();
            } else if let Some(val) = line.strip_prefix("DESCRIPTION =") {
                description = val.trim().to_string();
            } else if line.eq_ignore_ascii_case("MINUTES WATTS") {
                uses_watts = true;
            } else if line.eq_ignore_ascii_case("MINUTES PERCENT") {
                uses_watts = false;
            }
            continue;
        }

        let mut parts = line.split_whitespace();
        let (Some(min_s), Some(val_s)) = (parts.next(), parts.next()) else {
            return Err(WorkoutError::MrcParse(format!(
                "invalid data row: '{line}'"
            )));
        };
        let minute = min_s
            .parse::<f64>()
            .map_err(|e| WorkoutError::MrcParse(format!("invalid minute '{min_s}': {e}")))?;
        let value = val_s
            .parse::<f64>()
            .map_err(|e| WorkoutError::MrcParse(format!("invalid value '{val_s}': {e}")))?;
        if !minute.is_finite() || !value.is_finite() {
            return Err(WorkoutError::MrcParse(format!(
                "non-finite value in data row: '{line}'"
            )));
        }
        points.push((minute, value));
    }

    if points.len() < 2 {
        return Err(WorkoutError::MrcParse(
            "MRC file requires at least 2 data points".into(),
        ));
    }

    let make_target = |raw: f64| -> PowerTarget {
        if uses_watts {
            PowerTarget::AbsoluteWatts(raw)
        } else {
            PowerTarget::PercentFtp(raw / 100.0)
        }
    };

    let mut blocks = Vec::new();
    for pair in points.windows(2) {
        let dt_min = pair[1].0 - pair[0].0;
        if dt_min <= 1e-6 {
            continue;
        }
        let duration_seconds = dt_min * 60.0;
        let v0 = pair[0].1;
        let v1 = pair[1].1;
        if (v0 - v1).abs() < 1e-3 {
            blocks.push(WorkoutBlock::Steady {
                duration_seconds,
                power: make_target(v0),
                cadence_target_rpm: None,
                label: None,
            });
        } else if v1 > v0 {
            blocks.push(WorkoutBlock::WarmupRamp {
                duration_seconds,
                start_power: make_target(v0),
                end_power: make_target(v1),
                label: None,
            });
        } else {
            blocks.push(WorkoutBlock::CooldownRamp {
                duration_seconds,
                start_power: make_target(v0),
                end_power: make_target(v1),
                label: None,
            });
        }
    }

    let workout = Workout {
        name,
        description,
        protocol: None,
        blocks,
    };
    workout.validate()?;
    Ok(workout)
}

fn xml_escape(input: &str) -> String {
    quick_xml::escape::escape(input).into_owned()
}
