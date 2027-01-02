// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Czech (`cs`).
class AppLocalizationsCs extends AppLocalizations {
  AppLocalizationsCs([String locale = 'cs']) : super(locale);

  @override
  String get appTitle => 'UniTrainer';

  @override
  String get navRide => 'Jízda';

  @override
  String get navWorkouts => 'Tréninky';

  @override
  String get navRoutes => 'Trasy';

  @override
  String get navSync => 'Export';

  @override
  String get appBarDebug => 'Ladění';

  @override
  String get languageTooltip => 'Jazyk';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageCzech => 'Čeština';

  @override
  String engineError(String message) {
    return 'Chyba enginu: $message';
  }

  @override
  String lapLabel(int number) {
    return 'Kolo $number';
  }

  @override
  String get presetSilk => 'Hladký';

  @override
  String get presetNatural => 'Přirozený';

  @override
  String get presetCrisp => 'Ostrý';

  @override
  String get fanModeCooling => 'Chlazení';

  @override
  String get fanModeHeatAcclimation => 'Tepelná aklimatizace';

  @override
  String get blockTypeWarmupRamp => 'Zahřátí (rampa)';

  @override
  String get blockTypeSteady => 'Konstantní';

  @override
  String get blockTypeCooldownRamp => 'Vyjetí (rampa)';

  @override
  String get blockTypeFreeRideSlope => 'Volná jízda (sklon)';

  @override
  String get blockTypeRepeat => 'Opakování (On/Off)';

  @override
  String rideHeaderMetrics(
    String elapsed,
    String distanceKm,
    int ftpWatts,
    int lapCount,
  ) {
    return 'Čas $elapsed  •  $distanceKm km  •  FTP $ftpWatts W  •  Kola $lapCount';
  }

  @override
  String get btnPause => 'Pauza';

  @override
  String get btnResume => 'Pokračovat';

  @override
  String get btnStart => 'Start';

  @override
  String get btnLap => 'Kolo';

  @override
  String get btnReset => 'Reset';

  @override
  String get protocolRampTest => 'Rampový test';

  @override
  String get protocolFtp20Min => '20min FTP test';

  @override
  String ftpResultBanner(String protocol, int metricWatts, int ftpWatts) {
    return '$protocol dokončen — Metrika $metricWatts W  •  Nový odhad FTP: $ftpWatts W';
  }

  @override
  String btnApplyFtp(int ftpWatts) {
    return 'Použít FTP $ftpWatts W';
  }

  @override
  String get workoutReady => 'Připraveno';

  @override
  String get activeWorkoutFallback => 'Aktivní trénink';

  @override
  String get pressStartToBegin => 'Stiskněte Start nebo +1s pro zahájení';

  @override
  String get btnRampFailure => 'Selhání v rampě';

  @override
  String get metricPower => 'VÝKON';

  @override
  String metricPowerSubtitle(int power3sWatts, int pctFtp) {
    return '3s $power3sWatts W  •  $pctFtp% FTP';
  }

  @override
  String get metricHeartRate => 'TEPOVÁ FREKVENCE';

  @override
  String get metricHeartRateSubtitle => 'Připojený snímač tepu';

  @override
  String get metricSpeed => 'RYCHLOST';

  @override
  String get metricSpeedSubtitle => 'Fyzika jízdního odporu';

  @override
  String get metricCadence => 'KADENCE';

  @override
  String get metricCadenceSubtitle => 'Otáčky klik';

  @override
  String get metricCoreTemp => 'TEPLOTA JÁDRA';

  @override
  String get metricCoreNoReading => 'Bez údaje o teplotě';

  @override
  String get metricSafetyOverrideActive => 'AKTIVNÍ BEZPEČNOSTNÍ PŘEPIS';

  @override
  String get metricGrade => 'SKLON';

  @override
  String metricGradeRaw(String rawGrade) {
    return 'Surový $rawGrade%';
  }

  @override
  String get metricVirtualGear => 'VIRTUÁLNÍ PŘEVOD';

  @override
  String get metricVirtualGearSubtitle => '24rychlostní silniční kazeta';

  @override
  String get metricFanPitch => 'VENTILÁTOR / NÁKLON';

  @override
  String metricFanPitchOverride(String pitchPercent) {
    return '100% PŘEPIS  •  Náklon $pitchPercent%';
  }

