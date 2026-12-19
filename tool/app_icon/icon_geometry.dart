import 'dart:math' as math;

/// Geometry of the Geo Alarm icon ("Entering"), in the 108 x 108
/// adaptive-icon canvas (the launcher shows roughly the central 72 x 72 and
/// guarantees the central circle of diameter 66).
///
/// The mark: a ring (the alarm radius) and a point crossing into it at the
/// lower left: the geofence itself. The ring breaks where the point crosses,
/// leaving a clear gap, so the same shapes work in colour, as Android 13's
/// single-colour themed icon and as the white status-bar silhouette.
///
/// Pure Dart, so the same numbers drive the vector drawables and the PNGs
/// (see generate_icon_test.dart).
class IconGeometry {
  const IconGeometry._();

  static const double canvas = 108;

  /// Ring centre: nudged up-right so ring + point sit centred optically.
  static const double cx = 56;
  static const double cy = 52;
  static const double ringRadius = 19;
  static const double ringStroke = 7.5;

  /// Where the point crosses the ring (screen angles: 0 = right, clockwise).
  static const double dotAngleDeg = 135;
  static const double dotRadius = 7.5;

  /// Half-width of the break in the ring around the point. 34 deg keeps the
  /// ring ends ~3 units clear of the point (19 * sin 34 = 10.6 >= 7.5 + 3).
  static const double gapHalfDeg = 34;

  static const int background = 0xFFFFF4EA; // cream
  static const int ring = 0xFFE0451A; // vermilion
  static const int dot = 0xFF1A0A04; // ink

  static double _rad(double deg) => deg * math.pi / 180;

  static double get dotX => cx + ringRadius * math.cos(_rad(dotAngleDeg));
  static double get dotY => cy + ringRadius * math.sin(_rad(dotAngleDeg));

  /// Start / sweep of the ring arc, in radians (clockwise, y down).
  static double get arcStart => _rad(dotAngleDeg + gapHalfDeg);
  static double get arcSweep => _rad(360 - 2 * gapHalfDeg);

  /// Bounding box centre of the visible mark (ring outer edge + point).
  static (double, double) get markCentre {
    const double r = ringRadius + ringStroke / 2;
    final double minX = math.min(cx - r, dotX - dotRadius);
    const double maxX = cx + r;
    const double minY = cy - r;
    final double maxY = math.max(cy + r, dotY + dotRadius);
    return ((minX + maxX) / 2, (minY + maxY) / 2);
  }

  /// Width of the visible mark, for fitting it into small icons.
  static double get markSize {
    const double r = ringRadius + ringStroke / 2;
    return (cx + r) - math.min(cx - r, dotX - dotRadius);
  }

  static String _f(double v) => v.toStringAsFixed(2);

  /// Maps a canvas point into a viewport of [size], scaled by [scale] around
  /// [around] (canvas centre by default).
  static (double, double) map(
    double x,
    double y, {
    double scale = 1,
    double size = canvas,
    (double, double)? around,
  }) {
    final (double ax, double ay) = around ?? (canvas / 2, canvas / 2);
    return (size / 2 + (x - ax) * scale, size / 2 + (y - ay) * scale);
  }

  /// SVG / VectorDrawable path of the ring arc (to be stroked).
  static String arcPath({
    double scale = 1,
    double size = canvas,
    (double, double)? around,
  }) {
    final double a0 = arcStart;
    final double a1 = arcStart + arcSweep;
    final (double sx, double sy) = map(
      cx + ringRadius * math.cos(a0),
      cy + ringRadius * math.sin(a0),
      scale: scale,
      size: size,
      around: around,
    );
    final (double ex, double ey) = map(
      cx + ringRadius * math.cos(a1),
      cy + ringRadius * math.sin(a1),
      scale: scale,
      size: size,
      around: around,
    );
    final double r = ringRadius * scale;
    // Large arc (292 deg), clockwise.
    return 'M${_f(sx)},${_f(sy)}A${_f(r)},${_f(r)} 0 1,1 ${_f(ex)},${_f(ey)}';
  }

  /// SVG / VectorDrawable path of the point (to be filled).
  static String dotPath({
    double scale = 1,
    double size = canvas,
    (double, double)? around,
  }) {
    final (double x, double y) =
        map(dotX, dotY, scale: scale, size: size, around: around);
    final double r = dotRadius * scale;
    return 'M${_f(x - r)},${_f(y)}a${_f(r)},${_f(r)} 0,1 1,${_f(2 * r)},0'
        'a${_f(r)},${_f(r)} 0,1 1,${_f(-2 * r)},0Z';
  }
}
