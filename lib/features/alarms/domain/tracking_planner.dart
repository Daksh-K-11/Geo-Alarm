import 'dart:math' as math;

/// How location is obtained.
///
///  * [gps]: satellite fix (PRIORITY_HIGH_ACCURACY). 3-10 m outdoors, the
///    only way to resolve small fences, and the expensive one.
///  * [balanced]: Wi-Fi / cell (PRIORITY_BALANCED_POWER_ACCURACY). Typically
///    20-150 m in towns and up to a few km in the countryside, at a small
///    fraction of the battery cost. Plenty while the nearest fence is far.
enum TrackingPower { gps, balanced }

/// What the monitor should ask the location provider for next.
class TrackingPlan {
  const TrackingPlan({
    required this.intervalSeconds,
    required this.power,
    required this.reason,
  });

  final int intervalSeconds;
  final TrackingPower power;

  /// Short human explanation, for diagnostics and the notification.
  final String reason;

  @override
  String toString() => 'TrackingPlan(${intervalSeconds}s, $power, $reason)';
}

/// Movement as the planner sees it.
class MotionState {
  const MotionState({
    required this.known,
    required this.speed,
    required this.recentPeak,
    required this.stillFor,
  });

  /// Nothing learned yet (fewer than two usable fixes).
  static const MotionState unknown = MotionState(
    known: false,
    speed: 0,
    recentPeak: 0,
    stillFor: Duration.zero,
  );

  final bool known;

  /// Current speed estimate, metres/second. Deliberately leans high: a
  /// late alarm is worse than a few extra fixes.
  final double speed;

  /// Highest speed seen in the last [MotionTracker.peakWindow]. A train
  /// waiting at a platform is "still", but it will be doing 25 m/s again in a
  /// minute; the peak keeps the planner from relaxing as if it were a desk.
  final double recentPeak;

  /// How long the device has been still. Zero while moving.
  final Duration stillFor;

  bool get moving => known && speed >= TrackingPlanner.movingSpeed;

  @override
  String toString() =>
      'MotionState(known: $known, speed: ${speed.toStringAsFixed(1)}, '
      'peak: ${recentPeak.toStringAsFixed(1)}, still: ${stillFor.inSeconds}s)';
}

/// Turns raw fixes into a [MotionState].
///
/// Speed comes from two sources and the higher wins:
///  * the fix's own Doppler speed, trusted only on a precise fix;
///  * displacement between fixes **minus the fixes' uncertainty**, so two
///    Wi-Fi fixes 80 m apart at the same desk do not read as walking.
class MotionTracker {
  static const Duration peakWindow = Duration(minutes: 10);

  double? _lastLat;
  double? _lastLon;
  double _lastAccuracy = 0;
  DateTime? _lastTime;

  double _speed = 0;
  double _peak = 0;
  DateTime? _peakAt;
  DateTime? _stillSince;
  int _fixes = 0;

  MotionState stateAt(DateTime now) {
    if (_fixes < 2) {
      return MotionState(
        known: false,
        speed: _speed,
        recentPeak: _speed,
        stillFor: Duration.zero,
      );
    }
    final bool peakFresh =
        _peakAt != null && now.difference(_peakAt!) <= peakWindow;
    return MotionState(
      known: true,
      speed: _speed,
      recentPeak: peakFresh ? math.max(_peak, _speed) : _speed,
      stillFor:
          _stillSince == null ? Duration.zero : now.difference(_stillSince!),
    );
  }

  /// Feeds a fix. [distance] measures metres between two coordinates.
  void add({
    required double latitude,
    required double longitude,
    required double accuracy,
    required double reportedSpeed,
    required DateTime time,
    required double Function(double lat1, double lon1, double lat2, double lon2)
        distance,
  }) {
    final double acc = _sane(accuracy, fallback: 100);
    double reported =
        reportedSpeed.isFinite && reportedSpeed > 0 ? reportedSpeed : 0;
    // Network fixes report 0 or garbage; only a precise fix's Doppler speed
    // is trusted.
    if (acc > 50) reported = 0;

    double derived = 0;
    final DateTime? lastTime = _lastTime;
    if (lastTime != null && _lastLat != null && _lastLon != null) {
      final double seconds = time.difference(lastTime).inMilliseconds / 1000;
      // Duplicate / out-of-order fix: keep the previous estimate.
      if (seconds < 2) return;
      final double moved = distance(_lastLat!, _lastLon!, latitude, longitude);
      // Whatever is within the combined uncertainty may be pure noise.
      final double noise = (acc + _lastAccuracy) / 2;
      derived = math.max(0, moved - noise) / seconds;
    }

    final double sample = math.max(reported, derived);
    if (_fixes == 0) {
      _speed = sample;
    } else if (sample >= _speed) {
      _speed = sample; // react to acceleration at once
    } else {
      _speed = _speed * 0.4 + sample * 0.6; // ease down
      if (_speed < 0.2) _speed = 0;
    }

    if (_speed >= _peak ||
        _peakAt == null ||
        time.difference(_peakAt!) > peakWindow) {
      _peak = _speed;
      _peakAt = time;
    }

    if (_speed < TrackingPlanner.movingSpeed) {
      _stillSince ??= time;
    } else {
      _stillSince = null;
    }

    _lastLat = latitude;
    _lastLon = longitude;
    _lastAccuracy = acc;
    _lastTime = time;
    _fixes++;
  }