  @override
  String metricFanPitchNormal(String pitchPercent, String fanMode) {
    return 'Náklon $pitchPercent%  •  $fanMode';
  }

  @override
  String get metricPacerGap => 'ODSTUP VODIČE';

  @override
  String get routeProjectionTitle => '2D projekce trasy';

  @override
  String get btnLoadSample => 'Načíst ukázku';

  @override
  String get elevationProfileTitle => 'Výškový profil';

  @override
  String get chipRawOverlay => 'Původní profil';

  @override
  String get controlsCardTitle => 'Simulátor trenažéru a vyhlazování';

  @override
  String get labelPedalPower => 'Výkon šlapání';

  @override
  String get labelUphillDiff => 'Obtížn. stoup.';

  @override
  String get labelDownhillDiff => 'Obtížn. kles.';

  @override
  String get labelFeelPreset => 'Profil pocitu:';

  @override
  String get labelFan => 'Ventilátor:';

  @override
  String get workoutsHeaderTitle =>
      'Výkonnostní testy a strukturované tréninky';

  @override
  String workoutsScaledToFtp(int ftpWatts) {
    return 'Přizpůsobeno aktivnímu FTP: $ftpWatts W';
  }

  @override
  String get btnCustomBuilder => 'Vlastní editor';

  @override
  String get sectionFtpPowerTests => 'FTP výkonnostní testy';

  @override
  String get sectionBuiltInLibrary => 'Vestavěná knihovna tréninků';

  @override
  String get builderTitle => 'Editor vlastních intervalů';

  @override
  String get builderDefaultName => 'Vlastní trénink';

  @override
  String get builderDefaultDescription =>
      'Vytvořeno v editoru vlastních intervalů UniTrainer';

  @override
  String get builderAddBlockError =>
      'Přidejte alespoň jeden blok pro náhled zátěže.';

  @override
  String get btnStartRide => 'Spustit jízdu';

  @override
  String get labelWorkoutName => 'Název tréninku';

  @override
  String chipDuration(String duration) {
    return 'Délka: $duration';
  }

  @override
  String chipWork(int workKj) {
    return 'Práce: $workKj kJ';
  }

  @override
  String get btnSwitchToPercentFtp => 'Přepnout na %FTP';

  @override
  String get btnSwitchToWatts => 'Přepnout na Watty';

  @override
  String get tooltipRemoveBlock => 'Odstranit blok';

  @override
  String get labelDuration => 'Délka';

  @override
  String get labelGrade => 'Sklon';

  @override
  String get labelTarget => 'Cíl';

  @override
  String get labelStartOn => 'Start/Zátěž';

  @override
  String get labelEndTarget => 'Koncový cíl';

  @override
  String get labelRecovery => 'Odpočinek';

  @override
  String get labelRepeats => 'Opakování';

  @override
  String get routesHeaderTitle => 'Trasy a vyhlazování výšky (Fáze 1)';

  @override
  String get btnLoadSampleGpx => 'Načíst ukázkovou horskou GPX trasu';

  @override
  String get labelPasteGpx => 'Vložte vlastní GPX XML (<trkpt> nebo <rtept>)';

  @override
  String get btnConditionPastedGpx => 'Zpracovat vložené GPX';

  @override
  String get errorPasteGpxFirst =>
      'Nejprve vložte GPX XML nebo načtěte ukázkovou trasu.';

  @override
  String get customGpxRouteName => 'Vlastní GPX trasa';

  @override
  String routePresetHeading(String routeName, String presetLabel) {
    return '$routeName  •  Profil $presetLabel';
  }

  @override
  String routeStatsSummary(
    String distanceKm,
    int ascentM,
    int descentM,
    String rawGrade,
    String smoothedGrade,
  ) {
    return '$distanceKm km  •  Stoupání $ascentM m  •  Klesání $descentM m  •  Max. surový sklon $rawGrade% -> Vyhlazený $smoothedGrade%';
  }

  @override
  String get chartElevationComparison =>
      'Výška: Surová (červená) vs. Vyhlazená (barevná)';

  @override
  String get chartGradeComparison =>
      'Sklon %: Surový pilovitý profil (červená) vs. Omezené zakřivení (zelená)';

  @override
  String detectedClimbsTitle(int count) {
    return 'Rozpoznaná stoupání ($count)';
  }

