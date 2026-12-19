import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geo_alarm/services/notification_service.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_paths.dart';
import '../../../providers/app_providers.dart';
import '../../../services/background_location_service.dart';
import '../domain/alarm.dart';
import '../domain/alarm_enums.dart';
import '../domain/alarm_repository.dart';

/// Reactive list of every alarm, newest first.
///
/// **Cross-isolate note.** Drift stream queries only fire for writes made
/// through the same database instance. The background monitor holds its own
/// connection, so when it marks an alarm as ringing/snoozed/dismissed, this
/// stream would never notice. It therefore also re-reads whenever the service
/// announces a state change. (Isar's `watch()` fired across isolates and hid
/// this difference; Drift makes it explicit, which is the safer default.)
final StreamProvider<List<Alarm>> alarmListProvider =
    StreamProvider<List<Alarm>>((Ref ref) async* {
  final AlarmRepository repo = ref.watch(alarmRepositoryProvider);
  final BackgroundLocationService background =
      ref.watch(backgroundServiceProvider);

  // Emit initial state from DB
  yield await repo.getAll();

  final StreamController<void> updateController = StreamController<void>();
  final StreamSubscription<List<Alarm>> dbSub =
      repo.watchAll().listen((_) => updateController.add(null));
  final StreamSubscription<Map<String, dynamic>?> triggeredSub = background
      .on(ServiceEvents.alarmTriggered)
      .listen((_) => updateController.add(null));
  final StreamSubscription<Map<String, dynamic>?> stoppedSub = background
      .on(ServiceEvents.alarmStopped)
      .listen((_) => updateController.add(null));

  ref.onDispose(() {
    dbSub.cancel();
    triggeredSub.cancel();
    stoppedSub.cancel();
    updateController.close();
  });

  await for (final _ in updateController.stream) {
    yield await repo.getAll();
  }
});

/// A single alarm by id (used by the edit and ringing screens).
///
/// Derived from [alarmListProvider] rather than the repository directly, so it
/// inherits the cross-isolate refresh described above — otherwise the ringing
/// screen would never see the state the background isolate wrote.
final ProviderFamily<AsyncValue<Alarm?>, String> alarmByIdProvider =
    Provider.family<AsyncValue<Alarm?>, String>(
  (Ref ref, String id) => ref.watch(alarmListProvider).whenData(
        (List<Alarm> all) => all.where((Alarm a) => a.id == id).firstOrNull,
      ),
);

/// True when the foreground service *should* be running.
final Provider<bool> shouldMonitorProvider = Provider<bool>((Ref ref) {
  final List<Alarm> alarms =
      ref.watch(alarmListProvider).value ?? const <Alarm>[];
  return alarms.any((Alarm a) => a.needsMonitoring);
});

final Provider<AlarmController> alarmControllerProvider =
    Provider<AlarmController>(
  (Ref ref) => AlarmController(
    repository: ref.watch(alarmRepositoryProvider),
    background: ref.watch(backgroundServiceProvider),
    notifications: ref.watch(notificationServiceProvider),
  ),
);

/// The single write path for alarms.
///
/// Every mutation ends with [_syncServiceLifecycle], which is what enforces the
/// rule "the foreground service runs if and only if at least one alarm is
/// enabled". Because *all* writes funnel through here, that rule cannot be
/// bypassed by a screen forgetting to call it.
class AlarmController {
  AlarmController({
    required AlarmRepository repository,
    required BackgroundLocationService background,
    required NotificationService notifications,
  })  : _repository = repository,
        _background = background,
        _notifications = notifications;

  final AlarmRepository _repository;
  final BackgroundLocationService _background;
  final NotificationService _notifications;

  static const AppLogger _log = AppLogger('AlarmController');
  static const Uuid _uuid = Uuid();

  /// A blank alarm centred on [latitude]/[longitude], ready for the editor.
  Alarm draft({
    required double latitude,
    required double longitude,
    String address = '',
  }) =>
      Alarm(
        id: _uuid.v4(),
        title: '',
        latitude: latitude,
        longitude: longitude,
        address: address,
        ringtoneSource: RingtoneSource.bundled,
        ringtonePath: BundledTones.all['Classic'],
        ringtoneName: 'Classic',
        createdAt: DateTime.now(),
        state: AlarmState.monitoring,
      );

  Future<void> save(Alarm alarm) async {
    await _repository.save(alarm);
    await _syncServiceLifecycle();
  }

  Future<void> delete(String id) async {
    await _repository.delete(id);
    await _syncServiceLifecycle();
  }

  /// Copies an alarm with a fresh id, a "(copy)" title and a clean history.
  Future<Alarm> duplicate(Alarm source) async {
    final Alarm copy = source.copyWith(
      id: _uuid.v4(),
      title: '${source.title} (copy)',
      createdAt: DateTime.now(),
      lastTriggeredAt: null,
      snoozeUntil: null,
      snoozeTargetMetres: null,
      state: source.isEnabled ? AlarmState.monitoring : AlarmState.idle,
    );
    await save(copy);
    return copy;
  }

