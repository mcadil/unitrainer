import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/ride_models.dart';
import '../../theme/app_theme.dart';

/// Semi-transparent diagnostic overlay displaying live trainer protocol
/// negotiation, grade shaping pipeline, telemetry/actuators, and recent events.
///
/// Designed to stay overflow-free on both narrow mobile (`390x844`) and wide
/// desktop (`1280x800`) viewports via `LayoutBuilder` constraints and a
/// scrollable inner body.
class DebugOverlay extends StatelessWidget {
  const DebugOverlay({
    super.key,
    required this.snapshot,
    required this.quirkProfiles,
    required this.onSelectTrainerProfile,
    required this.onClose,
  });

  final EngineDebugSnapshotModel snapshot;
  final List<DeviceQuirkProfileModel> quirkProfiles;
  final ValueChanged<DeviceQuirkProfileModel> onSelectTrainerProfile;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connector = snapshot.connector;
    final hasMatchedId =
        quirkProfiles.any((p) => p.id == connector.matchedProfileId);
    final selectedId = hasMatchedId ? connector.matchedProfileId : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 500;
        final availWidth = math.max(0.0, constraints.maxWidth - 16);
        final availHeight = math.max(0.0, constraints.maxHeight - 16);
        final maxWidth =
            isNarrow ? math.min(availWidth, 460.0) : math.min(availWidth, 420.0);
        final maxHeight = math.min(availHeight, 760.0);

