import 'dart:convert';

import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/result.dart';
import '../domain/geo_point.dart';

/// Place lookup.
///
/// **Offline first.** Anything that looks like a coordinate pair is parsed
/// locally and returned immediately, with no network at all. Free-text queries
/// go to Google Places API (New) Text Search, using the same key as the map.
///
/// **Key security.** The key is read at runtime from the app manifest (it is
/// injected from git-ignored local.properties at build time) and sent together
/// with `X-Android-Package` / `X-Android-Cert`, so a key restricted to this
/// Android app (package + signing SHA-1) is accepted for these REST calls and
/// is useless to anyone who extracts it from the APK.
class PlaceSearchService {
  PlaceSearchService({
    this.enabled = true,
    http.Client? client,
    Future<AppIdentity> Function()? identity,
  })  : _client = client,
        _identity = identity ?? GeoAlarmNative.appIdentity;

  final bool enabled;
  final http.Client? _client;
  final Future<AppIdentity> Function() _identity;

  static const AppLogger _log = AppLogger('PlaceSearchService');

  /// Only what the picker needs. Keeping the field mask small also keeps the
  /// request in the cheapest Text Search billing tier that includes location.
  static const String fieldMask =
      'places.displayName,places.formattedAddress,places.location';

  /// Place Details for a picked suggestion: Essentials fields only (the name
  /// comes from the suggestion), the cheapest Details tier.
  static const String detailsFieldMask = 'location,formattedAddress';

  /// Search-as-you-type suggestions (Places Autocomplete, New).
  ///
  /// Pass the same [sessionToken] for every keystroke of one search and to
  /// the [details] call that ends it: Google then bills the whole session as
  /// one Place Details request instead of one charge per keystroke.
  /// Coordinates are answered locally. Errors come back as an empty list:
  /// suggestions are a convenience, and Search still reports problems.
  Future<List<PlaceSuggestion>> suggest(
    String input, {
    required String sessionToken,
    GeoPoint? near,
  }) async {
    final String trimmed = input.trim();
    final GeoPoint? coordinate = parseCoordinates(trimmed);
    if (coordinate != null) {
      return <PlaceSuggestion>[
        PlaceSuggestion(
          placeId: '',
          primary: 'Go to ${coordinate.coordinateLabel}',
          secondary: 'Coordinates',
          point: coordinate,
        ),
      ];
    }
    if (!enabled || trimmed.isEmpty) return const <PlaceSuggestion>[];

    final AppIdentity identity = await _identity();
    if (!identity.hasMapsApiKey) return const <PlaceSuggestion>[];

    final http.Client client = _client ?? http.Client();
    try {
      final http.Response response = await client
          .post(
            Uri.https(
              AppConstants.placesHost,
              AppConstants.placesAutocompletePath,
            ),
            headers: _headers(identity),
            body: jsonEncode(
              buildAutocompleteBody(trimmed, sessionToken, near: near),
            ),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        _log.w('Autocomplete ${response.statusCode}: ${response.body}');
        return const <PlaceSuggestion>[];
      }
      return parseAutocomplete(response.body);
    } catch (error) {
      _log.w('suggest failed: $error');
      return const <PlaceSuggestion>[];
    } finally {
      if (_client == null) client.close();
    }
  }

  /// Coordinates and address of a picked [suggestion]; ends the session.
  Future<Result<GeoPoint>> details(
    PlaceSuggestion suggestion, {
    required String sessionToken,
  }) async {
    final GeoPoint? local = suggestion.point;
    if (local != null) return Result<GeoPoint>.ok(local);

    final AppIdentity identity = await _identity();
    if (!identity.hasMapsApiKey) {
      return Result<GeoPoint>.failure('Place search is not configured.');
    }
    final http.Client client = _client ?? http.Client();
    try {
      final http.Response response = await client
          .get(
            Uri.https(
              AppConstants.placesHost,
              AppConstants.placeDetailsPath(suggestion.placeId),
              <String, String>{'sessionToken': sessionToken},
            ),
            headers: _headers(identity, mask: detailsFieldMask),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        _log.e('Details ${response.statusCode}: ${response.body}');
        return Result<GeoPoint>.failure(
          'Could not load that place (${response.statusCode}).',
        );
      }
      final GeoPoint? point = parseDetails(response.body, suggestion);
      return point == null
          ? Result<GeoPoint>.failure('That place has no location.')
          : Result<GeoPoint>.ok(point);
    } catch (error, stack) {
      _log.e('details failed', error, stack);
      return Result<GeoPoint>.failure(
        'No connection. Tap the map to drop a pin instead.',
      );
    } finally {
      if (_client == null) client.close();
    }
  }

