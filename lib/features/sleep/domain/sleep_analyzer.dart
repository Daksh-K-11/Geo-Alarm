import 'dart:math' as math;

import 'sleep_night.dart';

/// Turns a night's recording into stages and totals.
///
/// Movement-based (actigraphy): good at telling sleep from lying awake, only
/// an estimate for deep versus light, and blind to REM, which needs brain or
/// heart data. The app therefore shows three stages and never claims REM.
class SleepAnalyzer {
  const SleepAnalyzer._();

  /// A minute this active, on the night's own scale, means awake.
  static const double _wake = 0.32;

  /// Movement that is certainly real, in the recorder's units per 30 s.
  static const double _stir = 0.25;

  static SleepNight analyse({
    required String id,
    required DateTime start,
    required DateTime end,
    required List<SleepEpoch> epochs,
    List<SoundEvent> sounds = const <SoundEvent>[],
  }) {
    final int minutes = math.max(1, end.difference(start).inMinutes);
    final List<double> movement = List<double>.filled(minutes, 0);
    final List<bool> known = List<bool>.filled(minutes, false);
    final List<double> dbSum = List<double>.filled(minutes, 0);
    final List<int> dbCount = List<int>.filled(minutes, 0);
    int stirring = 0;
    for (final SleepEpoch e in epochs) {
      // An epoch is written at its end: it describes the 30 s before.
      final int m = e.at
              .subtract(const Duration(seconds: 15))
              .difference(start)
              .inSeconds ~/
          60;
      if (m < 0 || m >= minutes) continue;
      movement[m] += e.activity;
      known[m] = true;
      if (e.activity >= _stir) stirring++;
      if (e.db != null) {
        dbSum[m] += e.db!;
        dbCount[m]++;
      }
    }
    final bool heard = dbCount.any((int c) => c > 0);
    final List<double> noise = <double>[
      if (heard)
        for (int i = 0; i < minutes; i++)
          dbCount[i] == 0 ? -90 : dbSum[i] / dbCount[i],
    ];

    // Hardly any movement all night is not a perfect sleeper, it is a phone
    // on the bedside table. Do not invent stages from it.
    final double hours = epochs.length / 120;
    if (epochs.isEmpty || stirring < math.max(3, hours * 1.5)) {
      return SleepNight(
        id: id,
        start: start,
        end: end,
        quality: NightQuality.noMovement,
        movement: movement,
        noise: noise,
        sounds: sounds,
        totals: NightTotals(
          inBed: minutes,
          asleep: minutes,
          snoring: heard ? snoreMinutes(sounds) : null,
        ),
      );
    }

    final List<SleepStage> stages = _stage(movement, known);
    return SleepNight(
      id: id,
      start: start,
      end: end,
      stages: stages,
      movement: movement,
      noise: noise,
      sounds: sounds,
      totals: totalsOf(stages, heard ? snoreMinutes(sounds) : null),
    );
  }

