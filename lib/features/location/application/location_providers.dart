import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/utils/result.dart';
import '../../../services/location_service.dart';
import '../../settings/application/settings_controller.dart';
import '../data/place_search_service.dart';
import '../domain/geo_point.dart';

/// Search service, wired to the user's "online search" preference.
final Provider<PlaceSearchService> placeSearchServiceProvider =
    Provider<PlaceSearchService>((Ref ref) {
  final bool enabled =
      ref.watch(settingsProvider).value?.enableOnlineSearch ?? true;
  return PlaceSearchService(enabled: enabled);
});

/// Whether a Google Maps API key was compiled into this build. Used to show a
/// clear message instead of a blank grey map.
final FutureProvider<bool> mapsConfiguredProvider = FutureProvider<bool>(
  (Ref ref) async => (await GeoAlarmNative.appIdentity()).hasMapsApiKey,
);

/// A *fresh* fix every call.
///
/// This used to be a (non-auto-dispose) FutureProvider, which cached the very
/// first position for the whole app session: "Go to my location" kept jumping
/// to wherever the app had been opened.
Future<GeoPoint?> currentGeoPoint(LocationService location) async {
  final Result<Position> result = await location.currentPosition();
  return result.fold(
    onOk: (Position p) =>
        GeoPoint(latitude: p.latitude, longitude: p.longitude),
    onFailure: (_) => null,
  );
}
