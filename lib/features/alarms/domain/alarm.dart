import 'dart:math' as math;

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/time_format.dart';
import 'alarm_enums.dart';

part 'alarm.freezed.dart';
part 'alarm.g.dart';

/// Immutable domain representation of a location based alarm.
///
/// The UI and the services only ever see this class. The Isar entity
/// ([AlarmEntity]) is a persistence detail owned by the repository.
@freezed
abstract class Alarm with _$Alarm {
  const factory Alarm({
    /// Stable UUID; survives edit/duplicate/reboot.
    required String id,
    required String title,
    required double latitude,
    required double longitude,
    @Default('') String address,

    /// Radius in metres. The alarm fires when distance <= this value.
    @Default(AppConstants.defaultTriggerDistance) double triggerDistance,
    @Default(true) bool isEnabled,
    @Default(RingtoneSource.bundled) RingtoneSource ringtoneSource,

    /// Asset path or absolute file path, depending on [ringtoneSource].
    @Default('assets/sounds/classic.wav') String? ringtonePath,
    @Default('Classic') String ringtoneName,
    @Default(VibrationPreset.long) VibrationPreset vibrationPreset,

    /// With earphones connected, ring only in them; otherwise out loud.
    @Default(false) bool ringInEarphones,
    @Default(AlarmState.idle) AlarmState state,
    required DateTime createdAt,
    DateTime? lastTriggeredAt,

    /// While non-null and in the future, the monitor skips this alarm.
    DateTime? snoozeUntil,

    /// Distance snooze: Snooze makes the alarm ring again this fraction of
    /// the way in (0.5 = at half the radius). 0 = this alarm cannot snooze.
    @Default(AppConstants.defaultSnoozeFraction) double snoozeFraction,

    /// Non-null while distance-snoozed: rings again within this many metres.
    double? snoozeTargetMetres,

    /// How far from the waypoint the alarm was when it last started ringing.
    double? ringDistanceMetres,

    /// Schedule settings
    @Default(ScheduleType.always) ScheduleType scheduleType,
    DateTime? scheduledDate,
    @Default(RepeatMode.daily) RepeatMode repeatMode,
    @Default(<int>[1, 2, 3, 4, 5, 6, 7]) List<int> repeatDays,
    @Default(false) bool hasTimeWindow,
    int? startTimeHour,
    int? startTimeMinute,
    int? endTimeHour,
    int? endTimeMinute,
  }) = _Alarm;

  const Alarm._();

  factory Alarm.fromJson(Map<String, dynamic> json) => _$AlarmFromJson(json);

  /// Effective days of the week for repeating schedule (1 = Monday, 7 = Sunday).
  List<int> get effectiveRepeatDays {
    switch (repeatMode) {
      case RepeatMode.daily:
      case RepeatMode.once:
        return const <int>[1, 2, 3, 4, 5, 6, 7];
      case RepeatMode.weekdays:
        return const <int>[1, 2, 3, 4, 5];
      case RepeatMode.weekends:
        return const <int>[6, 7];
      case RepeatMode.custom:
        return repeatDays;
    }
  }

  /// Evaluates whether the schedule is currently active at [now].
  bool isScheduleActive([DateTime? now]) {
    final DateTime current = now ?? DateTime.now();

    // Any alarm that was triggered and stopped today will not ring again today.
    if (lastTriggeredAt != null) {
      final DateTime last = lastTriggeredAt!;
      if (last.year == current.year &&
          last.month == current.month &&
          last.day == current.day) {
        return false;
      }
    }

    switch (scheduleType) {
      case ScheduleType.always:
        break;

      case ScheduleType.specificDate:
        if (scheduledDate != null) {
          final DateTime sDate = scheduledDate!;
          if (current.year != sDate.year ||
              current.month != sDate.month ||
              current.day != sDate.day) {
            return false;
          }
        }
        break;

      case ScheduleType.repeating:
        if (!effectiveRepeatDays.contains(current.weekday)) {
          return false;
        }
        break;
    }

    if (_hasWindow) {
      final int now = current.hour * 60 + current.minute;
      if (_windowStart <= _windowEnd) {
        if (now < _windowStart || now > _windowEnd) return false;
      } else {
        // Overnight window (e.g. 22:00 - 06:00)
        if (now < _windowStart && now > _windowEnd) return false;
      }
    }

    return true;
  }

  /// A time window is set and complete.
  bool get _hasWindow =>
      hasTimeWindow &&
      startTimeHour != null &&
      startTimeMinute != null &&
      endTimeHour != null &&
      endTimeMinute != null;

  /// Window bounds in minutes after midnight (only when [_hasWindow]).
  int get _windowStart => startTimeHour! * 60 + startTimeMinute!;
  int get _windowEnd => endTimeHour! * 60 + endTimeMinute!;

