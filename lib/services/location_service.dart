import 'package:geolocator/geolocator.dart';

import '../core/utils/app_logger.dart';
import '../core/utils/distance_utils.dart';
import '../core/utils/result.dart';
import '../features/alarms/domain/tracking_planner.dart';

/// All GPS access goes through this class.
///
/// The background monitor subscribes to an *adaptive* stream
/// ([positionStream]) whose rate and power it retunes with
/// `TrackingPlanner`; [currentPosition] is the one-shot fix.
class LocationService {
  const LocationService();

  static const AppLogger _log = AppLogger('LocationService');

  /// Location is switched on in the system settings. Never throws.
  Future<bool> isServiceEnabled() async {
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return false;
    }
  }

  /// Location access granted ("while using" or "all the time"). Never
  /// throws.
  Future<bool> hasPermission() async {
    try {
      final LocationPermission p = await Geolocator.checkPermission();
      return p == LocationPermission.whileInUse ||
          p == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }

  /// Returns the current fix, or a [Failure] when GPS is off / denied /
  /// timed out. Falls back to the last known position, which is usually good
  /// enough to decide whether a 500 m geofence is nearby.
  Future<Result<Position>> currentPosition({
    LocationAccuracy accuracy = LocationAccuracy.high,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      if (!await isServiceEnabled()) {
        return Result<Position>.failure('Location services are disabled');
      }
      if (!await hasPermission()) {
        return Result<Position>.failure('Location permission not granted');
      }

      // geolocator 12.x API (locationSettings: arrived in a later major).
      final Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: accuracy,
        timeLimit: timeout,
      );
      return Result<Position>.ok(position);
    } catch (error) {
      _log.w('currentPosition failed: $error');
      final Position? last = await lastKnown();
      if (last != null) return Result<Position>.ok(last);
      return Result<Position>.failure('Could not get a location fix', error);
    }
  }

  /// Continuous fixes from the Fused Location Provider at roughly
  /// [intervalSeconds].
  ///
  /// Why the monitor needs this in addition to [currentPosition]: a Dart
  /// `Timer` does not fire while the CPU is suspended (screen off, phone in a
  /// pocket), and a foreground service does not keep the CPU awake. Location
  /// updates, on the other hand, are delivered by the system and wake the app
  /// process, so subscribing is what makes the alarm fire reliably with the
  /// screen off.
  ///
  /// [power] picks the provider priority: GPS near a fence, Wi-Fi/cell (a
  /// fraction of the battery) while every fence is far away.
  Stream<Position> positionStream({
    required int intervalSeconds,
    TrackingPower power = TrackingPower.gps,
  }) =>
      Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: power == TrackingPower.gps
              ? LocationAccuracy.high // PRIORITY_HIGH_ACCURACY
              : LocationAccuracy.medium, // PRIORITY_BALANCED_POWER_ACCURACY
          distanceFilter: 0,
          intervalDuration: Duration(seconds: intervalSeconds),
        ),
      );

  /// The platform's cached fix, if any. Free: no radio is switched on.
  Future<Position?> lastKnown() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (error, stack) {
      _log.e('lastKnown failed', error, stack);
      return null;
    }
  }

  /// Metres between two coordinates (delegates to the platform's optimised
  /// implementation, with a pure-Dart Haversine as the fallback).
  double distanceBetween(
    double startLat,
    double startLon,
    double endLat,
    double endLon,
  ) {
    try {
      return Geolocator.distanceBetween(startLat, startLon, endLat, endLon);
    } catch (_) {
      return DistanceUtils.haversineMetres(startLat, startLon, endLat, endLon);
    }
  }
}
