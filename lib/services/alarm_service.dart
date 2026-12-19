import '../core/utils/app_logger.dart';
import '../features/alarms/domain/alarm.dart';
import '../features/alarms/domain/alarm_enums.dart';
import '../features/alarms/domain/alarm_repository.dart';
import '../features/settings/domain/settings_repository.dart';
import 'audio_service.dart';
import 'notification_service.dart';
import 'vibration_service.dart';
import 'wake_lock_service.dart';

/// Orchestrates what "ringing" actually means.
///
/// **Ownership rule:** the alarm is always rung by the *background isolate*,
/// even when the app is in the foreground. The UI never starts audio itself; it
/// only renders the ringing screen and sends a `dismiss` / `snooze` command
/// back to the service. That guarantees exactly one sound source and one wake
/// lock, no matter how the alarm surfaced (full-screen intent, heads-up
/// notification, or the app already being open).
///
/// **One alarm at a time.** If a second alarm becomes due while one rings, it
/// is not started on top: the monitor re-evaluates as soon as the first is
/// stopped, snoozed or times out, and the next one rings then.
class AlarmService {
  AlarmService({
    required AlarmRepository alarmRepository,
    required SettingsRepository settingsRepository,
    required NotificationService notificationService,
    required AudioService audioService,
    required VibrationService vibrationService,
    required WakeLockService wakeLockService,
    DateTime Function()? clock,
  })  : _alarms = alarmRepository,
        _settings = settingsRepository,
        _notifications = notificationService,
        _audio = audioService,
        _vibration = vibrationService,
        _wakeLock = wakeLockService,
        _clock = clock ?? DateTime.now;

  final AlarmRepository _alarms;
  final SettingsRepository _settings;
  final NotificationService _notifications;
  final AudioService _audio;
  final VibrationService _vibration;
  final WakeLockService _wakeLock;
  final DateTime Function() _clock;

  static const AppLogger _log = AppLogger('AlarmService');

  String? _ringingId;
  DateTime? _ringStartedAt;
  Duration _ringLimit = const Duration(minutes: 10);

  /// The alarm currently making noise, if any.
  String? get ringingAlarmId => _ringingId;

  /// How long the current alarm may ring unanswered.
  Duration get ringLimit => _ringLimit;

  /// True once the current alarm has rung for its whole ring limit.
  bool ringTimedOut() {
    final DateTime? started = _ringStartedAt;
    return _ringingId != null &&
        started != null &&
        _clock().difference(started) >= _ringLimit;
  }

  /// Start ringing [alarm]. Idempotent for the alarm already ringing; a
  /// different alarm waits until this one is handled (see class comment).
  Future<void> trigger(Alarm alarm, double distanceMetres) async {
    if (_ringingId != null) {
      if (_ringingId != alarm.id) {
        _log.i('"${alarm.title}" is due but another alarm is ringing; '
            'it rings next.');
      }
      return;
    }
    _log.i('Triggering "${alarm.title}" at ${distanceMetres.round()} m');

    _ringingId = alarm.id;
    final DateTime now = _clock();
    _ringStartedAt = now;

    final Alarm ringing = alarm.copyWith(
      state: AlarmState.ringing,
      lastTriggeredAt: now,
      snoozeUntil: null,
      ringDistanceMetres: distanceMetres.isFinite ? distanceMetres : null,
    );
    await _alarms.save(ringing);

    final settings = await _settings.load();
    _ringLimit = Duration(minutes: settings.ringLimitMinutes.clamp(1, 30));

    // Order matters: wake the device first so the full screen intent lands on
    // a screen that is already turning on. The lock outlasts the ring limit
    // by a minute, so it can never be what cuts a ringing alarm short.
    await _wakeLock.acquire(
      wakeScreen: settings.wakeScreenOnAlarm,
      timeout: _ringLimit + const Duration(minutes: 1),
    );
    await _notifications.showAlarm(ringing, distanceMetres);
    await Future.wait<void>(<Future<void>>[
      _audio.play(ringing, overrideSilentMode: settings.overrideSilentMode),
      _vibration.start(ringing.vibrationPreset),
    ]);
  }

  /// Stop ringing and update alarm state.
  /// One-time alarms are completed and disabled; repeating alarms stay
  /// enabled for later days. Also ends a distance snooze.
  Future<Alarm?> dismiss(String alarmId) async {
    await _silence();

    final Alarm? alarm = await _alarms.getById(alarmId);
    if (alarm == null) return null;

    final Alarm updated = alarm.afterDismiss(_clock());
    await _alarms.save(updated);
    _log.i(
      'Dismissed "${alarm.title}" (isEnabled: ${updated.isEnabled}, state: ${updated.state})',
    );
    return updated;
  }

  /// Snooze: silence now, ring again closer in (see [Alarm.afterSnooze]).
  ///
  /// When the UI or the notification action already recorded the snooze
  /// (the alarm is no longer `ringing`), the record is left exactly as they
  /// wrote it. A ring that cannot be snoozed is stopped instead.
  Future<Alarm?> snooze(String alarmId) async {
    await _silence();

    final Alarm? alarm = await _alarms.getById(alarmId);
    if (alarm == null) return null;
    if (alarm.state != AlarmState.ringing) return alarm;

    final Alarm updated =
        alarm.canSnooze ? alarm.afterSnooze() : alarm.afterDismiss(_clock());
    await _alarms.save(updated);
    _log.i('Snoozed "${alarm.title}" to ${updated.snoozeTargetMetres} m');
    return updated;
  }

  /// Stops sound, vibration, wake lock and the notification without touching
  /// the alarm's record: used when another isolate (UI, notification action)
  /// already stopped or snoozed it and saved the outcome.
  Future<void> release() => _silence();

  /// Stops sound, vibration, wake lock and the notification.
  Future<void> _silence() async {
    _ringingId = null;
    _ringStartedAt = null;
    try {
      await _audio.stop();
    } catch (e) {
      _log.w('audio.stop error: $e');
    }
    try {
      await _vibration.stop();
    } catch (e) {
      _log.w('vibration.stop error: $e');
    }
    try {
      await _notifications.cancelAlarm();
    } catch (e) {
      _log.w('cancelAlarm error: $e');
    }
    try {
      await _wakeLock.release();
    } catch (e) {
      _log.w('wakeLock.release error: $e');
    }
  }

  /// Called when the service shuts down, so nothing is left buzzing.
  Future<void> disposeOutputs() => _silence();
}
