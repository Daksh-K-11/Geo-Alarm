import 'dart:math' as math;

/// Pure geodesic helpers.
///
/// `Geolocator.distanceBetween` is used by [LocationService], but this
/// dependency-free Haversine implementation lets distance logic be unit tested
/// without a platform channel and keeps the background isolate independent of
/// plugin registration for simple maths.
class DistanceUtils {
  const DistanceUtils._();

  static const double _earthRadiusMetres = 6371000;

  /// Great-circle distance in metres between two WGS84 coordinates.
  static double haversineMetres(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final double dLat = _toRadians(lat2 - lat1);
    final double dLon = _toRadians(lon2 - lon1);

    final double a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.pow(math.sin(dLon / 2), 2);

    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMetres * c;
  }

  static double _toRadians(double degrees) => degrees * math.pi / 180.0;

  /// Closest distance in metres from point C to the straight segment A-B.
  ///
  /// Uses a local flat projection centred on C, which is accurate to well
  /// under a metre for the short segments (a few km) it is used on.
  static double closestApproachMetres({
    required double latA,
    required double lonA,
    required double latB,
    required double lonB,
    required double latC,
    required double lonC,
  }) {
    final double k = math.cos(_toRadians(latC));
    double x(double lon) => _toRadians(lon - lonC) * k * _earthRadiusMetres;
    double y(double lat) => _toRadians(lat - latC) * _earthRadiusMetres;

    final double ax = x(lonA), ay = y(latA);
    final double bx = x(lonB), by = y(latB);
    final double dx = bx - ax, dy = by - ay;
    final double lengthSq = dx * dx + dy * dy;
    // Projection of C (the origin) onto A-B, clamped to the segment.
    final double t =
        lengthSq == 0 ? 0 : ((-ax * dx - ay * dy) / lengthSq).clamp(0.0, 1.0);
    final double px = ax + t * dx, py = ay + t * dy;
    return math.sqrt(px * px + py * py);
  }

  /// Human readable distance, e.g. `450 m`, `1.2 km`.
  static String format(double metres) {
    // Compare the rounded value so 999.7 m reads "1 km", never "1000 m".
    if (metres.round() < 1000) return '${metres.round()} m';
    final double km = metres / 1000;
    final String text = km.toStringAsFixed(km < 9.95 ? 1 : 0);
    // "1 km", not "1.0 km".
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text} km';
  }

  /// True when the user is inside the alarm radius.
  static bool isInside(double currentMetres, double triggerMetres) =>
      currentMetres <= triggerMetres;
}
