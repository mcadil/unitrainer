import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/ride_models.dart';
import '../../theme/app_theme.dart';

/// 2D equirectangular route projection colored segment-by-segment by smoothed
/// road grade, overlaid with live rider and virtual partner markers.
class RouteMapProjectionPainter extends CustomPainter {
  const RouteMapProjectionPainter({
    required this.points,
    required this.riderDistanceMeters,
    this.partnerDistanceMeters,
  });

  final List<RoutePreviewPoint> points;
  final double riderDistanceMeters;
  final double? partnerDistanceMeters;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) {
      _drawEmptyState(canvas, size, 'Load a GPX route to preview geometry');
      return;
    }

    const pad = 20.0;
    final drawW = math.max(1.0, size.width - pad * 2);
    final drawH = math.max(1.0, size.height - pad * 2);

    var minLat = points.first.latitudeDeg;
    var maxLat = points.first.latitudeDeg;
    var minLon = points.first.longitudeDeg;
    var maxLon = points.first.longitudeDeg;
    for (final p in points) {
      minLat = math.min(minLat, p.latitudeDeg);
      maxLat = math.max(maxLat, p.latitudeDeg);
      minLon = math.min(minLon, p.longitudeDeg);
      maxLon = math.max(maxLon, p.longitudeDeg);
    }

    // Scale longitude by cos(midLat) to avoid east-west stretching.
    final midLatRad = ((minLat + maxLat) * 0.5) * math.pi / 180.0;
    final lonScale = math.max(0.1, math.cos(midLatRad));
    final spanX = math.max(1e-6, (maxLon - minLon) * lonScale);
    final spanY = math.max(1e-6, maxLat - minLat);
    final scale = math.min(drawW / spanX, drawH / spanY);
    final offsetX = pad + (drawW - spanX * scale) * 0.5;
    final offsetY = pad + (drawH - spanY * scale) * 0.5;

    Offset project(RoutePreviewPoint p) {
      final x = offsetX + (p.longitudeDeg - minLon) * lonScale * scale;
      final y = offsetY + (maxLat - p.latitudeDeg) * scale;
      return Offset(x, y);
    }

    // Subtle background grid
    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Route casing for contrast
    final casingPaint = Paint()
      ..color = const Color(0xFF06090D)
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < points.length - 1; i++) {
      canvas.drawLine(project(points[i]), project(points[i + 1]), casingPaint);
    }

    // Grade-colored segments
    final segPaint = Paint()
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < points.length - 1; i++) {
      segPaint.color = gradeToColor(points[i].gradePercent);
      canvas.drawLine(project(points[i]), project(points[i + 1]), segPaint);
    }

    // Start marker
    final startPos = project(points.first);
    canvas.drawCircle(startPos, 5, Paint()..color = AppColors.positive);

    // Optional virtual pacer marker
    if (partnerDistanceMeters != null) {
      final pPt = _interpolateByDistance(points, partnerDistanceMeters!);
      final pPos = project(pPt);
      canvas.drawCircle(pPos, 7, Paint()..color = AppColors.pacer);
      canvas.drawCircle(
        pPos,
        7,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // Live rider marker
    final rPt = _interpolateByDistance(points, riderDistanceMeters);
    final rPos = project(rPt);
    canvas.drawCircle(
      rPos,
      11,
      Paint()..color = AppColors.primary.withValues(alpha: 0.28),
    );
    canvas.drawCircle(rPos, 6.5, Paint()..color = AppColors.primary);
    canvas.drawCircle(
      rPos,
      6.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant RouteMapProjectionPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.riderDistanceMeters != riderDistanceMeters ||
        oldDelegate.partnerDistanceMeters != partnerDistanceMeters;
  }
}

/// Elevation profile strip supporting Raw vs Smoothed overlay comparison,
/// grade-colored fill, and live rider/pacer progress markers.
class ElevationProfilePainter extends CustomPainter {
  const ElevationProfilePainter({
    required this.points,
    required this.riderDistanceMeters,
    this.partnerDistanceMeters,
    this.showRawOverlay = true,
  });

  final List<RoutePreviewPoint> points;
  final double riderDistanceMeters;
  final double? partnerDistanceMeters;
  final bool showRawOverlay;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) {
      _drawEmptyState(canvas, size, 'No elevation profile loaded');
      return;
    }

    const leftPad = 42.0;
    const rightPad = 12.0;
    const topPad = 14.0;
    const bottomPad = 20.0;
    final chartW = math.max(1.0, size.width - leftPad - rightPad);
    final chartH = math.max(1.0, size.height - topPad - bottomPad);

    final totalDist = math.max(1.0, points.last.distanceMeters);
    var minEle = double.infinity;
    var maxEle = double.negativeInfinity;
    for (final p in points) {
      minEle = math.min(minEle, p.smoothedElevationMeters);
      maxEle = math.max(maxEle, p.smoothedElevationMeters);
      if (showRawOverlay) {
        minEle = math.min(minEle, p.rawElevationMeters);
        maxEle = math.max(maxEle, p.rawElevationMeters);
      }
    }
    final padEle = math.max(5.0, (maxEle - minEle) * 0.1);
    minEle -= padEle;
    maxEle += padEle;
    final eleSpan = math.max(1.0, maxEle - minEle);

    double xOf(double distM) =>
        leftPad + (distM.clamp(0.0, totalDist) / totalDist) * chartW;
    double yOf(double eleM) =>
        topPad + (1.0 - (eleM - minEle) / eleSpan) * chartH;

    // Horizontal reference grid + elevation labels
    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final frac = i / 2.0;
      final ele = maxEle - frac * eleSpan;
      final y = topPad + frac * chartH;
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
      );
      _drawLabel(
        canvas,
        '${ele.round()}m',
        Offset(4, y - 6),
        AppColors.textSecondary,
        10,
      );
    }

    // Fill area under smoothed elevation profile
    final fillPath = Path()..moveTo(xOf(points.first.distanceMeters), topPad + chartH);
    for (final p in points) {
      fillPath.lineTo(xOf(p.distanceMeters), yOf(p.smoothedElevationMeters));
    }
    fillPath
      ..lineTo(xOf(points.last.distanceMeters), topPad + chartH)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.primary.withValues(alpha: 0.32),
            AppColors.primary.withValues(alpha: 0.04),
          ],
        ).createShader(Rect.fromLTWH(leftPad, topPad, chartW, chartH)),
    );

    // Optional noisy raw elevation dashed-style comparison line
    if (showRawOverlay) {
      final rawPath = Path()
        ..moveTo(
          xOf(points.first.distanceMeters),
          yOf(points.first.rawElevationMeters),
        );
      for (final p in points.skip(1)) {
        rawPath.lineTo(xOf(p.distanceMeters), yOf(p.rawElevationMeters));
      }
      canvas.drawPath(
        rawPath,
        Paint()
          ..color = AppColors.heartRate.withValues(alpha: 0.58)
          ..strokeWidth = 1.4
          ..style = PaintingStyle.stroke,
      );
    }

    // Smoothed elevation line colored by grade
    final linePaint = Paint()
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      linePaint.color = gradeToColor(p0.gradePercent);
      canvas.drawLine(
        Offset(xOf(p0.distanceMeters), yOf(p0.smoothedElevationMeters)),
        Offset(xOf(p1.distanceMeters), yOf(p1.smoothedElevationMeters)),
        linePaint,
      );
    }

    // Distance axis labels
    _drawLabel(
      canvas,
      '0.0 km',
      Offset(leftPad, size.height - 15),
      AppColors.textSecondary,
      10,
    );
    _drawLabel(
      canvas,
      '${(totalDist / 1000.0).toStringAsFixed(1)} km',
      Offset(size.width - rightPad - 40, size.height - 15),
      AppColors.textSecondary,
      10,
    );

    // Pacer cursor
    if (partnerDistanceMeters != null) {
      final px = xOf(partnerDistanceMeters!);
      canvas.drawLine(
        Offset(px, topPad),
        Offset(px, topPad + chartH),
        Paint()
          ..color = AppColors.pacer
          ..strokeWidth = 1.8,
      );
    }

    // Rider cursor
    final rx = xOf(riderDistanceMeters);
    final rPt = _interpolateByDistance(points, riderDistanceMeters);
    final ry = yOf(rPt.smoothedElevationMeters);
    canvas.drawLine(
      Offset(rx, topPad),
      Offset(rx, topPad + chartH),
      Paint()
        ..color = AppColors.primary
        ..strokeWidth = 1.8,
    );
    canvas.drawCircle(Offset(rx, ry), 5, Paint()..color = AppColors.primary);
    canvas.drawCircle(
      Offset(rx, ry),
      5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant ElevationProfilePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.riderDistanceMeters != riderDistanceMeters ||
        oldDelegate.partnerDistanceMeters != partnerDistanceMeters ||
        oldDelegate.showRawOverlay != showRawOverlay;
  }
}

