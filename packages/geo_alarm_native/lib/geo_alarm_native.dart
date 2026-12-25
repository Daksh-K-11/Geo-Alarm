import 'package:flutter/services.dart';

/// Identity of the running app, as Google's API-key restrictions see it.
class AppIdentity {
  const AppIdentity({
    this.packageName,
    this.sha1,
    this.mapsApiKey,
    this.versionName,
    this.versionCode,
  });

  final String? packageName;
  final String? sha1;
  final String? mapsApiKey;
  final String? versionName;
  final String? versionCode;

  /// True when a real key was injected at build time (not empty and not the
  /// placeholder from local.properties.example).
  bool get hasMapsApiKey {
    final String key = mapsApiKey?.trim() ?? '';
    return key.isNotEmpty && !key.startsWith('YOUR_');
  }
}

/// Answer of [GeoAlarmNative.requestLocationService].
enum LocationServiceRequest {
  /// Location is on (it was already, or the user switched it on).
  enabled,

  /// The user said no in the dialog. Respect it; do not open Settings.
  declined,

  /// The dialog cannot be shown here (no Google Play services, no Activity,
  /// airplane mode...). Fall back to the system Location settings screen.
  unavailable,
}

/// Dart API for the app's native Android glue.
///
/// **Why this is a plugin and not a `MethodChannel` in `MainActivity`.**
/// The foreground monitoring service runs in its own `FlutterEngine`, which is
/// a completely separate engine from the one the Activity creates. A channel
/// registered in `MainActivity.configureFlutterEngine` therefore does not exist
/// in the background isolate, and every call from the monitor would throw
/// `MissingPluginException` — silently killing the wake lock, the screen wake
/// and the alarm-volume boost, which is exactly the class of bug that only
/// shows up on a real device.
///
/// Because this is a proper `FlutterPlugin` declared in `pubspec.yaml`, it is
/// picked up by `GeneratedPluginRegistrant` and registered in **both** engines.
class GeoAlarmNative {
  const GeoAlarmNative._();

  static const MethodChannel _channel =
      MethodChannel('com.geoalarm.app/native');

  /// Keeps the CPU alive (and optionally lights the screen) while an alarm
  /// rings. Safe to call from the background isolate.
  /// [timeout] bounds how long it can be held (clamped natively to 1-35
  /// min); it should outlast the ring limit.
  static Future<void> acquireWakeLock({
    bool wakeScreen = true,
    Duration? timeout,
  }) =>
      _invoke('acquireWakeLock', <String, dynamic>{
        'wakeScreen': wakeScreen,
        if (timeout != null) 'timeoutMs': timeout.inMilliseconds,
      });

  /// Sends the app to the back, revealing whatever was there before (another
  /// app, the home screen or the lock screen). UI engine only.
  static Future<bool> moveTaskToBack() async =>
      await _invokeResult<bool>('moveTaskToBack') ?? false;

  /// Shows Google Play services' in-app "turn on device location" dialog.
  static Future<LocationServiceRequest> requestLocationService() async {
    final String? answer =
        await _invokeResult<String>('requestLocationService');
    return switch (answer) {
      'enabled' => LocationServiceRequest.enabled,
      'declined' => LocationServiceRequest.declined,
      _ => LocationServiceRequest.unavailable,
    };
  }

  static Future<void> releaseWakeLock() => _invoke('releaseWakeLock');

  /// Raises `STREAM_ALARM` to maximum, remembering the previous value.
  static Future<void> maximiseAlarmVolume() => _invoke('maximiseAlarmVolume');

  /// Puts back every volume the alarm changed (alarm stream, and the media
  /// stream raised for earphone ringing).
  static Future<void> restoreAlarmVolume() => _invoke('restoreAlarmVolume');

  /// Earphones, a headset or a hearing aid are connected for output.
  static Future<bool> isHeadsetConnected() async =>
      await _invokeResult<bool>('isHeadsetConnected') ?? false;

