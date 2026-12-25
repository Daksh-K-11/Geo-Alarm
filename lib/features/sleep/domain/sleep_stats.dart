import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'sleep_night.dart';

/// One line of the score, so the number is never a mystery.
@immutable
class ScorePart {
  const ScorePart(this.label, this.points, this.max, this.detail);
  final String label;
  final int points;
  final int max;
  final String detail;
}

@immutable
class SleepScore {
  const SleepScore(this.value, this.parts);

  /// 0..100.
  final int value;
  final List<ScorePart> parts;

  String get word => value >= 85
      ? 'Excellent'
      : value >= 70
          ? 'Good'
          : value >= 50
              ? 'Fair'
              : 'Poor';
}

/// How nights with a tag differ from nights without it.
@immutable
class TagEffect {
  const TagEffect(this.tag, this.nights, this.scoreDelta, this.minutesDelta);
  final String tag;
  final int nights;
  final double scoreDelta;
  final double minutesDelta;
}

/// Everything the trends page shows for a period.
@immutable
class SleepTrends {
  const SleepTrends({
    required this.nights,
    required this.averageAsleep,
    required this.averageScore,
    required this.averageEfficiency,
    required this.averageDeepShare,
    required this.averageSnoring,
    required this.bedtime,
    required this.wakeTime,
    required this.irregularity,
    required this.socialJetlag,
    required this.tags,
  });

  final int nights;
  final double averageAsleep;
  final double averageScore;
  final double averageEfficiency;
  final double? averageDeepShare;
  final double? averageSnoring;

  /// Minutes after midnight, averaged around the clock.
  final int? bedtime;
  final int? wakeTime;

  /// How much mid-sleep wanders from night to night, minutes.
  final double? irregularity;

  /// Weekend mid-sleep minus weekday mid-sleep, minutes.
  final double? socialJetlag;
  final List<TagEffect> tags;
}

class SleepStats {
  const SleepStats._();

  static const int debtDays = 14;

  /// Scores [night] against [goalMinutes]. Parts that are not known (no
  /// stages, too few earlier nights) are left out rather than guessed, and
  /// the rest is scaled to 100.
  static SleepScore score(
    SleepNight night,
    int goalMinutes, {
    List<SleepNight> earlier = const <SleepNight>[],
  }) {
    final NightTotals t = night.totals;
    final List<ScorePart> parts = <ScorePart>[];

    // Full marks from the goal up; oversleeping by hours costs a little.
    final double ratio = t.asleep / goalMinutes;
    final double duration = ratio >= 1
        ? 1 - ((ratio - 1.25).clamp(0, 0.5) * 0.6)
        : ((ratio - 0.4) / 0.6).clamp(0, 1).toDouble();
    parts.add(
      ScorePart(
        'Duration',
        (duration * 40).round(),
        40,
        '${durationLabel(t.asleep)} of ${durationLabel(goalMinutes)}',
      ),
    );

    if (night.quality == NightQuality.good) {
      parts.add(
        ScorePart(
          'Efficiency',
          (((t.efficiency - 0.6) / 0.3).clamp(0, 1) * 20).round(),
          20,
          '${(t.efficiency * 100).round()} % of the time in bed asleep',
        ),
      );
      final double? deep = t.deepShare;
      if (deep != null) {
        parts.add(
          ScorePart(
            'Deep sleep',
            ((deep / 0.18).clamp(0, 1) * 15).round(),
            15,
            '${(deep * 100).round()} %, estimated',
          ),
        );
      }
      final double perHour = t.awakenings / math.max(1, t.asleep / 60);
      parts.add(
        ScorePart(
          'Unbroken',
          ((1 - (perHour / 0.8).clamp(0, 1)) * 10).round(),
          10,
          t.awakenings == 0
              ? 'No long awakenings'
              : '${t.awakenings} long ${t.awakenings == 1 ? 'awakening' : 'awakenings'}',
        ),
      );
    }

    final List<SleepNight> before = earlier
        .where(
          (SleepNight n) =>
              !n.isNap &&
              n.id != night.id &&
              n.end.isBefore(night.end) &&
              night.end.difference(n.end).inDays <= 7,
        )
        .toList();
    if (!night.isNap && before.length >= 3) {
      final int usual = circularMean(before.map((SleepNight n) => _mid(n)))!;
      final int off = clockGap(_mid(night), usual).abs();
      parts.add(
        ScorePart(
          'Rhythm',
          ((1 - ((off - 20) / 100).clamp(0, 1)) * 15).round(),
          15,
          off < 20
              ? 'Right on your usual time'
              : '$off min off your usual time',
        ),
      );
    }

    final int got = parts.fold(0, (int a, ScorePart p) => a + p.points);
    final int most = parts.fold(0, (int a, ScorePart p) => a + p.max);
    return SleepScore((got * 100 / most).round(), parts);
  }

