import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/services/audio_service.dart';

/// Earphones-only ringing: where an alarm rings, given what is connected.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel native = MethodChannel('com.geoalarm.app/native');
  bool connected = false;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(native, (MethodCall call) async {
      if (call.method == 'isHeadsetConnected') return connected;
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(native, null);
  });

  Alarm alarm({required bool earphones}) => Alarm(
        id: 'a',
        title: 'Office',
        latitude: 0,
        longitude: 0,
        ringInEarphones: earphones,
        createdAt: DateTime(2026),
      );

  test('off by default: always out loud', () async {
    connected = true;
    expect(
      Alarm(
        id: 'x',
        title: '',
        latitude: 0,
        longitude: 0,
        createdAt: DateTime(2026),
      ).ringInEarphones,
      isFalse,
    );
    expect(
      await AudioService.routeFor(alarm(earphones: false)),
      AudioRoute.loud,
    );
  });

  test('earphones only, with earphones connected: earphones', () async {
    connected = true;
    expect(
      await AudioService.routeFor(alarm(earphones: true)),
      AudioRoute.earphones,
    );
  });

  test('earphones only, nothing connected: out loud', () async {
    connected = false;
    expect(
      await AudioService.routeFor(alarm(earphones: true)),
      AudioRoute.loud,
    );
  });

  test('if the check itself fails, it rings out loud', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(native, (MethodCall call) async {
      throw PlatformException(code: 'boom');
    });
    expect(
      await AudioService.routeFor(alarm(earphones: true)),
      AudioRoute.loud,
    );
  });
}
