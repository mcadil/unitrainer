import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/ride_models.dart';
import '../../theme/app_theme.dart';
import 'route_elevation_painter.dart';

/// Primary indoor-cycling cockpit displaying live telemetry, 2D route projection,
/// elevation profile, smoothness/difficulty tuning, virtual shifting, simulator
/// power slider, and active workout/power-test cues.
class RideScreen extends StatelessWidget {
  const RideScreen({
    super.key,
    required this.sessionName,
    required this.ftpWatts,
    required this.latestTick,
    this.lastTrainerCommand,
    required this.power3sWatts,
    required this.coreTempTrendC,
    required this.isRunning,
    required this.isPaused,
    required this.simulatorPowerWatts,
    required this.currentGear,
    required this.smoothnessPreset,
    required this.uphillDifficulty,
    required this.downhillDifficulty,
    required this.fanMode,
    required this.showRawOverlay,
    required this.activeRoute,
    required this.activeWorkoutName,
    required this.isRampTestActive,
    required this.lapCount,
    required this.onTogglePlayPause,
    required this.onStepOneSecond,
    required this.onStopReset,
    required this.onMarkLap,
    required this.onSimulatorPowerChanged,
    required this.onShiftUp,
    required this.onShiftDown,
    required this.onPresetChanged,
    required this.onDifficultyChanged,
    required this.onFanModeChanged,
    required this.onToggleRawOverlay,
    required this.onTriggerRampFailure,
    required this.onApplyFtpResult,
    required this.onQuickLoadSampleRoute,
    this.isLiveBleMode = false,
  });

  final String sessionName;
  final double ftpWatts;
  final TickSnapshot? latestTick;
  final TrainerCommandView? lastTrainerCommand;
  final double power3sWatts;
  final double coreTempTrendC;
  final bool isRunning;
  final bool isPaused;
  final double simulatorPowerWatts;
  final int currentGear;
  final SmoothnessPreset smoothnessPreset;
  final double uphillDifficulty;
  final double downhillDifficulty;
  final FanModeOption fanMode;
  final bool showRawOverlay;
  final LoadedRouteInfo? activeRoute;
  final String? activeWorkoutName;
  final bool isRampTestActive;
  final int lapCount;
  final bool isLiveBleMode;

