import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

String _joinExportPath(String dirPath, String child) {
  final trimmed = dirPath.replaceAll(RegExp(r'[/\\]+$'), '');
  return trimmed.isEmpty ? child : '$trimmed${Platform.pathSeparator}$child';
}

/// Metadata for a `.fit` or `.gpx` activity written to local disk.
class ExportedRideFile {
  const ExportedRideFile({
    required this.filePath,
    required this.fileName,
    required this.byteLength,
    this.shareDismissed = false,
  });

  final String filePath;
  final String fileName;
  final int byteLength;
  final bool shareDismissed;

  ExportedRideFile withShareDismissed(bool dismissed) => ExportedRideFile(
        filePath: filePath,
        fileName: fileName,
        byteLength: byteLength,
        shareDismissed: dismissed,
      );
}

/// Abstract local exporter and OS share-sheet dispatcher for ride activities.
abstract class RideFileExporter {
  Future<ExportedRideFile> saveFit({
    required String sessionName,
    required Uint8List bytes,
  });

  Future<ExportedRideFile> saveGpx({
    required String sessionName,
    required String gpxXml,
  });

  /// Returns `true` if shared (or status unavailable), `false` if dismissed.
  Future<bool> shareFile(
    ExportedRideFile file, {
    String? subject,
    Rect? sharePositionOrigin,
  });
}

/// Writes sanitized, timestamped `.fit`/`.gpx` files under
/// `<dir>/UniTrainerExports/` and opens the OS share sheet via `share_plus`.
class LocalRideFileExporter implements RideFileExporter {
  LocalRideFileExporter({
    this._directoryProvider,
    this._onShare,
    DateTime Function()? clockUtc,
  }) : _clockUtc = clockUtc ?? _defaultClockUtc;

  static DateTime _defaultClockUtc() => DateTime.now().toUtc();

  final Future<Directory> Function()? _directoryProvider;
  final Future<bool> Function(
    String filePath,
    String? subject,
    Rect? sharePositionOrigin,
  )? _onShare;
  final DateTime Function() _clockUtc;

  static final RegExp _unsafeSlugChars = RegExp(r'[^a-zA-Z0-9_-]+');
  static final RegExp _multiUnderscore = RegExp(r'_+');

  /// Converts [sessionName] to a safe ASCII filename stem (max 48 chars).
  static String sanitizeSlug(String sessionName) {
    var slug = sessionName.trim().replaceAll(_unsafeSlugChars, '_');
    slug = slug.replaceAll(_multiUnderscore, '_');
    slug = slug.replaceAll(RegExp(r'^_+|_+$'), '');
    if (slug.isEmpty) return 'unitrainer_ride';
    if (slug.length > 48) {
      slug = slug.substring(0, 48).replaceAll(RegExp(r'_+$'), '');
    }
    return slug.isEmpty ? 'unitrainer_ride' : slug;
  }

  static String formatTimestamp(DateTime utc) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${utc.year}${two(utc.month)}${two(utc.day)}_'
        '${two(utc.hour)}${two(utc.minute)}${two(utc.second)}';
  }

  Future<Directory> _resolveExportDir() async {
    Directory baseDir;
    if (_directoryProvider != null) {
      baseDir = await _directoryProvider();
    } else {
      try {
        baseDir = await getApplicationDocumentsDirectory();
      } catch (_) {
        try {
          baseDir = await getApplicationSupportDirectory();
        } catch (_) {
          baseDir = Directory.systemTemp;
        }
      }
    }
    final exportDir = Directory(_joinExportPath(baseDir.path, 'UniTrainerExports'));
    if (!exportDir.existsSync()) {
      await exportDir.create(recursive: true);
    }
    return exportDir;
  }

  (File, String) _resolveUniqueFile(
    Directory dir,
    String sessionName,
    String extension,
  ) {
    final slug = sanitizeSlug(sessionName);
    final ts = formatTimestamp(_clockUtc().toUtc());
    final stem = '${slug}_$ts';
    var fileName = '$stem.$extension';
    var candidate = File(_joinExportPath(dir.path, fileName));
    var suffix = 1;
    while (candidate.existsSync()) {
      fileName = '${stem}_$suffix.$extension';
      candidate = File(_joinExportPath(dir.path, fileName));
      suffix++;
    }
    return (candidate, fileName);
  }

  @override
  Future<ExportedRideFile> saveFit({
    required String sessionName,
    required Uint8List bytes,
  }) async {
    final dir = await _resolveExportDir();
    final (file, fileName) = _resolveUniqueFile(dir, sessionName, 'fit');
    await file.writeAsBytes(bytes, flush: true);
    return ExportedRideFile(
      filePath: file.path,
      fileName: fileName,
      byteLength: bytes.length,
    );
  }

  @override
  Future<ExportedRideFile> saveGpx({
    required String sessionName,
    required String gpxXml,
  }) async {
    final dir = await _resolveExportDir();
    final (file, fileName) = _resolveUniqueFile(dir, sessionName, 'gpx');
    await file.writeAsString(gpxXml, flush: true);
    final byteLen = await file.length();
    return ExportedRideFile(
      filePath: file.path,
      fileName: fileName,
      byteLength: byteLen,
    );
  }

  @override
  Future<bool> shareFile(
    ExportedRideFile file, {
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    if (_onShare != null) {
      return _onShare(file.filePath, subject, sharePositionOrigin);
    }
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.filePath)],
        subject: subject,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }
}