/// Renders Raw point-to-point grade spikes vs Stage 1 smoothed grade curve.
class GradeComparisonPainter extends CustomPainter {
  const GradeComparisonPainter({required this.points});

  final List<RoutePreviewPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 3) {
      _drawEmptyState(canvas, size, 'Load a route to inspect grade smoothing');
      return;
    }

    const leftPad = 36.0;
    const rightPad = 12.0;
    const topPad = 12.0;
    const bottomPad = 18.0;
    final chartW = math.max(1.0, size.width - leftPad - rightPad);
    final chartH = math.max(1.0, size.height - topPad - bottomPad);
    final totalDist = math.max(1.0, points.last.distanceMeters);

    // Compute dynamic bounds from actual raw + smoothed grades with safe floor.
    var minG = -8.0;
    var maxG = 12.0;
    final rawGrades = <double?>[null];
    for (var i = 1; i < points.length; i++) {
      final ds = points[i].distanceMeters - points[i - 1].distanceMeters;
      if (ds <= 0.1) {
        rawGrades.add(null);
        continue;
      }
      final g =
          (points[i].rawElevationMeters - points[i - 1].rawElevationMeters) /
              ds *
              100.0;
      rawGrades.add(g);
      if (g.isFinite) {
        minG = math.min(minG, g.clamp(-30.0, 30.0));
        maxG = math.max(maxG, g.clamp(-30.0, 30.0));
      }
    }
    for (final p in points) {
      if (p.gradePercent.isFinite) {
        minG = math.min(minG, p.gradePercent);
        maxG = math.max(maxG, p.gradePercent);
      }
    }
    final span = math.max(1.0, maxG - minG);
    double xOf(double d) =>
        leftPad + (d.clamp(0.0, totalDist) / totalDist) * chartW;
    double yOf(double g) =>
        topPad + (1.0 - (g.clamp(minG, maxG) - minG) / span) * chartH;

    // Zero grade baseline
    canvas.drawLine(
      Offset(leftPad, yOf(0)),
      Offset(size.width - rightPad, yOf(0)),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1.2,
    );
    _drawLabel(
      canvas,
      '${maxG >= 0 ? '+' : ''}${maxG.round()}%',
      Offset(2, yOf(maxG) - 6),
      AppColors.textSecondary,
      9,
    );
    _drawLabel(canvas, '0%', Offset(10, yOf(0) - 6), AppColors.textSecondary, 9);
    _drawLabel(
      canvas,
      '${minG.round()}%',
      Offset(2, yOf(minG) - 6),
      AppColors.textSecondary,
      9,
    );

    // Raw derivative spikes
    final rawPath = Path();
    var started = false;
    for (var i = 1; i < points.length; i++) {
      final g = rawGrades[i];
      if (g == null || !g.isFinite) continue;
      final pt = Offset(xOf(points[i].distanceMeters), yOf(g));
      if (!started) {
        rawPath.moveTo(pt.dx, pt.dy);
        started = true;
      } else {
        rawPath.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      rawPath,
      Paint()
        ..color = AppColors.heartRate.withValues(alpha: 0.45)
        ..strokeWidth = 1.1
        ..style = PaintingStyle.stroke,
    );

    // Conditioned smoothed grade
    final smoothPath = Path()
      ..moveTo(xOf(points.first.distanceMeters), yOf(points.first.gradePercent));
    for (final p in points.skip(1)) {
      smoothPath.lineTo(xOf(p.distanceMeters), yOf(p.gradePercent));
    }
    canvas.drawPath(
      smoothPath,
      Paint()
        ..color = AppColors.positive
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant GradeComparisonPainter oldDelegate) =>
      oldDelegate.points != points;
}

