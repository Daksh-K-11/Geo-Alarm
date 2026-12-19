import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/app_logger.dart';
import '../core/utils/app_paths.dart';
import '../core/utils/distance_utils.dart';
import '../core/utils/result.dart';
import '../database/app_database.dart';
import '../features/alarms/data/drift_alarm_repository.dart';
import '../features/alarms/domain/alarm.dart';
import '../features/alarms/domain/alarm_enums.dart';
import '../features/alarms/domain/alarm_repository.dart';
import '../features/alarms/domain/geofence_evaluator.dart';
import '../features/alarms/domain/tracking_planner.dart';
import '../features/settings/data/drift_settings_repository.dart';
import '../features/settings/domain/settings_repository.dart';
import 'alarm_service.dart';
import 'audio_service.dart';
import 'location_service.dart';
import 'notification_service.dart';
import 'vibration_service.dart';
import 'wake_lock_service.dart';
import '../core/utils/time_format.dart';

/// Configures and controls the foreground service.
///
/// Lifecycle contract:
///   * started only when at least one alarm needs monitoring AND the location
///     permission is granted (starting a location-type foreground service
///     without it crashes the app on Android 14+);
///   * stopped automatically when the last enabled alarm is disabled, deleted,
///     or completed after a dismiss (the monitor also stops itself).
class BackgroundLocationService {
  const BackgroundLocationService();

  static const AppLogger _log = AppLogger('BackgroundLocationService');

  /// Registers the isolate entry point. Called once from `main()` **before**
  /// `runApp`, in every launch.
  static Future<void> configure() async {
    final FlutterBackgroundService service = FlutterBackgroundService();

    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onServiceStart,
        // Never auto-start blindly: AlarmController decides, based on
        // whether any alarm is actually enabled.
        autoStart: false,
        isForegroundMode: true,
        autoStartOnBoot: false,
        notificationChannelId: NotificationChannels.monitoring,
        initialNotificationTitle: AppConstants.appName,
        initialNotificationContent: 'Getting ready',
        foregroundServiceNotificationId: NotificationIds.monitoring,
        foregroundServiceTypes: <AndroidForegroundType>[
          AndroidForegroundType.location,
        ],
      ),
      iosConfiguration: IosConfiguration(autoStart: false),
    );
  }

  Future<bool> get isRunning => FlutterBackgroundService().isRunning();

  /// Starts the service, or pokes a running one to re-read the alarms.
  ///
  /// Returns false (and does nothing) when location permission is missing.
  Future<bool> start() async {
    final FlutterBackgroundService service = FlutterBackgroundService();
    if (await service.isRunning()) {
      service.invoke(ServiceEvents.refreshAlarms);
      return true;
    }
    if (!await hasLocationPermission()) {
      _log.w('Not starting monitoring: location permission not granted');
      return false;
    }
    _log.i('Starting foreground service');
    return service.startService();
  }

  Future<void> stop() async {
    final FlutterBackgroundService service = FlutterBackgroundService();
    if (!await service.isRunning()) return;
    _log.i('Stopping foreground service');
    service.invoke(ServiceEvents.stopService);
  }

  /// A location-type foreground service may only be started when the app
  /// holds a location permission; otherwise Android 14+ kills the app with
  /// ForegroundServiceDidNotStartInTimeException.
  static Future<bool> hasLocationPermission() =>
      const LocationService().hasPermission();

  /// Tells a running service that the alarm set changed.
  void notifyAlarmsChanged() =>
      FlutterBackgroundService().invoke(ServiceEvents.refreshAlarms);

  void dismiss(String alarmId) => FlutterBackgroundService()
      .invoke(ServiceEvents.dismiss, <String, dynamic>{'id': alarmId});

  void snooze(String alarmId) => FlutterBackgroundService()
      .invoke(ServiceEvents.snooze, <String, dynamic>{'id': alarmId});

  /// Asks a running monitor to re-send its latest status.
  void requestStatus() =>
      FlutterBackgroundService().invoke(ServiceEvents.requestStatus);

  /// Broadcast of everything the service emits (triggered, stopped, heartbeat).
  Stream<Map<String, dynamic>?> on(String event) =>
      FlutterBackgroundService().on(event);
}

