import 'package:freezed_annotation/freezed_annotation.dart';

part 'geo_point.freezed.dart';
part 'geo_point.g.dart';

/// A picked or searched place: coordinates plus an optional human label.
@freezed
abstract class GeoPoint with _$GeoPoint {
  const factory GeoPoint({
    required double latitude,
    required double longitude,
    @Default('') String address,
  }) = _GeoPoint;

  const GeoPoint._();

  factory GeoPoint.fromJson(Map<String, dynamic> json) =>
      _$GeoPointFromJson(json);

  /// `12.97136, 77.59456` — also the offline fallback label when no reverse
  /// geocoding is available.
  String get coordinateLabel =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  String get displayLabel => address.isEmpty ? coordinateLabel : address;
}