/// Visual block profile preview rendered inside the Custom Interval Builder.
class WorkoutProfilePainter extends CustomPainter {
  const WorkoutProfilePainter({
    required this.blocks,
    required this.ftpWatts,
  });

  final List<CustomWorkoutBlock> blocks;
  final double ftpWatts;

  @override
  void paint(Canvas canvas, Size size) {
    final segments = _expandBlocksForChart(blocks, ftpWatts);
    if (segments.isEmpty) {
      _drawEmptyState(canvas, size, 'Add blocks to preview interval profile');
      return;
    }

    final totalSeconds = segments.fold<double>(0.0, (acc, s) => acc + s.durationS);
    if (totalSeconds <= 0) {
      _drawEmptyState(canvas, size, 'Workout has zero total duration');
      return;
    }

    const topPad = 14.0;
    const bottomPad = 16.0;
    final chartH = math.max(1.0, size.height - topPad - bottomPad);
    final maxFrac = math.max(
      1.25,
      segments
          .map((s) => math.max(s.startFrac, s.endFrac))
          .reduce(math.max),
    );

    // 100% FTP dashed reference line
    final ftpY = topPad + (1.0 - 1.0 / maxFrac) * chartH;
    canvas.drawLine(
      Offset(0, ftpY),
      Offset(size.width, ftpY),
      Paint()
        ..color = AppColors.textSecondary.withValues(alpha: 0.45)
        ..strokeWidth = 1.0,
    );
    _drawLabel(canvas, 'FTP', Offset(4, ftpY - 12), AppColors.textSecondary, 9);

    var cursor = 0.0;
    for (final seg in segments) {
      final x0 = (cursor / totalSeconds) * size.width;
      final x1 = ((cursor + seg.durationS) / totalSeconds) * size.width;
      cursor += seg.durationS;

      final y0 = topPad + (1.0 - seg.startFrac / maxFrac) * chartH;
      final y1 = topPad + (1.0 - seg.endFrac / maxFrac) * chartH;
      final base = topPad + chartH;

      final path = Path()
        ..moveTo(x0, base)
        ..lineTo(x0, y0)
        ..lineTo(x1, y1)
        ..lineTo(x1, base)
        ..close();

      final color = seg.isFreeRide
          ? AppColors.pacer
          : ftpFractionColor(0.5 * (seg.startFrac + seg.endFrac));
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.78));
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 1.0
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant WorkoutProfilePainter oldDelegate) =>
      oldDelegate.blocks != blocks || oldDelegate.ftpWatts != ftpWatts;
}