/// ---------------------------------------------------------------------------
/// Background isolate
/// ---------------------------------------------------------------------------

/// The entry point of the foreground service isolate.
///
/// This isolate has **its own memory**: no Riverpod container, no widget tree.
/// It builds its own dependency graph and opens its **own connection** to the
/// same SQLite file (safe in WAL mode). Writes made here do not invalidate
/// Drift streams in the UI isolate, which is why every state change is also
/// announced with `service.invoke`.
@pragma('vm:entry-point')
Future<void> onServiceStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  const AppLogger log = AppLogger('GeoAlarmMonitor');
  final _Monitor monitor = _Monitor(service, log);

  try {
    await monitor.boot();
  } catch (error, stack) {
    log.e('Monitor failed to boot; stopping service', error, stack);
    await service.stopSelf();
  }
}

/// Where a fix came from; decides how far it is trusted.
enum _FixSource {
  /// The adaptive location stream.
  stream,

  /// A one-shot GPS fix requested on demand (alarm added, confirm, stall).
  oneShot,

  /// A remembered fix re-used without switching any radio on.
  cache,
}

/// The monitoring loop.
///
/// Inputs, all funnelled through one serial queue ([_enqueue]) so they never
/// run concurrently:
///
///  * a **location stream** — the primary trigger. Its rate and power
///    (GPS or Wi-Fi/cell) are re-planned on every fix by [TrackingPlanner]
///    from the distance to the nearest fence edge, the fix's accuracy and the
///    current/recent speed. The system delivers these fixes even while the
///    CPU would otherwise sleep, which is what makes an alarm ring with the
///    screen off;
///  * **on-demand fixes** — when the alarm set changes, after a dismiss, when
///    an inside reading needs confirming and when the stream stalls. This is
///    why enabling an alarm where you stand rings within seconds instead of
///    at the next scheduled fix;
///  * a **housekeeping timer** — cheap work with no GPS: notification-action
///    markers, schedule windows, the ringing state, starting/stopping the
///    stream and the service itself.
class _Monitor {
  _Monitor(this._service, this._log);

  final ServiceInstance _service;
  final AppLogger _log;

  late final AppDatabase _db;
  late final AlarmRepository _alarms;
  late final SettingsRepository _settings;
  late final AlarmService _alarmService;
  final LocationService _location = const LocationService();
  final NotificationService _notifications = NotificationService();
  final GeofenceEvaluator _geofence = GeofenceEvaluator();
  final MotionTracker _motion = MotionTracker();
  static const TrackingPlanner _planner = TrackingPlanner();

  /// A re-used fix may ring an alarm only while it is this fresh.
  static const Duration _cacheRingAge = Duration(seconds: 60);

  /// Older fixes (e.g. a late last-known position) only update the display.
  static const Duration _staleAge = Duration(minutes: 2);

  Timer? _timer;
  int _timerSeconds = 0;

  StreamSubscription<Position>? _positionSub;
  TrackingPlan? _streamPlan;
  TrackingPlan _plan = const TrackingPlan(
    intervalSeconds: 10,
    power: TrackingPower.gps,
    reason: 'starting',
  );

  /// Last trusted live fix, and when it arrived.
  Position? _lastFix;
  DateTime? _lastFixAt;

  /// Typical Wi-Fi/cell accuracy here, learned from network-power fixes.
  double _networkAccuracy = 150;

  bool _oneShotInFlight = false;
  DateTime? _lastConfirmAt;

  Future<void> _queue = Future<void>.value();
  bool _tickQueued = false;
  bool _positionQueued = false;
  (Position, _FixSource)? _pendingPosition;

  bool _isShuttingDown = false;
  DateTime? _snoozeLocationWarningUntil;