  /// Lifts the media volume to at least [minFraction] of maximum if it is
  /// lower (restored by [restoreAlarmVolume]).
  static Future<void> ensureMediaVolume({double minFraction = 0.4}) => _invoke(
        'ensureMediaVolume',
        <String, dynamic>{'minFraction': minFraction},
      );

  /// Directs hardware volume buttons to the media stream (earphone ringing).
  static Future<void> setVolumeControlStreamToMedia() =>
      _invoke('setVolumeControlStreamToMedia');

  /// Directs hardware volume buttons to adjust STREAM_ALARM.
  static Future<void> setVolumeControlStreamToAlarm() =>
      _invoke('setVolumeControlStreamToAlarm');

  static Future<void> resetVolumeControlStream() =>
      _invoke('resetVolumeControlStream');

  /// Lets the Activity show over the lock screen (and keeps the display on)
  /// only while an alarm is ringing. Must be turned off again afterwards,
  /// otherwise the app's saved locations are visible on a locked phone.
  static Future<void> setShowOverLockScreen({required bool enabled}) =>
      _invoke('setShowOverLockScreen', <String, dynamic>{'enabled': enabled});

  /// Brightness of this app's window only: 0..1, or null for the user's own.
  static Future<void> setBrightness(double? level) =>
      _invoke('setBrightness', <String, dynamic>{'level': level ?? -1.0});

  static Future<void> keepScreenOn({required bool enabled}) =>
      _invoke('keepScreenOn', <String, dynamic>{'enabled': enabled});

  /// Package name, SHA-1 of the current signing certificate (uppercase hex,
  /// no colons) and the Maps API key from the manifest. Used to call Google
  /// REST APIs with an Android-restricted key.
  static Future<AppIdentity> appIdentity() async {
    try {
      final Map<Object?, Object?>? raw =
          await _channel.invokeMapMethod<Object?, Object?>('appIdentity');
      return AppIdentity(
        packageName: raw?['packageName'] as String?,
        sha1: raw?['sha1'] as String?,
        mapsApiKey: raw?['mapsApiKey'] as String?,
        versionName: raw?['versionName'] as String?,
        versionCode: raw?['versionCode'] as String?,
      );
    } catch (_) {
      return const AppIdentity();
    }
  }

  /// The device's own default alarm tone as a `content://` URI.
  ///
  /// This is what makes the app work with **no bundled audio files at all**:
  /// ExoPlayer (via `just_audio`) can play a content URI directly, so the
  /// "Default" ringtone is the same one the stock Clock app uses.
  static Future<String?> defaultAlarmUri() =>
      _invokeResult<String>('defaultAlarmUri');

  static Future<bool> isIgnoringBatteryOptimizations() async =>
      await _invokeResult<bool>('isIgnoringBatteryOptimizations') ?? false;

  static Future<void> requestIgnoreBatteryOptimizations() =>
      _invoke('requestIgnoreBatteryOptimizations');

  /// Android 14+ gates full-screen intents behind a user-granted permission for
  /// apps that are not phone/clock apps. Without it, a locked-screen alarm
  /// degrades to a heads-up notification instead of launching the alarm UI.
  static Future<bool> canUseFullScreenIntent() async =>
      await _invokeResult<bool>('canUseFullScreenIntent') ?? true;

  static Future<void> requestFullScreenIntentPermission() =>
      _invoke('requestFullScreenIntentPermission');

  static Future<void> openOemAutoStartSettings() =>
      _invoke('openOemAutoStartSettings');

  /// Starts repeating native vibration with [pattern] (milliseconds).
  /// Returns true if native vibration was successfully triggered.
  static Future<bool> startVibration(List<int> pattern) async {
    try {
      await _channel.invokeMethod<void>('startVibration', <String, dynamic>{
        'pattern': pattern,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stopVibration() => _invoke('stopVibration');

  /// Every call is guarded: native glue must never crash the alarm path.
  static Future<void> _invoke(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {
      // Deliberately swallowed: the alarm still rings without the wake lock.
    }
  }

  static Future<T?> _invokeResult<T>(String method) async {
    try {
      return await _channel.invokeMethod<T>(method);
    } catch (_) {
      return null;
    }
  }
}
