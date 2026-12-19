import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';
import 'package:geo_alarm/features/alarms/domain/geofence_evaluator.dart';

Alarm _alarm({
  String id = 'home',
  double radius = 500,
  DateTime? lastTriggeredAt,
  bool hasTimeWindow = false,
  ScheduleType scheduleType = ScheduleType.repeating,
  RepeatMode repeatMode = RepeatMode.daily,
}) =>
    Alarm(
      id: id,
      title: id,
      latitude: 0,
      longitude: 0,
      triggerDistance: radius,
      state: AlarmState.monitoring,
      createdAt: DateTime(2026),
      lastTriggeredAt: lastTriggeredAt,
      scheduleType: scheduleType,
      repeatMode: repeatMode,
      hasTimeWindow: hasTimeWindow,
      startTimeHour: hasTimeWindow ? 18 : null,
      startTimeMinute: hasTimeWindow ? 0 : null,
      endTimeHour: hasTimeWindow ? 19 : null,
      endTimeMinute: hasTimeWindow ? 0 : null,
    );

GeofenceDecision _at(
  GeofenceEvaluator evaluator,
  List<Alarm> armed,
  double distance, {
  double accuracy = 10,
}) =>
    evaluator.evaluate(armed, (_) => distance, accuracyMetres: accuracy);

void main() {
  group('GeofenceEvaluator', () {
    test('a never-triggered alarm rings as soon as the user is inside', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Alarm a = _alarm();
      final GeofenceDecision d = _at(g, <Alarm>[a], 100);
      expect(d.toRing?.id, 'home');
      expect(d.ringDistance, 100);
    });

    test('nothing rings while outside; nearest is still reported', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final GeofenceDecision d = _at(g, <Alarm>[_alarm()], 2000);
      expect(d.toRing, isNull);
      expect(d.nearest?.id, 'home');
      expect(d.nearestDistance, 2000);
    });

    test('boundary is inclusive (distance == radius rings)', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      expect(_at(g, <Alarm>[_alarm()], 500).toRing, isNotNull);
    });

    test(
        'REGRESSION: a re-armed daily alarm does not ring at midnight while '
        'the user is already inside', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Alarm a = _alarm(lastTriggeredAt: DateTime(2026, 1, 1, 19));
      // Service (re)starts / day rolls over with the user at home.
      expect(_at(g, <Alarm>[a], 50).toRing, isNull);
      expect(_at(g, <Alarm>[a], 50).toRing, isNull);
    });

    test('a re-armed alarm rings on a real arrival (exit then entry)', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Alarm a = _alarm(lastTriggeredAt: DateTime(2026, 1, 1, 19));
      expect(_at(g, <Alarm>[a], 50).toRing, isNull); // at home
      expect(_at(g, <Alarm>[a], 5000).toRing, isNull); // left
      expect(g.hasSeenOutside('home'), isTrue);
      expect(_at(g, <Alarm>[a], 80).toRing?.id, 'home'); // arrived back
    });

    test('ringing consumes the arrival: it needs a new exit to ring again', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Alarm a = _alarm(lastTriggeredAt: DateTime(2026, 1, 1, 19));
      _at(g, <Alarm>[a], 5000);
      expect(_at(g, <Alarm>[a], 80).toRing, isNotNull);
      expect(g.hasSeenOutside('home'), isFalse);
      expect(_at(g, <Alarm>[a], 80).toRing, isNull);
    });

    test('GPS jitter just outside the boundary is not treated as leaving', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Alarm a = _alarm(lastTriggeredAt: DateTime(2026, 1, 1, 19));
      // 520 m with 50 m accuracy: could still be inside -> not "left".
      _at(g, <Alarm>[a], 520, accuracy: 50);
      expect(g.hasSeenOutside('home'), isFalse);
      expect(_at(g, <Alarm>[a], 400).toRing, isNull);
    });

    test('time-window alarms keep presence semantics', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Alarm a = _alarm(
        id: 'gym',
        lastTriggeredAt: DateTime(2026, 1, 1, 18, 30),
        hasTimeWindow: true,
      );
      expect(_at(g, <Alarm>[a], 50).toRing?.id, 'gym');
    });

    test('the first eligible alarm in list order rings', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final List<Alarm> armed = <Alarm>[
        _alarm(id: 'a', lastTriggeredAt: DateTime(2026)), // not eligible
        _alarm(id: 'b'),
      ];
      expect(_at(g, armed, 10).toRing?.id, 'b');
    });

    test('NaN / negative accuracy is treated as zero', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Alarm a = _alarm(lastTriggeredAt: DateTime(2026));
      _at(g, <Alarm>[a], 600, accuracy: double.nan);
      expect(g.hasSeenOutside('home'), isTrue);
    });
  });

  group('Alarm.afterDismiss', () {
    final DateTime now = DateTime(2026, 3, 4, 8);

    test('repeating alarm stays enabled and goes back to monitoring', () {
      final Alarm a = _alarm().copyWith(state: AlarmState.ringing);
      final Alarm d = a.afterDismiss(now);
      expect(d.isEnabled, isTrue);
      expect(d.state, AlarmState.monitoring);
      expect(d.lastTriggeredAt, now);
      expect(d.isScheduleActive(now), isFalse); // done for today
      expect(d.isScheduleActive(now.add(const Duration(days: 1))), isTrue);
    });

    test('"repeating" with repeat mode once is treated as one-time', () {
      final Alarm a = _alarm(repeatMode: RepeatMode.once);
      final Alarm d = a.afterDismiss(now);
      expect(d.isEnabled, isFalse);
      expect(d.state, AlarmState.completed);
    });

    for (final ScheduleType type in <ScheduleType>[
      ScheduleType.always,
      ScheduleType.specificDate,
    ]) {
      test('$type alarm is completed and disabled', () {
        final Alarm d = _alarm(scheduleType: type).afterDismiss(now);
        expect(d.isEnabled, isFalse);
        expect(d.state, AlarmState.completed);
        expect(d.needsMonitoring, isFalse);
      });
    }
  });
}