  /// Summary string for UI chips and labels.
  String get scheduleSummary {
    final String timeStr = _hasWindow
        ? ' • ${clockLabel(startTimeHour!, startTimeMinute!)}–${clockLabel(endTimeHour!, endTimeMinute!)}'
        : '';

    switch (scheduleType) {
      case ScheduleType.always:
        return hasTimeWindow ? 'Once (window)$timeStr' : 'Once';

      case ScheduleType.specificDate:
        if (scheduledDate != null) {
          return '${isoDateLabel(scheduledDate!)}$timeStr';
        }
        return 'Specific date$timeStr';

      case ScheduleType.repeating:
        final String daysStr = switch (repeatMode) {
          RepeatMode.daily || RepeatMode.once => 'Daily',
          RepeatMode.weekdays => 'Weekdays (Mon–Fri)',
          RepeatMode.weekends => 'Weekends (Sat–Sun)',
          RepeatMode.custom => () {
              const List<String> dayNames = <String>[
                'Mon',
                'Tue',
                'Wed',
                'Thu',
                'Fri',
                'Sat',
                'Sun',
              ];
              final List<int> sortedDays = List<int>.from(repeatDays)..sort();
              final List<String> selected = sortedDays
                  .where((int d) => d >= 1 && d <= 7)
                  .map((int d) => dayNames[d - 1])
                  .toList();
              return selected.isEmpty ? 'No days' : selected.join(', ');
            }(),
        };
        return '$daysStr$timeStr';
    }
  }

  /// True for alarms that re-arm on later days after being stopped.
  bool get isRepeating =>
      scheduleType == ScheduleType.repeating && repeatMode != RepeatMode.once;

  /// Whether this alarm still needs the foreground service at all (it may be
  /// waiting for a schedule window rather than armed right now).
  bool get needsMonitoring => isEnabled && state != AlarmState.completed;

  /// The single source of truth for what "Stop" does to an alarm.
  ///
  /// Repeating alarms go back to monitoring (and will not ring again today
  /// because of [lastTriggeredAt]); everything else is completed and disabled.
  /// Previously this rule was copy-pasted in three places (UI controller,
  /// service and notification handler) and could drift apart.
  Alarm afterDismiss(DateTime now) => copyWith(
        state: isRepeating ? AlarmState.monitoring : AlarmState.completed,
        isEnabled: isRepeating && isEnabled,
        lastTriggeredAt: now,
        snoozeTargetMetres: null,
      );

  /// "Not today": quiet until the next midnight (repeating alarms).
  Alarm skippedForToday(DateTime now) => copyWith(
        state: AlarmState.snoozed,
        snoozeUntil: DateTime(now.year, now.month, now.day + 1),
        snoozeTargetMetres: null,
      );

  // ------------------------------------------------------- distance snooze --

  /// The snooze distance this alarm is set to, or null when it cannot snooze
  /// (turned off, or the radius is too small for a meaningful inner ring).
  double? get snoozeDistance =>
      snoozeMetresFor(triggerDistance, snoozeFraction);

  /// The snooze ring for a [radius] and [fraction], rounded to a readable
  /// step; null when off or too small to tell apart from the waypoint.
  static double? snoozeMetresFor(double radius, double fraction) {
    if (fraction <= 0 || fraction >= 1) return null;
    final double d = _roundSnooze(radius * fraction);
    return d >= AppConstants.minSnoozeMetres && d < radius ? d : null;
  }

  /// Where a snooze pressed right now would ring again, or null when this
  /// ring cannot be snoozed.
  ///
  /// The chosen snooze distance, as long as it is clearly ahead of where the
  /// alarm rang (see [snoozeAhead]). One snooze per arrival: the re-ring
  /// offers Stop only.
  double? get pendingSnoozeTarget {
    if (snoozeTargetMetres != null) return null;
    final double? base = snoozeDistance;
    if (base == null) return null;
    return snoozeAhead(base, ringDistanceMetres);
  }

  /// The snooze ring to use for someone [distance] metres from the waypoint.
  ///
  /// The chosen [base] whenever it is clearly ahead of them (at least 30 m,
  /// or 10 %, closer in: more than GPS jitter). Otherwise, e.g. an alarm
  /// switched on while already near the waypoint, half the remaining
  /// distance, so Snooze can never re-ring on the very next fix. Null when
  /// even that is too close to tell apart from the waypoint.
  static double? snoozeAhead(double base, double? distance) {
    if (distance == null || !distance.isFinite || distance < 0) return base;
    final double margin = math.max(30, base * 0.1);
    final double target =
        distance - base >= margin ? base : _roundSnooze(distance * 0.5);
    return target >= AppConstants.minSnoozeMetres ? target : null;
  }

