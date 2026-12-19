import 'dart:math' as math;

import 'alarm.dart';

/// Result of evaluating one location fix against the armed alarms.
class GeofenceDecision {
  const GeofenceDecision({
    this.toRing,
    this.ringDistance = 0,
    this.nearest,
    this.nearestDistance = double.infinity,
    this.gapMetres = double.infinity,
    this.waitingForExit = const <String>{},
    this.doubtful = const <String>{},
    this.distances = const <String, double>{},
  });

  /// The alarm that must ring now, if any.
  final Alarm? toRing;
  final double ringDistance;

  /// The closest armed alarm by distance to its centre (for display).
  final Alarm? nearest;
  final double nearestDistance;

  /// Distance to the nearest fence **edge** that can still ring by being
  /// entered; 0 while a ring is pending confirmation, infinite when none.
  /// This, not [nearestDistance], is what the tracking planner needs: a 5 km
  /// fence 6 km away is closer than a 50 m fence 2 km away.
  final double gapMetres;

  /// Alarms that contain the device but can only ring after it has left
  /// (arrival semantics, see [GeofenceEvaluator]).
  final Set<String> waitingForExit;

  /// Alarms that look inside on a fix too coarse to trust yet.
  final Set<String> doubtful;

  /// Metres from the fix to every armed alarm, by id.
  final Map<String, double> distances;
}

/// Decides which alarm rings for a given fix. Pure Dart, so it is unit tested.
///
/// **Arrival vs. presence.** A repeating alarm without a time window means
/// "ring when I *arrive* at this place". Evaluating it purely on presence made
/// a daily "Home" alarm ring at 00:00 every night while the user slept at home
/// (the alarm re-arms at midnight and the user is already inside the radius).
///
/// Rule implemented here:
///  * an alarm that has never rung ([Alarm.lastTriggeredAt] == null) rings as
///    soon as the user is inside its radius (including "create an alarm where
///    I already am");
///  * an alarm with a time window keeps presence semantics: the user chose
///    the hours explicitly (e.g. "remind me at the gym between 18:00-19:00");
///  * any other alarm that has already rung before must first be seen
///    confidently *outside* its radius, then inside again, i.e. a real
///    arrival.
///
/// **Coarse fixes.** A Wi-Fi/cell fix with 1.5 km uncertainty that happens to
/// land inside a 200 m fence is weak evidence. Such an alarm is held for up to
/// [doubtGrace] while a precise fix is fetched; if none better arrives it
/// rings anyway, because missing a stop is worse than an early alarm.
///
/// **Passing through.** At speed, a small fence can be crossed between two
/// fixes. When the caller supplies the closest approach of the path between
/// the previous and current fix, an alarm whose fence that path crossed rings
/// too.
///
/// **Distance snooze.** A snoozed alarm rings at its inner ring
/// ([Alarm.effectiveRadius]) with no exit needed: Snooze already said "ring
/// me again closer in".
///
/// "Seen outside" is remembered in memory for the life of the monitor. After a
/// reboot that means the user must leave and come back before such an alarm
/// can ring again, which is the safe direction for arrival semantics.
class GeofenceEvaluator {
  GeofenceEvaluator({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// How long an inside-but-coarse reading may wait for a better fix.
  static const Duration doubtGrace = Duration(seconds: 45);

  final Set<String> _seenOutside = <String>{};
  final Map<String, DateTime> _doubtSince = <String, DateTime>{};

  /// For tests / diagnostics.
  bool hasSeenOutside(String alarmId) => _seenOutside.contains(alarmId);

  /// A fix this precise is trusted to ring an alarm of [radius] metres.
  static bool preciseEnough(double accuracy, double radius) =>
      accuracy <= math.max(radius, 100);

  /// [distanceTo] returns the metres from the fix to an alarm.
  /// [accuracyMetres] is the fix's horizontal accuracy: an alarm only counts
  /// as "left" when the user is outside by more than the GPS uncertainty, so
  /// jitter around the boundary is not mistaken for an arrival.
  /// [approachTo] optionally returns the closest the path since the previous
  /// fix came to an alarm (null when there is no trustworthy path).
  /// With [commit] false nothing is remembered (no "seen outside", no
  /// consumed arrival): used for old readings that may not ring by
  /// themselves, so they cannot use up an arrival either.
  GeofenceDecision evaluate(
    List<Alarm> armed,
    double Function(Alarm alarm) distanceTo, {
    double accuracyMetres = 0,
    double? Function(Alarm alarm)? approachTo,
    bool commit = true,
  }) {
    final double accuracy =
        accuracyMetres.isNaN || accuracyMetres < 0 ? 0 : accuracyMetres;
    final DateTime now = _clock();
    final Set<String> seenOutside =
        commit ? _seenOutside : <String>{..._seenOutside};
    final Map<String, DateTime> doubtSince =
        commit ? _doubtSince : <String, DateTime>{..._doubtSince};

    Alarm? nearest;
    double nearestDistance = double.infinity;
    double gap = double.infinity;
    Alarm? toRing;
    double ringDistance = 0;
    final Set<String> waiting = <String>{};
    final Set<String> doubtful = <String>{};
    final Map<String, double> distances = <String, double>{};

    for (final Alarm alarm in armed) {
      final double distance = distanceTo(alarm);
      // While distance-snoozed, the inner ring is what rings.
      final double radius = alarm.effectiveRadius;
      distances[alarm.id] = distance;

      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = alarm;
      }

      // Eligibility is decided before this fix updates "seen outside": a fix
      // that passed through a fence and ended outside is still an arrival.
      final bool eligible = _isEligible(alarm, seenOutside);
      // "Left" is always judged against the full radius, so an expired snooze
      // cannot leave behind an exit that never happened.
      if (distance - accuracy > alarm.triggerDistance) {
        seenOutside.add(alarm.id);
      }

      final bool inside = distance <= radius;
      final double? approach = inside ? null : approachTo?.call(alarm);
      final bool passedThrough = approach != null && approach <= radius;

      if (!inside && !passedThrough) {
        doubtSince.remove(alarm.id);
        gap = math.min(gap, distance - radius);
        continue;
      }

      if (!eligible) {
        waiting.add(alarm.id);
        continue;
      }

      // Inside (or crossed), and allowed to ring.
      if (inside && !preciseEnough(accuracy, radius)) {
        final DateTime since = doubtSince.putIfAbsent(alarm.id, () => now);
        if (now.difference(since) < doubtGrace) {
          doubtful.add(alarm.id);
          gap = 0; // ask for a precise fix right away
          continue;
        }
      }

      if (toRing == null) {
        toRing = alarm;
        ringDistance = inside ? distance : approach!;
      } else {
        gap = 0; // another one is due as soon as this one is handled
      }
    }

    // Ringing consumes the arrival: the next ring needs a new exit + entry.
    if (toRing != null) {
      seenOutside.remove(toRing.id);
      doubtSince.remove(toRing.id);
    }

    return GeofenceDecision(
      toRing: toRing,
      ringDistance: ringDistance,
      nearest: nearest,
      nearestDistance: nearestDistance,
      gapMetres: gap,
      waitingForExit: waiting,
      doubtful: doubtful,
      distances: distances,
    );
  }

  static bool _isEligible(Alarm alarm, Set<String> seenOutside) {
    // Snooze was an explicit "ring me again closer in".
    if (alarm.isDistanceSnoozed) return true;
    if (alarm.lastTriggeredAt == null) return true;
    if (alarm.hasTimeWindow) return true;
    return seenOutside.contains(alarm.id);
  }
}