  @override
  String get noClimbsDetected =>
      'Nebylo rozpoznáno žádné souvislé stoupání >= 3.0 % na >= 300 m.';

  @override
  String get colStart => 'Start';

  @override
  String get colLength => 'Délka';

  @override
  String get colGain => 'Převýšení';

  @override
  String get colAvgPercent => 'Prům. %';

  @override
  String get colMaxPercent => 'Max. %';

  @override
  String get pacerCardTitle => 'Virtuální wattový vodič';

  @override
  String get chipShowWkg => 'Zobrazit W/kg';

  @override
  String get btnAddPacer => 'Přidat vodiče';

  @override
  String get btnClearPacers => 'Smazat vodiče';

  @override
  String get providerMapyTitle => 'Mapy.com REST API v1';

  @override
  String get providerMapyBadge => 'Silnice, MTB + Výškový profil';

  @override
  String get providerMapyDesc =>
      'Používá /v1/routing/route a /v1/elevation v dávkách po 256 bodech s hlavičkou X-Mapy-Api-Key a extrakcí průjezdních bodů ze sdílených URL.';

  @override
  String get providerOsmTitle => 'OpenStreetMap (BRouter / Valhalla)';

  @override
  String get providerOsmBadge => 'Vlastní server / Otevřené';

  @override
  String get providerOsmDesc =>
      'Generuje požadavky na cyklistické trasy vracející otevřené GeoJSON trasy přímo do Fáze 1 vyhlazování trasy.';

  @override
  String get providerGoogleTitle => 'Import odkazu Google Maps';

  @override
  String get providerGoogleBadge => 'Přetrasování v souladu s ToS';

  @override
  String get providerGoogleDesc =>
      'Extrahuje průjezdní body pouze z uživatelem vložených odkazů Google Maps nebo KML <coordinates> a následně stáhne legální geometrii a výšku z OSM nebo Mapy.com.';

  @override
  String get syncHeaderTitle => 'Export a cloudová synchronizace';

  @override
  String syncRecordedSamples(int count) {
    return 'Zaznamenané vzorky: $count';
  }

  @override
  String get btnExportFit => 'Exportovat .FIT (FIT 2.0 + CORE)';

  @override
  String get btnExportGpx => 'Exportovat .GPX (GPX 1.1)';

  @override
  String get btnSimulate10s => 'Simulovat 10s jízdu';

  @override
  String get syncStatusReset =>
      'Relace resetována. Před exportem zaznamenejte novou telemetrii.';

  @override
  String get syncStatusNoSamples =>
      'Zatím nejsou zaznamenány žádné vzorky. Nejprve jeďte nebo nasimulujte jízdu.';

  @override
  String syncStatusSummaryUnavailable(String error) {
    return ' (souhrn nedostupný: $error)';
  }

  @override
  String syncStatusFitOk(int bytes, String note) {
    return 'Exportováno FIT 2.0 ($bytes bajtů, CRC-16 platný)$note.';
  }

  @override
  String syncStatusFitFailed(int bytes) {
    return 'Exportováno FIT ($bytes bajtů) — kontrola CRC/hlavičky selhala!';
  }

  @override
  String get syncStatusNoGpx =>
      'Žádné GPS body nejsou k dispozici (nejprve načtěte GPX trasu a zaznamenejte jízdu).';

  @override
  String syncStatusGpxOk(int chars) {
    return 'Exportováno GPX 1.1 ($chars znaků).';
  }

  @override
  String chipDist(String km) {
    return 'Vzdál.: $km km';
  }

  @override
  String chipAvgPwr(int watts) {
    return 'Prům. výk.: $watts W';
  }

  @override
  String chipAscent(int meters) {
    return 'Stoupání: $meters m';
  }

  @override
  String chipMaxCore(String tempC) {
    return 'Max. jádro: $tempC °C';
  }

  @override
  String get fitVerificationTitle => 'Ověření FIT 2.0';

  @override
  String get gpxVerificationTitle => 'Ověření GPX 1.1';

  @override
  String fitVerificationSummary(
    int bytes,
    int headerSize,
    String signature,
    String protocolHex,
    String crcStatus,
  ) {
    return '$bytes B  •  Hlavička: $headerSize  •  Signatura: $signature  •  Protokol: 0x$protocolHex  •  CRC-16: $crcStatus';
  }

