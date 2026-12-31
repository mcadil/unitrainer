import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Shared dark-mode high-contrast indoor cycling theme tokens.
class AppColors {
  AppColors._();

  static const Color background = Color(0xFF0A0E14);
  static const Color surface = Color(0xFF131A24);
  static const Color surfaceAlt = Color(0xFF1B2533);
  static const Color border = Color(0xFF253244);

  static const Color primary = Color(0xFF38BDF8);
  static const Color power = Color(0xFFF59E0B);
  static const Color heartRate = Color(0xFFEF4444);
  static const Color cadence = Color(0xFF22D3EE);
  static const Color thermal = Color(0xFFFB923C);
  static const Color positive = Color(0xFF10B981);
  static const Color pacer = Color(0xFFA78BFA);

  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF94A3B8);
}

/// Maps a road grade (%) to a high-contrast gradient color for route painters.
Color gradeToColor(double gradePercent) {
  if (gradePercent >= 9.0) return const Color(0xFFEF4444);
  if (gradePercent >= 6.0) return const Color(0xFFF97316);
  if (gradePercent >= 3.0) return const Color(0xFFFACC15);
  if (gradePercent <= -3.0) return const Color(0xFF38BDF8);
  return const Color(0xFF10B981);
}

/// Maps an intensity fraction of FTP to Coggan-inspired training zone colors.
Color ftpFractionColor(double fraction) {
  if (fraction >= 1.15) return const Color(0xFFEF4444); // VO2/Anaerobic
  if (fraction >= 0.95) return const Color(0xFFF97316); // Threshold
  if (fraction >= 0.84) return const Color(0xFFF59E0B); // Sweet Spot / Tempo
  if (fraction >= 0.70) return const Color(0xFF10B981); // Endurance / Tempo low
  return const Color(0xFF38BDF8); // Recovery / Z2
}

ThemeData buildCyklotrenazerTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.dark,
    surface: AppColors.surface,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.textPrimary,
      elevation: 0,
    ),
    dividerColor: AppColors.border,
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: Color(0x3338BDF8),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: Color(0x3338BDF8),
    ),
  );
}

String formatDurationMmSs(double totalSeconds) {
  final clamped = totalSeconds.isFinite ? math.max(0.0, totalSeconds).round() : 0;
  final hours = clamped ~/ 3600;
  final minutes = (clamped % 3600) ~/ 60;
  final seconds = clamped % 60;
  if (hours > 0) {
    return '${hours.toString()}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}
