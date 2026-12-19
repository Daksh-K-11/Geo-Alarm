import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geo_alarm_native/geo_alarm_native.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/app_logger.dart';
import '../core/utils/app_paths.dart';
import '../database/app_database.dart';
import '../features/alarms/data/drift_alarm_repository.dart';
import '../core/utils/distance_utils.dart';
import '../features/alarms/domain/alarm.dart';
import '../features/alarms/domain/alarm_enums.dart';

/// Action ids used by the notification buttons.
class NotificationActions {
  const NotificationActions._();
  static const String dismiss = 'action_dismiss';
  static const String snooze = 'action_snooze';
  static const String snoozeLocationWarning = 'action_snooze_location_warning';
  static const String checkLocation = 'action_check_location';
}

/// Payload of notifications that are not about a specific alarm.
const String homePayload = 'home';

const AppLogger _bgLog = AppLogger('NotificationBackgroundResponse');

/// Entry point for taps on notification *action buttons* delivered while the
/// app's UI isolate is not running (`showsUserInterface: false` actions), and
/// the fallback used by the UI isolate for the same actions.
@pragma('vm:entry-point')
Future<void> onNotificationBackgroundResponse(
  NotificationResponse response,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  if (response.actionId == NotificationActions.snoozeLocationWarning) {
    try {
      final File marker =
          await AppPaths.cacheFile(AppPaths.snoozeLocationWarningMarker);
      await marker.parent.create(recursive: true);
      final DateTime snoozeUntil = DateTime.now().add(const Duration(hours: 2));
      await marker.writeAsString(snoozeUntil.toIso8601String());
    } catch (e) {
      _bgLog.e('Failed to write snooze location warning marker', e);
    }
    try {
      await FlutterLocalNotificationsPlugin()
          .cancel(NotificationIds.locationWarning);
    } catch (_) {}
    return;
  }

  if (response.actionId == NotificationActions.checkLocation) {
    try {
      final File marker =
          await AppPaths.cacheFile(AppPaths.checkLocationMarker);
      await marker.parent.create(recursive: true);
      await marker.writeAsString(DateTime.now().toIso8601String());
    } catch (e) {
      _bgLog.e('Failed to write check location marker', e);
    }
    return;
  }

  // Only the alarm's Stop and Snooze buttons get this far.
  final bool snooze = response.actionId == NotificationActions.snooze;
  if (!snooze && response.actionId != NotificationActions.dismiss) return;

  // Stop vibration, restore the volume and drop the wake lock immediately.
  // These are process-wide in the native plugin, so this works even though
  // the alarm was started by the service's engine. The sound itself belongs
  // to the service, which silences it within a second (it re-reads the
  // alarm every second while ringing).
  await GeoAlarmNative.stopVibration();
  await GeoAlarmNative.restoreAlarmVolume();
  await GeoAlarmNative.releaseWakeLock();

  final String? alarmId = response.payload;
  if (alarmId == null || alarmId.isEmpty || alarmId == homePayload) return;

  try {
    FlutterBackgroundService().invoke(
      snooze ? ServiceEvents.snooze : ServiceEvents.dismiss,
      <String, dynamic>{'id': alarmId},
    );
  } catch (_) {}

  // Marker file: the service notices it on its next (1 s while ringing)
  // housekeeping tick even if the IPC above is missed.
  try {
    final File marker = await AppPaths.cacheFile(
      snooze ? AppPaths.snoozeMarker : AppPaths.dismissMarker,
    );
    await marker.parent.create(recursive: true);
    await marker.writeAsString(alarmId);
  } catch (e) {
    _bgLog.e('Failed to write marker file', e);
  }

  // Persist the outcome so the alarm cannot re-ring even if both the IPC and
  // the marker were missed. Only while still ringing: if the service got
  // there first, its record stands.
  try {
    final AppDatabase db = AppDatabase();
    try {
      final DriftAlarmRepository repo = DriftAlarmRepository(db);
      final Alarm? alarm = await repo.getById(alarmId);
      if (alarm != null && alarm.state == AlarmState.ringing) {
        await repo.save(
          snooze && alarm.canSnooze
              ? alarm.afterSnooze()
              : alarm.afterDismiss(DateTime.now()),
        );
      }
    } finally {
      await db.close();
    }
  } catch (error, stack) {
    _bgLog.e('DB ${snooze ? 'snooze' : 'dismiss'} failed', error, stack);
  }
}