  String? _lastContent;
  Map<String, dynamic>? _lastHeartbeat;

  Future<void> boot() async {
    _db = AppDatabase();
    _alarms = DriftAlarmRepository(_db);
    _settings = DriftSettingsRepository(_db);

    await _notifications.init(requestPermission: false);

    _alarmService = AlarmService(
      alarmRepository: _alarms,
      settingsRepository: _settings,
      notificationService: _notifications,
      audioService: AudioService(),
      vibrationService: const VibrationService(),
      wakeLockService: const WakeLockService(),
    );

    _listenForCommands();

    final ServiceInstance s = _service;
    if (s is AndroidServiceInstance) {
      await s.setAsForegroundService();
    }

    await _updateMonitoringNotification('Finding your location');

    // Show distances immediately from the platform's cached fix (free), then
    // get a real one.
    _enqueue(_reuseLastFix);
    _requestTick();
    _requestFreshFix('boot');
  }

  // -------------------------------------------------------------------------
  // Serial execution
  // -------------------------------------------------------------------------

  /// Runs [job] after every previously queued job has finished.
  void _enqueue(Future<void> Function() job) {
    _queue = _queue.then((_) async {
      if (_isShuttingDown) return;
      try {
        await job();
      } catch (error, stack) {
        _log.e('monitor job failed', error, stack);
      }
    });
  }

  /// Coalesced: many timer ticks while one is queued collapse into one.
  void _requestTick() {
    if (_tickQueued) return;
    _tickQueued = true;
    _enqueue(() async {
      _tickQueued = false;
      await _tick();
    });
  }

  /// Coalesced: only the newest pending fix is evaluated.
  void _onPosition(Position position, _FixSource source) {
    _pendingPosition = (position, source);
    if (_positionQueued) return;
    _positionQueued = true;
    _enqueue(() async {
      _positionQueued = false;
      final (Position, _FixSource)? latest = _pendingPosition;
      _pendingPosition = null;
      if (latest != null) await _handlePosition(latest.$1, latest.$2);
    });
  }

  void _listenForCommands() {
    _service.on(ServiceEvents.dismiss).listen((Map<String, dynamic>? data) {
      final String? id = data?['id'] as String?;
      if (id == null) return;
      _log.i('Dismiss command received for $id');
      _enqueue(() async {
        await _alarmService.dismiss(id);
        _service
            .invoke(ServiceEvents.alarmStopped, <String, dynamic>{'id': id});
        await _tick();
        // Another alarm whose fence we are also inside must not wait for the
        // next scheduled fix.
        await _reuseLastFix();
      });
      _requestFreshFix('after dismiss');
    });

    _service.on(ServiceEvents.snooze).listen((Map<String, dynamic>? data) {
      final String? id = data?['id'] as String?;
      if (id == null) return;
      _log.i('Snooze command received for $id');
      _enqueue(() async {
        await _alarmService.snooze(id);
        await _tightenSnooze(id);
        _service
            .invoke(ServiceEvents.alarmStopped, <String, dynamic>{'id': id});
        await _tick();
        await _reuseLastFix();
      });
      _requestFreshFix('after snooze');
    });

    // The alarm set changed (added, enabled, edited, deleted): re-evaluate
    // now with what we know, then with a fresh fix.
    _service.on(ServiceEvents.refreshAlarms).listen((_) {
      _requestTick();
      _enqueue(_reuseLastFix);
      _requestFreshFix('alarms changed');
    });

    _service.on(ServiceEvents.requestStatus).listen((_) {
      final Map<String, dynamic>? last = _lastHeartbeat;
      if (last != null) _service.invoke(ServiceEvents.heartbeat, last);
    });

    _service.on(ServiceEvents.stopService).listen((_) {
      _enqueue(_shutdown);
    });
  }

  // -------------------------------------------------------------------------
  // Housekeeping (no GPS unless the stream has stalled)
  // -------------------------------------------------------------------------

