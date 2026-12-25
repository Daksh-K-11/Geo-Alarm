import 'package:flutter/foundation.dart';

/// Order matters for the chart (top to bottom) but is never persisted as an
/// index: nights store the letter.
enum SleepStage {
  awake('A', 'Awake'),
  light('L', 'Light'),
  deep('D', 'Deep');

  const SleepStage(this.code, this.label);
  final String code;
  final String label;

  static SleepStage parse(String code) => values.firstWhere(
        (SleepStage s) => s.code == code,
        orElse: () => SleepStage.light,
      );
}

enum SoundKind {
  snore('Snoring'),
  talk('Talking'),
  noise('Noise');

  const SoundKind(this.label);
  final String label;

  static SoundKind parse(Object? name) =>
      values.asNameMap()[name] ?? SoundKind.noise;
}

/// 30 seconds of raw recording.
@immutable
class SleepEpoch {
  const SleepEpoch(this.at, this.activity, {this.db});
  final DateTime at;
  final double activity;
  final double? db;
}

@immutable
class SoundEvent {
  const SoundEvent({
    required this.at,
    required this.duration,
    required this.kind,
    this.peakDb = -40,
    this.clipPath,
  });

  factory SoundEvent.fromJson(Map<String, dynamic> j) => SoundEvent(
        at: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
        duration: Duration(milliseconds: (j['ms'] as num).toInt()),
        kind: SoundKind.parse(j['k']),
        peakDb: (j['db'] as num?)?.toDouble() ?? -40,
        clipPath: j['clip'] as String?,
      );

  final DateTime at;
  final Duration duration;
  final SoundKind kind;
  final double peakDb;
  final String? clipPath;

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': at.millisecondsSinceEpoch,
        'ms': duration.inMilliseconds,
        'k': kind.name,
        'db': peakDb.round(),
        if (clipPath != null) 'clip': clipPath,
      };
}

/// Where a night came from.
enum NightSource { tracked, manual, imported }

/// How much the stages can be trusted.
enum NightQuality {
  good,

  /// The phone felt no movement: probably on a table. Only the times count.
  noMovement,

  /// Entered or imported without a recording.
  timesOnly,
}

/// The minutes everything else is computed from.
@immutable
class NightTotals {
  const NightTotals({
    required this.inBed,
    required this.asleep,
    this.deep,
    this.light,
    this.awake = 0,
    this.latency = 0,
    this.awakenings = 0,
    this.snoring,
  });

  factory NightTotals.fromJson(Map<String, dynamic> j) {
    int? i(String k) => (j[k] as num?)?.toInt();
    return NightTotals(
      inBed: i('bed') ?? 0,
      asleep: i('asleep') ?? 0,
      deep: i('deep'),
      light: i('light'),
      awake: i('awake') ?? 0,
      latency: i('latency') ?? 0,
      awakenings: i('wakes') ?? 0,
      snoring: i('snore'),
    );
  }

  final int inBed;
  final int asleep;

  /// Null when the stages are unknown.
  final int? deep;
  final int? light;
  final int awake;

  /// Minutes until asleep.
  final int latency;
  final int awakenings;

  /// Null when the microphone was not used.
  final int? snoring;

  double get efficiency => inBed <= 0 ? 0 : (asleep / inBed).clamp(0, 1);
  double? get deepShare =>
      deep == null || asleep <= 0 ? null : (deep! / asleep).clamp(0, 1);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'bed': inBed,
        'asleep': asleep,
        if (deep != null) 'deep': deep,
        if (light != null) 'light': light,
        'awake': awake,
        'latency': latency,
        'wakes': awakenings,
        if (snoring != null) 'snore': snoring,
      };
}

/// One finished night.
@immutable
class SleepNight {
  const SleepNight({
    required this.id,
    required this.start,
    required this.end,
    required this.totals,
    this.source = NightSource.tracked,
    this.quality = NightQuality.good,
    this.rating = 0,
    this.tags = const <String>[],
    this.note = '',
    this.stages = const <SleepStage>[],
    this.movement = const <double>[],
    this.noise = const <double>[],
    this.sounds = const <SoundEvent>[],
  });

