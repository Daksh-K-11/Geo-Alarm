import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';

Alarm _alarm({
  bool enabled = true,
  AlarmState state = AlarmState.monitoring,
  DateTime? snoozeUntil,
}) =>
    Alarm(
      id: 'test',
      title: 'Test',
      latitude: 12.9716,
      longitude: 77.5946,
      isEnabled: enabled,
      state: state,
      snoozeUntil: snoozeUntil,
      createdAt: DateTime(2026),
    );

void main() {
  group('Alarm.isArmed', () {
    test('a disabled alarm is never armed', () {
      expect(_alarm(enabled: false).isArmed, isFalse);
    });

    test('a completed alarm is never armed', () {
      expect(_alarm(state: AlarmState.completed).isArmed, isFalse);
    });

    test('a snoozed alarm is not armed until the snooze expires', () {
      final Alarm snoozed = _alarm(
        snoozeUntil: DateTime.now().add(const Duration(minutes: 5)),
      );
      expect(snoozed.isArmed, isFalse);

      final Alarm expired = _alarm(
        snoozeUntil: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      expect(expired.isArmed, isTrue);
    });

    test('a ringing alarm is not armed to prevent re-trigger loops', () {
      expect(_alarm(state: AlarmState.ringing).isArmed, isFalse);
    });
  });
}
