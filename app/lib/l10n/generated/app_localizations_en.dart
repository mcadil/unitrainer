// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'UniTrainer';

  @override
  String get navRide => 'Ride';

  @override
  String get navWorkouts => 'Workouts';

  @override
  String get navRoutes => 'Routes';

  @override
  String get navSync => 'Sync';

  @override
  String get appBarDebug => 'Debug';

  @override
  String get languageTooltip => 'Language';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageCzech => 'Čeština';

  @override
  String engineError(String message) {
    return 'Engine error: $message';
  }

  @override
  String lapLabel(int number) {
    return 'Lap $number';
  }

  @override
  String get presetSilk => 'Silk';

  @override
  String get presetNatural => 'Natural';

  @override
  String get presetCrisp => 'Crisp';

  @override
  String get fanModeCooling => 'Cooling';

  @override
  String get fanModeHeatAcclimation => 'Heat Acclimation';

  @override
  String get blockTypeWarmupRamp => 'Warmup Ramp';

  @override
  String get blockTypeSteady => 'Steady';

  @override
  String get blockTypeCooldownRamp => 'Cooldown Ramp';

  @override
  String get blockTypeFreeRideSlope => 'Free Ride Slope';

  @override
  String get blockTypeRepeat => 'Repeat (On/Off)';

  @override
  String rideHeaderMetrics(
    String elapsed,
    String distanceKm,
    int ftpWatts,
    int lapCount,
  ) {
    return 'Elapsed $elapsed  •  $distanceKm km  •  FTP $ftpWatts W  •  Laps $lapCount';
  }

  @override
  String get btnPause => 'Pause';

  @override
  String get btnResume => 'Resume';

  @override
  String get btnStart => 'Start';

  @override
  String get btnLap => 'Lap';

  @override
  String get btnReset => 'Reset';

  @override
  String get protocolRampTest => 'Ramp Test';

  @override
  String get protocolFtp20Min => '20-Min FTP Test';

  @override
  String ftpResultBanner(String protocol, int metricWatts, int ftpWatts) {
    return '$protocol Complete — Metric $metricWatts W  •  New FTP Estimate: $ftpWatts W';
  }

  @override
  String btnApplyFtp(int ftpWatts) {
    return 'Apply $ftpWatts W FTP';
  }

  @override
  String get workoutReady => 'Ready';

  @override
  String get activeWorkoutFallback => 'Active Workout';

  @override
  String get pressStartToBegin => 'Press Start or +1s to begin';

  @override
  String get btnRampFailure => 'Ramp Failure';

  @override
  String get metricPower => 'POWER';

  @override
  String metricPowerSubtitle(int power3sWatts, int pctFtp) {
    return '3s $power3sWatts W  •  $pctFtp% FTP';
  }

  @override
  String get metricHeartRate => 'HEART RATE';

  @override
  String get metricHeartRateSubtitle => 'Coupled HR monitor';

  @override
  String get metricSpeed => 'SPEED';

  @override
  String get metricSpeedSubtitle => 'Road-load physics';

  @override
  String get metricCadence => 'CADENCE';

  @override
  String get metricCadenceSubtitle => 'Crank speed';

  @override
  String get metricCoreTemp => 'CORE TEMP';

  @override
  String get metricCoreNoReading => 'No thermal reading';

  @override
  String get metricSafetyOverrideActive => 'SAFETY OVERRIDE ACTIVE';

  @override
  String get metricGrade => 'GRADE';

  @override
  String metricGradeRaw(String rawGrade) {
    return 'Raw $rawGrade%';
  }

  @override
  String get metricVirtualGear => 'VIRTUAL GEAR';

  @override
  String get metricVirtualGearSubtitle => '24-speed road table';

  @override
  String get metricFanPitch => 'FAN / PITCH';

  @override
  String metricFanPitchOverride(String pitchPercent) {
    return '100% OVERRIDE  •  Pitch $pitchPercent%';
  }

  @override
  String metricFanPitchNormal(String pitchPercent, String fanMode) {
    return 'Pitch $pitchPercent%  •  $fanMode';
  }

  @override
  String get metricPacerGap => 'PACER GAP';

  @override
  String get routeProjectionTitle => '2D Route Projection';

  @override
  String get btnLoadSample => 'Load Sample';

  @override
  String get elevationProfileTitle => 'Elevation Profile';

  @override
  String get chipRawOverlay => 'Raw overlay';

  @override
  String get controlsCardTitle => 'Trainer Simulator & Smoothing Controls';

  @override
  String get labelPedalPower => 'Pedal Power';

  @override
  String get labelUphillDiff => 'Uphill Diff.';

  @override
  String get labelDownhillDiff => 'Downhill Diff.';

  @override
  String get labelFeelPreset => 'Feel Preset:';

  @override
  String get labelFan => 'Fan:';

  @override
  String get workoutsHeaderTitle => 'Power Tests & Structured Workouts';

  @override
  String workoutsScaledToFtp(int ftpWatts) {
    return 'Scaled to active FTP: $ftpWatts W';
  }

  @override
  String get btnCustomBuilder => 'Custom Builder';

  @override
  String get sectionFtpPowerTests => 'FTP Power Tests';

  @override
  String get sectionBuiltInLibrary => 'Built-In Structured Library';

  @override
  String get builderTitle => 'Custom Interval Builder';

  @override
  String get builderDefaultName => 'Custom Workout';

  @override
  String get builderDefaultDescription =>
      'Built in UniTrainer Custom Interval Builder';

  @override
  String get builderAddBlockError => 'Add at least one block to preview load.';

  @override
  String get btnStartRide => 'Start Ride';

  @override
  String get labelWorkoutName => 'Workout Name';

  @override
  String chipDuration(String duration) {
    return 'Duration: $duration';
  }

  @override
  String chipWork(int workKj) {
    return 'Work: $workKj kJ';
  }

  @override
  String get btnSwitchToPercentFtp => 'Switch to %FTP';

  @override
  String get btnSwitchToWatts => 'Switch to Watts';

  @override
  String get tooltipRemoveBlock => 'Remove block';

  @override
  String get labelDuration => 'Duration';

  @override
  String get labelGrade => 'Grade';

  @override
  String get labelTarget => 'Target';

  @override
  String get labelStartOn => 'Start/On';

  @override
  String get labelEndTarget => 'End Target';

  @override
  String get labelRecovery => 'Recovery';

  @override
  String get labelRepeats => 'Repeats';

  @override
  String get routesHeaderTitle => 'Routes & Stage 1 Elevation Denoising';

  @override
  String get btnLoadSampleGpx => 'Load Sample Noisy Mountain GPX';

  @override
  String get labelPasteGpx => 'Paste custom GPX XML (<trkpt> or <rtept>)';

  @override
  String get btnConditionPastedGpx => 'Condition Pasted GPX';

  @override
  String get errorPasteGpxFirst =>
      'Paste GPX XML first or load the sample route.';

  @override
  String get customGpxRouteName => 'Custom GPX Route';

  @override
  String routePresetHeading(String routeName, String presetLabel) {
    return '$routeName  •  $presetLabel Preset';
  }

  @override
  String routeStatsSummary(
    String distanceKm,
    int ascentM,
    int descentM,
    String rawGrade,
    String smoothedGrade,
  ) {
    return '$distanceKm km  •  Ascent $ascentM m  •  Descent $descentM m  •  Peak Raw Grade $rawGrade% -> Smoothed $smoothedGrade%';
  }

  @override
  String get chartElevationComparison =>
      'Elevation: Raw (red) vs. Smoothed (colored)';

  @override
  String get chartGradeComparison =>
      'Grade %: Raw Sawtooth (red) vs. Curvature-Clamped (green)';

  @override
  String detectedClimbsTitle(int count) {
    return 'Detected Climbs ($count)';
  }

  @override
  String get noClimbsDetected =>
      'No sustained climbs >= 3.0% over >= 300 m detected.';

  @override
  String get colStart => 'Start';

  @override
  String get colLength => 'Length';

  @override
  String get colGain => 'Gain';

  @override
  String get colAvgPercent => 'Avg %';

  @override
  String get colMaxPercent => 'Max %';

  @override
  String get pacerCardTitle => 'Virtual Wattage Pacer';

  @override
  String get chipShowWkg => 'Show W/kg';

  @override
  String get btnAddPacer => 'Add Pacer';

  @override
  String get btnClearPacers => 'Clear Pacers';

  @override
  String get providerMapyTitle => 'Mapy.com REST API v1';

  @override
  String get providerMapyBadge => 'Road & MTB + Elevation';

  @override
  String get providerMapyDesc =>
      'Uses /v1/routing/route and /v1/elevation batched up to 256 points with X-Mapy-Api-Key header auth and share-URL waypoint extraction.';

  @override
  String get providerOsmTitle => 'OpenStreetMap (BRouter / Valhalla)';

  @override
  String get providerOsmBadge => 'Self-Hosted / Open';

  @override
  String get providerOsmDesc =>
      'Generates cycling profile requests returning open GeoJSON tracks directly into Stage 1 route conditioning.';

  @override
  String get providerGoogleTitle => 'Google Maps Link Import';

  @override
  String get providerGoogleBadge => 'ToS-Compliant Re-Route';

  @override
  String get providerGoogleDesc =>
      'Extracts waypoints solely from user-pasted Google Maps URLs or KML <coordinates>, then fetches compliant geometry and elevation from OSM or Mapy.com.';

  @override
  String get syncHeaderTitle => 'Export & Cloud Sync';

  @override
  String syncRecordedSamples(int count) {
    return 'Recorded Samples: $count';
  }

  @override
  String get btnExportFit => 'Export .FIT (FIT 2.0 + CORE)';

  @override
  String get btnExportGpx => 'Export .GPX (GPX 1.1)';

  @override
  String get btnSimulate10s => 'Simulate 10s Ride';

  @override
  String get syncStatusReset =>
      'Session reset. Record new telemetry before exporting.';

  @override
  String get syncStatusNoSamples =>
      'No samples recorded yet. Ride or seed demo ticks first.';

  @override
  String syncStatusSummaryUnavailable(String error) {
    return ' (summary unavailable: $error)';
  }

  @override
  String syncStatusFitOk(int bytes, String note) {
    return 'Exported FIT 2.0 ($bytes bytes, CRC-16 valid)$note.';
  }

  @override
  String syncStatusFitFailed(int bytes) {
    return 'Exported FIT ($bytes bytes) — CRC/header check failed!';
  }

  @override
  String get syncStatusNoGpx =>
      'No GPS trackpoints available (load a GPX route and record ticks first).';

  @override
  String syncStatusGpxOk(int chars) {
    return 'Exported GPX 1.1 ($chars chars).';
  }

  @override
  String chipDist(String km) {
    return 'Dist: $km km';
  }

  @override
  String chipAvgPwr(int watts) {
    return 'Avg Pwr: $watts W';
  }

  @override
  String chipAscent(int meters) {
    return 'Ascent: $meters m';
  }

  @override
  String chipMaxCore(String tempC) {
    return 'Max Core: $tempC °C';
  }

  @override
  String get fitVerificationTitle => 'FIT 2.0 Verification';

  @override
  String get gpxVerificationTitle => 'GPX 1.1 Verification';

  @override
  String fitVerificationSummary(
    int bytes,
    int headerSize,
    String signature,
    String protocolHex,
    String crcStatus,
  ) {
    return '$bytes bytes  •  Header size: $headerSize  •  Signature: $signature  •  Protocol: 0x$protocolHex  •  CRC-16: $crcStatus';
  }

  @override
  String gpxVerificationSummary(
    int chars,
    String hasRoot,
    String hasExtension,
    String hasPower,
  ) {
    return '$chars chars  •  Root <gpx>: $hasRoot  •  TrackPointExtension: $hasExtension  •  <power>: $hasPower';
  }

  @override
  String get statusValid => 'VALID';

  @override
  String get statusInvalid => 'INVALID';

  @override
  String get sectionCloudStrategy => '2026 Cloud Connector Strategy';

  @override
  String get connectorStravaStatus => 'Ready (Header-Token Auth)';

  @override
  String get connectorStravaNotes =>
      'Supports OAuth2 authorization, token refresh via Authorization: Bearer headers alongside RFC 6749 bodies, multipart .fit/.gpx uploads tagged trainer=1, and route GPX import. Accounts for June 2026 developer subscription and 1 -> 10 athlete tier.';

  @override
  String get connectorGarminStatus => 'Read-Only Pull + 1-Click .FIT Share';

  @override
  String get connectorGarminNotes =>
      'Targets October 2026 self-service Personal API key -> 24h token for read-only .fit pulls. Direct upload awaits Starter Tier partner approval; immediate UX exports valid FIT 2.0 files for 1-click share/upload.';

  @override
  String get connectorIntervalsStatus =>
      'Open API Ready (Basic API_KEY / Bearer)';

  @override
  String get connectorIntervalsNotes =>
      'Direct .fit activity uploads and planned workout calendar sync available immediately using Basic API_KEY:<key> or OAuth Bearer tokens.';

  @override
  String get debugTitle => 'Debug Info';

  @override
  String get debugCloseTooltip => 'Close debug overlay';

  @override
  String get debugSimulatedProfile => 'Simulated Trainer Profile';

  @override
  String get debugSelectProfileHint => 'Select trainer profile';

  @override
  String get debugSectionConnector => 'Trainer Connector';

  @override
  String get debugSectionGrade => 'Grade Pipeline';

  @override
  String get debugSectionTelemetry => 'Telemetry & Actuators';

  @override
  String get debugSectionEvents => 'Recent Events';

  @override
  String get debugNoEvents => 'No events recorded yet.';

  @override
  String get debugKvDevice => 'Device';

  @override
  String get debugKvProfileId => 'Profile ID';

  @override
  String get debugKvBrand => 'Brand';

  @override
  String get debugKvProtocol => 'Protocol';

  @override
  String get debugKvControl => 'Control';

  @override
  String get debugKvInFlight => 'In-flight Op';

  @override
  String get debugKvWrites => 'Writes';

  @override
  String get debugKvMinPeriod => 'Min Period';

  @override
  String get debugKvErgLag => 'ERG Lag';

  @override
  String get debugKvGradeBias => 'Grade Bias';

  @override
  String get debugKvNegGrade => 'Neg Grade';

  @override
  String get debugKvCapabilities => 'Capabilities';

  @override
  String get debugKvLastCmd => 'Last Cmd';

  @override
  String get debugKvLastError => 'Last Error';

  @override
  String get debugKvRawGrade => 'Raw Grade';

  @override
  String get debugKvLookahead => 'Lookahead';

  @override
  String get debugKvShapedGrade => 'Shaped Grade';

  @override
  String get debugKvSlewRate => 'Slew Rate';

  @override
  String get debugKvDifficulty => 'Difficulty';

  @override
  String get debugKvSession => 'Session';

  @override
  String get debugKvClock => 'Clock';

  @override
  String get debugKvSamplesLaps => 'Samples / Laps';

  @override
  String get debugKvPower => 'Power';

  @override
  String get debugKvSpeed => 'Speed';

  @override
  String get debugKvDistance => 'Distance';

  @override
  String get debugKvCadenceHr => 'Cadence / HR';

  @override
  String get debugKvCoreTemp => 'Core Temp';

  @override
  String get debugKvVirtualGear => 'Virtual Gear';

  @override
  String get debugKvSmartFan => 'Smart Fan';

  @override
  String get debugKvPitch => 'Pitch';

  @override
  String get debugKvSegment => 'Segment';

  @override
  String get debugValGranted => 'granted';

  @override
  String get debugValNone => 'none';

  @override
  String get debugValYes => 'yes';

  @override
  String get debugValNo => 'no';

  @override
  String get debugValPaused => 'PAUSED';

  @override
  String get debugValLive => 'LIVE';

  @override
  String debugValWrites(int sent, int failed) {
    return '$sent sent / $failed failed';
  }

  @override
  String debugValDifficulty(int up, int down) {
    return 'up $up% / dn $down%';
  }

  @override
  String debugValFanOverride(String percent) {
    return '$percent% (SAFETY 100%)';
  }
}