  static double _sane(double v, {required double fallback}) =>
      v.isFinite && v >= 0 ? v : fallback;
}

/// Chooses the next location interval and power level.
///
/// The idea is a **safety budget**: given how far the nearest fence edge is
/// (minus the fix's uncertainty) and the highest speed the device could
/// plausibly reach before the next fix, ask again when at most half of that
/// distance could have been used up. That guarantees at least two fixes
/// before any fence can be reached, whatever the scale:
///
///  * 300 km away on a highway       -> 10 min, Wi-Fi/cell;
///  * 20 km away at 30 m/s           -> ~4 min, Wi-Fi/cell;
///  * 1.5 km away at 30 m/s          -> ~19 s, GPS;
///  * 300 m from a 50 m fence on foot -> ~45 s, GPS, tightening to 5 s;
///  * at a desk 900 m from a fence for an hour -> minutes, Wi-Fi/cell.
///
/// GPS is used only where its precision matters: within [gpsZone] of a fence
/// edge, when the network fix is too coarse for the distance at hand, or to
/// confirm leaving a fence while moving.
class TrackingPlanner {
  const TrackingPlanner();

  /// Below this the device counts as still (m/s, ~2 km/h).
  static const double movingSpeed = 0.6;

  static const int minSeconds = 5;

  /// Lets a fast approach to a tiny fence take a fix every couple of seconds
  /// (50 m fence at 30 m/s is crossed in ~3 s).
  static const int burstSeconds = 2;
  static const int maxSeconds = 600;

  /// Fence-edge distance inside which GPS is used.
  static const double gpsZone = 2500;

  /// A settled device (still for [settledAfter]) may stay on Wi-Fi/cell this
  /// close to a fence: when it starts moving, the next network fix shows it
  /// and the planner switches back to GPS.
  static const double settledGpsZone = 400;
  static const Duration settledAfter = Duration(minutes: 10);

  /// Speed assumed when nothing is known yet (~29 km/h).
  static const double unknownSpeed = 8;

  /// Worst-case speed to plan for until the next fix.
  double assumedSpeed(MotionState m) {
    if (!m.known) return unknownSpeed;
    if (m.moving) return math.max(m.speed * 1.3, m.speed + 2);
    final double floor = m.stillFor < const Duration(minutes: 2)
        ? 4
        : m.stillFor < settledAfter
            ? 3
            : 2;
    return math.max(floor, m.recentPeak * 1.2);
  }

  /// [gapMetres]: distance to the nearest fence edge that could still ring on
  /// entry (infinite when there is none). [accuracyMetres]: the last fix's
  /// uncertainty. [networkAccuracyMetres]: typical Wi-Fi/cell accuracy seen
  /// here, so the GPS/network decision does not flip-flop with each fix.
  /// [waitingForExit]: some armed alarm contains the device and can only ring
  /// again after it has been left.
  TrackingPlan plan({
    required double gapMetres,
    required double accuracyMetres,
    required MotionState motion,
    bool waitingForExit = false,
    double networkAccuracyMetres = 150,
  }) {
    final double acc = accuracyMetres.isFinite && accuracyMetres >= 0
        ? math.min(accuracyMetres, 5000)
        : 100;
    final bool settled =
        motion.known && !motion.moving && motion.stillFor >= settledAfter;

    int seconds = maxSeconds;
    TrackingPower power = TrackingPower.balanced;
    String reason = 'no fence ahead';

    if (gapMetres.isFinite) {
      final double edge = math.max(0, gapMetres - acc);
      final double v = assumedSpeed(motion);
      final int floor = edge < 500 && v > 12 ? burstSeconds : minSeconds;
      // Rounded down: rounding up could spend more than half the gap.
      seconds = (edge / v / 2).floor().clamp(floor, maxSeconds);

      final double netAcc = math.max(networkAccuracyMetres, 20);
      final double networkOkBeyond =
          math.max(settled ? settledGpsZone : gpsZone, 4 * netAcc);
      power =
          edge > networkOkBeyond ? TrackingPower.balanced : TrackingPower.gps;
      reason = settled
          ? 'settled'
          : motion.moving
              ? 'moving'
              : 'still';
    }

    if (waitingForExit) {
      // Leaving is bookkeeping, not urgent, but it must be seen precisely
      // enough for a small fence: GPS while moving, cheap while still.
      final int exitSeconds = motion.moving ? 30 : (settled ? 300 : 60);
      if (exitSeconds < seconds) {
        seconds = exitSeconds;
        reason = 'waiting to leave';
      }
      if (motion.moving) power = TrackingPower.gps;
    }

    return TrackingPlan(intervalSeconds: seconds, power: power, reason: reason);
  }
}