        return Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                maxHeight: maxHeight,
              ),
              child: Material(
                key: const Key('debug_info_overlay'),
                color: AppColors.surface.withValues(alpha: 0.94),
                elevation: 8,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.border, width: 1.2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildHeader(l10n),
                    const Divider(height: 1),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (quirkProfiles.isNotEmpty) ...[
                              _buildProfileSelector(l10n, selectedId),
                              const SizedBox(height: 10),
                            ],
                            _buildConnectorSection(l10n, connector),
                            const SizedBox(height: 10),
                            _buildGradePipelineSection(l10n),
                            const SizedBox(height: 10),
                            _buildTelemetrySection(l10n),
                            const SizedBox(height: 10),
                            _buildRecentEventsSection(l10n),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(AppLocalizations l10n) {
    final isErg = snapshot.activeMode.toUpperCase() == 'ERG';
    final modeColor = isErg ? AppColors.power : AppColors.positive;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: AppColors.surfaceAlt.withValues(alpha: 0.92),
      child: Row(
        children: [
          const Icon(Icons.bug_report, size: 16, color: AppColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.debugTitle,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: modeColor.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: modeColor.withValues(alpha: 0.6)),
            ),
            child: Text(
              snapshot.activeMode,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: modeColor,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: const Key('debug_overlay_close'),
            onPressed: onClose,
            tooltip: l10n.debugCloseTooltip,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(
              Icons.close,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileSelector(AppLocalizations l10n, String? selectedId) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.debugSimulatedProfile,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const Key('debug_trainer_profile_dropdown'),
              isExpanded: true,
              isDense: true,
              value: selectedId,
              hint: Text(
                l10n.debugSelectProfileHint,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
              dropdownColor: AppColors.surfaceAlt,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textPrimary,
              ),
              items: quirkProfiles
                  .map(
                    (profile) => DropdownMenuItem<String>(
                      value: profile.id,
                      child: Text(
                        profile.modelName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (id) {
                if (id == null) return;
                final match = quirkProfiles.firstWhere((p) => p.id == id);
                onSelectTrainerProfile(match);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConnectorSection(
    AppLocalizations l10n,
    ConnectorDebugInfoModel c,
  ) {
    final inFlight = c.inFlightOpcode != null
        ? '0x${c.inFlightOpcode!.toRadixString(16).toUpperCase().padLeft(2, '0')}'
        : l10n.debugValNone;
    return _SectionCard(
      title: l10n.debugSectionConnector,
      rows: [
        _KvRow(l10n.debugKvDevice, c.deviceName),
        _KvRow(l10n.debugKvProfileId, c.matchedProfileId),
        _KvRow(l10n.debugKvBrand, c.brand),
        _KvRow(
          l10n.debugKvProtocol,
          c.activeProtocol,
          valueColor: AppColors.primary,
        ),
        _KvRow(
          l10n.debugKvControl,
          c.hasControl ? l10n.debugValGranted : l10n.debugValNone,
          valueColor: c.hasControl ? AppColors.positive : AppColors.textSecondary,
        ),
        _KvRow(l10n.debugKvInFlight, inFlight),
        _KvRow(l10n.debugKvWrites, l10n.debugValWrites(c.writesSent, c.writesFailed)),
        _KvRow(l10n.debugKvMinPeriod, '${c.minCommandPeriodMs} ms'),
        _KvRow(
          l10n.debugKvErgLag,
          '${c.ergResponseLagSeconds.toStringAsFixed(1)} s',
        ),
        _KvRow(l10n.debugKvGradeBias, '${c.gradeScaleBias.toStringAsFixed(2)}x'),
        _KvRow(
          l10n.debugKvNegGrade,
          c.supportsNegativeGrade ? l10n.debugValYes : l10n.debugValNo,
        ),
        _KvRow(l10n.debugKvCapabilities, c.capabilities.toSummaryString()),
        if (c.lastCommandSummary != null)
          _KvRow(l10n.debugKvLastCmd, c.lastCommandSummary!),
        if (c.lastError != null)
          _KvRow(
            l10n.debugKvLastError,
            c.lastError!,
            valueColor: AppColors.heartRate,
          ),
      ],
    );
  }

  Widget _buildGradePipelineSection(AppLocalizations l10n) {
    return _SectionCard(
      title: l10n.debugSectionGrade,
      rows: [
        _KvRow(
          l10n.debugKvRawGrade,
          '${snapshot.rawGradePercent.toStringAsFixed(2)}%',
        ),
        _KvRow(
          l10n.debugKvLookahead,
          '${snapshot.lookaheadGradePercent.toStringAsFixed(2)}%',
        ),
        _KvRow(
          l10n.debugKvShapedGrade,
          '${snapshot.shapedGradePercent.toStringAsFixed(2)}%',
          valueColor: AppColors.cadence,
        ),
        _KvRow(
          l10n.debugKvSlewRate,
          '${snapshot.shaperRatePctPerS.toStringAsFixed(2)} %/s',
        ),
        _KvRow(
          l10n.debugKvDifficulty,
          l10n.debugValDifficulty(
            (snapshot.uphillDifficulty * 100).round(),
            (snapshot.downhillDifficulty * 100).round(),
          ),
        ),
      ],
    );
  }

  Widget _buildTelemetrySection(AppLocalizations l10n) {
    final cadenceText = snapshot.cadenceRpm != null
        ? '${snapshot.cadenceRpm!.toStringAsFixed(0)} rpm'
        : '--';
    final hrText =
        snapshot.heartRateBpm != null ? '${snapshot.heartRateBpm} bpm' : '--';
    final coreText = snapshot.coreTempCelsius != null
        ? '${snapshot.coreTempCelsius!.toStringAsFixed(2)} °C'
        : '--';
    final fanText = snapshot.fanSafetyOverride
        ? l10n.debugValFanOverride(snapshot.fanPercent.toStringAsFixed(0))
        : '${snapshot.fanPercent.toStringAsFixed(0)}%';

    return _SectionCard(
      title: l10n.debugSectionTelemetry,
      rows: [
        _KvRow(l10n.debugKvSession, snapshot.sessionName),
        _KvRow(
          l10n.debugKvClock,
          '${formatDurationMmSs(snapshot.elapsedSeconds)} '
              '(${snapshot.paused ? l10n.debugValPaused : l10n.debugValLive})',
        ),
        _KvRow(
          l10n.debugKvSamplesLaps,
          '${snapshot.sampleCount} / ${snapshot.lapCount}',
        ),
        _KvRow(
          l10n.debugKvPower,
          '${snapshot.powerWatts.toStringAsFixed(0)} W',
          valueColor: AppColors.power,
        ),
        _KvRow(
          l10n.debugKvSpeed,
          '${snapshot.speedKmh.toStringAsFixed(1)} km/h '
              '(${snapshot.speedMps.toStringAsFixed(2)} m/s)',
        ),
        _KvRow(
          l10n.debugKvDistance,
          '${(snapshot.distanceMeters / 1000.0).toStringAsFixed(2)} km',
        ),
        _KvRow(l10n.debugKvCadenceHr, '$cadenceText / $hrText'),
        _KvRow(l10n.debugKvCoreTemp, coreText),
        _KvRow(l10n.debugKvVirtualGear, '${snapshot.currentGear} / 24'),
        _KvRow(
          l10n.debugKvSmartFan,
          fanText,
          valueColor: snapshot.fanSafetyOverride ? AppColors.heartRate : null,
        ),
        _KvRow(
          l10n.debugKvPitch,
          '${snapshot.pitchGradePercent.toStringAsFixed(2)}%',
        ),
        if (snapshot.activeWorkoutSegment != null)
          _KvRow(l10n.debugKvSegment, snapshot.activeWorkoutSegment!),
      ],
    );
  }

  Widget _buildRecentEventsSection(AppLocalizations l10n) {
    final newestFirst = snapshot.recentEvents.reversed.toList();
    return _SectionCard(
      title: l10n.debugSectionEvents,
      customChild: newestFirst.isEmpty
          ? Text(
              l10n.debugNoEvents,
              style: const TextStyle(
                fontSize: 10.5,
                fontFamily: 'monospace',
                color: AppColors.textSecondary,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final event in newestFirst)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Text(
                      '• $event',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: AppColors.textPrimary,
                        height: 1.25,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    this.rows = const [],
    this.customChild,
  });

  final String title;
  final List<_KvRow> rows;
  final Widget? customChild;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 5),
          if (customChild != null)
            customChild!
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        row.label,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        row.value,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          color: row.valueColor ?? AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _KvRow {
  const _KvRow(this.label, this.value, {this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;
}