  static List<SleepStage> _stage(List<double> movement, List<bool> known) {
    final int n = movement.length;
    final double scale = _scale(movement);
    final List<double> x = <double>[
      for (final double v in movement) math.min(1, v / scale),
    ];

    // 1. Sleep or wake: a weighted window around each minute, so one turn in
    // bed is not an awakening but a restless stretch is.
    const List<double> w = <double>[.06, .08, .14, .34, .16, .12, .10];
    final List<bool> awake = List<bool>.generate(n, (int i) {
      double d = 0;
      for (int k = 0; k < w.length; k++) {
        final int j = i + k - 3;
        if (j >= 0 && j < n) d += w[k] * x[j];
      }
      return d > _wake;
    });

    // 2. Falling asleep = the first ten calm minutes in a row.
    int onset = n;
    int calm = 0;
    for (int i = 0; i < n; i++) {
      calm = awake[i] || x[i] > 0.35 ? 0 : calm + 1;
      if (calm == 10) {
        onset = i - 9;
        break;
      }
    }
    if (onset == n) return List<SleepStage>.filled(n, SleepStage.awake);

    // 3. Awakenings shorter than three minutes are arousals, not wake-ups.
    for (int i = onset; i < n;) {
      if (!awake[i]) {
        i++;
        continue;
      }
      int j = i;
      while (j < n && awake[j]) {
        j++;
      }
      if (j - i < 3 && j < n) awake.fillRange(i, j, false);
      i = j;
    }

    final List<SleepStage> out = List<SleepStage>.generate(
      n,
      (int i) => i < onset || awake[i] ? SleepStage.awake : SleepStage.light,
    );

    // 4. Deep sleep: long still stretches. Physiology limits it: it takes a
    // few minutes to reach, comes in blocks, and fades out over the night, so
    // a merely quiet morning is not counted as deep.
    int i = onset;
    while (i < n) {
      if (out[i] != SleepStage.light || x[i] > 0.12 || !known[i]) {
        i++;
        continue;
      }
      int j = i;
      while (j < n && out[j] == SleepStage.light && x[j] <= 0.12 && known[j]) {
        j++;
      }
      final double hour = (i - onset) / 60;
      final int most = hour < 3 ? 45 : (hour < 5 ? 25 : 12);
      const int descend = 8;
      // A stretch longer than a sleep cycle holds one block per cycle.
      for (int from = i; from < j; from += 90) {
        final int to = math.min(j, from + 90);
        final int deep = math.min(most, to - from - descend);
        if (deep >= 8) {
          out.fillRange(from + descend, from + descend + deep, SleepStage.deep);
        }
      }
      i = j;
    }
    return out;
  }

  /// What counts as "a lot" of movement tonight. Mattress, phone and sleeper
  /// differ, so it is the night's own 95th percentile, within sane bounds.
  static double _scale(List<double> movement) {
    final List<double> active = movement.where((double v) => v > _stir).toList()
      ..sort();
    if (active.isEmpty) return 6;
    final double p95 = active[((active.length - 1) * 0.95).round()];
    return p95.clamp(6, 30);
  }

  static NightTotals totalsOf(List<SleepStage> stages, int? snoring) {
    int deep = 0;
    int light = 0;
    int awake = 0;
    int wakes = 0;
    int latency = 0;
    bool slept = false;
    SleepStage? previous;
    for (final SleepStage s in stages) {
      switch (s) {
        case SleepStage.deep:
          deep++;
        case SleepStage.light:
          light++;
        case SleepStage.awake:
          awake++;
          if (!slept) latency++;
          if (slept && previous != SleepStage.awake) wakes++;
      }
      if (s != SleepStage.awake) slept = true;
      previous = s;
    }
    // Waking up for good in the morning is not an awakening.
    if (slept && previous == SleepStage.awake) wakes = math.max(0, wakes - 1);
    return NightTotals(
      inBed: stages.length,
      asleep: deep + light,
      deep: deep,
      light: light,
      awake: awake,
      latency: latency,
      awakenings: wakes,
      snoring: snoring,
    );
  }

  static int snoreMinutes(List<SoundEvent> sounds) =>
      (sounds.where((SoundEvent s) => s.kind == SoundKind.snore).fold<int>(
                    0,
                    (int sum, SoundEvent s) => sum + s.duration.inSeconds,
                  ) /
              60)
          .round();

  /// Moves the start or end of a night, cutting or keeping what was recorded.
  /// Time added beyond the recording counts as awake.
  static SleepNight retime(SleepNight night, DateTime start, DateTime end) {
    final int minutes = math.max(1, end.difference(start).inMinutes);
    if (night.stages.isEmpty) {
      return night.copyWith(
        start: start,
        end: end,
        totals: NightTotals(
          inBed: minutes,
          asleep: minutes,
          snoring: night.totals.snoring,
        ),
      );
    }
    final int shift = start.difference(night.start).inMinutes;
    List<T> cut<T>(List<T> of, T fill) => of.isEmpty
        ? of
        : List<T>.generate(minutes, (int i) {
            final int j = i + shift;
            return j >= 0 && j < of.length ? of[j] : fill;
          });
    final List<SleepStage> stages = cut(night.stages, SleepStage.awake);
    return night.copyWith(
      start: start,
      end: end,
      stages: stages,
      movement: cut(night.movement, 0),
      noise: cut(night.noise, -90),
      totals: totalsOf(stages, night.totals.snoring),
    );
  }
}