/// Creates channels and renders the monitoring card, the full-screen alarm and
/// the auxiliary notifications.
///
/// This class is instantiated **in both isolates**: the UI isolate uses it to
/// react to taps, the background isolate uses it to post the alarm.
class NotificationService {
  NotificationService();

  static const AppLogger _log = AppLogger('NotificationService');

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialised = false;

  /// [onSelect] receives the alarm id when the user taps the notification body.
  Future<void> init({
    void Function(String alarmId)? onSelect,
    void Function()? onSelectHome,
    bool requestPermission = true,
  }) async {
    if (_initialised) return;

    const AndroidInitializationSettings android =
        AndroidInitializationSettings('@drawable/ic_stat_geoalarm');

    await _plugin.initialize(
      const InitializationSettings(android: android),
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.actionId == NotificationActions.snoozeLocationWarning ||
            response.actionId == NotificationActions.checkLocation) {
          onNotificationBackgroundResponse(response);
          return;
        }

        final String? payload = response.payload;

        // Stop / Snooze never open the app (showsUserInterface: false), so
        // Android normally routes them to the background handler. Should one
        // arrive here instead, handle it the same way: no navigation.
        if (response.actionId == NotificationActions.dismiss ||
            response.actionId == NotificationActions.snooze) {
          onNotificationBackgroundResponse(response);
          return;
        }

        if (payload == null || payload.isEmpty || payload == homePayload) {
          onSelectHome?.call();
          return;
        }

        onSelect?.call(payload);
      },
      onDidReceiveBackgroundNotificationResponse:
          onNotificationBackgroundResponse,
    );

    final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (requestPermission) {
      await androidPlugin?.requestNotificationsPermission();
    }

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        NotificationChannels.monitoring,
        NotificationChannels.monitoringName,
        description: NotificationChannels.monitoringDescription,
        importance: Importance.low,
        showBadge: false,
      ),
    );

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        NotificationChannels.alarm,
        NotificationChannels.alarmName,
        description: NotificationChannels.alarmDescription,
        importance: Importance.max,
        playSound: false, // AudioService owns the sound (looping, alarm stream)
        enableVibration: false, // VibrationService owns the vibration
        enableLights: true,
        ledColor: Color(0xFF4C6FFF),
      ),
    );

    _initialised = true;
  }

  /// The notification interaction that cold-started the app, if any.
  ///
  /// Callers must look at [NotificationResponse.actionId]: a cold start caused
  /// by the *Dismiss* button must dismiss the alarm, not open the ringing
  /// screen (previously it did the latter, so the user had to stop it twice).
  Future<NotificationResponse?> launchResponse() async {
    try {
      final NotificationAppLaunchDetails? details =
          await _plugin.getNotificationAppLaunchDetails();
      if (details?.didNotificationLaunchApp ?? false) {
        return details!.notificationResponse;
      }
    } catch (error, stack) {
      _log.e('launchResponse failed', error, stack);
    }
    return null;
  }

  /// The persistent, low-importance card shown while monitoring is active.
  Future<void> showMonitoring({
    required String title,
    required String body,
  }) async {
    try {
      await _plugin.show(
        NotificationIds.monitoring,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationChannels.monitoring,
            NotificationChannels.monitoringName,
            channelDescription: NotificationChannels.monitoringDescription,
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            autoCancel: false,
            showWhen: false,
            onlyAlertOnce: true,
            silent: true,
            category: AndroidNotificationCategory.service,
          ),
        ),
        payload: homePayload,
      );
    } catch (error, stack) {
      _log.e('showMonitoring failed', error, stack);
    }
  }

  /// The ringing alarm.
  ///
  /// `fullScreenIntent: true` + a max-importance channel makes Android launch
  /// the activity directly when the device is locked or the screen is off, and
  /// fall back to a heads-up notification when the user is actively using the
  /// phone. That is exactly the AOSP Clock behaviour.
  ///
  /// Stop and Snooze act right from the notification without opening the
  /// app; tapping the notification itself opens the ringing screen.
  Future<void> showAlarm(Alarm alarm, double currentDistanceMetres) async {
    final double? snoozeAt = alarm.pendingSnoozeTarget;
    try {
      await _plugin.show(
        NotificationIds.alarm,
        alarm.title,
        "You're here",
        NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationChannels.alarm,
            NotificationChannels.alarmName,
            channelDescription: NotificationChannels.alarmDescription,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            fullScreenIntent: true,
            ongoing: true,
            autoCancel: false,
            playSound: false,
            enableVibration: false,
            visibility: NotificationVisibility.public,
            actions: <AndroidNotificationAction>[
              if (snoozeAt != null)
                AndroidNotificationAction(
                  NotificationActions.snooze,
                  'Snooze · ${DistanceUtils.format(snoozeAt)}',
                  cancelNotification: true,
                ),
              const AndroidNotificationAction(
                NotificationActions.dismiss,
                'Stop',
                cancelNotification: true,
              ),
            ],
          ),
        ),
        payload: alarm.id,
      );
    } catch (error, stack) {
      _log.e('showAlarm failed', error, stack);
    }
  }

  /// The alarm rang for its whole ring limit without being stopped.
  Future<void> showMissedAlarm(Alarm alarm, Duration rangFor) async {
    final String name =
        alarm.title.trim().isEmpty ? 'Your alarm' : alarm.title.trim();
    final int minutes = rangFor.inMinutes;
    try {
      await _plugin.show(
        NotificationIds.missedAlarm,
        'Missed: $name',
        'Rang for $minutes min',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationChannels.monitoring,
            NotificationChannels.monitoringName,
            channelDescription: NotificationChannels.monitoringDescription,
            importance: Importance.high,
            priority: Priority.high,
            autoCancel: true,
            category: AndroidNotificationCategory.alarm,
          ),
        ),
        payload: homePayload,
      );
    } catch (error, stack) {
      _log.e('showMissedAlarm failed', error, stack);
    }
  }

  Future<void> cancelAlarm() => _cancel(NotificationIds.alarm);
  Future<void> cancelMonitoring() => _cancel(NotificationIds.monitoring);
  Future<void> cancelLocationWarning() =>
      _cancel(NotificationIds.locationWarning);

  /// Persistent warning that location is off while an upcoming alarm exists.
  Future<void> showLocationWarning() async {
    try {
      await _plugin.show(
        NotificationIds.locationWarning,
        'Location is off',
        'Turn it on so your alarms can ring',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationChannels.monitoring,
            NotificationChannels.monitoringName,
            channelDescription: NotificationChannels.monitoringDescription,
            importance: Importance.high,
            priority: Priority.high,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            actions: <AndroidNotificationAction>[
              AndroidNotificationAction(
                NotificationActions.snoozeLocationWarning,
                'Remind me in 2 h',
                showsUserInterface: false,
                cancelNotification: true,
              ),
            ],
          ),
        ),
        payload: homePayload,
      );
    } catch (error, stack) {
      _log.e('showLocationWarning failed', error, stack);
    }
  }

  Future<void> _cancel(int id) async {
    try {
      await _plugin.cancel(id);
    } catch (error, stack) {
      _log.e('cancel($id) failed', error, stack);
    }
  }
}
