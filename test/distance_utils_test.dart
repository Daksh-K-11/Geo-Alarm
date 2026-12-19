import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/utils/distance_utils.dart';

void main() {
  group('DistanceUtils.haversineMetres', () {
    test('returns zero for identical points', () {
      expect(
        DistanceUtils.haversineMetres(12.9716, 77.5946, 12.9716, 77.5946),
        closeTo(0, 0.001),
      );
    });

    test(
        'matches a known distance (Bangalore -> Mysore, ~128 km straight-line)',
        () {
      final double metres =
          DistanceUtils.haversineMetres(12.9716, 77.5946, 12.2958, 76.6394);
      expect(metres, closeTo(128000, 3000));
    });
  });

  group('DistanceUtils.isInside', () {
    test('is inclusive at the boundary (distance <= trigger)', () {
      expect(DistanceUtils.isInside(500, 500), isTrue);
      expect(DistanceUtils.isInside(500.1, 500), isFalse);
    });
  });

  group('DistanceUtils.format', () {
    test('uses metres below 1 km and km above', () {
      expect(DistanceUtils.format(450), '450 m');
      expect(DistanceUtils.format(1200), '1.2 km');
    });

    test('drops a trailing ".0" and never shows "1000 m"', () {
      expect(DistanceUtils.format(1000), '1 km');
      expect(DistanceUtils.format(999.7), '1 km');
      expect(DistanceUtils.format(2000), '2 km');
      expect(DistanceUtils.format(9970), '10 km');
      expect(DistanceUtils.format(12500), '13 km');
    });
  });
}
