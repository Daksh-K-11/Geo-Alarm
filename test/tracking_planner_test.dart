import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/utils/distance_utils.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';
import 'package:geo_alarm/features/alarms/domain/geofence_evaluator.dart';
import 'package:geo_alarm/features/alarms/domain/tracking_planner.dart';

const TrackingPlanner planner = TrackingPlanner();

MotionState moving(double speed) => MotionState(
      known: true,
      speed: speed,
      recentPeak: speed,
      stillFor: Duration.zero,
    );

MotionState still(Duration forHowLong, {double peak = 0}) => MotionState(
      known: true,
      speed: 0,
      recentPeak: peak,
      stillFor: forHowLong,
    );

TrackingPlan plan(
  double gap,
  MotionState motion, {
  double accuracy = 10,
  bool waiting = false,
  double network = 150,
}) =>
    planner.plan(
      gapMetres: gap,
      accuracyMetres: accuracy,
      motion: motion,
      waitingForExit: waiting,
      networkAccuracyMetres: network,
    );

Alarm alarm(String id, {double radius = 500, DateTime? lastTriggeredAt}) =>
    Alarm(
      id: id,
      title: id,
      latitude: 0,
      longitude: 0,
      triggerDistance: radius,
      state: AlarmState.monitoring,
      createdAt: DateTime(2026),
      lastTriggeredAt: lastTriggeredAt,
      scheduleType: ScheduleType.repeating,
      repeatMode: RepeatMode.daily,
    );

