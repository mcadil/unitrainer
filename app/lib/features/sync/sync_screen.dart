import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/ride_models.dart';
import '../../storage/ride_file_exporter.dart';
import '../../theme/app_theme.dart';

/// Computes the standard Garmin FIT nibble-table CRC-16 checksum.
int computeFitCrc16(Uint8List bytes, int start, int end) {
  const table = <int>[
    0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
    0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
  ];
  var crc = 0;
  for (var i = start; i < end; i++) {
    final b = bytes[i];
    var tmp = table[crc & 0x0F];
    crc = ((crc >> 4) & 0x0FFF) ^ tmp ^ table[b & 0x0F];
    tmp = table[crc & 0x0F];
    crc = ((crc >> 4) & 0x0FFF) ^ tmp ^ table[(b >> 4) & 0x0F];
  }
  return crc;
}

/// Validates FIT 2.0 header size, protocol byte, `.FIT` magic, `data_size`,
/// header CRC-16 (`0..12`), and trailing data CRC-16 (`14..end-2`).
bool validateFitBinary(Uint8List bytes) {
  if (bytes.length < 16 || bytes[0] != 14) return false;
  if (bytes[1] < 0x10) return false;
  final sig = ascii.decode(bytes.sublist(8, 12), allowInvalid: true);
  if (sig != '.FIT') return false;

  final bd = ByteData.sublistView(bytes);
  final dataSize = bd.getUint32(4, Endian.little);
  if (14 + dataSize + 2 != bytes.length) return false;

  final expectedHeaderCrc = bd.getUint16(12, Endian.little);
  final actualHeaderCrc = computeFitCrc16(bytes, 0, 12);
  if (expectedHeaderCrc != actualHeaderCrc) return false;

  final expectedDataCrc = bd.getUint16(bytes.length - 2, Endian.little);
  final actualDataCrc = computeFitCrc16(bytes, 14, bytes.length - 2);
  return expectedDataCrc == actualDataCrc;
}

/// Ride export verification screen (.fit & .gpx through Rust FFI) alongside
/// 2026 Strava, Garmin Connect Personal API, and Intervals.icu configuration cards.
class SyncScreen extends StatefulWidget {
  const SyncScreen({
    super.key,
    required this.sampleCount,
    required this.onExportFit,
    required this.onExportGpx,
    required this.onGetSummary,
    required this.onSeedSampleTelemetry,
    this.onSaveFit,
    this.onSaveGpx,
    this.onShareFit,
    this.onShareGpx,
  });

  final int sampleCount;
  final Uint8List? Function() onExportFit;
  final String? Function() onExportGpx;
  final SessionSummaryModel? Function() onGetSummary;
  final VoidCallback onSeedSampleTelemetry;
  final Future<ExportedRideFile?> Function()? onSaveFit;
  final Future<ExportedRideFile?> Function()? onSaveGpx;
  final Future<ExportedRideFile?> Function({Rect? sharePositionOrigin})?
      onShareFit;
  final Future<ExportedRideFile?> Function({Rect? sharePositionOrigin})?
      onShareGpx;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  Uint8List? _lastFitBytes;
  String? _lastGpxXml;
  SessionSummaryModel? _summary;
  String? _statusMessage;
  bool _busyFileOp = false;

