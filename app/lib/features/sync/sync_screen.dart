import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../models/ride_models.dart';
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
  });

  final int sampleCount;
  final Uint8List? Function() onExportFit;
  final String? Function() onExportGpx;
  final SessionSummaryModel? Function() onGetSummary;
  final VoidCallback onSeedSampleTelemetry;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  Uint8List? _lastFitBytes;
  String? _lastGpxXml;
  SessionSummaryModel? _summary;
  String? _statusMessage;

  @override
  void didUpdateWidget(covariant SyncScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sampleCount == 0 && oldWidget.sampleCount > 0) {
      _lastFitBytes = null;
      _lastGpxXml = null;
      _summary = null;
      _statusMessage = 'Session reset. Record new telemetry before exporting.';
    }
  }

  void _runFitExport() {
    final bytes = widget.onExportFit();
    if (bytes == null) {
      setState(() {
        _lastFitBytes = null;
        _statusMessage = 'No samples recorded yet. Ride or seed demo ticks first.';
      });
      return;
    }
    SessionSummaryModel? summary;
    String? errNote;
    try {
      summary = widget.onGetSummary();
    } catch (err) {
      errNote = ' (summary unavailable: $err)';
    }
    final valid = validateFitBinary(bytes);
    setState(() {
      _lastFitBytes = bytes;
      _summary = summary;
      _statusMessage = valid
          ? 'Exported FIT 2.0 (${bytes.length} bytes, CRC-16 valid)${errNote ?? ''}.'
          : 'Exported FIT (${bytes.length} bytes) — CRC/header check failed!';
    });
  }

  void _runGpxExport() {
    final xml = widget.onExportGpx();
    if (xml == null) {
      setState(() {
        _lastGpxXml = null;
        _statusMessage =
            'No GPS trackpoints available (load a GPX route and record ticks first).';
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
      _statusMessage = 'Exported GPX 1.1 (${xml.length} chars).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final fit = _lastFitBytes;
    final gpx = _lastGpxXml;
    final summary = _summary;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Export & Cloud Sync',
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
                    'Recorded Samples: ${widget.sampleCount}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        key: const Key('export_fit_btn'),
                        onPressed: _runFitExport,
                        icon: const Icon(Icons.file_download),
                        label: const Text('Export .FIT (FIT 2.0 + CORE)'),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('export_gpx_btn'),
                        onPressed: _runGpxExport,
                        icon: const Icon(Icons.route),
                        label: const Text('Export .GPX (GPX 1.1)'),
                      ),
                      if (widget.sampleCount == 0)
                        OutlinedButton.icon(
                          key: const Key('seed_samples_btn'),
                          onPressed: widget.onSeedSampleTelemetry,
                          icon: const Icon(Icons.play_circle_outline),
                          label: const Text('Simulate 10s Ride'),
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
                            'Dist: ${(summary.totalDistanceMeters / 1000).toStringAsFixed(2)} km',
                          ),
                        ),
                        Chip(
                          label: Text('Avg Pwr: ${summary.avgPowerWatts.round()} W'),
                        ),
                        if (summary.normalizedPowerWatts != null)
                          Chip(
                            label: Text(
                              'NP: ${summary.normalizedPowerWatts!.round()} W',
                            ),
                          ),
                        Chip(
                          label: Text('Ascent: ${summary.totalAscentMeters.round()} m'),
                        ),
                        if (summary.maxCoreTempCelsius != null)
                          Chip(
                            label: Text(
                              'Max Core: ${summary.maxCoreTempCelsius!.toStringAsFixed(2)} °C',
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (fit != null) ...[
                    const SizedBox(height: 12),
                    _ExportVerificationBox(
                      title: 'FIT 2.0 Verification',
                      isValid: validateFitBinary(fit),
                      summary:
                          '${fit.length} bytes  •  Header size: ${fit[0]}  •  '
                          'Signature: ${ascii.decode(fit.sublist(8, 12), allowInvalid: true)}  •  '
                          'Protocol: 0x${fit[1].toRadixString(16).toUpperCase()}  •  '
                          'CRC-16: ${validateFitBinary(fit) ? 'VALID' : 'INVALID'}',
                      preview: fit
                          .take(24)
                          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
                          .join(' '),
                    ),
                  ],
                  if (gpx != null) ...[
                    const SizedBox(height: 12),
                    _ExportVerificationBox(
                      title: 'GPX 1.1 Verification',
                      isValid: gpx.contains('<gpx') && gpx.contains('<power>'),
                      summary:
                          '${gpx.length} chars  •  Root <gpx>: ${gpx.contains('<gpx')}  •  '
                          'TrackPointExtension: ${gpx.contains('TrackPointExtension')}  •  '
                          '<power>: ${gpx.contains('<power>')}',
                      preview: gpx.length > 360 ? '${gpx.substring(0, 360)}...' : gpx,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '2026 Cloud Connector Strategy',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: const [
              _ConnectorCard(
                name: 'Strava API v3',
                status: 'Ready (Header-Token Auth)',
                accent: Color(0xFFFC4C02),
                notes:
                    'Supports OAuth2 authorization, token refresh via '
                    'Authorization: Bearer headers alongside RFC 6749 bodies, '
                    'multipart .fit/.gpx uploads tagged trainer=1, and route '
                    'GPX import. Accounts for June 2026 developer subscription '
                    'and 1 -> 10 athlete tier.',
              ),
              _ConnectorCard(
                name: 'Garmin Connect Personal API',
                status: 'Read-Only Pull + 1-Click .FIT Share',
                accent: AppColors.primary,
                notes:
                    'Targets October 2026 self-service Personal API key -> 24h '
                    'token for read-only .fit pulls. Direct upload awaits '
                    'Starter Tier partner approval; immediate UX exports valid '
                    'FIT 2.0 files for 1-click share/upload.',
              ),
              _ConnectorCard(
                name: 'Intervals.icu',
                status: 'Open API Ready (Basic API_KEY / Bearer)',
                accent: AppColors.positive,
                notes:
                    'Direct .fit activity uploads and planned workout calendar '
                    'sync available immediately using Basic API_KEY:<key> or '
                    'OAuth Bearer tokens.',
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
