import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/utils/result.dart';
import 'package:geo_alarm/features/location/data/place_search_service.dart';
import 'package:geo_alarm/features/location/domain/geo_point.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const AppIdentity _identity = AppIdentity(
  packageName: 'com.vigilalarm.app',
  sha1: 'F2916767',
  mapsApiKey: 'AIzaTestKey',
);

void main() {
  group('parseCoordinates (offline)', () {
    test('accepts "lat, lon" and "lat lon"', () {
      expect(
        PlaceSearchService.parseCoordinates('12.9716, 77.5946'),
        const GeoPoint(latitude: 12.9716, longitude: 77.5946),
      );
      expect(
        PlaceSearchService.parseCoordinates('-33.86 151.2'),
        const GeoPoint(latitude: -33.86, longitude: 151.2),
      );
    });

    test('rejects out-of-range and free text', () {
      expect(PlaceSearchService.parseCoordinates('91, 10'), isNull);
      expect(PlaceSearchService.parseCoordinates('10, 181'), isNull);
      expect(PlaceSearchService.parseCoordinates('MG Road'), isNull);
    });
  });

  group('Places (New) request', () {
    test('body has textQuery, pageSize and an optional 50 km bias', () {
      expect(
        PlaceSearchService.buildRequestBody('cafe'),
        <String, Object>{'textQuery': 'cafe', 'pageSize': 8},
      );
      final Map<String, Object> biased = PlaceSearchService.buildRequestBody(
        'cafe',
        near: const GeoPoint(latitude: 1, longitude: 2),
      );
      expect(
        jsonEncode(biased['locationBias']),
        '{"circle":{"center":{"latitude":1.0,"longitude":2.0},"radius":50000.0}}',
      );
    });

    test('sends key, field mask and Android identity headers', () async {
      late http.Request captured;
      final PlaceSearchService service = PlaceSearchService(
        identity: () async => _identity,
        client: MockClient((http.Request request) async {
          captured = request;
          return http.Response('{"places":[]}', 200);
        }),
      );

      final Result<List<GeoPoint>> result = await service.search('cafe');

      expect(result.isOk, isTrue);
      expect(captured.method, 'POST');
      expect(
        captured.url.toString(),
        'https://places.googleapis.com/v1/places:searchText',
      );
      expect(captured.headers['X-Goog-Api-Key'], 'AIzaTestKey');
      expect(
        captured.headers['X-Goog-FieldMask'],
        PlaceSearchService.fieldMask,
      );
      expect(captured.headers['X-Android-Package'], 'com.vigilalarm.app');
      expect(captured.headers['X-Android-Cert'], 'F2916767');
    });

    test('coordinates never hit the network', () async {
      final PlaceSearchService service = PlaceSearchService(
        identity: () async => _identity,
        client: MockClient((_) async => fail('network must not be used')),
      );
      final Result<List<GeoPoint>> result = await service.search('12.9, 77.5');
      expect(result.valueOrNull?.single.latitude, 12.9);
    });

    test('missing key fails cleanly without a request', () async {
      final PlaceSearchService service = PlaceSearchService(
        identity: () async => const AppIdentity(mapsApiKey: ''),
        client: MockClient((_) async => fail('network must not be used')),
      );
      expect((await service.search('cafe')).isOk, isFalse);
    });

    test('disabled online search fails cleanly without a request', () async {
      final PlaceSearchService service = PlaceSearchService(
        enabled: false,
        identity: () async => _identity,
        client: MockClient((_) async => fail('network must not be used')),
      );
      expect((await service.search('cafe')).isOk, isFalse);
    });

    test('403 (key restriction) becomes a readable failure', () async {
      final PlaceSearchService service = PlaceSearchService(
        identity: () async => _identity,
        client: MockClient((_) async => http.Response('denied', 403)),
      );
      final Result<List<GeoPoint>> result = await service.search('cafe');
      expect(result.isOk, isFalse);
    });
  });

  group('Places (New) response parsing', () {
    test('maps name + address + location, skips malformed entries', () {
      const String body = '''
{"places":[
  {"displayName":{"text":"Cubbon Park","languageCode":"en"},
   "formattedAddress":"Kasturba Road, Bengaluru",
   "location":{"latitude":12.9763,"longitude":77.5929}},
  {"displayName":{"text":"No location"}},
  {"formattedAddress":"Only address",
   "location":{"latitude":1.5,"longitude":2.5}},
  {"displayName":{"text":"Bad"},"location":{"latitude":95,"longitude":0}}
]}''';
      final List<GeoPoint> places = PlaceSearchService.parseResponse(body);
      expect(places, hasLength(2));
      expect(places[0].address, 'Cubbon Park, Kasturba Road, Bengaluru');
      expect(places[0].latitude, 12.9763);
      expect(places[1].address, 'Only address');
    });

    test('empty / unexpected payloads give an empty list', () {
      expect(PlaceSearchService.parseResponse('{}'), isEmpty);
      expect(PlaceSearchService.parseResponse('[]'), isEmpty);
    });
  });
}
