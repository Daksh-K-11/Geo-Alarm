import 'package:geo_alarm_native/geo_alarm_native.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/utils/app_logger.dart';
import 'location_service.dart';

/// A snapshot of everything the app needs in order to work reliably.
class PermissionStatusSnapshot {
  const PermissionStatusSnapshot({
    required this.locationWhenInUse,
    required this.locationAlways,
    required this.notifications,
    required this.ignoringBatteryOptimizations,
    required this.locationServiceEnabled,
    required this.fullScreenIntent,
  });

  final bool locationWhenInUse;
  final bool locationAlways;
  final bool notifications;
  final bool ignoringBatteryOptimizations;
  final bool locationServiceEnabled;

  /// Android 14+: without this a locked-screen alarm cannot launch the full
  /// screen UI and degrades to a heads-up notification.
  final bool fullScreenIntent;

  /// The bare minimum required to arm an alarm.
  bool get canMonitor => locationWhenInUse && locationServiceEnabled;

  /// Everything green: monitoring survives backgrounding, Doze and the lock
  /// screen.
  bool get isFullyGranted =>
      canMonitor &&
      locationAlways &&
      notifications &&
      ignoringBatteryOptimizations &&
      fullScreenIntent;
}

/// Centralises every runtime permission request.
///
/// Android requires foreground location to be granted *before* background
/// location can even be requested, so the order in [requestAll] matters.
class PermissionService {
  const PermissionService();

  static const AppLogger _log = AppLogger('PermissionService');

  Future<PermissionStatusSnapshot> check() async {
    return PermissionStatusSnapshot(
      locationWhenInUse: await _isGranted(Permission.locationWhenInUse),
      locationAlways: await _isGranted(Permission.locationAlways),
      notifications: await _isGranted(Permission.notification),
      ignoringBatteryOptimizations:
          await GeoAlarmNative.isIgnoringBatteryOptimizations(),
      fullScreenIntent: await GeoAlarmNative.canUseFullScreenIntent(),
      locationServiceEnabled: await const LocationService().isServiceEnabled(),
    );
  }

  /// First-run essentials: notifications (to show the alarm) and location
  /// while in use. "Allow all the time" is a separate, explained step in
  /// Settings: on Android 11+ it can only be granted on a system screen.
  Future<void> requestEssentials() async {
    await _safe(() => Permission.notification.request(), fallback: null);
    await _safe(
      () => Permission.locationWhenInUse.request(),
      fallback: PermissionStatus.denied,
    );
  }

  /// Fixes a specific permission: requests runtime dialog first, and if not granted,
  /// opens the system App Settings so the user can toggle it on manually.
  Future<void> fixPermission(Permission permission) async {
    final PermissionStatus status = await _safe(
      () => permission.request(),
      fallback: PermissionStatus.denied,
    );
    if (!status.isGranted) {
      await openSystemSettings();
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() =>
      GeoAlarmNative.requestIgnoreBatteryOptimizations();

  Future<void> requestFullScreenIntentPermission() =>
      GeoAlarmNative.requestFullScreenIntentPermission();

  /// Opens the OEM autostart / protected-app screen (Xiaomi, Oppo, Vivo...).
  Future<void> openOemAutoStartSettings() =>
      GeoAlarmNative.openOemAutoStartSettings();

  Future<void> openSystemSettings() async {
    await _safe(() => openAppSettings(), fallback: false);
  }

  /// Turns device location on from inside the app: Google Play services'
  /// "turn on device location" dialog, the one Google Maps and ride-hailing
  /// apps show. Falls back to the system Location settings screen only when
  /// that dialog cannot be shown here (no Play services, airplane mode...).
  /// A "No thanks" in the dialog is respected, not overridden by Settings.
  /// Returns whether location is on afterwards.
  Future<bool> enableLocationService() async {
    final LocationServiceRequest answer = await _safe(
      GeoAlarmNative.requestLocationService,
      fallback: LocationServiceRequest.unavailable,
    );
    switch (answer) {
      case LocationServiceRequest.enabled:
        return true;
      case LocationServiceRequest.declined:
        return false;
      case LocationServiceRequest.unavailable:
        await openLocationSettings();
        return const LocationService().isServiceEnabled();
    }
  }

  Future<void> openLocationSettings() async {
    await _safe(() => Geolocator.openLocationSettings(), fallback: false);
  }

  Future<bool> _isGranted(Permission permission) async {
    final PermissionStatus status = await _safe(
      () => permission.status,
      fallback: PermissionStatus.denied,
    );
    return status.isGranted;
  }

  /// Permission plugins can throw on odd OEM ROMs; never let that crash the UI.
  Future<T> _safe<T>(Future<T> Function() body, {required T fallback}) async {
    try {
      return await body();
    } catch (error, stack) {
      _log.e('permission call failed', error, stack);
      return fallback;
    }
  }
}
