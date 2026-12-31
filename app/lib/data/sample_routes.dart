import 'dart:math' as math;

/// Generates a realistic synthetic mountain-pass GPX 1.1 route with alternating
/// barometric/GPS sawtooth noise (`±2.2 m` jitter) so users and tests can
/// inspect Stage 1 zero-phase Gaussian smoothing and climb detection right away.
String buildSampleNoisyMountainGpx() {
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<gpx version="1.1" creator="CyklotrenazerSample" '
      'xmlns="http://www.topografix.com/GPX/1/1">',
    )
    ..writeln('  <trk>')
    ..writeln('    <name>Jested Ridge Switchbacks (Noisy GPS)</name>')
    ..writeln('    <trkseg>');

  const baseLat = 50.7200;
  const baseLon = 14.9800;
  const degPerMeter = 1.0 / 111195.0;
  const totalPoints = 280; // ~4.2 km at 15 m spacing

  for (var i = 0; i <= totalPoints; i++) {
    final s = i * 15.0;
    // Gentle winding switchbacks so the 2D route projection looks realistic.
    final lateralM = 180.0 * math.sin(s / 380.0) + 55.0 * math.cos(s / 170.0);
    final lat = baseLat + s * degPerMeter;
    final lon = baseLon + lateralM * degPerMeter / math.cos(baseLat * math.pi / 180.0);

    final double trueEle;
    if (s <= 600.0) {
      // Flat lead-in
      trueEle = 420.0;
    } else if (s <= 2550.0) {
      // Sustained 7.0% climb with mild rolling section near the middle
      final climbDist = s - 600.0;
      trueEle = 420.0 + climbDist * 0.07 + 6.0 * math.sin(climbDist / 220.0);
    } else if (s <= 2850.0) {
      // Ridge plateau
      trueEle = 556.5 + 3.0 * math.sin((s - 2550.0) / 80.0);
    } else {
      // Fast 5.5% descent
      trueEle = 556.5 - (s - 2850.0) * 0.055;
    }

    // High-frequency sawtooth jitter mimics noisy DEM/GPS tracks.
    final sawtooth = (i.isEven ? 2.2 : -2.2) + 0.9 * math.sin(i * 1.7);
    final noisyEle = trueEle + sawtooth;

    buffer.writeln(
      '      <trkpt lat="${lat.toStringAsFixed(6)}" lon="${lon.toStringAsFixed(6)}">'
      '<ele>${noisyEle.toStringAsFixed(2)}</ele></trkpt>',
    );
  }

  buffer
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..writeln('</gpx>');
  return buffer.toString();
}