  Future<void> _tick() async {
    await _processMarkers();

    // While an alarm rings, only watch for it being stopped. No GPS work.
    final String? ringingId = _alarmService.ringingAlarmId;
    if (ringingId != null) {
      final Alarm? ringing = await _alarms.getById(ringingId);
      if (ringing == null || ringing.state != AlarmState.ringing) {
        // Stopped or snoozed by the UI or a notification action, which saved
        // the outcome already: only silence. (Re-applying "dismiss" here
        // would cancel a snooze.)
        _log.i('Alarm $ringingId was handled elsewhere. Silencing.');
        await _alarmService.release();
        await _tightenSnooze(ringingId);
        _service.invoke(
          ServiceEvents.alarmStopped,
          <String, dynamic>{'id': ringingId},
        );
        _requestFreshFix('after alarm handled');
      } else if (_alarmService.ringTimedOut()) {
        // Nobody answered. Stop like Stop would, and say so, so a phone left
        // behind does not ring until its battery dies, and so the next due
        // alarm is not blocked forever.
        final Duration rangFor = _alarmService.ringLimit;
        _log.i(
          'Alarm $ringingId rang for ${rangFor.inMinutes} min unanswered.',
        );
        await _alarmService.dismiss(ringingId);
        await _notifications.showMissedAlarm(ringing, rangFor);
        _service.invoke(
          ServiceEvents.alarmStopped,
          <String, dynamic>{'id': ringingId},
        );
        _requestFreshFix('after missed alarm');
      } else {
        _scheduleTimer(1);
        return;
      }
    }

    // Distance snoozes whose trip was abandoned long ago end like a Stop.
    final DateTime now = DateTime.now();
    for (final Alarm a in await _alarms.getAll()) {
      if (a.needsMonitoring && a.isSnoozeExpired(now)) {
        _log.i('Snooze of "${a.title}" expired.');
        await _alarms.save(a.afterDismiss(now));
      }
    }

    final List<Alarm> all = await _alarms.getAll();
    final List<Alarm> monitored =
        all.where((Alarm a) => a.needsMonitoring).toList();

    if (monitored.isEmpty) {
      // Nothing left to watch: honour the lifecycle contract and stop,
      // instead of running a location service with "No alarms set" forever.
      await _shutdown();
      return;
    }

    final List<Alarm> armed = monitored.where((Alarm a) => a.isArmed).toList();
    final bool hasUpcomingAlarms = monitored.any((Alarm a) => a.isUpcoming());
    final bool isLocationEnabled = await _location.isServiceEnabled();
    await _updateLocationWarning(
      hasUpcomingAlarms: hasUpcomingAlarms,
      isLocationEnabled: isLocationEnabled,
    );

    if (armed.isEmpty) {
      _stopStream();
      await _showScheduledStatus(monitored);
      return;
    }

    if (!isLocationEnabled) {
      _stopStream();
      await _updateMonitoringNotification(
        'Location is off',
      );
      _scheduleTimer(PollingIntervals.housekeeping);
      return;
    }

    _ensureStream(_plan);

    // Watchdog: the stream has not produced a fix for well over its interval
    // (or ever). Ask for one directly.
    final DateTime? last = _lastFixAt;
    final Duration stallLimit =
        Duration(seconds: (_plan.intervalSeconds * 1.5).round() + 30);
    if (last == null || DateTime.now().difference(last) > stallLimit) {
      _requestFreshFix('stream quiet');
    }

    if (_alarmService.ringingAlarmId == null) {
      _scheduleTimer(PollingIntervals.housekeeping);
    }
  }

  Future<void> _updateLocationWarning({
    required bool hasUpcomingAlarms,
    required bool isLocationEnabled,
  }) async {
    final bool isLocationSnoozed = _snoozeLocationWarningUntil != null &&
        DateTime.now().isBefore(_snoozeLocationWarningUntil!);

    if (hasUpcomingAlarms && !isLocationEnabled) {
      if (!isLocationSnoozed) {
        await _notifications.showLocationWarning();
      } else {
        await _notifications.cancelLocationWarning();
      }
    } else {
      if (isLocationEnabled) _snoozeLocationWarningUntil = null;
      await _notifications.cancelLocationWarning();
    }
  }

