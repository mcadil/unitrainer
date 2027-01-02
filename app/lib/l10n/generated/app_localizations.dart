import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_cs.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('cs'),
    Locale('en'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'UniTrainer'**
  String get appTitle;

  /// No description provided for @navRide.
  ///
  /// In en, this message translates to:
  /// **'Ride'**
  String get navRide;

  /// No description provided for @navWorkouts.
  ///
  /// In en, this message translates to:
  /// **'Workouts'**
  String get navWorkouts;

  /// No description provided for @navRoutes.
  ///
  /// In en, this message translates to:
  /// **'Routes'**
  String get navRoutes;

  /// No description provided for @navSync.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get navSync;

  /// No description provided for @appBarDebug.
  ///
  /// In en, this message translates to:
  /// **'Debug'**
  String get appBarDebug;

  /// No description provided for @languageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageTooltip;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageCzech.
  ///
  /// In en, this message translates to:
  /// **'Čeština'**
  String get languageCzech;

  /// No description provided for @engineError.
  ///
  /// In en, this message translates to:
  /// **'Engine error: {message}'**
  String engineError(String message);

  /// No description provided for @lapLabel.
  ///
  /// In en, this message translates to:
  /// **'Lap {number}'**
  String lapLabel(int number);

  /// No description provided for @presetSilk.
  ///
  /// In en, this message translates to:
  /// **'Silk'**
  String get presetSilk;

  /// No description provided for @presetNatural.
  ///
  /// In en, this message translates to:
  /// **'Natural'**
  String get presetNatural;

  /// No description provided for @presetCrisp.
  ///
  /// In en, this message translates to:
  /// **'Crisp'**
  String get presetCrisp;

  /// No description provided for @fanModeCooling.
  ///
  /// In en, this message translates to:
  /// **'Cooling'**
  String get fanModeCooling;

  /// No description provided for @fanModeHeatAcclimation.
  ///
  /// In en, this message translates to:
  /// **'Heat Acclimation'**
  String get fanModeHeatAcclimation;

  /// No description provided for @blockTypeWarmupRamp.
  ///
  /// In en, this message translates to:
  /// **'Warmup Ramp'**
  String get blockTypeWarmupRamp;

  /// No description provided for @blockTypeSteady.
  ///
  /// In en, this message translates to:
  /// **'Steady'**
  String get blockTypeSteady;

  /// No description provided for @blockTypeCooldownRamp.
  ///
  /// In en, this message translates to:
  /// **'Cooldown Ramp'**
  String get blockTypeCooldownRamp;

  /// No description provided for @blockTypeFreeRideSlope.
  ///
  /// In en, this message translates to:
  /// **'Free Ride Slope'**
  String get blockTypeFreeRideSlope;

  /// No description provided for @blockTypeRepeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat (On/Off)'**
  String get blockTypeRepeat;

  /// No description provided for @rideHeaderMetrics.
  ///
  /// In en, this message translates to:
  /// **'Elapsed {elapsed}  •  {distanceKm} km  •  FTP {ftpWatts} W  •  Laps {lapCount}'**
  String rideHeaderMetrics(
    String elapsed,
    String distanceKm,
    int ftpWatts,
    int lapCount,
  );

  /// No description provided for @btnPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get btnPause;

  /// No description provided for @btnResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get btnResume;

  /// No description provided for @btnStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get btnStart;

  /// No description provided for @btnLap.
  ///
  /// In en, this message translates to:
  /// **'Lap'**
  String get btnLap;

  /// No description provided for @btnReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get btnReset;

  /// No description provided for @protocolRampTest.
  ///
  /// In en, this message translates to:
  /// **'Ramp Test'**
  String get protocolRampTest;

  /// No description provided for @protocolFtp20Min.
  ///
  /// In en, this message translates to:
  /// **'20-Min FTP Test'**
  String get protocolFtp20Min;

  /// No description provided for @ftpResultBanner.
  ///
  /// In en, this message translates to:
  /// **'{protocol} Complete — Metric {metricWatts} W  •  New FTP Estimate: {ftpWatts} W'**
  String ftpResultBanner(String protocol, int metricWatts, int ftpWatts);

  /// No description provided for @btnApplyFtp.
  ///
  /// In en, this message translates to:
  /// **'Apply {ftpWatts} W FTP'**
  String btnApplyFtp(int ftpWatts);

  /// No description provided for @workoutReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get workoutReady;

  /// No description provided for @activeWorkoutFallback.
  ///
  /// In en, this message translates to:
  /// **'Active Workout'**
  String get activeWorkoutFallback;

  /// No description provided for @pressStartToBegin.
  ///
  /// In en, this message translates to:
  /// **'Press Start or +1s to begin'**
  String get pressStartToBegin;

  /// No description provided for @btnRampFailure.
  ///
  /// In en, this message translates to:
  /// **'Ramp Failure'**
  String get btnRampFailure;

  /// No description provided for @metricPower.
  ///
  /// In en, this message translates to:
  /// **'POWER'**
  String get metricPower;

  /// No description provided for @metricPowerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'3s {power3sWatts} W  •  {pctFtp}% FTP'**
  String metricPowerSubtitle(int power3sWatts, int pctFtp);

  /// No description provided for @metricHeartRate.
  ///
  /// In en, this message translates to:
  /// **'HEART RATE'**
  String get metricHeartRate;

  /// No description provided for @metricHeartRateSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Coupled HR monitor'**
  String get metricHeartRateSubtitle;

  /// No description provided for @metricSpeed.
  ///
  /// In en, this message translates to:
  /// **'SPEED'**
  String get metricSpeed;

  /// No description provided for @metricSpeedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Road-load physics'**
  String get metricSpeedSubtitle;

  /// No description provided for @metricCadence.
  ///
  /// In en, this message translates to:
  /// **'CADENCE'**
  String get metricCadence;

  /// No description provided for @metricCadenceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Crank speed'**
  String get metricCadenceSubtitle;

  /// No description provided for @metricCoreTemp.
  ///
  /// In en, this message translates to:
  /// **'CORE TEMP'**
  String get metricCoreTemp;

  /// No description provided for @metricCoreNoReading.
  ///
  /// In en, this message translates to:
  /// **'No thermal reading'**
  String get metricCoreNoReading;

  /// No description provided for @metricSafetyOverrideActive.
  ///
  /// In en, this message translates to:
  /// **'SAFETY OVERRIDE ACTIVE'**
  String get metricSafetyOverrideActive;

  /// No description provided for @metricGrade.
  ///
  /// In en, this message translates to:
  /// **'GRADE'**
  String get metricGrade;

  /// No description provided for @metricGradeRaw.
  ///
  /// In en, this message translates to:
  /// **'Raw {rawGrade}%'**
  String metricGradeRaw(String rawGrade);

  /// No description provided for @metricVirtualGear.
  ///
  /// In en, this message translates to:
  /// **'VIRTUAL GEAR'**
  String get metricVirtualGear;

  /// No description provided for @metricVirtualGearSubtitle.
  ///
  /// In en, this message translates to:
  /// **'24-speed road table'**
  String get metricVirtualGearSubtitle;

  /// No description provided for @metricFanPitch.
  ///
  /// In en, this message translates to:
  /// **'FAN / PITCH'**
  String get metricFanPitch;

  /// No description provided for @metricFanPitchOverride.
  ///
  /// In en, this message translates to:
  /// **'100% OVERRIDE  •  Pitch {pitchPercent}%'**
  String metricFanPitchOverride(String pitchPercent);

  /// No description provided for @metricFanPitchNormal.
  ///
  /// In en, this message translates to:
  /// **'Pitch {pitchPercent}%  •  {fanMode}'**
  String metricFanPitchNormal(String pitchPercent, String fanMode);

  /// No description provided for @metricPacerGap.
  ///
  /// In en, this message translates to:
  /// **'PACER GAP'**
  String get metricPacerGap;

  /// No description provided for @routeProjectionTitle.
  ///
  /// In en, this message translates to:
  /// **'2D Route Projection'**
  String get routeProjectionTitle;

  /// No description provided for @btnLoadSample.
  ///
  /// In en, this message translates to:
  /// **'Load Sample'**
  String get btnLoadSample;

  /// No description provided for @elevationProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Elevation Profile'**
  String get elevationProfileTitle;

  /// No description provided for @chipRawOverlay.
  ///
  /// In en, this message translates to:
  /// **'Raw overlay'**
  String get chipRawOverlay;

  /// No description provided for @controlsCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Trainer Simulator & Smoothing Controls'**
  String get controlsCardTitle;

  /// No description provided for @labelPedalPower.
  ///
  /// In en, this message translates to:
  /// **'Pedal Power'**
  String get labelPedalPower;

  /// No description provided for @labelUphillDiff.
  ///
  /// In en, this message translates to:
  /// **'Uphill Diff.'**
  String get labelUphillDiff;

  /// No description provided for @labelDownhillDiff.
  ///
  /// In en, this message translates to:
  /// **'Downhill Diff.'**
  String get labelDownhillDiff;

  /// No description provided for @labelFeelPreset.
  ///
  /// In en, this message translates to:
  /// **'Feel Preset:'**
  String get labelFeelPreset;

  /// No description provided for @labelFan.
  ///
  /// In en, this message translates to:
  /// **'Fan:'**
  String get labelFan;

  /// No description provided for @workoutsHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'Power Tests & Structured Workouts'**
  String get workoutsHeaderTitle;

  /// No description provided for @workoutsScaledToFtp.
  ///
  /// In en, this message translates to:
  /// **'Scaled to active FTP: {ftpWatts} W'**
  String workoutsScaledToFtp(int ftpWatts);

  /// No description provided for @btnCustomBuilder.
  ///
  /// In en, this message translates to:
  /// **'Custom Builder'**
  String get btnCustomBuilder;

  /// No description provided for @sectionFtpPowerTests.
  ///
  /// In en, this message translates to:
  /// **'FTP Power Tests'**
  String get sectionFtpPowerTests;

  /// No description provided for @sectionBuiltInLibrary.
  ///
  /// In en, this message translates to:
  /// **'Built-In Structured Library'**
  String get sectionBuiltInLibrary;

  /// No description provided for @builderTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Interval Builder'**
  String get builderTitle;

  /// No description provided for @builderDefaultName.
  ///
  /// In en, this message translates to:
  /// **'Custom Workout'**
  String get builderDefaultName;

  /// No description provided for @builderDefaultDescription.
  ///
  /// In en, this message translates to:
  /// **'Built in UniTrainer Custom Interval Builder'**
  String get builderDefaultDescription;

  /// No description provided for @builderAddBlockError.
  ///
  /// In en, this message translates to:
  /// **'Add at least one block to preview load.'**
  String get builderAddBlockError;

  /// No description provided for @btnStartRide.
  ///
  /// In en, this message translates to:
  /// **'Start Ride'**
  String get btnStartRide;

  /// No description provided for @labelWorkoutName.
  ///
  /// In en, this message translates to:
  /// **'Workout Name'**
  String get labelWorkoutName;

  /// No description provided for @chipDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration: {duration}'**
  String chipDuration(String duration);

  /// No description provided for @chipWork.
  ///
  /// In en, this message translates to:
  /// **'Work: {workKj} kJ'**
  String chipWork(int workKj);

  /// No description provided for @btnSwitchToPercentFtp.
  ///
  /// In en, this message translates to:
  /// **'Switch to %FTP'**
  String get btnSwitchToPercentFtp;

  /// No description provided for @btnSwitchToWatts.
  ///
  /// In en, this message translates to:
  /// **'Switch to Watts'**
  String get btnSwitchToWatts;

  /// No description provided for @tooltipRemoveBlock.
  ///
  /// In en, this message translates to:
  /// **'Remove block'**
  String get tooltipRemoveBlock;

  /// No description provided for @labelDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get labelDuration;

  /// No description provided for @labelGrade.
  ///
  /// In en, this message translates to:
  /// **'Grade'**
  String get labelGrade;

  /// No description provided for @labelTarget.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get labelTarget;

  /// No description provided for @labelStartOn.
  ///
  /// In en, this message translates to:
  /// **'Start/On'**
  String get labelStartOn;

  /// No description provided for @labelEndTarget.
  ///
  /// In en, this message translates to:
  /// **'End Target'**
  String get labelEndTarget;

  /// No description provided for @labelRecovery.
  ///
  /// In en, this message translates to:
  /// **'Recovery'**
  String get labelRecovery;

  /// No description provided for @labelRepeats.
  ///
  /// In en, this message translates to:
  /// **'Repeats'**
  String get labelRepeats;

  /// No description provided for @routesHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'Routes & Stage 1 Elevation Denoising'**
  String get routesHeaderTitle;

  /// No description provided for @btnLoadSampleGpx.
  ///
  /// In en, this message translates to:
  /// **'Load Sample Noisy Mountain GPX'**
  String get btnLoadSampleGpx;

  /// No description provided for @labelPasteGpx.
  ///
  /// In en, this message translates to:
  /// **'Paste custom GPX XML (<trkpt> or <rtept>)'**
  String get labelPasteGpx;

  /// No description provided for @btnConditionPastedGpx.
  ///
  /// In en, this message translates to:
  /// **'Condition Pasted GPX'**
  String get btnConditionPastedGpx;

  /// No description provided for @errorPasteGpxFirst.
  ///
  /// In en, this message translates to:
  /// **'Paste GPX XML first or load the sample route.'**
  String get errorPasteGpxFirst;

  /// No description provided for @customGpxRouteName.
  ///
  /// In en, this message translates to:
  /// **'Custom GPX Route'**
  String get customGpxRouteName;

  /// No description provided for @routePresetHeading.
  ///
  /// In en, this message translates to:
  /// **'{routeName}  •  {presetLabel} Preset'**
  String routePresetHeading(String routeName, String presetLabel);

  /// No description provided for @routeStatsSummary.
  ///
  /// In en, this message translates to:
  /// **'{distanceKm} km  •  Ascent {ascentM} m  •  Descent {descentM} m  •  Peak Raw Grade {rawGrade}% -> Smoothed {smoothedGrade}%'**
  String routeStatsSummary(
    String distanceKm,
    int ascentM,
    int descentM,
    String rawGrade,
    String smoothedGrade,
  );

  /// No description provided for @chartElevationComparison.
  ///
  /// In en, this message translates to:
  /// **'Elevation: Raw (red) vs. Smoothed (colored)'**
  String get chartElevationComparison;

  /// No description provided for @chartGradeComparison.
  ///
  /// In en, this message translates to:
  /// **'Grade %: Raw Sawtooth (red) vs. Curvature-Clamped (green)'**
  String get chartGradeComparison;

  /// No description provided for @detectedClimbsTitle.
  ///
  /// In en, this message translates to:
  /// **'Detected Climbs ({count})'**
  String detectedClimbsTitle(int count);

  /// No description provided for @noClimbsDetected.
  ///
  /// In en, this message translates to:
  /// **'No sustained climbs >= 3.0% over >= 300 m detected.'**
  String get noClimbsDetected;

  /// No description provided for @colStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get colStart;

  /// No description provided for @colLength.
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get colLength;

  /// No description provided for @colGain.
  ///
  /// In en, this message translates to:
  /// **'Gain'**
  String get colGain;

  /// No description provided for @colAvgPercent.
  ///
  /// In en, this message translates to:
  /// **'Avg %'**
  String get colAvgPercent;

  /// No description provided for @colMaxPercent.
  ///
  /// In en, this message translates to:
  /// **'Max %'**
  String get colMaxPercent;

  /// No description provided for @pacerCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Virtual Wattage Pacer'**
  String get pacerCardTitle;

  /// No description provided for @chipShowWkg.
  ///
  /// In en, this message translates to:
  /// **'Show W/kg'**
  String get chipShowWkg;

  /// No description provided for @btnAddPacer.
  ///
  /// In en, this message translates to:
  /// **'Add Pacer'**
  String get btnAddPacer;

  /// No description provided for @btnClearPacers.
  ///
  /// In en, this message translates to:
  /// **'Clear Pacers'**
  String get btnClearPacers;

  /// No description provided for @providerMapyTitle.
  ///
  /// In en, this message translates to:
  /// **'Mapy.com REST API v1'**
  String get providerMapyTitle;

  /// No description provided for @providerMapyBadge.
  ///
  /// In en, this message translates to:
  /// **'Road & MTB + Elevation'**
  String get providerMapyBadge;

  /// No description provided for @providerMapyDesc.
  ///
  /// In en, this message translates to:
  /// **'Uses /v1/routing/route and /v1/elevation batched up to 256 points with X-Mapy-Api-Key header auth and share-URL waypoint extraction.'**
  String get providerMapyDesc;

  /// No description provided for @providerOsmTitle.
  ///
  /// In en, this message translates to:
  /// **'OpenStreetMap (BRouter / Valhalla)'**
  String get providerOsmTitle;

  /// No description provided for @providerOsmBadge.
  ///
  /// In en, this message translates to:
  /// **'Self-Hosted / Open'**
  String get providerOsmBadge;

  /// No description provided for @providerOsmDesc.
  ///
  /// In en, this message translates to:
  /// **'Generates cycling profile requests returning open GeoJSON tracks directly into Stage 1 route conditioning.'**
  String get providerOsmDesc;

  /// No description provided for @providerGoogleTitle.
  ///
  /// In en, this message translates to:
  /// **'Google Maps Link Import'**
  String get providerGoogleTitle;

  /// No description provided for @providerGoogleBadge.
  ///
  /// In en, this message translates to:
  /// **'ToS-Compliant Re-Route'**
  String get providerGoogleBadge;

  /// No description provided for @providerGoogleDesc.
  ///
  /// In en, this message translates to:
  /// **'Extracts waypoints solely from user-pasted Google Maps URLs or KML <coordinates>, then fetches compliant geometry and elevation from OSM or Mapy.com.'**
  String get providerGoogleDesc;

  /// No description provided for @syncHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'Export & Cloud Sync'**
  String get syncHeaderTitle;

  /// No description provided for @syncRecordedSamples.
  ///
  /// In en, this message translates to:
  /// **'Recorded Samples: {count}'**
  String syncRecordedSamples(int count);

  /// No description provided for @btnExportFit.
  ///
  /// In en, this message translates to:
  /// **'Export .FIT (FIT 2.0 + CORE)'**
  String get btnExportFit;

  /// No description provided for @btnExportGpx.
  ///
  /// In en, this message translates to:
  /// **'Export .GPX (GPX 1.1)'**
  String get btnExportGpx;

  /// No description provided for @btnSimulate10s.
  ///
  /// In en, this message translates to:
  /// **'Simulate 10s Ride'**
  String get btnSimulate10s;

  /// No description provided for @syncStatusReset.
  ///
  /// In en, this message translates to:
  /// **'Session reset. Record new telemetry before exporting.'**
  String get syncStatusReset;

  /// No description provided for @syncStatusNoSamples.
  ///
  /// In en, this message translates to:
  /// **'No samples recorded yet. Ride or seed demo ticks first.'**
  String get syncStatusNoSamples;

  /// No description provided for @syncStatusSummaryUnavailable.
  ///
  /// In en, this message translates to:
  /// **' (summary unavailable: {error})'**
  String syncStatusSummaryUnavailable(String error);

  /// No description provided for @syncStatusFitOk.
  ///
  /// In en, this message translates to:
  /// **'Exported FIT 2.0 ({bytes} bytes, CRC-16 valid){note}.'**
  String syncStatusFitOk(int bytes, String note);

  /// No description provided for @syncStatusFitFailed.
  ///
  /// In en, this message translates to:
  /// **'Exported FIT ({bytes} bytes) — CRC/header check failed!'**
  String syncStatusFitFailed(int bytes);

  /// No description provided for @syncStatusNoGpx.
  ///
  /// In en, this message translates to:
  /// **'No GPS trackpoints available (load a GPX route and record ticks first).'**
  String get syncStatusNoGpx;

  /// No description provided for @syncStatusGpxOk.
  ///
  /// In en, this message translates to:
  /// **'Exported GPX 1.1 ({chars} chars).'**
  String syncStatusGpxOk(int chars);

  /// No description provided for @chipDist.
  ///
  /// In en, this message translates to:
  /// **'Dist: {km} km'**
  String chipDist(String km);

  /// No description provided for @chipAvgPwr.
  ///
  /// In en, this message translates to:
  /// **'Avg Pwr: {watts} W'**
  String chipAvgPwr(int watts);

  /// No description provided for @chipAscent.
  ///
  /// In en, this message translates to:
  /// **'Ascent: {meters} m'**
  String chipAscent(int meters);

  /// No description provided for @chipMaxCore.
  ///
  /// In en, this message translates to:
  /// **'Max Core: {tempC} °C'**
  String chipMaxCore(String tempC);

  /// No description provided for @fitVerificationTitle.
  ///
  /// In en, this message translates to:
  /// **'FIT 2.0 Verification'**
  String get fitVerificationTitle;

  /// No description provided for @gpxVerificationTitle.
  ///
  /// In en, this message translates to:
  /// **'GPX 1.1 Verification'**
  String get gpxVerificationTitle;

  /// No description provided for @fitVerificationSummary.
  ///
  /// In en, this message translates to:
  /// **'{bytes} bytes  •  Header size: {headerSize}  •  Signature: {signature}  •  Protocol: 0x{protocolHex}  •  CRC-16: {crcStatus}'**
  String fitVerificationSummary(
    int bytes,
    int headerSize,
    String signature,
    String protocolHex,
    String crcStatus,
  );

  /// No description provided for @gpxVerificationSummary.
  ///
  /// In en, this message translates to:
  /// **'{chars} chars  •  Root <gpx>: {hasRoot}  •  TrackPointExtension: {hasExtension}  •  <power>: {hasPower}'**
  String gpxVerificationSummary(
    int chars,
    String hasRoot,
    String hasExtension,
    String hasPower,
  );

  /// No description provided for @statusValid.
  ///
  /// In en, this message translates to:
  /// **'VALID'**
  String get statusValid;

  /// No description provided for @statusInvalid.
  ///
  /// In en, this message translates to:
  /// **'INVALID'**
  String get statusInvalid;

  /// No description provided for @sectionCloudStrategy.
  ///
  /// In en, this message translates to:
  /// **'2026 Cloud Connector Strategy'**
  String get sectionCloudStrategy;

  /// No description provided for @connectorStravaStatus.
  ///
  /// In en, this message translates to:
  /// **'Ready (Header-Token Auth)'**
  String get connectorStravaStatus;

  /// No description provided for @connectorStravaNotes.
  ///
  /// In en, this message translates to:
  /// **'Supports OAuth2 authorization, token refresh via Authorization: Bearer headers alongside RFC 6749 bodies, multipart .fit/.gpx uploads tagged trainer=1, and route GPX import. Accounts for June 2026 developer subscription and 1 -> 10 athlete tier.'**
  String get connectorStravaNotes;

  /// No description provided for @connectorGarminStatus.
  ///
  /// In en, this message translates to:
  /// **'Read-Only Pull + 1-Click .FIT Share'**
  String get connectorGarminStatus;

  /// No description provided for @connectorGarminNotes.
  ///
  /// In en, this message translates to:
  /// **'Targets October 2026 self-service Personal API key -> 24h token for read-only .fit pulls. Direct upload awaits Starter Tier partner approval; immediate UX exports valid FIT 2.0 files for 1-click share/upload.'**
  String get connectorGarminNotes;

  /// No description provided for @connectorIntervalsStatus.
  ///
  /// In en, this message translates to:
  /// **'Open API Ready (Basic API_KEY / Bearer)'**
  String get connectorIntervalsStatus;

  /// No description provided for @connectorIntervalsNotes.
  ///
  /// In en, this message translates to:
  /// **'Direct .fit activity uploads and planned workout calendar sync available immediately using Basic API_KEY:<key> or OAuth Bearer tokens.'**
  String get connectorIntervalsNotes;

  /// No description provided for @debugTitle.
  ///
  /// In en, this message translates to:
  /// **'Debug Info'**
  String get debugTitle;

  /// No description provided for @debugCloseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close debug overlay'**
  String get debugCloseTooltip;

  /// No description provided for @debugSimulatedProfile.
  ///
  /// In en, this message translates to:
  /// **'Simulated Trainer Profile'**
  String get debugSimulatedProfile;

  /// No description provided for @debugSelectProfileHint.
  ///
  /// In en, this message translates to:
  /// **'Select trainer profile'**
  String get debugSelectProfileHint;

  /// No description provided for @debugSectionConnector.
  ///
  /// In en, this message translates to:
  /// **'Trainer Connector'**
  String get debugSectionConnector;

  /// No description provided for @debugSectionGrade.
  ///
  /// In en, this message translates to:
  /// **'Grade Pipeline'**
  String get debugSectionGrade;

  /// No description provided for @debugSectionTelemetry.
  ///
  /// In en, this message translates to:
  /// **'Telemetry & Actuators'**
  String get debugSectionTelemetry;

  /// No description provided for @debugSectionEvents.
  ///
  /// In en, this message translates to:
  /// **'Recent Events'**
  String get debugSectionEvents;

  /// No description provided for @debugNoEvents.
  ///
  /// In en, this message translates to:
  /// **'No events recorded yet.'**
  String get debugNoEvents;

  /// No description provided for @debugKvDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get debugKvDevice;

  /// No description provided for @debugKvProfileId.
  ///
  /// In en, this message translates to:
  /// **'Profile ID'**
  String get debugKvProfileId;

  /// No description provided for @debugKvBrand.
  ///
  /// In en, this message translates to:
  /// **'Brand'**
  String get debugKvBrand;

  /// No description provided for @debugKvProtocol.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get debugKvProtocol;

  /// No description provided for @debugKvControl.
  ///
  /// In en, this message translates to:
  /// **'Control'**
  String get debugKvControl;

  /// No description provided for @debugKvInFlight.
  ///
  /// In en, this message translates to:
  /// **'In-flight Op'**
  String get debugKvInFlight;

  /// No description provided for @debugKvWrites.
  ///
  /// In en, this message translates to:
  /// **'Writes'**
  String get debugKvWrites;

  /// No description provided for @debugKvMinPeriod.
  ///
  /// In en, this message translates to:
  /// **'Min Period'**
  String get debugKvMinPeriod;

  /// No description provided for @debugKvErgLag.
  ///
  /// In en, this message translates to:
  /// **'ERG Lag'**
  String get debugKvErgLag;

  /// No description provided for @debugKvGradeBias.
  ///
  /// In en, this message translates to:
  /// **'Grade Bias'**
  String get debugKvGradeBias;

  /// No description provided for @debugKvNegGrade.
  ///
  /// In en, this message translates to:
  /// **'Neg Grade'**
  String get debugKvNegGrade;

  /// No description provided for @debugKvCapabilities.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get debugKvCapabilities;

  /// No description provided for @debugKvLastCmd.
  ///
  /// In en, this message translates to:
  /// **'Last Cmd'**
  String get debugKvLastCmd;

  /// No description provided for @debugKvLastError.
  ///
  /// In en, this message translates to:
  /// **'Last Error'**
  String get debugKvLastError;

  /// No description provided for @debugKvRawGrade.
  ///
  /// In en, this message translates to:
  /// **'Raw Grade'**
  String get debugKvRawGrade;

  /// No description provided for @debugKvLookahead.
  ///
  /// In en, this message translates to:
  /// **'Lookahead'**
  String get debugKvLookahead;

  /// No description provided for @debugKvShapedGrade.
  ///
  /// In en, this message translates to:
  /// **'Shaped Grade'**
  String get debugKvShapedGrade;

  /// No description provided for @debugKvSlewRate.
  ///
  /// In en, this message translates to:
  /// **'Slew Rate'**
  String get debugKvSlewRate;

  /// No description provided for @debugKvDifficulty.
  ///
  /// In en, this message translates to:
  /// **'Difficulty'**
  String get debugKvDifficulty;

  /// No description provided for @debugKvSession.
  ///
  /// In en, this message translates to:
  /// **'Session'**
  String get debugKvSession;

  /// No description provided for @debugKvClock.
  ///
  /// In en, this message translates to:
  /// **'Clock'**
  String get debugKvClock;

  /// No description provided for @debugKvSamplesLaps.
  ///
  /// In en, this message translates to:
  /// **'Samples / Laps'**
  String get debugKvSamplesLaps;

  /// No description provided for @debugKvPower.
  ///
  /// In en, this message translates to:
  /// **'Power'**
  String get debugKvPower;

  /// No description provided for @debugKvSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get debugKvSpeed;

  /// No description provided for @debugKvDistance.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get debugKvDistance;

  /// No description provided for @debugKvCadenceHr.
  ///
  /// In en, this message translates to:
  /// **'Cadence / HR'**
  String get debugKvCadenceHr;

  /// No description provided for @debugKvCoreTemp.
  ///
  /// In en, this message translates to:
  /// **'Core Temp'**
  String get debugKvCoreTemp;

  /// No description provided for @debugKvVirtualGear.
  ///
  /// In en, this message translates to:
  /// **'Virtual Gear'**
  String get debugKvVirtualGear;

  /// No description provided for @debugKvSmartFan.
  ///
  /// In en, this message translates to:
  /// **'Smart Fan'**
  String get debugKvSmartFan;

  /// No description provided for @debugKvPitch.
  ///
  /// In en, this message translates to:
  /// **'Pitch'**
  String get debugKvPitch;

  /// No description provided for @debugKvSegment.
  ///
  /// In en, this message translates to:
  /// **'Segment'**
  String get debugKvSegment;

  /// No description provided for @debugValGranted.
  ///
  /// In en, this message translates to:
  /// **'granted'**
  String get debugValGranted;

  /// No description provided for @debugValNone.
  ///
  /// In en, this message translates to:
  /// **'none'**
  String get debugValNone;

  /// No description provided for @debugValYes.
  ///
  /// In en, this message translates to:
  /// **'yes'**
  String get debugValYes;

  /// No description provided for @debugValNo.
  ///
  /// In en, this message translates to:
  /// **'no'**
  String get debugValNo;

  /// No description provided for @debugValPaused.
  ///
  /// In en, this message translates to:
  /// **'PAUSED'**
  String get debugValPaused;

  /// No description provided for @debugValLive.
  ///
  /// In en, this message translates to:
  /// **'LIVE'**
  String get debugValLive;

  /// No description provided for @debugValWrites.
  ///
  /// In en, this message translates to:
  /// **'{sent} sent / {failed} failed'**
  String debugValWrites(int sent, int failed);

  /// No description provided for @debugValDifficulty.
  ///
  /// In en, this message translates to:
  /// **'up {up}% / dn {down}%'**
  String debugValDifficulty(int up, int down);

  /// No description provided for @debugValFanOverride.
  ///
  /// In en, this message translates to:
  /// **'{percent}% (SAFETY 100%)'**
  String debugValFanOverride(String percent);

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @settingsHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings — Rider, Bike & Devices'**
  String get settingsHeaderTitle;

  /// No description provided for @settingsRiderCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Rider & Bike Profile'**
  String get settingsRiderCardTitle;

  /// No description provided for @settingsTotalMassChip.
  ///
  /// In en, this message translates to:
  /// **'Total System Mass: {massKg} kg'**
  String settingsTotalMassChip(String massKg);

  /// No description provided for @settingsSavedToEngine.
  ///
  /// In en, this message translates to:
  /// **'Synced to physics engine'**
  String get settingsSavedToEngine;

  /// No description provided for @settingsRiderWeight.
  ///
  /// In en, this message translates to:
  /// **'Rider Weight'**
  String get settingsRiderWeight;

  /// No description provided for @settingsBikeWeight.
  ///
  /// In en, this message translates to:
  /// **'Bike Weight'**
  String get settingsBikeWeight;

  /// No description provided for @settingsBikeType.
  ///
  /// In en, this message translates to:
  /// **'Bike Type'**
  String get settingsBikeType;

  /// No description provided for @bikeTypeRoad.
  ///
  /// In en, this message translates to:
  /// **'Road'**
  String get bikeTypeRoad;

  /// No description provided for @bikeTypeTt.
  ///
  /// In en, this message translates to:
  /// **'TT / Aero'**
  String get bikeTypeTt;

  /// No description provided for @bikeTypeGravel.
  ///
  /// In en, this message translates to:
  /// **'Gravel'**
  String get bikeTypeGravel;

  /// No description provided for @bikeTypeMtb.
  ///
  /// In en, this message translates to:
  /// **'MTB'**
  String get bikeTypeMtb;

  /// No description provided for @settingsRidingPosition.
  ///
  /// In en, this message translates to:
  /// **'Riding Position'**
  String get settingsRidingPosition;

  /// No description provided for @posTops.
  ///
  /// In en, this message translates to:
  /// **'Tops / Upright'**
  String get posTops;

  /// No description provided for @posHoods.
  ///
  /// In en, this message translates to:
  /// **'Hoods'**
  String get posHoods;

  /// No description provided for @posDrops.
  ///
  /// In en, this message translates to:
  /// **'Drops'**
  String get posDrops;

  /// No description provided for @posAero.
  ///
  /// In en, this message translates to:
  /// **'Aero / TT Bars'**
  String get posAero;

  /// No description provided for @settingsAeroCda.
  ///
  /// In en, this message translates to:
  /// **'Aero Drag (CdA)'**
  String get settingsAeroCda;

  /// No description provided for @settingsRollingCrr.
  ///
  /// In en, this message translates to:
  /// **'Rolling Res. (Crr)'**
  String get settingsRollingCrr;

  /// No description provided for @settingsWheelCirc.
  ///
  /// In en, this message translates to:
  /// **'Wheel Circ.'**
  String get settingsWheelCirc;

  /// No description provided for @settingsFtp.
  ///
  /// In en, this message translates to:
  /// **'FTP'**
  String get settingsFtp;

  /// No description provided for @settingsMaxHr.
  ///
  /// In en, this message translates to:
  /// **'Max Heart Rate'**
  String get settingsMaxHr;

  /// No description provided for @settingsTrainerCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Smart Trainer Connection'**
  String get settingsTrainerCardTitle;

  /// No description provided for @settingsSimOnlyBadge.
  ///
  /// In en, this message translates to:
  /// **'Simulation'**
  String get settingsSimOnlyBadge;

  /// No description provided for @settingsTrainerBleNote.
  ///
  /// In en, this message translates to:
  /// **'Universal connector (FTMS, Tacx FE-C, Wahoo legacy, virtual power). Pair a real trainer above for live BLE control, or pick a profile below for simulator testing and custom quirk overrides.'**
  String get settingsTrainerBleNote;

  /// No description provided for @settingsActiveProtocol.
  ///
  /// In en, this message translates to:
  /// **'Active Protocol'**
  String get settingsActiveProtocol;

  /// No description provided for @settingsTrainerProfile.
  ///
  /// In en, this message translates to:
  /// **'Trainer Model / Profile'**
  String get settingsTrainerProfile;

  /// No description provided for @btnConnectTrainer.
  ///
  /// In en, this message translates to:
  /// **'Connect Trainer'**
  String get btnConnectTrainer;

  /// No description provided for @settingsQuirkOverrides.
  ///
  /// In en, this message translates to:
  /// **'Custom Trainer Quirk Overrides'**
  String get settingsQuirkOverrides;

  /// No description provided for @settingsMinPeriod.
  ///
  /// In en, this message translates to:
  /// **'Min Command Period'**
  String get settingsMinPeriod;

  /// No description provided for @settingsErgLag.
  ///
  /// In en, this message translates to:
  /// **'ERG Response Lag'**
  String get settingsErgLag;

  /// No description provided for @settingsGradeBias.
  ///
  /// In en, this message translates to:
  /// **'Grade Scale Bias'**
  String get settingsGradeBias;

  /// No description provided for @settingsNegGrade.
  ///
  /// In en, this message translates to:
  /// **'Negative Grade (Downhill Drive)'**
  String get settingsNegGrade;

  /// No description provided for @btnApplyOverrides.
  ///
  /// In en, this message translates to:
  /// **'Apply Overrides'**
  String get btnApplyOverrides;

  /// No description provided for @btnResetOverrides.
  ///
  /// In en, this message translates to:
  /// **'Reset Defaults'**
  String get btnResetOverrides;

  /// No description provided for @settingsSensorsCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Sensors & Accessories'**
  String get settingsSensorsCardTitle;

  /// No description provided for @settingsSensorsBleNote.
  ///
  /// In en, this message translates to:
  /// **'Connected BLE sensors appear below as Live. PowerMatch is wired directly to the Rust ERG control loop; accessory toggles without live hardware remain simulator preview.'**
  String get settingsSensorsBleNote;

  /// No description provided for @sensorHrTitle.
  ///
  /// In en, this message translates to:
  /// **'Heart Rate Monitor'**
  String get sensorHrTitle;

  /// No description provided for @sensorHrSubtitle.
  ///
  /// In en, this message translates to:
  /// **'BLE HRS (0x180D)'**
  String get sensorHrSubtitle;

  /// No description provided for @sensorPmTitle.
  ///
  /// In en, this message translates to:
  /// **'External Power Meter'**
  String get sensorPmTitle;

  /// No description provided for @sensorPmSubtitle.
  ///
  /// In en, this message translates to:
  /// **'BLE CPS (0x1818)'**
  String get sensorPmSubtitle;

  /// No description provided for @sensorPowerMatchTitle.
  ///
  /// In en, this message translates to:
  /// **'PowerMatch (Prefer External Power Meter)'**
  String get sensorPowerMatchTitle;

  /// No description provided for @sensorPowerMatchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Anti-windup PI control keeps trainer resistance locked to your crank/pedal power meter'**
  String get sensorPowerMatchSubtitle;

  /// No description provided for @sensorCscTitle.
  ///
  /// In en, this message translates to:
  /// **'Speed / Cadence Sensor'**
  String get sensorCscTitle;

  /// No description provided for @sensorCscSubtitle.
  ///
  /// In en, this message translates to:
  /// **'BLE CSC (0x1816) — enables virtual power for classic trainers'**
  String get sensorCscSubtitle;

  /// No description provided for @sensorCoreTitle.
  ///
  /// In en, this message translates to:
  /// **'CORE Body Temperature Sensor'**
  String get sensorCoreTitle;

  /// No description provided for @sensorCoreSubtitle.
  ///
  /// In en, this message translates to:
  /// **'greenTEG CORE BLE — drives closed-loop thermal fan & FIT developer fields'**
  String get sensorCoreSubtitle;

  /// No description provided for @sensorPitchTitle.
  ///
  /// In en, this message translates to:
  /// **'Smart Bike Pitch Actuator'**
  String get sensorPitchTitle;

  /// No description provided for @sensorPitchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Elite Rizer / Wahoo KICKR CLIMB / DIY bridge'**
  String get sensorPitchSubtitle;

  /// No description provided for @sensorFanTitle.
  ///
  /// In en, this message translates to:
  /// **'Smart Fan'**
  String get sensorFanTitle;

  /// No description provided for @sensorFanSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Wahoo Headwind / Elite Aria / MQTT-ESPHome'**
  String get sensorFanSubtitle;

  /// No description provided for @sensorStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Simulated (UI preview)'**
  String get sensorStatusConnected;

  /// No description provided for @sensorStatusDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get sensorStatusDisconnected;

  /// No description provided for @sensorStatusLiveConnected.
  ///
  /// In en, this message translates to:
  /// **'Live BLE ({deviceName})'**
  String sensorStatusLiveConnected(String deviceName);

  /// No description provided for @tooltipShiftDown.
  ///
  /// In en, this message translates to:
  /// **'Shift down'**
  String get tooltipShiftDown;

  /// No description provided for @tooltipShiftUp.
  ///
  /// In en, this message translates to:
  /// **'Shift up'**
  String get tooltipShiftUp;

  /// No description provided for @rideModeLiveBle.
  ///
  /// In en, this message translates to:
  /// **'LIVE BLE'**
  String get rideModeLiveBle;

  /// No description provided for @rideModeSimulator.
  ///
  /// In en, this message translates to:
  /// **'SIM'**
  String get rideModeSimulator;

  /// No description provided for @settingsBleCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth Devices (Live BLE)'**
  String get settingsBleCardTitle;

  /// No description provided for @settingsLiveBadge.
  ///
  /// In en, this message translates to:
  /// **'Live BLE'**
  String get settingsLiveBadge;

  /// No description provided for @btnScanBle.
  ///
  /// In en, this message translates to:
  /// **'Scan Devices'**
  String get btnScanBle;

  /// No description provided for @btnStopScan.
  ///
  /// In en, this message translates to:
  /// **'Stop Scan'**
  String get btnStopScan;

  /// No description provided for @btnConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get btnConnect;

  /// No description provided for @btnDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get btnDisconnect;

  /// No description provided for @bleStatusReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get bleStatusReady;

  /// No description provided for @bleStatusScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning...'**
  String get bleStatusScanning;

  /// No description provided for @bleStatusOff.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth Off'**
  String get bleStatusOff;

  /// No description provided for @bleStatusPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Permission Denied'**
  String get bleStatusPermissionDenied;

  /// No description provided for @bleStatusUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get bleStatusUnsupported;

  /// No description provided for @bleStatusError.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth Error'**
  String get bleStatusError;

  /// No description provided for @settingsBleAutoReconnect.
  ///
  /// In en, this message translates to:
  /// **'Auto-reconnect dropped devices'**
  String get settingsBleAutoReconnect;

  /// No description provided for @settingsBleShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all BLE devices'**
  String get settingsBleShowAll;

  /// No description provided for @settingsBleEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Tap Scan Devices to discover nearby smart trainers, heart-rate monitors, power meters, speed/cadence, or CORE sensors.'**
  String get settingsBleEmptyHint;

  /// No description provided for @settingsBleReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting ({attempt})...'**
  String settingsBleReconnecting(int attempt);

  /// No description provided for @bleRoleTrainer.
  ///
  /// In en, this message translates to:
  /// **'Trainer'**
  String get bleRoleTrainer;

  /// No description provided for @bleRoleHr.
  ///
  /// In en, this message translates to:
  /// **'HR'**
  String get bleRoleHr;

  /// No description provided for @bleRolePower.
  ///
  /// In en, this message translates to:
  /// **'Power'**
  String get bleRolePower;

  /// No description provided for @bleRoleCsc.
  ///
  /// In en, this message translates to:
  /// **'CSC'**
  String get bleRoleCsc;

  /// No description provided for @bleRoleCore.
  ///
  /// In en, this message translates to:
  /// **'CORE'**
  String get bleRoleCore;

  /// No description provided for @btnSaveFit.
  ///
  /// In en, this message translates to:
  /// **'Save .FIT'**
  String get btnSaveFit;

  /// No description provided for @btnSaveGpx.
  ///
  /// In en, this message translates to:
  /// **'Save .GPX'**
  String get btnSaveGpx;

  /// No description provided for @btnShareFit.
  ///
  /// In en, this message translates to:
  /// **'Share .FIT'**
  String get btnShareFit;

  /// No description provided for @btnShareGpx.
  ///
  /// In en, this message translates to:
  /// **'Share .GPX'**
  String get btnShareGpx;

  /// No description provided for @syncStatusSavedFile.
  ///
  /// In en, this message translates to:
  /// **'Saved {fileName} to {filePath}'**
  String syncStatusSavedFile(String fileName, String filePath);

  /// No description provided for @syncStatusSharedFile.
  ///
  /// In en, this message translates to:
  /// **'Shared {fileName}'**
  String syncStatusSharedFile(String fileName);

  /// No description provided for @syncStatusShareDismissed.
  ///
  /// In en, this message translates to:
  /// **'Share canceled for {fileName}'**
  String syncStatusShareDismissed(String fileName);

  /// No description provided for @syncStatusExportError.
  ///
  /// In en, this message translates to:
  /// **'File export failed: {error}'**
  String syncStatusExportError(String error);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['cs', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'cs':
      return AppLocalizationsCs();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