  @override
  String gpxVerificationSummary(
    int chars,
    String hasRoot,
    String hasExtension,
    String hasPower,
  ) {
    return '$chars znaků  •  Kořen <gpx>: $hasRoot  •  TrackPointExtension: $hasExtension  •  <power>: $hasPower';
  }

  @override
  String get statusValid => 'PLATNÉ';

  @override
  String get statusInvalid => 'NEPLATNÉ';

  @override
  String get sectionCloudStrategy => 'Cloudové konektory 2026';

  @override
  String get connectorStravaStatus => 'Připraveno (Bearer hlavička)';

  @override
  String get connectorStravaNotes =>
      'Podporuje OAuth2 autorizaci, obnovu tokenu přes hlavičku Authorization: Bearer spolu s tělem RFC 6749, multipart nahrávání .fit/.gpx se značkou trainer=1 a import GPX tras. Počítá s předplatným pro vývojáře od června 2026 a limitem 1 -> 10 sportovců.';

  @override
  String get connectorGarminStatus =>
      'Pouze čtení + sdílení .FIT na 1 kliknutí';

  @override
  String get connectorGarminNotes =>
      'Cílí na samoobslužné Personal API (říjen 2026, 24h token) pro stahování .fit aktivit. Přímé nahrávání čeká na schválení Starter Tier; ihned exportuje platné soubory FIT 2.0 pro sdílení na 1 kliknutí.';

  @override
  String get connectorIntervalsStatus =>
      'Otevřené API připraveno (Basic API_KEY / Bearer)';

  @override
  String get connectorIntervalsNotes =>
      'Přímé nahrávání .fit aktivit a synchronizace plánovaných tréninků jsou k dispozici ihned pomocí Basic API_KEY:<klíč> nebo OAuth Bearer tokenu.';

  @override
  String get debugTitle => 'Ladicí informace';

  @override
  String get debugCloseTooltip => 'Zavřít ladicí překryv';

  @override
  String get debugSimulatedProfile => 'Simulovaný profil trenažéru';

  @override
  String get debugSelectProfileHint => 'Vyberte profil trenažéru';

  @override
  String get debugSectionConnector => 'Konektor trenažéru';

  @override
  String get debugSectionGrade => 'Zpracování sklonu';

  @override
  String get debugSectionTelemetry => 'Telemetrie a akční členy';

  @override
  String get debugSectionEvents => 'Poslední události';

  @override
  String get debugNoEvents => 'Zatím nebyly zaznamenány žádné události.';

  @override
  String get debugKvDevice => 'Zařízení';

  @override
  String get debugKvProfileId => 'ID profilu';

  @override
  String get debugKvBrand => 'Značka';

  @override
  String get debugKvProtocol => 'Protokol';

  @override
  String get debugKvControl => 'Řízení';

  @override
  String get debugKvInFlight => 'Probíhající příkaz';

  @override
  String get debugKvWrites => 'Zápisy';

  @override
  String get debugKvMinPeriod => 'Min. perioda';

  @override
  String get debugKvErgLag => 'Zpoždění ERG';

  @override
  String get debugKvGradeBias => 'Korekce skl.';

  @override
  String get debugKvNegGrade => 'Záp. sklon';

  @override
  String get debugKvCapabilities => 'Funkce';

  @override
  String get debugKvLastCmd => 'Posl. příkaz';

  @override
  String get debugKvLastError => 'Posl. chyba';

  @override
  String get debugKvRawGrade => 'Surový sklon';

  @override
  String get debugKvLookahead => 'Výhled';

  @override
  String get debugKvShapedGrade => 'Vyhl. sklon';

  @override
  String get debugKvSlewRate => 'Rychl. změny';

  @override
  String get debugKvDifficulty => 'Obtížnost';

  @override
  String get debugKvSession => 'Relace';

  @override
  String get debugKvClock => 'Časovač';

  @override
  String get debugKvSamplesLaps => 'Vzorky / Kola';

  @override
  String get debugKvPower => 'Výkon';

  @override
  String get debugKvSpeed => 'Rychlost';

  @override
  String get debugKvDistance => 'Vzdálenost';

  @override
  String get debugKvCadenceHr => 'Kadence / Tep';

  @override
  String get debugKvCoreTemp => 'Teplota jádra';

