import 'dart:convert';
import 'dart:typed_data';

/// Smoothing / S-curve feel preset shared with the Rust route and grade engines.
enum SmoothnessPreset {
  silk('silk', 'Silk'),
  natural('natural', 'Natural'),
  crisp('crisp', 'Crisp');

  const SmoothnessPreset(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

/// Operating mode for the closed-loop thermal fan controller.
enum FanModeOption {
  cooling('cooling', 'Cooling'),
  heatAcclimation('heat_acclimation', 'Heat Acclimation');

  const FanModeOption(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

/// Instantaneous telemetry sample returned by `app-runtime::SessionEngine`.
class TelemetrySample {
  const TelemetrySample({
    required this.timestampMs,
    required this.elapsedSeconds,
    required this.distanceMeters,
    required this.speedMps,
    required this.powerWatts,
    this.cadenceRpm,
    this.heartRateBpm,
    this.coreTempCelsius,
    this.skinTempCelsius,
    this.heatStrainIndex,
    required this.rawGradePercent,
    required this.smoothedGradePercent,
    required this.elevationMeters,
    this.latitudeDeg,
    this.longitudeDeg,
  });

  final int timestampMs;
  final double elapsedSeconds;
  final double distanceMeters;
  final double speedMps;
  final double powerWatts;
  final double? cadenceRpm;
  final int? heartRateBpm;
  final double? coreTempCelsius;
  final double? skinTempCelsius;
  final double? heatStrainIndex;
  final double rawGradePercent;
  final double smoothedGradePercent;
  final double elevationMeters;
  final double? latitudeDeg;
  final double? longitudeDeg;

  double get speedKmh => speedMps * 3.6;

  factory TelemetrySample.fromJson(Map<String, dynamic> json) {
    return TelemetrySample(
      timestampMs: (json['timestamp_ms'] as num).toInt(),
      elapsedSeconds: (json['elapsed_seconds'] as num).toDouble(),
      distanceMeters: (json['distance_meters'] as num).toDouble(),
      speedMps: (json['speed_mps'] as num).toDouble(),
      powerWatts: (json['power_watts'] as num).toDouble(),
      cadenceRpm: (json['cadence_rpm'] as num?)?.toDouble(),
      heartRateBpm: (json['heart_rate_bpm'] as num?)?.toInt(),
      coreTempCelsius: (json['core_temp_celsius'] as num?)?.toDouble(),
      skinTempCelsius: (json['skin_temp_celsius'] as num?)?.toDouble(),
      heatStrainIndex: (json['heat_strain_index'] as num?)?.toDouble(),
      rawGradePercent: (json['raw_grade_percent'] as num).toDouble(),
      smoothedGradePercent: (json['smoothed_grade_percent'] as num).toDouble(),
      elevationMeters: (json['elevation_meters'] as num).toDouble(),
      latitudeDeg: (json['latitude_deg'] as num?)?.toDouble(),
      longitudeDeg: (json['longitude_deg'] as num?)?.toDouble(),
    );
  }
}

/// Gap relative to a virtual pacing partner (positive = rider ahead).
class PartnerGapSnapshot {
  const PartnerGapSnapshot({
    required this.name,
    required this.partnerDistanceMeters,
    required this.partnerSpeedMps,
    required this.distanceGapMeters,
    required this.timeGapSeconds,
  });

  final String name;
  final double partnerDistanceMeters;
  final double partnerSpeedMps;
  final double distanceGapMeters;
  final double timeGapSeconds;

  factory PartnerGapSnapshot.fromTuple(List<dynamic> tuple) {
    final name = tuple[0] as String;
    final map = tuple[1] as Map<String, dynamic>;
    return PartnerGapSnapshot(
      name: name,
      partnerDistanceMeters: (map['partner_distance_meters'] as num).toDouble(),
      partnerSpeedMps: (map['partner_speed_mps'] as num).toDouble(),
      distanceGapMeters: (map['distance_gap_meters'] as num).toDouble(),
      timeGapSeconds: (map['time_gap_seconds'] as num).toDouble(),
    );
  }
}

/// Result produced upon finishing a Ramp or 20-minute FTP test.
class PowerTestResult {
  const PowerTestResult({
    required this.protocol,
    required this.metricPowerWatts,
    required this.estimatedFtpWatts,
  });

  final String protocol;
  final double metricPowerWatts;
  final double estimatedFtpWatts;

  factory PowerTestResult.fromJson(Map<String, dynamic> json) {
    return PowerTestResult(
      protocol: json['protocol'] as String,
      metricPowerWatts: (json['metric_power_watts'] as num).toDouble(),
      estimatedFtpWatts: (json['estimated_ftp_watts'] as num).toDouble(),
    );
  }
}

/// Trainer command extracted from `TickOutput.commands` (ERG vs SIM mode cue).
class TrainerCommandView {
  const TrainerCommandView({
    required this.isErg,
    this.targetPowerWatts,
    this.simGradePercent,
  });

  final bool isErg;
  final int? targetPowerWatts;
  final double? simGradePercent;
}

/// Complete snapshot returned by every `tick` / `step_simulated` call.
class TickSnapshot {
  const TickSnapshot({
    required this.sample,
    required this.currentGear,
    required this.fanPercent,
    required this.fanSafetyOverride,
    required this.pitchGradePercent,
    required this.partnerGaps,
    this.activeSegmentLabel,
    this.segmentRemainingSeconds,
    required this.workoutFinished,
    this.powerTestResult,
    this.trainerCommand,
  });

  final TelemetrySample sample;
  final int currentGear;
  final double fanPercent;
  final bool fanSafetyOverride;
  final double pitchGradePercent;
  final List<PartnerGapSnapshot> partnerGaps;
  final String? activeSegmentLabel;
  final double? segmentRemainingSeconds;
  final bool workoutFinished;
  final PowerTestResult? powerTestResult;
  final TrainerCommandView? trainerCommand;

  factory TickSnapshot.fromJson(Map<String, dynamic> json) {
    final rawPartners = (json['partner_gaps'] as List<dynamic>? ?? const []);
    final partnerGaps = rawPartners
        .map((e) => PartnerGapSnapshot.fromTuple(e as List<dynamic>))
        .toList();

    TrainerCommandView? cmdView;
    final commands = json['commands'] as List<dynamic>? ?? const [];
    for (final raw in commands) {
      if (raw is Map<String, dynamic>) {
        if (raw.containsKey('SetErgPower')) {
          final inner = raw['SetErgPower'] as Map<String, dynamic>;
          cmdView = TrainerCommandView(
            isErg: true,
            targetPowerWatts: (inner['power_watts'] as num).toInt(),
          );
        } else if (raw.containsKey('SetSimulation')) {
          final inner = raw['SetSimulation'] as Map<String, dynamic>;
          cmdView = TrainerCommandView(
            isErg: false,
            simGradePercent: (inner['grade_percent'] as num).toDouble(),
          );
        }
      }
    }

    return TickSnapshot(
      sample: TelemetrySample.fromJson(json['sample'] as Map<String, dynamic>),
      currentGear: (json['current_gear'] as num).toInt(),
      fanPercent: (json['fan_percent'] as num).toDouble(),
      fanSafetyOverride: json['fan_safety_override'] as bool,
      pitchGradePercent: (json['pitch_grade_percent'] as num).toDouble(),
      partnerGaps: partnerGaps,
      activeSegmentLabel: json['active_segment_label'] as String?,
      segmentRemainingSeconds:
          (json['segment_remaining_seconds'] as num?)?.toDouble(),
      workoutFinished: json['workout_finished'] as bool? ?? false,
      powerTestResult: json['power_test_result'] != null
          ? PowerTestResult.fromJson(
              json['power_test_result'] as Map<String, dynamic>,
            )
          : null,
      trainerCommand: cmdView,
    );
  }
}

/// High-level engine status returned by `get_status`.
class EngineStatus {
  const EngineStatus({
    required this.sessionName,
    required this.elapsedSeconds,
    required this.paused,
    required this.distanceMeters,
    required this.speedMps,
    required this.sampleCount,
    required this.lapCount,
    required this.currentGear,
    required this.ftpWatts,
    required this.hasRoute,
    required this.hasWorkout,
  });

  final String sessionName;
  final double elapsedSeconds;
  final bool paused;
  final double distanceMeters;
  final double speedMps;
  final int sampleCount;
  final int lapCount;
  final int currentGear;
  final double ftpWatts;
  final bool hasRoute;
  final bool hasWorkout;

  factory EngineStatus.fromJson(Map<String, dynamic> json) {
    return EngineStatus(
      sessionName: json['session_name'] as String,
      elapsedSeconds: (json['elapsed_seconds'] as num).toDouble(),
      paused: json['paused'] as bool,
      distanceMeters: (json['distance_meters'] as num).toDouble(),
      speedMps: (json['speed_mps'] as num).toDouble(),
      sampleCount: (json['sample_count'] as num).toInt(),
      lapCount: (json['lap_count'] as num?)?.toInt() ?? 1,
      currentGear: (json['current_gear'] as num).toInt(),
      ftpWatts: (json['ftp_watts'] as num).toDouble(),
      hasRoute: json['has_route'] as bool,
      hasWorkout: json['has_workout'] as bool,
    );
  }
}

/// Single point along a conditioned route preview.
class RoutePreviewPoint {
  const RoutePreviewPoint({
    required this.distanceMeters,
    required this.latitudeDeg,
    required this.longitudeDeg,
    required this.rawElevationMeters,
    required this.smoothedElevationMeters,
    required this.gradePercent,
    required this.headingDeg,
  });

  final double distanceMeters;
  final double latitudeDeg;
  final double longitudeDeg;
  final double rawElevationMeters;
  final double smoothedElevationMeters;
  final double gradePercent;
  final double headingDeg;

  factory RoutePreviewPoint.fromJson(Map<String, dynamic> json) {
    return RoutePreviewPoint(
      distanceMeters: (json['distance_meters'] as num).toDouble(),
      latitudeDeg: (json['latitude_deg'] as num).toDouble(),
      longitudeDeg: (json['longitude_deg'] as num).toDouble(),
      rawElevationMeters: (json['raw_elevation_meters'] as num).toDouble(),
      smoothedElevationMeters:
          (json['smoothed_elevation_meters'] as num).toDouble(),
      gradePercent: (json['grade_percent'] as num).toDouble(),
      headingDeg: (json['heading_deg'] as num).toDouble(),
    );
  }
}

/// Detected sustained climb returned by `route-engine`.
class ClimbSegmentSummary {
  const ClimbSegmentSummary({
    required this.index,
    required this.startDistanceMeters,
    required this.endDistanceMeters,
    required this.lengthMeters,
    required this.elevationGainMeters,
    required this.avgGradePercent,
    required this.maxGradePercent,
  });

  final int index;
  final double startDistanceMeters;
  final double endDistanceMeters;
  final double lengthMeters;
  final double elevationGainMeters;
  final double avgGradePercent;
  final double maxGradePercent;

  factory ClimbSegmentSummary.fromJson(Map<String, dynamic> json) {
    return ClimbSegmentSummary(
      index: (json['index'] as num).toInt(),
      startDistanceMeters: (json['start_distance_meters'] as num).toDouble(),
      endDistanceMeters: (json['end_distance_meters'] as num).toDouble(),
      lengthMeters: (json['length_meters'] as num).toDouble(),
      elevationGainMeters: (json['elevation_gain_meters'] as num).toDouble(),
      avgGradePercent: (json['avg_grade_percent'] as num).toDouble(),
      maxGradePercent: (json['max_grade_percent'] as num).toDouble(),
    );
  }
}

/// Conditioned route metadata and preview geometry returned by `load_gpx_route`.
class LoadedRouteInfo {
  const LoadedRouteInfo({
    required this.name,
    required this.totalDistanceMeters,
    required this.totalAscentMeters,
    required this.totalDescentMeters,
    required this.minElevationMeters,
    required this.maxElevationMeters,
    required this.climbs,
    required this.pointCount,
    required this.points,
    required this.preset,
  });

  final String name;
  final double totalDistanceMeters;
  final double totalAscentMeters;
  final double totalDescentMeters;
  final double minElevationMeters;
  final double maxElevationMeters;
  final List<ClimbSegmentSummary> climbs;
  final int pointCount;
  final List<RoutePreviewPoint> points;
  final SmoothnessPreset preset;

  double get maxSmoothedGradePercent {
    if (points.isEmpty) return 0;
    return points
        .map((p) => p.gradePercent.abs())
        .reduce((a, b) => a > b ? a : b);
  }

  /// Approximates peak point-to-point raw grade prior to Stage 1 denoising.
  double get maxRawGradePercent {
    double maxAbs = 0;
    for (var i = 1; i < points.length; i++) {
      final ds = points[i].distanceMeters - points[i - 1].distanceMeters;
      if (ds <= 0.1) continue;
      final dz =
          points[i].rawElevationMeters - points[i - 1].rawElevationMeters;
      final grade = (dz / ds * 100.0).abs();
      if (grade > maxAbs) maxAbs = grade;
    }
    return maxAbs;
  }

  factory LoadedRouteInfo.fromJson(
    Map<String, dynamic> json,
    SmoothnessPreset preset,
  ) {
    final climbs = (json['climbs'] as List<dynamic>? ?? const [])
        .map((c) => ClimbSegmentSummary.fromJson(c as Map<String, dynamic>))
        .toList();
    final points = (json['points'] as List<dynamic>? ?? const [])
        .map((p) => RoutePreviewPoint.fromJson(p as Map<String, dynamic>))
        .toList();
    return LoadedRouteInfo(
      name: json['name'] as String,
      totalDistanceMeters: (json['total_distance_meters'] as num).toDouble(),
      totalAscentMeters: (json['total_ascent_meters'] as num).toDouble(),
      totalDescentMeters: (json['total_descent_meters'] as num).toDouble(),
      minElevationMeters:
          (json['min_elevation_meters'] as num?)?.toDouble() ?? 0.0,
      maxElevationMeters:
          (json['max_elevation_meters'] as num?)?.toDouble() ?? 0.0,
      climbs: climbs,
      pointCount: (json['point_count'] as num).toInt(),
      points: points,
      preset: preset,
    );
  }
}

/// Built-in workout listing item returned by `list_workouts`.
class WorkoutCatalogEntry {
  const WorkoutCatalogEntry({
    required this.name,
    required this.description,
    this.protocol,
    required this.durationSeconds,
    required this.estimatedTss,
    required this.estimatedIf,
    required this.estimatedWorkKj,
  });

  final String name;
  final String description;
  final String? protocol;
  final double durationSeconds;
  final double estimatedTss;
  final double estimatedIf;
  final double estimatedWorkKj;

  bool get isPowerTest => protocol != null;

  factory WorkoutCatalogEntry.fromJson(Map<String, dynamic> json) {
    return WorkoutCatalogEntry(
      name: json['name'] as String,
      description: json['description'] as String,
      protocol: json['protocol'] as String?,
      durationSeconds: (json['duration_seconds'] as num).toDouble(),
      estimatedTss: (json['estimated_tss'] as num).toDouble(),
      estimatedIf: (json['estimated_if'] as num).toDouble(),
      estimatedWorkKj: (json['estimated_work_kj'] as num).toDouble(),
    );
  }
}

/// Load estimation returned by Rust `estimate_workout`.
class WorkoutEstimate {
  const WorkoutEstimate({
    required this.totalDurationSeconds,
    required this.estimatedTss,
    required this.estimatedIf,
    required this.estimatedWorkKj,
  });

  final double totalDurationSeconds;
  final double estimatedTss;
  final double estimatedIf;
  final double estimatedWorkKj;

  factory WorkoutEstimate.fromJson(Map<String, dynamic> json) {
    return WorkoutEstimate(
      totalDurationSeconds: (json['total_duration_seconds'] as num).toDouble(),
      estimatedTss: (json['estimated_tss'] as num).toDouble(),
      estimatedIf: (json['estimated_if'] as num).toDouble(),
      estimatedWorkKj: (json['estimated_work_kj'] as num).toDouble(),
    );
  }
}

/// Editable workout block model used by the Custom Interval Builder.
enum CustomBlockType {
  warmupRamp('Warmup Ramp'),
  steady('Steady'),
  cooldownRamp('Cooldown Ramp'),
  freeRideSlope('Free Ride Slope'),
  repeat('Repeat (On/Off)');

  const CustomBlockType(this.label);
  final String label;
}

class CustomWorkoutBlock {
  const CustomWorkoutBlock({
    required this.type,
    required this.durationSeconds,
    required this.startPowerValue,
    required this.endPowerValue,
    this.useAbsoluteWatts = false,
    this.cadenceTargetRpm,
    this.gradePercent = 2.0,
    this.repeatCount = 3,
    this.offDurationSeconds = 60,
    this.offPowerValue = 0.55,
    this.label,
  });

  final CustomBlockType type;
  final double durationSeconds;
  /// Fraction of FTP (e.g. `0.90`) unless [useAbsoluteWatts] is true.
  final double startPowerValue;
  final double endPowerValue;
  final bool useAbsoluteWatts;
  final double? cadenceTargetRpm;
  final double gradePercent;
  final int repeatCount;
  final double offDurationSeconds;
  final double offPowerValue;
  final String? label;

  CustomWorkoutBlock copyWith({
    CustomBlockType? type,
    double? durationSeconds,
    double? startPowerValue,
    double? endPowerValue,
    bool? useAbsoluteWatts,
    double? cadenceTargetRpm,
    double? gradePercent,
    int? repeatCount,
    double? offDurationSeconds,
    double? offPowerValue,
    String? label,
  }) {
    return CustomWorkoutBlock(
      type: type ?? this.type,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      startPowerValue: startPowerValue ?? this.startPowerValue,
      endPowerValue: endPowerValue ?? this.endPowerValue,
      useAbsoluteWatts: useAbsoluteWatts ?? this.useAbsoluteWatts,
      cadenceTargetRpm: cadenceTargetRpm ?? this.cadenceTargetRpm,
      gradePercent: gradePercent ?? this.gradePercent,
      repeatCount: repeatCount ?? this.repeatCount,
      offDurationSeconds: offDurationSeconds ?? this.offDurationSeconds,
      offPowerValue: offPowerValue ?? this.offPowerValue,
      label: label ?? this.label,
    );
  }

  Map<String, dynamic> _encodeTarget(double val) {
    return useAbsoluteWatts ? {'AbsoluteWatts': val} : {'PercentFtp': val};
  }

  Map<String, dynamic> toRustJson() {
    switch (type) {
      case CustomBlockType.warmupRamp:
        return {
          'WarmupRamp': {
            'duration_seconds': durationSeconds,
            'start_power': _encodeTarget(startPowerValue),
            'end_power': _encodeTarget(endPowerValue),
            'label': label ?? 'Warmup',
          },
        };
      case CustomBlockType.steady:
        return {
          'Steady': {
            'duration_seconds': durationSeconds,
            'power': _encodeTarget(startPowerValue),
            'cadence_target_rpm': cadenceTargetRpm,
            'label': label ?? 'Steady',
          },
        };
      case CustomBlockType.cooldownRamp:
        return {
          'CooldownRamp': {
            'duration_seconds': durationSeconds,
            'start_power': _encodeTarget(startPowerValue),
            'end_power': _encodeTarget(endPowerValue),
            'label': label ?? 'Cooldown',
          },
        };
      case CustomBlockType.freeRideSlope:
        return {
          'FreeRideSlope': {
            'duration_seconds': durationSeconds,
            'grade_percent': gradePercent,
            'is_ftp_test_block': false,
            'label': label ?? 'Free Ride ${gradePercent.toStringAsFixed(1)}%',
          },
        };
      case CustomBlockType.repeat:
        return {
          'Repeat': {
            'count': repeatCount,
            'blocks': [
              {
                'Steady': {
                  'duration_seconds': durationSeconds,
                  'power': _encodeTarget(startPowerValue),
                  'cadence_target_rpm': cadenceTargetRpm,
                  'label': '${label ?? "Interval"} On',
                },
              },
              {
                'Steady': {
                  'duration_seconds': offDurationSeconds,
                  'power': _encodeTarget(offPowerValue),
                  'cadence_target_rpm': null,
                  'label': '${label ?? "Interval"} Recovery',
                },
              },
            ],
          },
        };
    }
  }
}

/// Complete custom workout JSON payload accepted by Rust `load_custom_workout`
/// and `estimate_workout`.
class CustomWorkoutDefinition {
  const CustomWorkoutDefinition({
    required this.name,
    required this.description,
    required this.blocks,
  });

  final String name;
  final String description;
  final List<CustomWorkoutBlock> blocks;

  Map<String, dynamic> toRustJson() => {
        'name': name,
        'description': description,
        'protocol': null,
        'blocks': blocks.map((b) => b.toRustJson()).toList(),
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toRustJson());
}

/// Session summary returned by `get_summary`.
class SessionSummaryModel {
  const SessionSummaryModel({
    required this.totalElapsedSeconds,
    required this.totalTimerSeconds,
    required this.totalDistanceMeters,
    required this.totalWorkJoules,
    required this.avgPowerWatts,
    required this.maxPowerWatts,
    this.normalizedPowerWatts,
    this.intensityFactor,
    this.tss,
    required this.avgSpeedMps,
    required this.maxSpeedMps,
    this.avgHeartRateBpm,
    this.maxHeartRateBpm,
    this.avgCadenceRpm,
    required this.totalAscentMeters,
    required this.totalDescentMeters,
    this.maxCoreTempCelsius,
  });

  final double totalElapsedSeconds;
  final double totalTimerSeconds;
  final double totalDistanceMeters;
  final double totalWorkJoules;
  final double avgPowerWatts;
  final double maxPowerWatts;
  final double? normalizedPowerWatts;
  final double? intensityFactor;
  final double? tss;
  final double avgSpeedMps;
  final double maxSpeedMps;
  final int? avgHeartRateBpm;
  final int? maxHeartRateBpm;
  final double? avgCadenceRpm;
  final double totalAscentMeters;
  final double totalDescentMeters;
  final double? maxCoreTempCelsius;

  factory SessionSummaryModel.fromJson(Map<String, dynamic> json) {
    return SessionSummaryModel(
      totalElapsedSeconds: (json['total_elapsed_seconds'] as num).toDouble(),
      totalTimerSeconds: (json['total_timer_seconds'] as num).toDouble(),
      totalDistanceMeters: (json['total_distance_meters'] as num).toDouble(),
      totalWorkJoules: (json['total_work_joules'] as num).toDouble(),
      avgPowerWatts: (json['avg_power_watts'] as num).toDouble(),
      maxPowerWatts: (json['max_power_watts'] as num).toDouble(),
      normalizedPowerWatts:
          (json['normalized_power_watts'] as num?)?.toDouble(),
      intensityFactor: (json['intensity_factor'] as num?)?.toDouble(),
      tss: (json['tss'] as num?)?.toDouble(),
      avgSpeedMps: (json['avg_speed_mps'] as num).toDouble(),
      maxSpeedMps: (json['max_speed_mps'] as num).toDouble(),
      avgHeartRateBpm: (json['avg_heart_rate_bpm'] as num?)?.toInt(),
      maxHeartRateBpm: (json['max_heart_rate_bpm'] as num?)?.toInt(),
      avgCadenceRpm: (json['avg_cadence_rpm'] as num?)?.toDouble(),
      totalAscentMeters: (json['total_ascent_meters'] as num).toDouble(),
      totalDescentMeters: (json['total_descent_meters'] as num).toDouble(),
      maxCoreTempCelsius: (json['max_core_temp_celsius'] as num?)?.toDouble(),
    );
  }
}

/// Bike type presets providing realistic default mass, rolling resistance (Crr),
/// wheel circumference, and aerodynamic drag offset.
enum BikeTypePreset {
  road(
    defaultBikeMassKg: 8.5,
    defaultCrr: 0.0040,
    defaultWheelCircumferenceM: 2.096,
    cdaOffsetM2: 0.0,
  ),
  tt(
    defaultBikeMassKg: 8.5,
    defaultCrr: 0.0036,
    defaultWheelCircumferenceM: 2.105,
    cdaOffsetM2: -0.02,
  ),
  gravel(
    defaultBikeMassKg: 9.5,
    defaultCrr: 0.0065,
    defaultWheelCircumferenceM: 2.200,
    cdaOffsetM2: 0.03,
  ),
  mtb(
    defaultBikeMassKg: 12.0,
    defaultCrr: 0.0095,
    defaultWheelCircumferenceM: 2.300,
    cdaOffsetM2: 0.08,
  );

  const BikeTypePreset({
    required this.defaultBikeMassKg,
    required this.defaultCrr,
    required this.defaultWheelCircumferenceM,
    required this.cdaOffsetM2,
  });

  final double defaultBikeMassKg;
  final double defaultCrr;
  final double defaultWheelCircumferenceM;
  final double cdaOffsetM2;
}

/// Riding posture presets determining baseline aerodynamic drag area (CdA).
enum RidingPositionPreset {
  tops(baseCdaM2: 0.38),
  hoods(baseCdaM2: 0.32),
  drops(baseCdaM2: 0.28),
  aero(baseCdaM2: 0.23);

  const RidingPositionPreset({required this.baseCdaM2});

  final double baseCdaM2;

  /// Computes combined aerodynamic drag area `CdA` (m²) for [bikeType].
  double effectiveCdaM2(BikeTypePreset bikeType) {
    return (baseCdaM2 + bikeType.cdaOffsetM2).clamp(0.18, 0.55);
  }
}

/// Active sensor and accessory connection toggles managed in Settings.
class SensorConnectionConfig {
  const SensorConnectionConfig({
    this.heartRateConnected = true,
    this.externalPowerMeterConnected = false,
    this.powerMatchEnabled = false,
    this.cadenceSpeedConnected = true,
    this.coreTempConnected = true,
    this.smartPitchConnected = false,
    this.smartFanConnected = true,
  });

  final bool heartRateConnected;
  final bool externalPowerMeterConnected;
  final bool powerMatchEnabled;
  final bool cadenceSpeedConnected;
  final bool coreTempConnected;
  final bool smartPitchConnected;
  final bool smartFanConnected;

  SensorConnectionConfig copyWith({
    bool? heartRateConnected,
    bool? externalPowerMeterConnected,
    bool? powerMatchEnabled,
    bool? cadenceSpeedConnected,
    bool? coreTempConnected,
    bool? smartPitchConnected,
    bool? smartFanConnected,
  }) {
    return SensorConnectionConfig(
      heartRateConnected: heartRateConnected ?? this.heartRateConnected,
      externalPowerMeterConnected:
          externalPowerMeterConnected ?? this.externalPowerMeterConnected,
      powerMatchEnabled: powerMatchEnabled ?? this.powerMatchEnabled,
      cadenceSpeedConnected:
          cadenceSpeedConnected ?? this.cadenceSpeedConnected,
      coreTempConnected: coreTempConnected ?? this.coreTempConnected,
      smartPitchConnected: smartPitchConnected ?? this.smartPitchConnected,
      smartFanConnected: smartFanConnected ?? this.smartFanConnected,
    );
  }
}

/// Rider profile payload matching `core-domain::RiderProfile`.
class RiderProfileModel {
  const RiderProfileModel({
    this.riderMassKg = 75.0,
    this.bikeMassKg = 8.5,
    this.ftpWatts = 250.0,
    this.maxHeartRateBpm = 190,
    this.rollingResistanceCrr = 0.004,
    this.dragAreaCdaM2 = 0.32,
    this.wheelCircumferenceM = 2.096,
  });

  final double riderMassKg;
  final double bikeMassKg;
  final double ftpWatts;
  final int maxHeartRateBpm;
  final double rollingResistanceCrr;
  final double dragAreaCdaM2;
  final double wheelCircumferenceM;

  double get totalMassKg => riderMassKg + bikeMassKg;

  RiderProfileModel copyWith({
    double? riderMassKg,
    double? bikeMassKg,
    double? ftpWatts,
    int? maxHeartRateBpm,
    double? rollingResistanceCrr,
    double? dragAreaCdaM2,
    double? wheelCircumferenceM,
  }) {
    return RiderProfileModel(
      riderMassKg: riderMassKg ?? this.riderMassKg,
      bikeMassKg: bikeMassKg ?? this.bikeMassKg,
      ftpWatts: ftpWatts ?? this.ftpWatts,
      maxHeartRateBpm: maxHeartRateBpm ?? this.maxHeartRateBpm,
      rollingResistanceCrr: rollingResistanceCrr ?? this.rollingResistanceCrr,
      dragAreaCdaM2: dragAreaCdaM2 ?? this.dragAreaCdaM2,
      wheelCircumferenceM: wheelCircumferenceM ?? this.wheelCircumferenceM,
    );
  }

  Map<String, dynamic> toRustJson() => {
        'rider_mass_kg': riderMassKg,
        'bike_mass_kg': bikeMassKg,
        'ftp_watts': ftpWatts,
        'max_heart_rate_bpm': maxHeartRateBpm,
        'rolling_resistance_crr': rollingResistanceCrr,
        'drag_area_cda_m2': dragAreaCdaM2,
        'wheel_circumference_m': wheelCircumferenceM,
      };

  static double _clampNum(
    Object? raw,
    double fallback,
    double minVal,
    double maxVal,
  ) {
    final v = (raw is num && raw.isFinite) ? raw.toDouble() : fallback;
    return v.clamp(minVal, maxVal).toDouble();
  }

  factory RiderProfileModel.fromJson(Map<String, dynamic> json) {
    return RiderProfileModel(
      riderMassKg: _clampNum(json['rider_mass_kg'], 75.0, 40.0, 150.0),
      bikeMassKg: _clampNum(json['bike_mass_kg'], 8.5, 5.0, 20.0),
      ftpWatts: _clampNum(json['ftp_watts'], 250.0, 80.0, 500.0),
      maxHeartRateBpm:
          _clampNum(json['max_heart_rate_bpm'], 190.0, 120.0, 220.0).round(),
      rollingResistanceCrr:
          _clampNum(json['rolling_resistance_crr'], 0.004, 0.002, 0.015),
      dragAreaCdaM2: _clampNum(json['drag_area_cda_m2'], 0.32, 0.18, 0.55),
      wheelCircumferenceM:
          _clampNum(json['wheel_circumference_m'], 2.096, 1.9, 2.4),
    );
  }
}

/// BLE service UUID constants matching `rust/crates/protocol-drivers/src/transport.rs`.
class TrainerServiceUuids {
  TrainerServiceUuids._();

  static const String ftmsService = '00001826-0000-1000-8000-00805f9b34fb';
  static const String tacxFecService = '6e40fec1-b5a3-f393-e0a9-e50e24dcca9e';
  static const String wahooLegacyControl =
      'a026e005-0a7d-4ab3-97fa-f1500f9feb8b';
}

/// Per-brand/model trainer quirk profile returned by `list_quirk_profiles`.
class DeviceQuirkProfileModel {
  const DeviceQuirkProfileModel({
    required this.id,
    required this.brand,
    required this.modelName,
    required this.namePatterns,
    required this.preferredProtocol,
    required this.prefersTacxFec,
    required this.minCommandPeriodMs,
    required this.gradeScaleBias,
    required this.supportsNegativeGrade,
    required this.requiresControlResetOnReconnect,
    required this.ergResponseLagSeconds,
    required this.maxSupportedWatts,
    required this.minSupportedWatts,
    required this.supportsRoadFeel,
    required this.invertCadenceFlagQuirk,
  });

  final String id;
  final String brand;
  final String modelName;
  final List<String> namePatterns;
  final String preferredProtocol;
  final bool prefersTacxFec;
  final int minCommandPeriodMs;
  final double gradeScaleBias;
  final bool supportsNegativeGrade;
  final bool requiresControlResetOnReconnect;
  final double ergResponseLagSeconds;
  final int maxSupportedWatts;
  final int minSupportedWatts;
  final bool supportsRoadFeel;
  final bool invertCadenceFlagQuirk;

  factory DeviceQuirkProfileModel.fromJson(Map<String, dynamic> json) {
    return DeviceQuirkProfileModel(
      id: json['id'] as String? ?? '',
      brand: json['brand'] as String? ?? '',
      modelName: json['model_name'] as String,
      namePatterns: (json['name_patterns'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      preferredProtocol: json['preferred_protocol'] as String? ?? 'Auto',
      prefersTacxFec: json['prefers_tacx_fec'] as bool? ?? false,
      minCommandPeriodMs: (json['min_command_period_ms'] as num).toInt(),
      gradeScaleBias: (json['grade_scale_bias'] as num).toDouble(),
      supportsNegativeGrade: json['supports_negative_grade'] as bool? ?? false,
      requiresControlResetOnReconnect:
          json['requires_control_reset_on_reconnect'] as bool? ?? false,
      ergResponseLagSeconds:
          (json['erg_response_lag_seconds'] as num).toDouble(),
      maxSupportedWatts: (json['max_supported_watts'] as num?)?.toInt() ?? 2000,
      minSupportedWatts: (json['min_supported_watts'] as num?)?.toInt() ?? 0,
      supportsRoadFeel: json['supports_road_feel'] as bool? ?? false,
      invertCadenceFlagQuirk:
          json['invert_cadence_flag_quirk'] as bool? ?? false,
    );
  }
}

/// Capabilities exposed by the negotiated protocol and trainer quirk profile.
class TrainerCapabilitiesModel {
  const TrainerCapabilitiesModel({
    required this.supportsErg,
    required this.supportsSimGrade,
    required this.supportsResistance,
    required this.supportsNegativeGrade,
    required this.supportsRoadFeel,
    required this.readOnlyVirtualPower,
  });

  final bool supportsErg;
  final bool supportsSimGrade;
  final bool supportsResistance;
  final bool supportsNegativeGrade;
  final bool supportsRoadFeel;
  final bool readOnlyVirtualPower;

  factory TrainerCapabilitiesModel.fromJson(Map<String, dynamic> json) {
    return TrainerCapabilitiesModel(
      supportsErg: json['supports_erg'] as bool? ?? false,
      supportsSimGrade: json['supports_sim_grade'] as bool? ?? false,
      supportsResistance: json['supports_resistance'] as bool? ?? false,
      supportsNegativeGrade: json['supports_negative_grade'] as bool? ?? false,
      supportsRoadFeel: json['supports_road_feel'] as bool? ?? false,
      readOnlyVirtualPower: json['read_only_virtual_power'] as bool? ?? false,
    );
  }

  /// Compact capability badge string for debug diagnostics.
  String toSummaryString() {
    final caps = <String>[
      if (supportsErg) 'ERG',
      if (supportsSimGrade) 'SIM',
      if (supportsResistance) 'RES',
      if (supportsNegativeGrade) '-Grade',
      if (supportsRoadFeel) 'RoadFeel',
      if (readOnlyVirtualPower) 'VirtualPower(RO)',
    ];
    return caps.isEmpty ? 'None' : caps.join(', ');
  }
}

/// Live diagnostics from `protocol-drivers::ConnectorDebugInfo`.
class ConnectorDebugInfoModel {
  const ConnectorDebugInfoModel({
    required this.activeProtocol,
    required this.deviceName,
    required this.matchedProfileId,
    required this.brand,
    required this.capabilities,
    required this.hasControl,
    this.inFlightOpcode,
    required this.writesSent,
    required this.writesFailed,
    this.lastCommandSummary,
    this.lastError,
    required this.minCommandPeriodMs,
    required this.ergResponseLagSeconds,
    required this.gradeScaleBias,
    required this.supportsNegativeGrade,
  });

  final String activeProtocol;
  final String deviceName;
  final String matchedProfileId;
  final String brand;
  final TrainerCapabilitiesModel capabilities;
  final bool hasControl;
  final int? inFlightOpcode;
  final int writesSent;
  final int writesFailed;
  final String? lastCommandSummary;
  final String? lastError;
  final int minCommandPeriodMs;
  final double ergResponseLagSeconds;
  final double gradeScaleBias;
  final bool supportsNegativeGrade;

  factory ConnectorDebugInfoModel.fromJson(Map<String, dynamic> json) {
    return ConnectorDebugInfoModel(
      activeProtocol: json['active_protocol'] as String,
      deviceName: json['device_name'] as String,
      matchedProfileId: json['matched_profile_id'] as String,
      brand: json['brand'] as String,
      capabilities: TrainerCapabilitiesModel.fromJson(
        json['capabilities'] as Map<String, dynamic>,
      ),
      hasControl: json['has_control'] as bool? ?? false,
      inFlightOpcode: (json['in_flight_opcode'] as num?)?.toInt(),
      writesSent: (json['writes_sent'] as num).toInt(),
      writesFailed: (json['writes_failed'] as num).toInt(),
      lastCommandSummary: json['last_command_summary'] as String?,
      lastError: json['last_error'] as String?,
      minCommandPeriodMs: (json['min_command_period_ms'] as num).toInt(),
      ergResponseLagSeconds:
          (json['erg_response_lag_seconds'] as num).toDouble(),
      gradeScaleBias: (json['grade_scale_bias'] as num).toDouble(),
      supportsNegativeGrade: json['supports_negative_grade'] as bool? ?? false,
    );
  }

  /// Compares configuration fields that drive Settings screen controls so
  /// unrelated telemetry/write-counter updates do not clobber unsaved edits.
  bool sameConfigAs(ConnectorDebugInfoModel? other) {
    if (other == null) return false;
    return matchedProfileId == other.matchedProfileId &&
        activeProtocol == other.activeProtocol &&
        minCommandPeriodMs == other.minCommandPeriodMs &&
        (ergResponseLagSeconds - other.ergResponseLagSeconds).abs() < 1e-6 &&
        (gradeScaleBias - other.gradeScaleBias).abs() < 1e-6 &&
        supportsNegativeGrade == other.supportsNegativeGrade;
  }
}

/// Comprehensive diagnostic snapshot returned by `get_debug_info`.
class EngineDebugSnapshotModel {
  const EngineDebugSnapshotModel({
    required this.connector,
    required this.sessionName,
    required this.elapsedSeconds,
    required this.paused,
    required this.sampleCount,
    required this.lapCount,
    required this.rawGradePercent,
    required this.lookaheadGradePercent,
    required this.shapedGradePercent,
    required this.shaperRatePctPerS,
    required this.uphillDifficulty,
    required this.downhillDifficulty,
    required this.speedMps,
    required this.distanceMeters,
    required this.powerWatts,
    this.cadenceRpm,
    this.heartRateBpm,
    this.coreTempCelsius,
    required this.currentGear,
    required this.fanPercent,
    required this.fanSafetyOverride,
    required this.pitchGradePercent,
    required this.activeMode,
    this.activeWorkoutSegment,
    required this.recentEvents,
  });

  final ConnectorDebugInfoModel connector;
  final String sessionName;
  final double elapsedSeconds;
  final bool paused;
  final int sampleCount;
  final int lapCount;
  final double rawGradePercent;
  final double lookaheadGradePercent;
  final double shapedGradePercent;
  final double shaperRatePctPerS;
  final double uphillDifficulty;
  final double downhillDifficulty;
  final double speedMps;
  final double distanceMeters;
  final double powerWatts;
  final double? cadenceRpm;
  final int? heartRateBpm;
  final double? coreTempCelsius;
  final int currentGear;
  final double fanPercent;
  final bool fanSafetyOverride;
  final double pitchGradePercent;
  final String activeMode;
  final String? activeWorkoutSegment;
  final List<String> recentEvents;

  double get speedKmh => speedMps * 3.6;

  factory EngineDebugSnapshotModel.fromJson(Map<String, dynamic> json) {
    return EngineDebugSnapshotModel(
      connector: ConnectorDebugInfoModel.fromJson(
        json['connector'] as Map<String, dynamic>,
      ),
      sessionName: json['session_name'] as String,
      elapsedSeconds: (json['elapsed_seconds'] as num).toDouble(),
      paused: json['paused'] as bool? ?? false,
      sampleCount: (json['sample_count'] as num).toInt(),
      lapCount: (json['lap_count'] as num).toInt(),
      rawGradePercent: (json['raw_grade_percent'] as num).toDouble(),
      lookaheadGradePercent:
          (json['lookahead_grade_percent'] as num).toDouble(),
      shapedGradePercent: (json['shaped_grade_percent'] as num).toDouble(),
      shaperRatePctPerS: (json['shaper_rate_pct_per_s'] as num).toDouble(),
      uphillDifficulty: (json['uphill_difficulty'] as num).toDouble(),
      downhillDifficulty: (json['downhill_difficulty'] as num).toDouble(),
      speedMps: (json['speed_mps'] as num).toDouble(),
      distanceMeters: (json['distance_meters'] as num).toDouble(),
      powerWatts: (json['power_watts'] as num).toDouble(),
      cadenceRpm: (json['cadence_rpm'] as num?)?.toDouble(),
      heartRateBpm: (json['heart_rate_bpm'] as num?)?.toInt(),
      coreTempCelsius: (json['core_temp_celsius'] as num?)?.toDouble(),
      currentGear: (json['current_gear'] as num).toInt(),
      fanPercent: (json['fan_percent'] as num).toDouble(),
      fanSafetyOverride: json['fan_safety_override'] as bool? ?? false,
      pitchGradePercent: (json['pitch_grade_percent'] as num).toDouble(),
      activeMode: json['active_mode'] as String,
      activeWorkoutSegment: json['active_workout_segment'] as String?,
      recentEvents: (json['recent_events'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

/// BLE advertisement payload fed into Rust `connect_trainer`.
class DiscoveredTrainerInput {
  const DiscoveredTrainerInput({
    required this.deviceName,
    this.manufacturer,
    this.advertisedServiceUuids = const [],
    this.characteristicUuids = const [],
  });

  final String deviceName;
  final String? manufacturer;
  final List<String> advertisedServiceUuids;
  final List<String> characteristicUuids;

  /// Synthesizes a discovery payload matching [profile] unambiguously.
  ///
  /// Uses the profile's first name pattern rather than [profile.modelName]
  /// because labels like `"Wahoo KICKR / SNAP (Legacy)"` would otherwise
  /// match the shorter/newer FTMS `"wahoo kickr"` pattern during resolution.
  factory DiscoveredTrainerInput.fromProfile(DeviceQuirkProfileModel profile) {
    final deviceName = profile.namePatterns.isNotEmpty
        ? profile.namePatterns.first
        : profile.modelName;
    final List<String> services;
    switch (profile.preferredProtocol) {
      case 'TacxFec':
        services = const [TrainerServiceUuids.tacxFecService];
      case 'WahooLegacy':
        services = const [TrainerServiceUuids.wahooLegacyControl];
      case 'VirtualPowerReadOnly':
        services = const [];
      default:
        services = const [TrainerServiceUuids.ftmsService];
    }
    return DiscoveredTrainerInput(
      deviceName: deviceName,
      manufacturer: profile.brand,
      advertisedServiceUuids: services,
    );
  }

  Map<String, dynamic> toRustJson() => {
        'device_name': deviceName,
        'manufacturer': manufacturer,
        'advertised_service_uuids': advertisedServiceUuids,
        'characteristic_uuids': characteristicUuids,
      };
}

/// Optional user overrides applied on top of a resolved trainer quirk profile.
class QuirkOverridesInput {
  const QuirkOverridesInput({
    this.preferredProtocol,
    this.minCommandPeriodMs,
    this.ergResponseLagSeconds,
    this.gradeScaleBias,
    this.supportsNegativeGrade,
  });

  final String? preferredProtocol;
  final int? minCommandPeriodMs;
  final double? ergResponseLagSeconds;
  final double? gradeScaleBias;
  final bool? supportsNegativeGrade;

  Map<String, dynamic> toRustJson() => {
        if (preferredProtocol != null) 'preferred_protocol': preferredProtocol,
        if (minCommandPeriodMs != null)
          'min_command_period_ms': minCommandPeriodMs,
        if (ergResponseLagSeconds != null)
          'erg_response_lag_seconds': ergResponseLagSeconds,
        if (gradeScaleBias != null) 'grade_scale_bias': gradeScaleBias,
        if (supportsNegativeGrade != null)
          'supports_negative_grade': supportsNegativeGrade,
      };

  factory QuirkOverridesInput.fromJson(Map<String, dynamic> json) {
    final period = json['min_command_period_ms'];
    final lag = json['erg_response_lag_seconds'];
    final bias = json['grade_scale_bias'];
    final neg = json['supports_negative_grade'];
    final proto = json['preferred_protocol'];
    return QuirkOverridesInput(
      preferredProtocol: proto is String && proto.isNotEmpty ? proto : null,
      minCommandPeriodMs:
          period is num && period.isFinite ? period.round().clamp(100, 2000) : null,
      ergResponseLagSeconds:
          lag is num && lag.isFinite ? lag.toDouble().clamp(0.5, 6.0) : null,
      gradeScaleBias:
          bias is num && bias.isFinite ? bias.toDouble().clamp(0.5, 1.5) : null,
      supportsNegativeGrade: neg is bool ? neg : null,
    );
  }
}

/// Encoded outbound GATT frame polled from Rust for live BLE dispatch.
class OutboundGattWriteModel {
  const OutboundGattWriteModel({
    this.writeId = 0,
    required this.serviceUuid,
    required this.characteristicUuid,
    required this.bytes,
    required this.withResponse,
    required this.summary,
  });

  final int writeId;
  final String serviceUuid;
  final String characteristicUuid;
  final Uint8List bytes;
  final bool withResponse;
  final String summary;

  factory OutboundGattWriteModel.fromJson(Map<String, dynamic> json) {
    final rawBytes = (json['bytes'] as List<dynamic>? ?? const [])
        .map((e) => (e as num).toInt() & 0xFF)
        .toList(growable: false);
    return OutboundGattWriteModel(
      writeId: (json['write_id'] as num?)?.toInt() ?? 0,
      serviceUuid: json['service_uuid'] as String,
      characteristicUuid: json['characteristic_uuid'] as String,
      bytes: Uint8List.fromList(rawBytes),
      withResponse: json['with_response'] as bool? ?? true,
      summary: json['summary'] as String? ?? '',
    );
  }
}

/// Summary returned after Rust decodes an inbound raw BLE notification packet.
class BlePacketSummaryModel {
  const BlePacketSummaryModel({
    required this.characteristicUuid,
    required this.kind,
    this.powerWatts,
    this.cadenceRpm,
    this.speedMps,
    this.heartRateBpm,
    this.coreTempCelsius,
    this.ftmsHasControl,
  });

  final String characteristicUuid;
  final String kind;
  final double? powerWatts;
  final double? cadenceRpm;
  final double? speedMps;
  final int? heartRateBpm;
  final double? coreTempCelsius;
  final bool? ftmsHasControl;

  factory BlePacketSummaryModel.fromJson(Map<String, dynamic> json) {
    return BlePacketSummaryModel(
      characteristicUuid: json['characteristic_uuid'] as String,
      kind: json['kind'] as String? ?? 'unknown',
      powerWatts: (json['power_watts'] as num?)?.toDouble(),
      cadenceRpm: (json['cadence_rpm'] as num?)?.toDouble(),
      speedMps: (json['speed_mps'] as num?)?.toDouble(),
      heartRateBpm: (json['heart_rate_bpm'] as num?)?.toInt(),
      coreTempCelsius: (json['core_temp_celsius'] as num?)?.toDouble(),
      ftmsHasControl: json['ftms_has_control'] as bool?,
    );
  }
}