  /// No alarm is armed right now (outside its window / done for today).
  Future<void> _showScheduledStatus(List<Alarm> monitored) async {
    // Nothing is armed, so there is no live distance to show.
    if (_lastHeartbeat?['idle'] != true) {
      _emitHeartbeat(<String, dynamic>{'idle': true});
    }
    final DateTime now = DateTime.now();
    int? secondsUntilNextStart;
    Alarm? nextAlarm;
    final List<Alarm> doneToday = <Alarm>[];

    for (final Alarm alarm in monitored) {
      if (alarm.isDoneToday) {
        doneToday.add(alarm);
        continue;
      }
      if (alarm.hasTimeWindow &&
          alarm.startTimeHour != null &&
          alarm.startTimeMinute != null) {
        final int currentMins = now.hour * 60 + now.minute;
        final int startMins =
            alarm.startTimeHour! * 60 + alarm.startTimeMinute!;
        if (currentMins < startMins) {
          final int diffSecs = (startMins - currentMins) * 60 - now.second;
          if (secondsUntilNextStart == null ||
              diffSecs < secondsUntilNextStart) {
            secondsUntilNextStart = diffSecs;
            nextAlarm = alarm;
          }
        }
      }
    }

    final String message;
    if (nextAlarm != null) {
      message =
          'Starts at ${clockLabel(nextAlarm.startTimeHour!, nextAlarm.startTimeMinute!)}';
    } else if (doneToday.isNotEmpty) {
      message = 'Done for today';
    } else {
      message = 'Waiting for its time';
    }

    await _updateMonitoringNotification(message);

    final int next = (secondsUntilNextStart != null &&
            secondsUntilNextStart < PollingIntervals.housekeeping)
        ? (secondsUntilNextStart > 5 ? secondsUntilNextStart : 5)
        : PollingIntervals.housekeeping;
    _scheduleTimer(next);
  }

  /// Notification action handlers run in their own isolate and cannot always
  /// reach this one over IPC, so they also leave marker files in the cache.
  Future<void> _processMarkers() async {
    try {
      final File dismiss = await AppPaths.cacheFile(AppPaths.dismissMarker);
      if (await dismiss.exists()) {
        final String id = (await dismiss.readAsString()).trim();
        await _deleteQuietly(dismiss);
        if (id.isNotEmpty) await _applyMarker(id, snooze: false);
      }
    } catch (e) {
      _log.w('Error processing dismiss marker: $e');
    }

    try {
      final File snooze = await AppPaths.cacheFile(AppPaths.snoozeMarker);
      if (await snooze.exists()) {
        final String id = (await snooze.readAsString()).trim();
        await _deleteQuietly(snooze);
        if (id.isNotEmpty) await _applyMarker(id, snooze: true);
      }
    } catch (e) {
      _log.w('Error processing snooze marker: $e');
    }

    try {
      final File snooze =
          await AppPaths.cacheFile(AppPaths.snoozeLocationWarningMarker);
      if (await snooze.exists()) {
        final DateTime? until =
            DateTime.tryParse((await snooze.readAsString()).trim());
        if (until != null && DateTime.now().isBefore(until)) {
          _snoozeLocationWarningUntil = until;
          await _notifications.cancelLocationWarning();
        } else {
          await _deleteQuietly(snooze);
          _snoozeLocationWarningUntil = null;
        }
      }
    } catch (e) {
      _log.w('Error processing snooze-location marker: $e');
    }

    try {
      final File check = await AppPaths.cacheFile(AppPaths.checkLocationMarker);
      if (await check.exists()) {
        await _deleteQuietly(check);
        await _deleteQuietly(
          await AppPaths.cacheFile(AppPaths.snoozeLocationWarningMarker),
        );
        _snoozeLocationWarningUntil = null;
        _log.i('Check location requested via notification action');
      }
    } catch (e) {
      _log.w('Error processing check-location marker: $e');
    }
  }