  @override
  String get debugKvVirtualGear => 'Virt. převod';

  @override
  String get debugKvSmartFan => 'Ventilátor';

  @override
  String get debugKvPitch => 'Náklon';

  @override
  String get debugKvSegment => 'Segment';

  @override
  String get debugValGranted => 'uděleno';

  @override
  String get debugValNone => 'žádné';

  @override
  String get debugValYes => 'ano';

  @override
  String get debugValNo => 'ne';

  @override
  String get debugValPaused => 'POZASTAVENO';

  @override
  String get debugValLive => 'ŽIVĚ';

  @override
  String debugValWrites(int sent, int failed) {
    return '$sent odesláno / $failed chyb';
  }

  @override
  String debugValDifficulty(int up, int down) {
    return 'stoup. $up% / kles. $down%';
  }

  @override
  String debugValFanOverride(String percent) {
    return '$percent% (BEZPEČN. 100%)';
  }

  @override
  String get navSettings => 'Nastavení';

  @override
  String get settingsHeaderTitle => 'Nastavení — Jezdec, kolo a zařízení';

  @override
  String get settingsRiderCardTitle => 'Profil jezdce a kola';

  @override
  String settingsTotalMassChip(String massKg) {
    return 'Celková hmotnost soustavy: $massKg kg';
  }

  @override
  String get settingsSavedToEngine => 'Synchronizováno s fyzikálním enginem';

  @override
  String get settingsRiderWeight => 'Hmotnost jezdce';

  @override
  String get settingsBikeWeight => 'Hmotnost kola';

  @override
  String get settingsBikeType => 'Typ kola';

  @override
  String get bikeTypeRoad => 'Silniční';

  @override
  String get bikeTypeTt => 'Časovka / Aero';

  @override
  String get bikeTypeGravel => 'Gravel';

  @override
  String get bikeTypeMtb => 'Horské (MTB)';

  @override
  String get settingsRidingPosition => 'Jízdní pozice';

  @override
  String get posTops => 'Nahoře / Vzpřímeně';

  @override
  String get posHoods => 'Na pákách';

  @override
  String get posDrops => 'V obloucích';

  @override
  String get posAero => 'Aero / Hrazda';

  @override
  String get settingsAeroCda => 'Aerod. odpor (CdA)';

  @override
  String get settingsRollingCrr => 'Valivý odpor (Crr)';

  @override
  String get settingsWheelCirc => 'Obvod kola';

  @override
  String get settingsFtp => 'FTP';

  @override
  String get settingsMaxHr => 'Max. tepová frekvence';

  @override
  String get settingsTrainerCardTitle => 'Připojení chytrého trenažéru';

  @override
  String get settingsSimOnlyBadge => 'Simulace';

  @override
  String get settingsTrainerBleNote =>
      'Univerzální konektor (FTMS, Tacx FE-C, starší Wahoo, virtuální výkon). Spárujte reálný trenažér výše pro živé BLE řízení, nebo vyberte profil níže pro simulaci a vlastní úpravy.';

  @override
  String get settingsActiveProtocol => 'Aktivní protokol';

  @override
  String get settingsTrainerProfile => 'Model / profil trenažéru';

  @override
  String get btnConnectTrainer => 'Připojit trenažér';

  @override
  String get settingsQuirkOverrides => 'Vlastní úpravy chování trenažéru';

  @override
  String get settingsMinPeriod => 'Min. perioda příkazů';

  @override
  String get settingsErgLag => 'Zpoždění ERG';

  @override
  String get settingsGradeBias => 'Korekce sklonu';

  @override
  String get settingsNegGrade => 'Záporný sklon (pohon z kopce)';

  @override
  String get btnApplyOverrides => 'Použít úpravy';

  @override
  String get btnResetOverrides => 'Obnovit výchozí';

  @override
  String get settingsSensorsCardTitle => 'Snímače a příslušenství';

  @override
  String get settingsSensorsBleNote =>
      'Připojené BLE snímače se níže zobrazí jako Živé. PowerMatch je napojen přímo na Rust ERG regulaci; přepínače příslušenství bez živého hardwaru zůstávají jako simulace.';

  @override
  String get sensorHrTitle => 'Snímač tepové frekvence';

  @override
  String get sensorHrSubtitle => 'BLE HRS (0x180D)';