  Future<void> setEnabled(Alarm alarm, {required bool enabled}) async {
    await save(
      alarm.copyWith(
        isEnabled: enabled,
        // Re-enabling an alarm clears any previous completed/triggered state.
        state: enabled ? AlarmState.monitoring : AlarmState.idle,
        snoozeUntil: null,
        snoozeTargetMetres: null,
        lastTriggeredAt: enabled ? null : alarm.lastTriggeredAt,
      ),
    );
  }

  /// Clears today's trigger history so a repeating alarm can ring again today.
  Future<void> resetForToday(Alarm alarm) async {
    await save(
      alarm.copyWith(
        lastTriggeredAt: null,
        state: AlarmState.monitoring,
        snoozeUntil: null,
        snoozeTargetMetres: null,
      ),
    );
  }

  /// Snoozes a repeating alarm for the remainder of today.
  Future<void> snoozeForToday(Alarm alarm) =>
      save(alarm.skippedForToday(DateTime.now()));

  /// Snoozes a currently ringing alarm for the remainder of today.
  Future<void> snoozeRingingForToday(String alarmId) async {
    final Alarm? alarm = await _repository.getById(alarmId);
    if (alarm != null) {
      await _repository.save(alarm.skippedForToday(DateTime.now()));
    }
    _background.dismiss(alarmId);
    await _syncServiceLifecycle();
  }

  /// Stops the alarm that is currently ringing and updates its database state.
  Future<void> dismissRinging(String alarmId) async {
    final Alarm? alarm = await _repository.getById(alarmId);
    if (alarm != null) {
      await _repository.save(alarm.afterDismiss(DateTime.now()));
    }
    _background.dismiss(alarmId);
    await _syncServiceLifecycle();
  }

  /// Snoozes the ringing alarm by distance: it goes quiet and rings again
  /// closer in (see [Alarm.afterSnooze]). A ring that cannot be snoozed is
  /// stopped instead.
  Future<void> snoozeRinging(String alarmId) async {
    final Alarm? alarm = await _repository.getById(alarmId);
    if (alarm != null && alarm.state == AlarmState.ringing) {
      await _repository.save(
        alarm.canSnooze
            ? alarm.afterSnooze()
            : alarm.afterDismiss(DateTime.now()),
      );
    }
    _background.snooze(alarmId);
    await _syncServiceLifecycle();
  }

  /// Settings > Erase all data: every waypoint, custom ringtone file and
  /// cached marker. Stops monitoring first so nothing can ring mid-erase.
  /// Settings are reset by the caller (they live in another repository).
  Future<void> eraseAll() async {
    await _background.stop();
    for (final Alarm a in await _repository.getAll()) {
      await _repository.delete(a.id);
    }
    await _notifications.cancelAlarm();
    await _notifications.cancelMonitoring();
    await _notifications.cancelLocationWarning();
    try {
      final Directory tones = await AppPaths.ringtonesDir();
      if (await tones.exists()) await tones.delete(recursive: true);
    } catch (error, stack) {
      _log.e('erase ringtones failed', error, stack);
    }
    // Only the app's own marker files; the rest of the cache belongs to
    // libraries (audio, file picker) that manage it themselves.
    try {
      final Directory cache = await AppPaths.cacheDir();
      if (await cache.exists()) {
        const Set<String> markers = <String>{
          AppPaths.dismissMarker,
          AppPaths.snoozeMarker,
          AppPaths.snoozeLocationWarningMarker,
          AppPaths.checkLocationMarker,
        };
        await for (final FileSystemEntity e in cache.list()) {
          final String name = e.uri.pathSegments.last;
          if (e is File &&
              (markers.contains(name) ||
                  name.startsWith(AppPaths.doneNotificationPrefix))) {
            try {
              await e.delete();
            } catch (_) {}
          }
        }
      }
    } catch (error, stack) {
      _log.e('erase markers failed', error, stack);
    }
  }

  /// Enforces "the foreground service runs if and only if at least one alarm
  /// needs monitoring". Previously this always started the service, so
  /// deleting the last alarm left a location service (and its notification)
  /// running indefinitely.
  Future<void> _syncServiceLifecycle() async {
    try {
      if (!await _needsMonitoring()) {
        await _background.stop();
        return;
      }
      // Starts the service, or tells a running one to re-read the alarms.
      final bool started = await _background.start();
      if (!started) return; // location permission missing
      // A save can race a monitor that was just stopping itself (it saw no
      // alarms a moment earlier). Verify shortly afterwards and restart.
      unawaited(
        Future<void>.delayed(const Duration(seconds: 3), _ensureRunning),
      );
    } catch (error, stack) {
      _log.e('service lifecycle sync failed', error, stack);
    }
  }

  Future<bool> _needsMonitoring() async =>
      (await _repository.getAll()).any((Alarm a) => a.needsMonitoring);

  Future<void> _ensureRunning() async {
    try {
      if (await _background.isRunning) return;
      if (!await _needsMonitoring()) return;
      _log.w('Monitor was not running although alarms need it; restarting');
      await _background.start();
    } catch (error, stack) {
      _log.e('ensureRunning failed', error, stack);
    }
  }

  /// Called at app start: restores monitoring (or stops a stale service)
  /// without blocking app launch.
  Future<void> restoreMonitoring() => _syncServiceLifecycle();
}