void main() {
  group('TrackingPlanner: interval scales with distance and speed', () {
    test('very far, at highway speed: slow and on Wi-Fi/cell', () {
      final TrackingPlan p = plan(300000, moving(33));
      expect(p.intervalSeconds, TrackingPlanner.maxSeconds);
      expect(p.power, TrackingPower.balanced);
    });

    test('20 km at 30 m/s: minutes, still on Wi-Fi/cell', () {
      final TrackingPlan p = plan(20000, moving(30), accuracy: 60);
      expect(p.intervalSeconds, inInclusiveRange(200, 300));
      expect(p.power, TrackingPower.balanced);
    });

    test('1.5 km at 30 m/s: GPS within about 20 s', () {
      final TrackingPlan p = plan(1500, moving(30));
      expect(p.power, TrackingPower.gps);
      expect(p.intervalSeconds, inInclusiveRange(15, 22));
    });

    test('an approach always leaves two fixes before the edge', () {
      for (final double gap in <double>[100, 400, 1000, 5000, 40000]) {
        for (final double v in <double>[1.4, 5, 15, 33]) {
          final TrackingPlan p = plan(gap, moving(v));
          final double worstCase = planner.assumedSpeed(moving(v));
          // Distance coverable before the next fix is at most half the gap,
          // except where the interval floor takes over.
          final bool atFloor = p.intervalSeconds <= TrackingPlanner.minSeconds;
          expect(
            atFloor || worstCase * p.intervalSeconds <= (gap - 10) / 2 + 1,
            isTrue,
            reason: 'gap $gap, speed $v -> $p',
          );
        }
      }
    });

    test('a fast approach to a tiny fence fixes every couple of seconds', () {
      final TrackingPlan p = plan(60, moving(30));
      expect(p.intervalSeconds, TrackingPlanner.burstSeconds);
      expect(p.power, TrackingPower.gps);
    });

    test('walking toward a 50 m fence from 300 m tightens as it nears', () {
      final int far = plan(300, moving(1.4)).intervalSeconds;
      final int near = plan(60, moving(1.4)).intervalSeconds;
      expect(far, greaterThan(near));
      // ~7 s: at most ~24 m walked of the 50 m left to the edge.
      expect(near, inInclusiveRange(TrackingPlanner.minSeconds, 10));
    });

    test('nothing is known yet: plans for a moving vehicle', () {
      final TrackingPlan p = plan(2000, MotionState.unknown);
      expect(p.power, TrackingPower.gps);
      expect(p.intervalSeconds, lessThanOrEqualTo(125));
    });

    test('no fence that can ring: slowest rate on Wi-Fi/cell', () {
      final TrackingPlan p = plan(double.infinity, still(Duration.zero));
      expect(p.intervalSeconds, TrackingPlanner.maxSeconds);
      expect(p.power, TrackingPower.balanced);
    });
  });

  group('TrackingPlanner: staying still saves battery safely', () {
    test('at a desk 900 m from a fence for an hour: Wi-Fi/cell, minutes', () {
      final TrackingPlan p = plan(900, still(const Duration(hours: 1)));
      expect(p.power, TrackingPower.balanced);
      expect(p.intervalSeconds, greaterThanOrEqualTo(120));
    });

    test('a train stopped at a platform keeps its pace in mind', () {
      final TrackingPlan train =
          plan(3000, still(const Duration(seconds: 60), peak: 25));
      final TrackingPlan desk = plan(3000, still(const Duration(hours: 1)));
      expect(train.intervalSeconds, lessThan(desk.intervalSeconds));
      expect(train.intervalSeconds, lessThanOrEqualTo(60));
    });

    test('a coarse network fix pulls in GPS sooner', () {
      final TrackingPlan p = plan(3500, moving(10), network: 1500);
      expect(p.power, TrackingPower.gps);
    });
  });

  group('TrackingPlanner: waiting to leave a fence', () {
    test('settled inside: cheap and slow', () {
      final TrackingPlan p = plan(
        double.infinity,
        still(const Duration(hours: 2)),
        waiting: true,
      );
      expect(p.power, TrackingPower.balanced);
      expect(p.intervalSeconds, 300);
    });

    test('moving out: GPS so a small fence is seen being left', () {
      final TrackingPlan p = plan(double.infinity, moving(1.5), waiting: true);
      expect(p.power, TrackingPower.gps);
      expect(p.intervalSeconds, 30);
    });
  });

  group('MotionTracker', () {
    // Roughly 111 km per degree of latitude.
    double metresNorth(double m) => m / 111195;
    final DateTime t0 = DateTime(2026, 1, 1, 8);

    MotionTracker feed(
      List<(double north, double acc, int sec, double rep)> f,
    ) {
      final MotionTracker m = MotionTracker();
      for (final (double north, double acc, int sec, double rep) in f) {
        m.add(
          latitude: metresNorth(north),
          longitude: 0,
          accuracy: acc,
          reportedSpeed: rep,
          time: t0.add(Duration(seconds: sec)),
          distance: DistanceUtils.haversineMetres,
        );
      }
      return m;
    }

    test('Wi-Fi jitter at a desk is not mistaken for walking', () {
      final MotionTracker m = feed(<(double, double, int, double)>[
        (0, 80, 0, 0),
        (70, 80, 60, 0),
        (10, 80, 120, 0),
        (60, 80, 180, 0),
      ]);
      final MotionState s = m.stateAt(t0.add(const Duration(seconds: 180)));
      expect(s.known, isTrue);
      expect(s.moving, isFalse);
    });

    test('driving is detected from displacement', () {
      final MotionTracker m = feed(<(double, double, int, double)>[
        (0, 10, 0, 0),
        (300, 10, 20, 0),
      ]);
      final MotionState s = m.stateAt(t0.add(const Duration(seconds: 20)));
      expect(s.speed, closeTo(14, 1.5));
      expect(s.moving, isTrue);
    });

    test('speeding up is reflected at once, slowing down gradually', () {
      final MotionTracker m = feed(<(double, double, int, double)>[
        (0, 5, 0, 0),
        (200, 5, 10, 20),
        (210, 5, 20, 0),
      ]);
      final MotionState s = m.stateAt(t0.add(const Duration(seconds: 20)));
      expect(s.speed, greaterThan(2));
      expect(s.speed, lessThan(20));
      expect(s.recentPeak, greaterThanOrEqualTo(19));
    });

    test('stillness is timed and the peak expires after the window', () {
      final MotionTracker m = feed(<(double, double, int, double)>[
        (0, 5, 0, 0),
        (300, 5, 20, 0),
        (300, 5, 40, 0),
        (300, 5, 60, 0),
        (300, 5, 80, 0),
        (300, 5, 100, 0),
      ]);
      final MotionState soon = m.stateAt(t0.add(const Duration(seconds: 100)));
      expect(soon.moving, isFalse);
      expect(soon.recentPeak, greaterThan(10));
      final MotionState later = m.stateAt(t0.add(const Duration(minutes: 30)));
      expect(later.recentPeak, lessThan(1));
      expect(later.stillFor, greaterThan(const Duration(minutes: 25)));
    });

    test('a duplicate fix is ignored', () {
      final MotionTracker m = feed(<(double, double, int, double)>[
        (0, 5, 0, 0),
        (300, 5, 20, 0),
        (300, 5, 20, 0),
      ]);
      expect(
        m.stateAt(t0.add(const Duration(seconds: 20))).speed,
        closeTo(14, 1.5),
      );
    });
  });

  group('DistanceUtils.closestApproachMetres', () {
    test('a segment passing 30 m from the point', () {
      // East-west segment 30 m north of the point.
      const double north = 30 / 111195;
      final double d = DistanceUtils.closestApproachMetres(
        latA: north,
        lonA: -0.002,
        latB: north,
        lonB: 0.002,
        latC: 0,
        lonC: 0,
      );
      expect(d, closeTo(30, 0.5));
    });

    test('the closest point can be an end of the segment', () {
      final double d = DistanceUtils.closestApproachMetres(
        latA: 0.001,
        lonA: 0,
        latB: 0.002,
        lonB: 0,
        latC: 0,
        lonC: 0,
      );
      expect(d, closeTo(111.2, 0.5));
    });
  });

  group('GeofenceEvaluator: new rules', () {
    test('gap is to the nearest fence edge, not the nearest centre', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final Map<String, double> dist = <String, double>{
        'small': 2000,
        'big': 6000,
      };
      final GeofenceDecision d = g.evaluate(
        <Alarm>[alarm('small', radius: 50), alarm('big', radius: 5000)],
        (Alarm a) => dist[a.id]!,
      );
      expect(d.nearest?.id, 'small');
      expect(d.gapMetres, 1000); // the big fence's edge is closer
      expect(d.distances, dist);
    });

    test('an already-rung alarm we are inside is reported as waiting', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final GeofenceDecision d = g.evaluate(
        <Alarm>[alarm('home', lastTriggeredAt: DateTime(2026))],
        (_) => 100,
      );
      expect(d.toRing, isNull);
      expect(d.waitingForExit, <String>{'home'});
      expect(d.gapMetres, double.infinity);
    });

    test('a coarse inside reading waits for a better fix, then rings', () {
      DateTime now = DateTime(2026, 1, 1, 9);
      final GeofenceEvaluator g = GeofenceEvaluator(clock: () => now);
      final List<Alarm> armed = <Alarm>[alarm('stop', radius: 200)];

      GeofenceDecision d = g.evaluate(armed, (_) => 150, accuracyMetres: 1500);
      expect(d.toRing, isNull);
      expect(d.doubtful, <String>{'stop'});
      expect(d.gapMetres, 0);

      now = now.add(const Duration(seconds: 20));
      d = g.evaluate(armed, (_) => 150, accuracyMetres: 1500);
      expect(d.toRing, isNull);

      now = now.add(GeofenceEvaluator.doubtGrace);
      d = g.evaluate(armed, (_) => 150, accuracyMetres: 1500);
      expect(d.toRing?.id, 'stop');
    });

    test('a precise inside reading rings immediately', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final GeofenceDecision d = g.evaluate(
        <Alarm>[alarm('stop', radius: 200)],
        (_) => 150,
        accuracyMetres: 15,
      );
      expect(d.toRing?.id, 'stop');
    });

    test('passing through a small fence between two fixes rings', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final GeofenceDecision d = g.evaluate(
        <Alarm>[alarm('stop', radius: 50)],
        (_) => 120, // both fixes are outside ...
        accuracyMetres: 8,
        approachTo: (_) => 20, // ... but the path went through it
      );
      expect(d.toRing?.id, 'stop');
      expect(d.ringDistance, 20);
    });

    test('a path that missed the fence does not ring', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final GeofenceDecision d = g.evaluate(
        <Alarm>[alarm('stop', radius: 50)],
        (_) => 120,
        approachTo: (_) => 80,
      );
      expect(d.toRing, isNull);
    });

    test('a non-committing look does not use up an arrival', () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final List<Alarm> armed = <Alarm>[
        alarm('home', lastTriggeredAt: DateTime(2026)),
      ];
      g.evaluate(armed, (_) => 5000); // left: arrival now allowed
      expect(g.hasSeenOutside('home'), isTrue);

      final GeofenceDecision peek = g.evaluate(armed, (_) => 50, commit: false);
      expect(peek.toRing?.id, 'home');
      expect(g.hasSeenOutside('home'), isTrue); // still allowed

      expect(g.evaluate(armed, (_) => 50).toRing?.id, 'home');
      expect(g.hasSeenOutside('home'), isFalse); // consumed for real
    });

    test('two fences we are inside: one rings, the other keeps the gap at 0',
        () {
      final GeofenceEvaluator g = GeofenceEvaluator();
      final GeofenceDecision d = g.evaluate(
        <Alarm>[alarm('a'), alarm('b')],
        (_) => 10,
      );
      expect(d.toRing?.id, 'a');
      expect(d.gapMetres, 0);
    });
  });
}