  bool get canSnooze => pendingSnoozeTarget != null;

  /// True while a distance snooze is waiting to re-ring.
  bool get isDistanceSnoozed => snoozeTargetMetres != null;

  /// A snooze whose trip was abandoned (it never re-rang) is dropped.
  bool isSnoozeExpired(DateTime now) {
    if (snoozeTargetMetres == null) return false;
    final DateTime? rang = lastTriggeredAt;
    return rang == null || now.difference(rang) > AppConstants.snoozeLifetime;
  }

  /// What Snooze does: back to watching, with the inner ring armed.
  Alarm afterSnooze() {
    final double? target = pendingSnoozeTarget;
    if (target == null) return this;
    return copyWith(state: AlarmState.monitoring, snoozeTargetMetres: target);
  }

  /// The radius that rings right now: the inner ring while snoozed.
  double get effectiveRadius => snoozeTargetMetres ?? triggerDistance;

  /// Moved well back out of the radius after snoozing: the trip changed, so
  /// the snooze ends as if the alarm had been stopped.
  bool leftAfterSnooze(double distance, double accuracy) =>
      snoozeTargetMetres != null &&
      accuracy <= 100 &&
      distance - accuracy > triggerDistance * 1.2;

  /// Keeps a just-pressed snooze ahead of the user. If they kept moving while
  /// it rang and the snooze ring is no longer clearly ahead of them, it moves
  /// in to half the remaining [distance] ([snoozeAhead]), so Snooze never
  /// re-rings at once. Null when even that is too close: stop instead.
  Alarm? tightenedSnooze(double distance) {
    final double? target = snoozeTargetMetres;
    if (target == null) return this;
    final double? next = snoozeAhead(target, distance);
    if (next == null) return null;
    return next == target ? this : copyWith(snoozeTargetMetres: next);
  }

  static double _roundSnooze(double m) =>
      m < 1000 ? (m / 10).round() * 10.0 : (m / 50).round() * 50.0;

  /// The alarm is watched by the background monitor only when this is true.
  ///
  /// This single predicate is the source of truth for the service lifecycle:
  /// zero armed alarms => the foreground service must stop.
  bool get isArmed {
    if (!isEnabled) return false;
    if (state == AlarmState.completed || state == AlarmState.ringing) {
      return false;
    }
    // A distance snooze outranks the schedule: the user asked to be woken
    // closer in, so a time window closing or "rang today" must not cancel it.
    if (isDistanceSnoozed) return !isSnoozeExpired(DateTime.now());
    if (snoozeUntil != null && snoozeUntil!.isAfter(DateTime.now())) {
      return false;
    }
    if (!isScheduleActive()) return false;
    return true;
  }

  /// Whether this alarm was already triggered and stopped today.
  bool get isDoneToday {
    if (lastTriggeredAt == null) return false;
    final DateTime now = DateTime.now();
    final DateTime last = lastTriggeredAt!;
    return last.year == now.year &&
        last.month == now.month &&
        last.day == now.day;
  }

  /// Whether this alarm is snoozed for the remainder of today.
  bool get isSnoozedToday {
    if (snoozeUntil == null) return false;
    final DateTime now = DateTime.now();
    if (!snoozeUntil!.isAfter(now)) return false;
    return snoozeUntil!.year > now.year ||
        snoozeUntil!.month > now.month ||
        snoozeUntil!.day > now.day;
  }

  /// Whether this alarm is enabled, not completed, not done/snoozed today,
  /// and scheduled for today or an upcoming window.
  bool isUpcoming([DateTime? now]) {
    final DateTime current = now ?? DateTime.now();
    if (!isEnabled || state == AlarmState.completed) return false;
    if (isDistanceSnoozed) return !isSnoozeExpired(current);
    if (isDoneToday || isSnoozedToday) return false;

    switch (scheduleType) {
      case ScheduleType.always:
        break;

      case ScheduleType.specificDate:
        if (scheduledDate != null) {
          final DateTime sDate = scheduledDate!;
          if (current.year > sDate.year ||
              (current.year == sDate.year && current.month > sDate.month) ||
              (current.year == sDate.year &&
                  current.month == sDate.month &&
                  current.day > sDate.day)) {
            return false;
          }
        }
        break;

      case ScheduleType.repeating:
        if (!effectiveRepeatDays.contains(current.weekday)) {
          return false;
        }
        break;
    }

    // Upcoming = today's window has not closed yet.
    if (_hasWindow) {
      final int now = current.hour * 60 + current.minute;
      if (_windowStart <= _windowEnd) {
        if (now > _windowEnd) return false;
      } else {
        if (now > _windowEnd && now < _windowStart) return false;
      }
    }

    return true;
  }
}