  /// A Stop / Snooze marker left by a notification action. Usually the IPC
  /// got here first, so the marker is only acted on while the alarm still
  /// rings; otherwise it is stale and only the outputs are released.
  Future<void> _applyMarker(String id, {required bool snooze}) async {
    final Alarm? alarm = await _alarms.getById(id);
    if (alarm != null && alarm.state == AlarmState.ringing) {
      _log.i('Found ${snooze ? 'snooze' : 'dismiss'} marker for $id.');
      if (snooze) {
        await _alarmService.snooze(id);
        await _tightenSnooze(id);
      } else {
        await _alarmService.dismiss(id);
      }
    } else if (_alarmService.ringingAlarmId == id) {
      await _alarmService.release();
    } else {
      return;
    }
    _service.invoke(ServiceEvents.alarmStopped, <String, dynamic>{'id': id});
  }

  /// See [Alarm.tightenedSnooze]: uses the newest fix, which keeps arriving
  /// while the alarm rings.
  Future<void> _tightenSnooze(String id) async {
    final Position? fix = _lastFix;
    if (fix == null || _ageOf(fix) > _staleAge) return;
    final Alarm? alarm = await _alarms.getById(id);
    if (alarm == null || !alarm.isDistanceSnoozed) return;
    final double distance = _location.distanceBetween(
      fix.latitude,
      fix.longitude,
      alarm.latitude,
      alarm.longitude,
    );
    final Alarm? next = alarm.tightenedSnooze(distance);
    if (next == null) {
      _log.i('Snoozed "${alarm.title}" too close to the waypoint; stopped.');
      await _alarms.save(alarm.afterDismiss(DateTime.now()));
    } else if (next != alarm) {
      await _alarms.save(next);
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  // -------------------------------------------------------------------------
  // Location
  // -------------------------------------------------------------------------

  /// (Re)subscribes when the plan changes enough to matter: a different power
  /// level, a much tighter interval (applied at once) or a much looser one.
  void _ensureStream(TrackingPlan plan) {
    final TrackingPlan? current = _streamPlan;
    if (_positionSub != null && current != null) {
      final bool samePower = plan.power == current.power;
      final double ratio = plan.intervalSeconds / current.intervalSeconds;
      if (samePower && ratio > 0.75 && ratio < 1.5) return;
    }
    _positionSub?.cancel();
    _streamPlan = plan;
    _log.i('Location stream: $plan');
    _positionSub = _location
        .positionStream(
      intervalSeconds: plan.intervalSeconds,
      power: plan.power,
    )
        .listen(
      (Position p) => _onPosition(p, _FixSource.stream),
      onError: (Object error) {
        // Location turned off / permission revoked. The next housekeeping
        // tick re-subscribes once the condition clears.
        _log.w('Location stream error: $error');
        _stopStream();
      },
      cancelOnError: true,
    );
  }

  void _stopStream() {
    _positionSub?.cancel();
    _positionSub = null;
    _streamPlan = null;
  }

  /// One precise fix now, outside the serial queue (it can take seconds and
  /// must not hold up dismiss commands). Concurrent requests collapse.
  void _requestFreshFix(String why) {
    if (_oneShotInFlight || _isShuttingDown) return;
    _oneShotInFlight = true;
    _log.i('One-shot fix: $why');
    unawaited(() async {
      try {
        final Result<Position> fix = await _location.currentPosition(
          timeout: const Duration(seconds: 15),
        );
        fix.fold(
          onOk: (Position p) => _onPosition(p, _FixSource.oneShot),
          onFailure: (Failure<Position> f) => _log.w(f.message),
        );
      } finally {
        _oneShotInFlight = false;
      }
    }());
  }

  /// Re-evaluates the alarms against the newest fix we already have (or the
  /// platform's cached one) without switching any radio on.
  Future<void> _reuseLastFix() async {
    final Position? cached = _lastFix ?? await _location.lastKnown();
    if (cached != null) await _handlePosition(cached, _FixSource.cache);
  }

  static Duration _ageOf(Position p) {
    final Duration age = DateTime.now().difference(p.timestamp);
    return age.isNegative ? Duration.zero : age;
  }

  Future<void> _handlePosition(Position position, _FixSource source) async {
    final Duration age = _ageOf(position);
    final bool live = source != _FixSource.cache && age <= _staleAge;
    final bool mayRing =
        source == _FixSource.cache ? age <= _cacheRingAge : age <= _staleAge;

    final Position? previous = _lastFix;
    if (live) {
      _lastFixAt = DateTime.now();
      _lastFix = position;
      _motion.add(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        reportedSpeed: position.speed,
        time: position.timestamp,
        distance: _location.distanceBetween,
      );
      if (source == _FixSource.stream &&
          _streamPlan?.power == TrackingPower.balanced &&
          position.accuracy.isFinite &&
          position.accuracy > 0) {
        _networkAccuracy = (_networkAccuracy * 0.7 + position.accuracy * 0.3)
            .clamp(20, 3000)
            .toDouble();
      }
    }

    if (_alarmService.ringingAlarmId != null) return;

    // Re-read so a just-disabled/deleted alarm can never ring.
    final List<Alarm> armed = (await _alarms.getAll())
        .where((Alarm a) => a.needsMonitoring && a.isArmed)
        .toList();
    if (armed.isEmpty) {
      _requestTick(); // lets housekeeping stop the stream / service
      return;
    }

    await _evaluate(
      position,
      armed,
      allowRing: mayRing,
      // Only a path between two consecutive live fixes can show a fence that
      // was crossed in between.
      pathFrom: live ? previous : null,
    );
  }

  /// Closest the straight path [from] -> [to] came to [alarm], or null when
  /// that path is not trustworthy (too old, too long or too imprecise for
  /// "straight line" to describe where the device actually went).
  double? _approach(Position from, Position to, Alarm alarm) {
    final int seconds = to.timestamp.difference(from.timestamp).inSeconds;
    if (seconds <= 0 || seconds > 180) return null;
    if (from.accuracy > 100 || to.accuracy > 100) return null;
    final double length = _location.distanceBetween(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );
    final double maxLength =
        (alarm.effectiveRadius * 4).clamp(300, 2000).toDouble();
    if (length > maxLength) return null;
    return DistanceUtils.closestApproachMetres(
      latA: from.latitude,
      lonA: from.longitude,
      latB: to.latitude,
      lonB: to.longitude,
      latC: alarm.latitude,
      lonC: alarm.longitude,
    );
  }

  Future<void> _evaluate(
    Position position,
    List<Alarm> armed, {
    required bool allowRing,
    Position? pathFrom,
  }) async {
    final GeofenceDecision decision = _geofence.evaluate(
      armed,
      (Alarm alarm) => _location.distanceBetween(
        position.latitude,
        position.longitude,
        alarm.latitude,
        alarm.longitude,
      ),
      accuracyMetres: position.accuracy,
      approachTo: pathFrom == null
          ? null
          : (Alarm a) => _approach(pathFrom, position, a),
      commit: allowRing,
    );

    // Snoozed, then went well back out of the radius: the trip changed, so
    // the snooze ends as if the alarm had been stopped. Live fixes only.
    if (allowRing) {
      for (final Alarm a in armed) {
        final double? d = decision.distances[a.id];
        if (d != null &&
            a.id != decision.toRing?.id &&
            a.leftAfterSnooze(d, position.accuracy)) {
          _log.i('Left the area of snoozed "${a.title}"; snooze ended.');
          await _alarms.save(a.afterDismiss(DateTime.now()));
        }
      }
    }

    final Alarm? toRing = decision.toRing;
    if (toRing != null && allowRing) {
      await _alarmService.trigger(toRing, decision.ringDistance);
      _service.invoke(ServiceEvents.alarmTriggered, <String, dynamic>{
        'id': toRing.id,
        'title': toRing.title,
        'distance': decision.ringDistance,
      });
      // Tight housekeeping so a notification dismiss is reflected instantly.
      _scheduleTimer(1);
      return;
    }

    // An old reading says "inside", or a coarse one is waiting for
    // confirmation: get a precise fix now rather than at the next interval.
    // Throttled: without satellite signal the request falls back to the same
    // old reading, and this must not become a tight GPS retry loop.
    final bool confirm = toRing != null || decision.doubtful.isNotEmpty;
    final DateTime now = DateTime.now();
    if (confirm &&
        (_lastConfirmAt == null ||
            now.difference(_lastConfirmAt!) > const Duration(seconds: 30))) {
      _lastConfirmAt = now;
      _requestFreshFix('confirm arrival');
    }

    final TrackingPlan plan = _planner.plan(
      // A pending arrival keeps the stream at its tightest GPS rate.
      gapMetres: confirm ? 0 : decision.gapMetres,
      accuracyMetres: position.accuracy,
      motion: _motion.stateAt(DateTime.now()),
      waitingForExit: decision.waitingForExit.isNotEmpty,
      networkAccuracyMetres: _networkAccuracy,
    );
    _plan = plan;
    _ensureStream(plan);

    final Alarm? nearest = decision.nearest;
    await _updateMonitoringNotification(
      nearest == null
          ? 'Watching'
          : '${nearest.title} · ${DistanceUtils.format(decision.nearestDistance)}',
    );

    _emitHeartbeat(<String, dynamic>{
      'nearest':
          decision.nearestDistance.isFinite ? decision.nearestDistance : null,
      'interval': plan.intervalSeconds,
      'power': plan.power.name,
      'speed': _motion.stateAt(DateTime.now()).speed,
      'accuracy': position.accuracy,
      'distances': decision.distances,
      'waiting': decision.waitingForExit.toList(),
    });
  }

  void _emitHeartbeat(Map<String, dynamic> data) {
    _lastHeartbeat = data;
    _service.invoke(ServiceEvents.heartbeat, data);
  }

  // -------------------------------------------------------------------------
  // Plumbing
  // -------------------------------------------------------------------------

  /// Reschedules housekeeping; only rebuilds the timer when the period changes.
  void _scheduleTimer(int seconds) {
    if (_timer != null && _timer!.isActive && seconds == _timerSeconds) return;
    _timerSeconds = seconds;
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: seconds), (_) => _requestTick());
  }