class _ChartSeg {
  const _ChartSeg(
    this.durationS,
    this.startFrac,
    this.endFrac, {
    this.isFreeRide = false,
  });

  final double durationS;
  final double startFrac;
  final double endFrac;
  final bool isFreeRide;
}

List<_ChartSeg> _expandBlocksForChart(
  List<CustomWorkoutBlock> blocks,
  double ftpWatts,
) {
  final out = <_ChartSeg>[];
  double toFrac(CustomWorkoutBlock b, double v) {
    if (b.useAbsoluteWatts) {
      return ftpWatts > 0 ? v / ftpWatts : 0.5;
    }
    return v;
  }

  for (final b in blocks) {
    switch (b.type) {
      case CustomBlockType.warmupRamp:
      case CustomBlockType.cooldownRamp:
        out.add(_ChartSeg(
          b.durationSeconds,
          toFrac(b, b.startPowerValue),
          toFrac(b, b.endPowerValue),
        ));
      case CustomBlockType.steady:
        final f = toFrac(b, b.startPowerValue);
        out.add(_ChartSeg(b.durationSeconds, f, f));
      case CustomBlockType.freeRideSlope:
        out.add(_ChartSeg(b.durationSeconds, 0.70, 0.70, isFreeRide: true));
      case CustomBlockType.repeat:
        final onF = toFrac(b, b.startPowerValue);
        final offF = toFrac(b, b.offPowerValue);
        for (var i = 0; i < b.repeatCount; i++) {
          out.add(_ChartSeg(b.durationSeconds, onF, onF));
          out.add(_ChartSeg(b.offDurationSeconds, offF, offF));
        }
    }
  }
  return out;
}

RoutePreviewPoint _interpolateByDistance(
  List<RoutePreviewPoint> points,
  double distanceMeters,
) {
  if (distanceMeters <= points.first.distanceMeters) return points.first;
  if (distanceMeters >= points.last.distanceMeters) return points.last;

  for (var i = 1; i < points.length; i++) {
    final p1 = points[i];
    if (p1.distanceMeters >= distanceMeters) {
      final p0 = points[i - 1];
      final ds = p1.distanceMeters - p0.distanceMeters;
      final t = ds <= 1e-6 ? 0.0 : (distanceMeters - p0.distanceMeters) / ds;
      return RoutePreviewPoint(
        distanceMeters: distanceMeters,
        latitudeDeg: p0.latitudeDeg + t * (p1.latitudeDeg - p0.latitudeDeg),
        longitudeDeg: p0.longitudeDeg + t * (p1.longitudeDeg - p0.longitudeDeg),
        rawElevationMeters: p0.rawElevationMeters +
            t * (p1.rawElevationMeters - p0.rawElevationMeters),
        smoothedElevationMeters: p0.smoothedElevationMeters +
            t * (p1.smoothedElevationMeters - p0.smoothedElevationMeters),
        gradePercent: p0.gradePercent + t * (p1.gradePercent - p0.gradePercent),
        headingDeg: p0.headingDeg,
      );
    }
  }
  return points.last;
}

void _drawEmptyState(Canvas canvas, Size size, String text) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: size.width - 16);
  painter.paint(
    canvas,
    Offset((size.width - painter.width) / 2, (size.height - painter.height) / 2),
  );
}

void _drawLabel(
  Canvas canvas,
  String text,
  Offset offset,
  Color color,
  double fontSize,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: fontSize),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, offset);
}