  /// [detail] is loaded separately from the database for lists.
  factory SleepNight.fromParts({
    required String id,
    required DateTime start,
    required DateTime end,
    required Map<String, dynamic> summary,
    Map<String, dynamic> detail = const <String, dynamic>{},
  }) {
    List<double> numbers(String key) => <double>[
          for (final Object? v in detail[key] as List<dynamic>? ?? const [])
            (v! as num).toDouble(),
        ];
    return SleepNight(
      id: id,
      start: start,
      end: end,
      totals: NightTotals.fromJson(
        summary['totals'] as Map<String, dynamic>? ?? const {},
      ),
      source: NightSource.values.asNameMap()[summary['source']] ??
          NightSource.tracked,
      quality: NightQuality.values.asNameMap()[summary['quality']] ??
          NightQuality.good,
      rating: (summary['rating'] as num?)?.toInt() ?? 0,
      tags: <String>[
        for (final Object? t in summary['tags'] as List<dynamic>? ?? const [])
          '$t',
      ],
      note: summary['note'] as String? ?? '',
      stages: <SleepStage>[
        for (final String c in (detail['stages'] as String? ?? '').split(''))
          if (c.isNotEmpty) SleepStage.parse(c),
      ],
      movement: numbers('movement'),
      noise: numbers('noise'),
      sounds: <SoundEvent>[
        for (final Object? s in detail['sounds'] as List<dynamic>? ?? const [])
          SoundEvent.fromJson(s! as Map<String, dynamic>),
      ],
    );
  }

  final String id;
  final DateTime start;
  final DateTime end;
  final NightTotals totals;
  final NightSource source;
  final NightQuality quality;

  /// 1..5 as rated in the morning, 0 = not rated.
  final int rating;
  final List<String> tags;
  final String note;

  /// One entry per minute from [start]; empty if unknown.
  final List<SleepStage> stages;
  final List<double> movement;

  /// dB relative to full scale, per minute.
  final List<double> noise;
  final List<SoundEvent> sounds;

  /// Short sleeps in the daytime are naps: they repay debt but say nothing
  /// about rhythm.
  bool get isNap =>
      totals.asleep < 180 &&
      end.difference(start).inMinutes < 240 &&
      middle.hour >= 9 &&
      middle.hour < 21;

  DateTime get middle => start.add(end.difference(start) ~/ 2);

  /// The calendar day this sleep belongs to: the day it ended.
  DateTime get day => DateTime(end.year, end.month, end.day);

  Map<String, dynamic> summaryJson() => <String, dynamic>{
        'totals': totals.toJson(),
        'source': source.name,
        'quality': quality.name,
        'rating': rating,
        'tags': tags,
        'note': note,
      };

  Map<String, dynamic> detailJson() => <String, dynamic>{
        'stages': stages.map((SleepStage s) => s.code).join(),
        'movement': movement.map((double v) => _round(v)).toList(),
        'noise': noise.map((double v) => v.round()).toList(),
        'sounds': sounds.map((SoundEvent s) => s.toJson()).toList(),
      };

  static double _round(double v) => (v * 10).round() / 10;

  SleepNight copyWith({
    DateTime? start,
    DateTime? end,
    NightTotals? totals,
    int? rating,
    List<String>? tags,
    String? note,
    List<SleepStage>? stages,
    List<double>? movement,
    List<double>? noise,
    List<SoundEvent>? sounds,
  }) =>
      SleepNight(
        id: id,
        start: start ?? this.start,
        end: end ?? this.end,
        totals: totals ?? this.totals,
        source: source,
        quality: quality,
        rating: rating ?? this.rating,
        tags: tags ?? this.tags,
        note: note ?? this.note,
        stages: stages ?? this.stages,
        movement: movement ?? this.movement,
        noise: noise ?? this.noise,
        sounds: sounds ?? this.sounds,
      );
}

String nightsLabel(int n) => n == 1 ? '1 night' : '$n nights';

/// `7 h 05`, `45 min`.
String durationLabel(int minutes) {
  final int m = minutes.abs();
  if (m < 60) return '$m min';
  return '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${(m % 60).toString().padLeft(2, '0')}'}';
}