  Future<void> _updateMonitoringNotification(String content) async {
    if (_lastContent == content) return;
    _lastContent = content;

    final ServiceInstance s = _service;
    if (s is! AndroidServiceInstance) return;
    if (!await s.isForegroundService()) return;

    await s.setForegroundNotificationInfo(
      title: AppConstants.appName,
      content: content,
    );
  }

  /// Stops everything, unless an alarm was added while we were deciding to
  /// stop (UI save racing a shutdown), in which case monitoring continues.
  Future<void> _shutdown() async {
    if (_isShuttingDown) return;

    final bool stillNeeded =
        (await _alarms.getAll()).any((Alarm a) => a.needsMonitoring);
    if (stillNeeded) {
      _log.i('Shutdown skipped: an alarm still needs monitoring');
      _scheduleTimer(PollingIntervals.housekeeping);
      return;
    }

    _isShuttingDown = true;
    _log.i('Shutting down monitor');
    _timer?.cancel();
    _timer = null;
    _stopStream();
    // Silence outputs first, then stop the service. The database is not
    // closed here: Android reclaims the handles when the process exits, and
    // closing it under in-flight queries raises ConnectionClosedException.
    await _alarmService.disposeOutputs();
    await _notifications.cancelLocationWarning();
    await _notifications.cancelMonitoring();
    await _service.stopSelf();
  }
}
