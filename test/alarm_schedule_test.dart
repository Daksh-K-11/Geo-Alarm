import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/theme/survey.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/alarm_card.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';

void main() {
  group('Alarm Schedule & Time Window Tests', () {
    final DateTime monday10am = DateTime(2026, 8, 24, 10, 0); // Monday 10:00
    final DateTime tuesday10am = DateTime(2026, 8, 25, 10, 0); // Tuesday 10:00
    final DateTime monday8pm = DateTime(2026, 8, 24, 20, 0); // Monday 20:00

    final Alarm baseAlarm = Alarm(
      id: 'sched_1',
      title: 'Office Alarm',
      latitude: 12.97,
      longitude: 77.59,
      createdAt: DateTime(2026),
    );

    test('ScheduleType.always is active anytime', () {
      final Alarm alarm = baseAlarm.copyWith(scheduleType: ScheduleType.always);
      expect(alarm.isScheduleActive(monday10am), isTrue);
      expect(alarm.isScheduleActive(tuesday10am), isTrue);
      expect(alarm.isScheduleActive(monday8pm), isTrue);
    });

    test('ScheduleType.specificDate is active only on that specific date', () {
      final Alarm alarm = baseAlarm.copyWith(
        scheduleType: ScheduleType.specificDate,
        scheduledDate: DateTime(2026, 8, 24),
      );
      expect(alarm.isScheduleActive(monday10am), isTrue);
      expect(alarm.isScheduleActive(tuesday10am), isFalse);
    });

    test('ScheduleType.repeating weekdays is active Mon-Fri, inactive Sat-Sun',
        () {
      final Alarm alarm = baseAlarm.copyWith(
        scheduleType: ScheduleType.repeating,
        repeatMode: RepeatMode.weekdays,
      );
      expect(alarm.isScheduleActive(monday10am), isTrue); // Monday

      final DateTime sunday = DateTime(2026, 8, 30, 10, 0);
      expect(alarm.isScheduleActive(sunday), isFalse);
    });

    test('ScheduleType.repeating custom days toggling', () {
      final Alarm alarm = baseAlarm.copyWith(
        scheduleType: ScheduleType.repeating,
        repeatMode: RepeatMode.custom,
        repeatDays: const <int>[2, 4], // Tue, Thu
      );
      expect(alarm.isScheduleActive(monday10am), isFalse); // Mon
      expect(alarm.isScheduleActive(tuesday10am), isTrue); // Tue
    });

    test('hasTimeWindow restricts active hours', () {
      final Alarm alarm = baseAlarm.copyWith(
        scheduleType: ScheduleType.always,
        hasTimeWindow: true,
        startTimeHour: 9,
        startTimeMinute: 0,
        endTimeHour: 17,
        endTimeMinute: 0,
      );
      expect(
        alarm.isScheduleActive(monday10am),
        isTrue,
      ); // 10:00 is within 09:00 - 17:00
      expect(alarm.isScheduleActive(monday8pm), isFalse); // 20:00 is outside
    });

    test('hasTimeWindow overnight handles late night range', () {
      final Alarm alarm = baseAlarm.copyWith(
        scheduleType: ScheduleType.always,
        hasTimeWindow: true,
        startTimeHour: 22, // 10 PM
        startTimeMinute: 0,
        endTimeHour: 6, // 6 AM next day
        endTimeMinute: 0,
      );
      final DateTime midnight = DateTime(2026, 8, 25, 0, 30);
      final DateTime afternoon = DateTime(2026, 8, 25, 14, 0);

      expect(alarm.isScheduleActive(midnight), isTrue);
      expect(alarm.isScheduleActive(afternoon), isFalse);
    });

    test(
        'Once triggered and stopped, repeat alarm is inactive for rest of the day',
        () {
      final Alarm alarm = baseAlarm.copyWith(
        scheduleType: ScheduleType.repeating,
        repeatMode: RepeatMode.daily,
        lastTriggeredAt: monday10am,
      );

      // On the same day (Monday), alarm should not fire again
      expect(alarm.isScheduleActive(monday10am), isFalse);
      expect(alarm.isScheduleActive(monday8pm), isFalse);

      // On next day (Tuesday), alarm is active again
      expect(alarm.isScheduleActive(tuesday10am), isTrue);
    });

    test(
        'Snoozed for today sets isSnoozedToday and disables isArmed until tomorrow',
        () {
      final DateTime now = DateTime.now();
      final DateTime tomorrow = DateTime(now.year, now.month, now.day + 1);
      final Alarm alarm = baseAlarm.copyWith(
        scheduleType: ScheduleType.repeating,
        repeatMode: RepeatMode.daily,
        state: AlarmState.snoozed,
        snoozeUntil: tomorrow,
      );

      expect(alarm.isSnoozedToday, isTrue);
      expect(AlarmStatus.of(alarm, Survey.paper).label, 'Snoozed today');
      expect(alarm.isArmed, isFalse);
    });
  });
}