  /// Sleep owed over the last [debtDays] days, minutes. Only days with data
  /// count (an untracked night is unknown, not sleepless). Extra sleep pays
  /// debt back but cannot be banked.
  static int debt(List<SleepNight> nights, int goalMinutes, DateTime now) {
    final DateTime from = DateTime(now.year, now.month, now.day - debtDays + 1);
    final Map<DateTime, int> perDay = <DateTime, int>{};
    for (final SleepNight n in nights) {
      if (n.day.isBefore(from) || n.end.isAfter(now)) continue;
      perDay[n.day] = (perDay[n.day] ?? 0) + n.totals.asleep;
    }
    int owed = 0;
    for (final DateTime d in perDay.keys.toList()..sort()) {
      owed = math.max(0, owed + goalMinutes - perDay[d]!);
    }
    return owed;
  }

  static SleepTrends trends(List<SleepNight> all, int goalMinutes) {
    final List<SleepNight> nights =
        all.where((SleepNight n) => !n.isNap).toList();
    final List<SleepNight> staged =
        nights.where((SleepNight n) => n.quality == NightQuality.good).toList();
    final List<SleepNight> heard =
        nights.where((SleepNight n) => n.totals.snoring != null).toList();
    final List<int> mids = nights.map(_mid).toList();
    final int? mean = circularMean(mids);
    double? irregularity;
    if (nights.length >= 3 && mean != null) {
      irregularity = math.sqrt(
        average(mids.map((int m) => math.pow(clockGap(m, mean), 2).toDouble())),
      );
    }
    // A night ending on Saturday or Sunday morning is a free night.
    bool free(SleepNight n) => n.end.weekday >= DateTime.saturday;
    final List<int> freeMids = nights.where(free).map(_mid).toList();
    final List<int> workMids =
        nights.where((SleepNight n) => !free(n)).map(_mid).toList();

    return SleepTrends(
      nights: nights.length,
      averageAsleep:
          average(nights.map((SleepNight n) => n.totals.asleep.toDouble())),
      averageScore: average(
        nights.map(
          (SleepNight n) =>
              score(n, goalMinutes, earlier: nights).value.toDouble(),
        ),
      ),
      averageEfficiency:
          average(staged.map((SleepNight n) => n.totals.efficiency)),
      averageDeepShare: staged.isEmpty
          ? null
          : average(staged.map((SleepNight n) => n.totals.deepShare ?? 0)),
      averageSnoring: heard.isEmpty
          ? null
          : average(heard.map((SleepNight n) => n.totals.snoring!.toDouble())),
      bedtime: circularMean(nights.map((SleepNight n) => _clock(n.start))),
      wakeTime: circularMean(nights.map((SleepNight n) => _clock(n.end))),
      irregularity: irregularity,
      socialJetlag: freeMids.length >= 2 && workMids.length >= 3
          ? clockGap(circularMean(freeMids)!, circularMean(workMids)!)
              .toDouble()
          : null,
      tags: tagEffects(nights, goalMinutes),
    );
  }