  @override
  void didUpdateWidget(covariant SyncScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sampleCount == 0 && oldWidget.sampleCount > 0) {
      _lastFitBytes = null;
      _lastGpxXml = null;
      _summary = null;
      _statusMessage = context.l10n.syncStatusReset;
    }
  }

  void _runFitExport(AppLocalizations l10n) {
    final bytes = widget.onExportFit();
    if (bytes == null) {
      setState(() {
        _lastFitBytes = null;
        _statusMessage = l10n.syncStatusNoSamples;
      });
      return;
    }
    SessionSummaryModel? summary;
    String? errNote;
    try {
      summary = widget.onGetSummary();
    } catch (err) {
      errNote = l10n.syncStatusSummaryUnavailable(err.toString());
    }
    final valid = validateFitBinary(bytes);
    setState(() {
      _lastFitBytes = bytes;
      _summary = summary;
      _statusMessage = valid
          ? l10n.syncStatusFitOk(bytes.length, errNote ?? '')
          : l10n.syncStatusFitFailed(bytes.length);
    });
  }

  void _runGpxExport(AppLocalizations l10n) {
    final xml = widget.onExportGpx();
    if (xml == null) {
      setState(() {
        _lastGpxXml = null;
        _statusMessage = l10n.syncStatusNoGpx;
      });
      return;
    }
    SessionSummaryModel? summary;
    try {
      summary = widget.onGetSummary();
    } catch (_) {
      summary = null;
    }
    setState(() {
      _lastGpxXml = xml;
      _summary = summary;
      _statusMessage = l10n.syncStatusGpxOk(xml.length);
    });
  }

  Rect? _buttonRect(BuildContext btnContext) {
    final box = btnContext.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return null;
  }

  Future<void> _runFileAction(
    Future<ExportedRideFile?> Function() action, {
    required bool isShare,
    required bool isFit,
  }) async {
    if (_busyFileOp) return;
    setState(() => _busyFileOp = true);
    try {
      final exported = await action();
      if (!mounted) return;
      final l10n = context.l10n;
      if (exported == null) {
        setState(
          () => _statusMessage =
              isFit ? l10n.syncStatusNoSamples : l10n.syncStatusNoGpx,
        );
        return;
      }
      setState(() {
        if (isShare) {
          _statusMessage = exported.shareDismissed
              ? l10n.syncStatusShareDismissed(exported.fileName)
              : l10n.syncStatusSharedFile(exported.fileName);
        } else {
          _statusMessage =
              l10n.syncStatusSavedFile(exported.fileName, exported.filePath);
        }
      });
    } catch (err) {
      if (!mounted) return;
      final l10n = context.l10n;
      setState(() => _statusMessage = l10n.syncStatusExportError(err.toString()));
    } finally {
      if (mounted) {
        setState(() => _busyFileOp = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fit = _lastFitBytes;
    final gpx = _lastGpxXml;
    final summary = _summary;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.syncHeaderTitle,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.syncRecordedSamples(widget.sampleCount),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        key: const Key('export_fit_btn'),
                        onPressed: () => _runFitExport(l10n),
                        icon: const Icon(Icons.file_download),
                        label: Text(l10n.btnExportFit),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('export_gpx_btn'),
                        onPressed: () => _runGpxExport(l10n),
                        icon: const Icon(Icons.route),
                        label: Text(l10n.btnExportGpx),
                      ),
                      if (widget.onSaveFit != null)
                        OutlinedButton.icon(
                          key: const Key('save_fit_btn'),
                          onPressed: _busyFileOp
                              ? null
                              : () => unawaited(
                                    _runFileAction(
                                      widget.onSaveFit!,
                                      isShare: false,
                                      isFit: true,
                                    ),
                                  ),
                          icon: const Icon(Icons.save_alt, size: 18),
                          label: Text(l10n.btnSaveFit),
                        ),
                      if (widget.onSaveGpx != null)
                        OutlinedButton.icon(
                          key: const Key('save_gpx_btn'),
                          onPressed: _busyFileOp
                              ? null
                              : () => unawaited(
                                    _runFileAction(
                                      widget.onSaveGpx!,
                                      isShare: false,
                                      isFit: false,
                                    ),
                                  ),
                          icon: const Icon(Icons.save_alt, size: 18),
                          label: Text(l10n.btnSaveGpx),
                        ),
                      if (widget.onShareFit != null)
                        Builder(
                          builder: (btnContext) => OutlinedButton.icon(
                            key: const Key('share_fit_btn'),
                            onPressed: _busyFileOp
                                ? null
                                : () {
                                    final origin = _buttonRect(btnContext);
                                    unawaited(
                                      _runFileAction(
                                        () => widget.onShareFit!(
                                          sharePositionOrigin: origin,
                                        ),
                                        isShare: true,
                                        isFit: true,
                                      ),
                                    );
                                  },
                            icon: const Icon(Icons.share, size: 18),
                            label: Text(l10n.btnShareFit),
                          ),
                        ),
                      if (widget.onShareGpx != null)
                        Builder(
                          builder: (btnContext) => OutlinedButton.icon(
                            key: const Key('share_gpx_btn'),
                            onPressed: _busyFileOp
                                ? null
                                : () {
                                    final origin = _buttonRect(btnContext);
                                    unawaited(
                                      _runFileAction(
                                        () => widget.onShareGpx!(
                                          sharePositionOrigin: origin,
                                        ),
                                        isShare: true,
                                        isFit: false,
                                      ),
                                    );
                                  },
                            icon: const Icon(Icons.share, size: 18),
                            label: Text(l10n.btnShareGpx),
                          ),
                        ),
                      if (widget.sampleCount == 0)
                        OutlinedButton.icon(
                          key: const Key('seed_samples_btn'),
                          onPressed: widget.onSeedSampleTelemetry,
                          icon: const Icon(Icons.play_circle_outline),
                          label: Text(l10n.btnSimulate10s),
                        ),
                    ],
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _statusMessage!,
                      style: const TextStyle(color: AppColors.primary),
                    ),
                  ],
                  if (summary != null) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(
                          label: Text(
                            l10n.chipDist(
                              (summary.totalDistanceMeters / 1000)
                                  .toStringAsFixed(2),
                            ),
                          ),
                        ),
                        Chip(
                          label: Text(
                            l10n.chipAvgPwr(summary.avgPowerWatts.round()),
                          ),
                        ),
                        if (summary.normalizedPowerWatts != null)
                          Chip(
                            label: Text(
                              'NP: ${summary.normalizedPowerWatts!.round()} W',
                            ),
                          ),
                        Chip(
                          label: Text(
                            l10n.chipAscent(summary.totalAscentMeters.round()),
                          ),
                        ),
                        if (summary.maxCoreTempCelsius != null)
                          Chip(
                            label: Text(
                              l10n.chipMaxCore(
                                summary.maxCoreTempCelsius!.toStringAsFixed(2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (fit != null) ...[
                    const SizedBox(height: 12),
                    _ExportVerificationBox(
                      title: l10n.fitVerificationTitle,
                      isValid: validateFitBinary(fit),
                      summary: l10n.fitVerificationSummary(
                        fit.length,
                        fit[0],
                        ascii.decode(fit.sublist(8, 12), allowInvalid: true),
                        fit[1].toRadixString(16).toUpperCase(),
                        validateFitBinary(fit)
                            ? l10n.statusValid
                            : l10n.statusInvalid,
                      ),
                      preview: fit
                          .take(24)
                          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
                          .join(' '),
                    ),
                  ],
                  if (gpx != null) ...[
                    const SizedBox(height: 12),
                    _ExportVerificationBox(
                      title: l10n.gpxVerificationTitle,
                      isValid: gpx.contains('<gpx') && gpx.contains('<power>'),
                      summary: l10n.gpxVerificationSummary(
                        gpx.length,
                        gpx.contains('<gpx')
                            ? l10n.debugValYes
                            : l10n.debugValNo,
                        gpx.contains('TrackPointExtension')
                            ? l10n.debugValYes
                            : l10n.debugValNo,
                        gpx.contains('<power>')
                            ? l10n.debugValYes
                            : l10n.debugValNo,
                      ),
                      preview: gpx.length > 360 ? '${gpx.substring(0, 360)}...' : gpx,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.sectionCloudStrategy,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ConnectorCard(
                name: 'Strava API v3',
                status: l10n.connectorStravaStatus,
                accent: const Color(0xFFFC4C02),
                notes: l10n.connectorStravaNotes,
              ),
              _ConnectorCard(
                name: 'Garmin Connect Personal API',
                status: l10n.connectorGarminStatus,
                accent: AppColors.primary,
                notes: l10n.connectorGarminNotes,
              ),
              _ConnectorCard(
                name: 'Intervals.icu',
                status: l10n.connectorIntervalsStatus,
                accent: AppColors.positive,
                notes: l10n.connectorIntervalsNotes,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExportVerificationBox extends StatelessWidget {
  const _ExportVerificationBox({
    required this.title,
    required this.isValid,
    required this.summary,
    required this.preview,
  });

  final String title;
  final bool isValid;
  final String summary;
  final String preview;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isValid ? AppColors.positive : AppColors.heartRate,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isValid ? Icons.verified : Icons.error_outline,
                color: isValid ? AppColors.positive : AppColors.heartRate,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          SelectableText(
            preview,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectorCard extends StatelessWidget {
  const _ConnectorCard({
    required this.name,
    required this.status,
    required this.accent,
    required this.notes,
  });

  final String name;
  final String status;
  final Color accent;
  final String notes;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 330,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                status,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                notes,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