  @override
  String get sensorPmTitle => 'Externí wattmetr';

  @override
  String get sensorPmSubtitle => 'BLE CPS (0x1818)';

  @override
  String get sensorPowerMatchTitle =>
      'PowerMatch (upřednostnit externí wattmetr)';

  @override
  String get sensorPowerMatchSubtitle =>
      'PI regulace s ochranou proti saturaci drží odpor trenažéru podle wattmetru na klikách/pedálech';

  @override
  String get sensorCscTitle => 'Snímač rychlosti / kadence';

  @override
  String get sensorCscSubtitle =>
      'BLE CSC (0x1816) — umožňuje virtuální výkon pro klasické trenažéry';

  @override
  String get sensorCoreTitle => 'Snímač tělesné teploty CORE';

  @override
  String get sensorCoreSubtitle =>
      'greenTEG CORE BLE — řídí chytrý ventilátor a ukládá data do FIT';

  @override
  String get sensorPitchTitle => 'Naklápěč kola (simulace stoupání)';

  @override
  String get sensorPitchSubtitle =>
      'Elite Rizer / Wahoo KICKR CLIMB / DIY adaptér';

  @override
  String get sensorFanTitle => 'Chytrý ventilátor';

  @override
  String get sensorFanSubtitle => 'Wahoo Headwind / Elite Aria / MQTT-ESPHome';

  @override
  String get sensorStatusConnected => 'Simulováno (náhled UI)';

  @override
  String get sensorStatusDisconnected => 'Odpojeno';

  @override
  String sensorStatusLiveConnected(String deviceName) {
    return 'Živé BLE ($deviceName)';
  }

  @override
  String get tooltipShiftDown => 'Podřadit';

  @override
  String get tooltipShiftUp => 'Přeřadit nahoru';

  @override
  String get rideModeLiveBle => 'ŽIVÉ BLE';

  @override
  String get rideModeSimulator => 'SIM';

  @override
  String get settingsBleCardTitle => 'Bluetooth zařízení (živé BLE)';

  @override
  String get settingsLiveBadge => 'Živé BLE';

  @override
  String get btnScanBle => 'Hledat zařízení';

  @override
  String get btnStopScan => 'Zastavit hledání';

  @override
  String get btnConnect => 'Připojit';

  @override
  String get btnDisconnect => 'Odpojit';

  @override
  String get bleStatusReady => 'Připraveno';

  @override
  String get bleStatusScanning => 'Hledání...';

  @override
  String get bleStatusOff => 'Bluetooth vypnuto';

  @override
  String get bleStatusPermissionDenied => 'Bez oprávnění';

  @override
  String get bleStatusUnsupported => 'Nedostupné';

  @override
  String get bleStatusError => 'Chyba Bluetooth';

  @override
  String get settingsBleAutoReconnect =>
      'Automaticky znovu připojit odpojená zařízení';

  @override
  String get settingsBleShowAll => 'Zobrazit všechna BLE zařízení';

  @override
  String get settingsBleEmptyHint =>
      'Klepněte na Hledat zařízení pro nalezení blízkých chytrých trenažérů, snímačů tepu, wattmetrů, rychlosti/kadence nebo CORE.';

  @override
  String settingsBleReconnecting(int attempt) {
    return 'Opětovné připojování ($attempt)...';
  }

  @override
  String get bleRoleTrainer => 'Trenažér';

  @override
  String get bleRoleHr => 'Tep';

  @override
  String get bleRolePower => 'Výkon';

  @override
  String get bleRoleCsc => 'CSC';

  @override
  String get bleRoleCore => 'CORE';

  @override
  String get btnSaveFit => 'Uložit .FIT';

  @override
  String get btnSaveGpx => 'Uložit .GPX';

  @override
  String get btnShareFit => 'Sdílet .FIT';

  @override
  String get btnShareGpx => 'Sdílet .GPX';

  @override
  String syncStatusSavedFile(String fileName, String filePath) {
    return 'Uloženo $fileName do $filePath';
  }

  @override
  String syncStatusSharedFile(String fileName) {
    return 'Sdíleno $fileName';
  }

  @override
  String syncStatusShareDismissed(String fileName) {
    return 'Sdílení zrušeno pro $fileName';
  }

  @override
  String syncStatusExportError(String error) {
    return 'Export souboru selhal: $error';
  }
}