  /// Needs three nights on each side; fewer would be noise dressed as advice.
  static List<TagEffect> tagEffects(List<SleepNight> nights, int goalMinutes) {
    final Set<String> tags = <String>{
      for (final SleepNight n in nights) ...n.tags,
    };
    final List<TagEffect> out = <TagEffect>[];
    double scoreOf(Iterable<SleepNight> of) => average(
          of.map((SleepNight n) => score(n, goalMinutes).value.toDouble()),
        );
    double sleepOf(Iterable<SleepNight> of) =>
        average(of.map((SleepNight n) => n.totals.asleep.toDouble()));
    for (final String tag in tags) {
      final List<SleepNight> yes =
          nights.where((SleepNight n) => n.tags.contains(tag)).toList();
      final List<SleepNight> no =
          nights.where((SleepNight n) => !n.tags.contains(tag)).toList();
      if (yes.length < 3 || no.length < 3) continue;
      out.add(
        TagEffect(
          tag,
          yes.length,
          scoreOf(yes) - scoreOf(no),
          sleepOf(yes) - sleepOf(no),
        ),
      );
    }
    out.sort(
      (TagEffect a, TagEffect b) =>
          b.scoreDelta.abs().compareTo(a.scoreDelta.abs()),
    );
    return out;
  }

  /// Plain-language observations, most useful first.
  static List<String> advice(SleepTrends t, int debtMinutes, int goalMinutes) {
    final List<String> out = <String>[];
    if (t.nights < 3) return out;
    final double short = goalMinutes - t.averageAsleep;
    if (debtMinutes >= 120) {
      out.add(
        'You are ${durationLabel(debtMinutes)} behind over two weeks. Going to '
        'bed 30 minutes earlier pays it back more gently than one long lie-in.',
      );
    } else if (short >= 30) {
      out.add(
        'You average ${durationLabel(short.round())} less than your goal. Move '
        'bedtime, or set a goal you can keep.',
      );
    }
    if ((t.irregularity ?? 0) > 60) {
      out.add(
        'Your sleep shifts by about ${t.irregularity!.round()} minutes from '
        'night to night. A steady wake-up time helps most.',
      );
    }
    if ((t.socialJetlag ?? 0) > 60) {
      out.add(
        'Weekends run ${durationLabel(t.socialJetlag!.round())} later than '
        'weekdays. That feels like flying across time zones every Monday.',
      );
    }
    if (t.averageEfficiency > 0 && t.averageEfficiency < 0.82) {
      out.add(
        'You lie awake for a good part of the night. Going to bed only when '
        'sleepy can help.',
      );
    }
    if ((t.averageSnoring ?? 0) >= 45) {
      out.add(
        'Snoring takes up ${t.averageSnoring!.round()} minutes a night. If you '
        'also feel tired in the day, it is worth telling a doctor.',
      );
    }
    if (out.isEmpty) out.add('Steady and sufficient. Keep doing this.');
    return out;
  }

  // ------------------------------------------------------------- helpers ----

  static double average(Iterable<double> values) {
    if (values.isEmpty) return 0;
    return values.reduce((double a, double b) => a + b) / values.length;
  }

  static int _clock(DateTime t) => t.hour * 60 + t.minute;
  static int _mid(SleepNight n) => _clock(n.middle);

  /// Signed distance from [b] to [a] around the clock, -720..720 minutes.
  static int clockGap(int a, int b) => (a - b + 720) % 1440 - 720;

  /// Mean time of day: 23:30 and 00:30 average to midnight, not noon.
  static int? circularMean(Iterable<int> minutes) {
    if (minutes.isEmpty) return null;
    double x = 0;
    double y = 0;
    for (final int m in minutes) {
      final double a = m / 1440 * 2 * math.pi;
      x += math.cos(a);
      y += math.sin(a);
    }
    if (x.abs() < 1e-9 && y.abs() < 1e-9) return minutes.first;
    return (math.atan2(y, x) / (2 * math.pi) * 1440).round() % 1440;
  }
}