  Map<String, String> _headers(AppIdentity identity, {String? mask}) =>
      <String, String>{
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': identity.mapsApiKey!.trim(),
        if (mask != null) 'X-Goog-FieldMask': mask,
        if (identity.packageName != null)
          'X-Android-Package': identity.packageName!,
        if (identity.sha1 != null) 'X-Android-Cert': identity.sha1!,
      };

  /// Autocomplete (New) request body. Public for tests.
  static Map<String, Object> buildAutocompleteBody(
    String input,
    String sessionToken, {
    GeoPoint? near,
  }) =>
      <String, Object>{
        'input': input,
        'sessionToken': sessionToken,
        if (near != null)
          'locationBias': <String, Object>{
            'circle': <String, Object>{
              'center': <String, double>{
                'latitude': near.latitude,
                'longitude': near.longitude,
              },
              'radius': 50000.0,
            },
          },
      };

  /// Parses an Autocomplete (New) response, places only. Public for tests.
  static List<PlaceSuggestion> parseAutocomplete(String body) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const <PlaceSuggestion>[];
    final Object? suggestions = decoded['suggestions'];
    if (suggestions is! List) return const <PlaceSuggestion>[];
    final List<PlaceSuggestion> out = <PlaceSuggestion>[];
    for (final Object? s in suggestions) {
      if (s is! Map<String, dynamic>) continue;
      final Object? p = s['placePrediction'];
      if (p is! Map<String, dynamic>) continue;
      final String id = '${p['placeId'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      String text(Object? node) =>
          node is Map<String, dynamic> ? '${node['text'] ?? ''}'.trim() : '';
      final Object? structured = p['structuredFormat'];
      String primary = '';
      String secondary = '';
      if (structured is Map<String, dynamic>) {
        primary = text(structured['mainText']);
        secondary = text(structured['secondaryText']);
      }
      if (primary.isEmpty) primary = text(p['text']);
      if (primary.isEmpty) continue;
      out.add(
        PlaceSuggestion(placeId: id, primary: primary, secondary: secondary),
      );
    }
    return out;
  }

  /// Parses a Place Details (New) response. Public for tests.
  static GeoPoint? parseDetails(String body, PlaceSuggestion suggestion) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final Object? location = decoded['location'];
    if (location is! Map<String, dynamic>) return null;
    final double? lat = (location['latitude'] as num?)?.toDouble();
    final double? lon = (location['longitude'] as num?)?.toDouble();
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      return null;
    }
    final String formatted = '${decoded['formattedAddress'] ?? ''}'.trim();
    final String name = suggestion.primary;
    final String label = formatted.isEmpty
        ? name
        : formatted.startsWith(name)
            ? formatted
            : '$name, $formatted';
    return GeoPoint(latitude: lat, longitude: lon, address: label);
  }

  /// Searches for [query]. When [near] is given, results are biased toward it
  /// (50 km radius, the API maximum).
  Future<Result<List<GeoPoint>>> search(String query, {GeoPoint? near}) async {
    final String trimmed = query.trim();
    if (trimmed.isEmpty) return Result<List<GeoPoint>>.ok(const <GeoPoint>[]);

    final GeoPoint? coordinate = parseCoordinates(trimmed);
    if (coordinate != null) {
      return Result<List<GeoPoint>>.ok(<GeoPoint>[coordinate]);
    }

    if (!enabled) {
      return Result<List<GeoPoint>>.failure(
        'Online search is off. Enter coordinates like "12.9716, 77.5946", '
        'or tap the map to drop a pin.',
      );
    }

    final AppIdentity identity = await _identity();
    if (!identity.hasMapsApiKey) {
      return Result<List<GeoPoint>>.failure(
        'Place search is not configured (missing Google Maps API key). '
        'Tap the map to drop a pin instead.',
      );
    }

    final http.Client client = _client ?? http.Client();
    try {
      final http.Response response = await client
          .post(
            Uri.https(
              AppConstants.placesHost,
              AppConstants.placesTextSearchPath,
            ),
            headers: _headers(identity, mask: fieldMask),
            body: jsonEncode(buildRequestBody(trimmed, near: near)),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 403 || response.statusCode == 401) {
        // Logged in full for the developer; the user gets a short message.
        _log.e('Places request rejected (${response.statusCode}): '
            '${response.body}');
        return Result<List<GeoPoint>>.failure(
          'Place search was rejected by Google. Check that "Places API (New)" '
          'is enabled for the key and that the key allows this app.',
        );
      }
      if (response.statusCode != 200) {
        return Result<List<GeoPoint>>.failure(
          'Search unavailable (${response.statusCode}).',
        );
      }

      return Result<List<GeoPoint>>.ok(parseResponse(response.body));
    } catch (error, stack) {
      _log.e('search failed', error, stack);
      return Result<List<GeoPoint>>.failure(
        'No connection. Tap the map to drop a pin instead.',
      );
    } finally {
      if (_client == null) client.close();
    }
  }

  /// Request body for Text Search (New). Public for tests.
  static Map<String, Object> buildRequestBody(String query, {GeoPoint? near}) {
    return <String, Object>{
      'textQuery': query,
      'pageSize': 8,
      if (near != null)
        'locationBias': <String, Object>{
          'circle': <String, Object>{
            'center': <String, double>{
              'latitude': near.latitude,
              'longitude': near.longitude,
            },
            'radius': 50000.0,
          },
        },
    };
  }

  /// Parses a Text Search (New) response. Public for tests. Malformed entries
  /// are skipped rather than failing the whole search.
  static List<GeoPoint> parseResponse(String body) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const <GeoPoint>[];
    final Object? places = decoded['places'];
    if (places is! List) return const <GeoPoint>[];

    final List<GeoPoint> results = <GeoPoint>[];
    for (final Object? place in places) {
      if (place is! Map<String, dynamic>) continue;
      final Object? location = place['location'];
      if (location is! Map<String, dynamic>) continue;
      final double? lat = (location['latitude'] as num?)?.toDouble();
      final double? lon = (location['longitude'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      if (lat.abs() > 90 || lon.abs() > 180) continue;

      final Object? displayName = place['displayName'];
      final String name = displayName is Map<String, dynamic>
          ? '${displayName['text'] ?? ''}'.trim()
          : '';
      final String formatted = '${place['formattedAddress'] ?? ''}'.trim();

      final String label;
      if (name.isEmpty) {
        label = formatted;
      } else if (formatted.isEmpty || formatted.startsWith(name)) {
        label = formatted.isEmpty ? name : formatted;
      } else {
        label = '$name, $formatted';
      }

      results.add(GeoPoint(latitude: lat, longitude: lon, address: label));
    }
    return results;
  }

  /// Parses `12.9716, 77.5946` / `12.9716 77.5946` entirely offline.
  static GeoPoint? parseCoordinates(String input) {
    final RegExp pattern = RegExp(
      r'^\s*(-?\d{1,2}(?:\.\d+)?)\s*[, ]\s*(-?\d{1,3}(?:\.\d+)?)\s*$',
    );
    final RegExpMatch? match = pattern.firstMatch(input);
    if (match == null) return null;

    final double? lat = double.tryParse(match.group(1)!);
    final double? lon = double.tryParse(match.group(2)!);
    if (lat == null || lon == null) return null;
    if (lat.abs() > 90 || lon.abs() > 180) return null;

    return GeoPoint(latitude: lat, longitude: lon);
  }
}

/// One search-as-you-type suggestion.
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.placeId,
    required this.primary,
    this.secondary = '',
    this.point,
  });

  final String placeId;

  /// Place name ("Chennai Central").
  final String primary;

  /// Where it is ("Periyamet, Chennai, Tamil Nadu").
  final String secondary;

  /// Already known (typed coordinates): no lookup needed.
  final GeoPoint? point;
}