  final VoidCallback onTogglePlayPause;
  final VoidCallback onStepOneSecond;
  final VoidCallback onStopReset;
  final VoidCallback onMarkLap;
  final ValueChanged<double> onSimulatorPowerChanged;
  final VoidCallback onShiftUp;
  final VoidCallback onShiftDown;
  final ValueChanged<SmoothnessPreset> onPresetChanged;
  final void Function(double uphill, double downhill) onDifficultyChanged;
  final ValueChanged<FanModeOption> onFanModeChanged;
  final ValueChanged<bool> onToggleRawOverlay;
  final VoidCallback onTriggerRampFailure;
  final ValueChanged<double> onApplyFtpResult;
  final VoidCallback onQuickLoadSampleRoute;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sample = latestTick?.sample;
    final powerW = sample?.powerWatts ?? 0.0;
    final pctFtp = ftpWatts > 0 ? (powerW / ftpWatts * 100.0) : 0.0;
    final speedKmh = sample?.speedKmh ?? 0.0;
    final hrBpm = sample?.heartRateBpm;
    final cadenceRpm = sample?.cadenceRpm;
    final coreC = sample?.coreTempCelsius;
    final smoothGrade = sample?.smoothedGradePercent ?? 0.0;
    final rawGrade = sample?.rawGradePercent ?? 0.0;
    final fanPct = latestTick?.fanPercent ?? 0.0;
    final fanOverride = latestTick?.fanSafetyOverride ?? false;
    final pitchDeg = latestTick?.pitchGradePercent ?? 0.0;
    final elapsedS = sample?.elapsedSeconds ?? 0.0;
    final distKm = (sample?.distanceMeters ?? 0.0) / 1000.0;
    final primaryGap = (latestTick?.partnerGaps.isNotEmpty ?? false)
        ? latestTick!.partnerGaps.first
        : null;
    final testResult = latestTick?.powerTestResult;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeaderBar(context, l10n, elapsedS, distKm),
          const SizedBox(height: 12),
          if (testResult != null) ...[
            _buildFtpResultBanner(l10n, testResult),
            const SizedBox(height: 12),
          ],
          if (activeWorkoutName != null || latestTick?.activeSegmentLabel != null) ...[
            _buildWorkoutCueBanner(l10n),
            const SizedBox(height: 12),
          ],
          _buildTelemetryGrid(
            l10n: l10n,
            powerW: powerW,
            pctFtp: pctFtp,
            speedKmh: speedKmh,
            hrBpm: hrBpm,
            cadenceRpm: cadenceRpm,
            coreC: coreC,
            smoothGrade: smoothGrade,
            rawGrade: rawGrade,
            fanPct: fanPct,
            fanOverride: fanOverride,
            pitchDeg: pitchDeg,
            primaryGap: primaryGap,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 780;
              final routeCard = _buildRouteProjectionCard(
                l10n,
                sample?.distanceMeters ?? 0.0,
                primaryGap?.partnerDistanceMeters,
              );
              final elevCard = _buildElevationProfileCard(
                l10n,
                sample?.distanceMeters ?? 0.0,
                primaryGap?.partnerDistanceMeters,
              );
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: routeCard),
                    const SizedBox(width: 12),
                    Expanded(flex: 7, child: elevCard),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  routeCard,
                  const SizedBox(height: 12),
                  elevCard,
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          _buildControlsCard(context, l10n),
        ],
      ),
    );
  }

  Widget _buildHeaderBar(
    BuildContext context,
    AppLocalizations l10n,
    double elapsedS,
    double distKm,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      sessionName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Chip(
                      key: const Key('ride_mode_chip'),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      avatar: Icon(
                        isLiveBleMode
                            ? Icons.bluetooth_connected
                            : Icons.science_outlined,
                        size: 14,
                        color: isLiveBleMode
                            ? AppColors.positive
                            : AppColors.textSecondary,
                      ),
                      label: Text(
                        isLiveBleMode
                            ? l10n.rideModeLiveBle
                            : l10n.rideModeSimulator,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isLiveBleMode
                              ? AppColors.positive
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  l10n.rideHeaderMetrics(
                    formatDurationMmSs(elapsedS),
                    distKm.toStringAsFixed(2),
                    ftpWatts.round(),
                    lapCount,
                  ),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('ride_play_pause_btn'),
                  onPressed: onTogglePlayPause,
                  icon: Icon(
                    isRunning && !isPaused ? Icons.pause : Icons.play_arrow,
                  ),
                  label: Text(
                    isRunning && !isPaused
                        ? l10n.btnPause
                        : (isPaused ? l10n.btnResume : l10n.btnStart),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('ride_step_btn'),
                  onPressed: onStepOneSecond,
                  icon: const Icon(Icons.fast_forward, size: 18),
                  label: const Text('+1s'),
                ),
                OutlinedButton.icon(
                  key: const Key('ride_lap_btn'),
                  onPressed: onMarkLap,
                  icon: const Icon(Icons.flag_outlined, size: 18),
                  label: Text(l10n.btnLap),
                ),
                OutlinedButton.icon(
                  key: const Key('ride_stop_btn'),
                  onPressed: onStopReset,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(l10n.btnReset),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFtpResultBanner(AppLocalizations l10n, PowerTestResult result) {
    final protocolLabel = result.protocol == 'RampTest'
        ? l10n.protocolRampTest
        : l10n.protocolFtp20Min;
    return Card(
      color: const Color(0xFF0E2920),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.emoji_events, color: AppColors.positive),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    l10n.ftpResultBanner(
                      protocolLabel,
                      result.metricPowerWatts.round(),
                      result.estimatedFtpWatts.round(),
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            FilledButton.tonal(
              onPressed: () => onApplyFtpResult(result.estimatedFtpWatts),
              child: Text(l10n.btnApplyFtp(result.estimatedFtpWatts.round())),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkoutCueBanner(AppLocalizations l10n) {
    final cmd = latestTick?.trainerCommand ?? lastTrainerCommand;
    final targetLabel = cmd == null
        ? l10n.workoutReady
        : cmd.isErg
            ? 'ERG ${cmd.targetPowerWatts ?? 0} W'
            : 'SIM ${(cmd.simGradePercent ?? 0).toStringAsFixed(1)}%';
    final rem = latestTick?.segmentRemainingSeconds;
    return Card(
      color: AppColors.surfaceAlt,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activeWorkoutName ?? l10n.activeWorkoutFallback,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  latestTick?.activeSegmentLabel ?? l10n.pressStartToBegin,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: Icon(
                    cmd?.isErg ?? true ? Icons.bolt : Icons.terrain,
                    size: 16,
                    color: AppColors.power,
                  ),
                  label: Text(targetLabel),
                ),
                if (rem != null)
                  Text(
                    formatDurationMmSs(rem),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                if (isRampTestActive)
                  FilledButton.icon(
                    key: const Key('trigger_ramp_failure_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.heartRate,
                    ),
                    onPressed: onTriggerRampFailure,
                    icon: const Icon(Icons.pan_tool_outlined, size: 18),
                    label: Text(l10n.btnRampFailure),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTelemetryGrid({
    required AppLocalizations l10n,
    required double powerW,
    required double pctFtp,
    required double speedKmh,
    required int? hrBpm,
    required double? cadenceRpm,
    required double? coreC,
    required double smoothGrade,
    required double rawGrade,
    required double fanPct,
    required bool fanOverride,
    required double pitchDeg,
    required PartnerGapSnapshot? primaryGap,
  }) {
    final trendArrow = coreTempTrendC > 0.02
        ? '↑'
        : coreTempTrendC < -0.02
            ? '↓'
            : '→';
    final coreSubtitle = coreC == null
        ? l10n.metricCoreNoReading
        : '$trendArrow ${coreTempTrendC >= 0 ? '+' : ''}${coreTempTrendC.toStringAsFixed(2)} °C';

    final cards = <Widget>[
      _MetricTile(
        label: l10n.metricPower,
        value: '${powerW.round()}',
        unit: 'W',
        subtitle: l10n.metricPowerSubtitle(power3sWatts.round(), pctFtp.round()),
        accent: AppColors.power,
      ),
      _MetricTile(
        label: l10n.metricHeartRate,
        value: hrBpm != null ? '$hrBpm' : '--',
        unit: 'bpm',
        subtitle: l10n.metricHeartRateSubtitle,
        accent: AppColors.heartRate,
      ),
      _MetricTile(
        label: l10n.metricSpeed,
        value: speedKmh.toStringAsFixed(1),
        unit: 'km/h',
        subtitle: l10n.metricSpeedSubtitle,
        accent: AppColors.primary,
      ),
      _MetricTile(
        label: l10n.metricCadence,
        value: cadenceRpm != null ? '${cadenceRpm.round()}' : '--',
        unit: 'rpm',
        subtitle: l10n.metricCadenceSubtitle,
        accent: AppColors.cadence,
      ),
      _MetricTile(
        label: l10n.metricCoreTemp,
        value: coreC != null ? coreC.toStringAsFixed(2) : '--',
        unit: '°C',
        subtitle: fanOverride ? l10n.metricSafetyOverrideActive : coreSubtitle,
        accent: fanOverride ? AppColors.heartRate : AppColors.thermal,
      ),
      _MetricTile(
        label: l10n.metricGrade,
        value: '${smoothGrade >= 0 ? '+' : ''}${smoothGrade.toStringAsFixed(1)}',
        unit: '%',
        subtitle: l10n.metricGradeRaw(
          '${rawGrade >= 0 ? '+' : ''}${rawGrade.toStringAsFixed(1)}',
        ),
        accent: gradeToColor(smoothGrade),
      ),
      _GearTile(
        gear: currentGear,
        onShiftDown: onShiftDown,
        onShiftUp: onShiftUp,
      ),
      _MetricTile(
        label: l10n.metricFanPitch,
        value: '${fanPct.round()}',
        unit: '%',
        subtitle: fanOverride
            ? l10n.metricFanPitchOverride(pitchDeg.toStringAsFixed(1))
            : l10n.metricFanPitchNormal(
                pitchDeg.toStringAsFixed(1),
                fanMode.localizedLabel(l10n),
              ),
        accent: fanOverride ? AppColors.heartRate : AppColors.positive,
      ),
      if (primaryGap != null)
        _MetricTile(
          label: l10n.metricPacerGap,
          value:
              '${primaryGap.distanceGapMeters >= 0 ? '+' : ''}${primaryGap.distanceGapMeters.round()}',
          unit: 'm',
          subtitle:
              '${primaryGap.name}  •  ${primaryGap.timeGapSeconds >= 0 ? '+' : ''}${primaryGap.timeGapSeconds.toStringAsFixed(1)} s',
          accent: primaryGap.distanceGapMeters >= 0
              ? AppColors.positive
              : AppColors.pacer,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cols = width >= 980
            ? 4
            : width >= 620
                ? 3
                : 2;
        const spacing = 10.0;
        final tileWidth = (width - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map((card) => SizedBox(width: tileWidth, child: card))
              .toList(),
        );
      },
    );
  }

  Widget _buildRouteProjectionCard(
    AppLocalizations l10n,
    double riderDistM,
    double? partnerDistM,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.routeProjectionTitle,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (activeRoute == null)
                  TextButton(
                    onPressed: onQuickLoadSampleRoute,
                    child: Text(l10n.btnLoadSample),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 170,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: CustomPaint(
                  painter: RouteMapProjectionPainter(
                    points: activeRoute?.points ?? const [],
                    riderDistanceMeters: riderDistM,
                    partnerDistanceMeters: partnerDistM,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildElevationProfileCard(
    AppLocalizations l10n,
    double riderDistM,
    double? partnerDistM,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  l10n.elevationProfileTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                FilterChip(
                  label: Text(l10n.chipRawOverlay),
                  selected: showRawOverlay,
                  onSelected: onToggleRawOverlay,
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 170,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: CustomPaint(
                  painter: ElevationProfilePainter(
                    points: activeRoute?.points ?? const [],
                    riderDistanceMeters: riderDistM,
                    partnerDistanceMeters: partnerDistM,
                    showRawOverlay: showRawOverlay,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlsCard(BuildContext context, AppLocalizations l10n) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.controlsCardTitle,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 112,
                  child: Text(
                    l10n.labelPedalPower,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  child: Slider(
                    key: const Key('sim_power_slider'),
                    min: 0,
                    max: 500,
                    divisions: 100,
                    value: simulatorPowerWatts.clamp(0, 500),
                    label: '${simulatorPowerWatts.round()} W',
                    onChanged: onSimulatorPowerChanged,
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: Text(
                    '${simulatorPowerWatts.round()} W',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                SizedBox(
                  width: 112,
                  child: Text(
                    l10n.labelUphillDiff,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  child: Slider(
                    min: 0,
                    max: 1.5,
                    divisions: 30,
                    value: uphillDifficulty.clamp(0, 1.5),
                    onChanged: (v) => onDifficultyChanged(v, downhillDifficulty),
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: Text(
                    '${(uphillDifficulty * 100).round()}%',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                SizedBox(
                  width: 112,
                  child: Text(
                    l10n.labelDownhillDiff,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  child: Slider(
                    min: 0,
                    max: 1.0,
                    divisions: 20,
                    value: downhillDifficulty.clamp(0, 1.0),
                    onChanged: (v) => onDifficultyChanged(uphillDifficulty, v),
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: Text(
                    '${(downhillDifficulty * 100).round()}%',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  l10n.labelFeelPreset,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                SegmentedButton<SmoothnessPreset>(
                  segments: SmoothnessPreset.values
                      .map(
                        (p) => ButtonSegment(
                          value: p,
                          label: Text(p.localizedLabel(l10n)),
                        ),
                      )
                      .toList(),
                  selected: {smoothnessPreset},
                  onSelectionChanged: (s) => onPresetChanged(s.first),
                ),
                Text(
                  l10n.labelFan,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                SegmentedButton<FanModeOption>(
                  segments: FanModeOption.values
                      .map(
                        (m) => ButtonSegment(
                          value: m,
                          label: Text(m.localizedLabel(l10n)),
                        ),
                      )
                      .toList(),
                  selected: {fanMode},
                  onSelectionChanged: (s) => onFanModeChanged(s.first),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.unit,
    required this.subtitle,
    required this.accent,
  });

  final String label;
  final String value;
  final String unit;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: accent,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    value,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GearTile extends StatelessWidget {
  const _GearTile({
    required this.gear,
    required this.onShiftDown,
    required this.onShiftUp,
  });

  final int gear;
  final VoidCallback onShiftDown;
  final VoidCallback onShiftUp;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.metricVirtualGear,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton.outlined(
                  key: const Key('shift_down_btn'),
                  tooltip: l10n.tooltipShiftDown,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onPressed: onShiftDown,
                  icon: const Icon(Icons.remove, size: 16),
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$gear / 24',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton.outlined(
                  key: const Key('shift_up_btn'),
                  tooltip: l10n.tooltipShiftUp,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onPressed: onShiftUp,
                  icon: const Icon(Icons.add, size: 16),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l10n.metricVirtualGearSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
