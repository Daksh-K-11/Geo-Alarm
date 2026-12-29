import 'package:flutter/foundation.dart';

import '../../../core/utils/time_format.dart';
import '../../alarms/domain/alarm_enums.dart';
import 'app_trigger.dart';

/// What has to be done before a wake alarm can be stopped.
enum WakePuzzle {
  none('Off', 'Hold to stop'),
  math('Sums', 'Solve sums'),
  memory('Memory', 'Repeat a pattern of tiles'),
  sheep('Sheep', 'Count the sheep in the field'),
  typing('Typing', 'Type a sentence exactly'),
  shake('Shake', 'Shake the phone hard');

  const WakePuzzle(this.label, this.about);
  final String label;
  final String about;

  static WakePuzzle parse(Object? name) =>
      values.asNameMap()[name] ?? WakePuzzle.none;
}

/// What an alarm is for. Only [wake] has anything to do with sleep.
enum AlarmKind {
  wake,
  alarm,
  reminder,

  /// Set off by a notification of another app, never at a time.
  app;

  static AlarmKind parse(Object? name) =>
      values.asNameMap()[name] ?? AlarmKind.wake;
}

/// Where an alarm is heard.
enum RingOutput {
  speaker('Out loud', 'Rings on the speaker, even with earphones in.'),
  earphones(
    'Earphones',
    'With earphones connected, only you hear it. Without them it rings out '
        'loud.',
  ),
  earphonesOnly(
    'Earphones only',
    'Never on the speaker. Without earphones it only vibrates and shows on '
        'the screen.',
  );

  const RingOutput(this.label, this.about);
  final String label;
  final String about;

  static RingOutput parse(Object? name) =>
      values.asNameMap()[name] ?? RingOutput.speaker;
}

/// A wake alarm, a nap, a plain alarm, a reminder, or an alarm set off by
/// another app (places have their own [Alarm] model).
///
/// Stored as JSON by the native engine, which reads the same keys: see
/// `WakeAlarm` in SleepStore.kt before renaming anything here.
@immutable
class WakeAlarm {
  const WakeAlarm({
    required this.id,
    required this.hour,
    required this.minute,
    this.kind = AlarmKind.wake,
    this.note = '',
    this.date,
    this.output = RingOutput.speaker,
    this.insist = false,
    this.label = '',
    this.enabled = true,
    this.days = const <int>{},
    this.dateMillis,
    this.nap = false,
    this.skipUntil = 0,
    this.smartMinutes = 30,
    this.smartOnly = false,
    this.toneSource = RingtoneSource.bundled,
    this.toneName = 'Chime',
    this.tonePath = 'assets/sounds/chime.wav',
    this.rampSeconds = 60,
    this.volume = 80,
    this.vibration = VibrationPreset.long,
    this.snoozeMinutes = 9,
    this.maxSnoozes = 3,
    this.puzzle = WakePuzzle.none,
    this.puzzleLevel = 1,
    this.wakeCheck = false,
    this.sunrise = true,
    this.nextAt,
    this.snoozedUntil,
    this.trigger,
    this.rangAt,
    this.appMissing = false,
  });

  /// A new alarm with sensible choices for its [kind].
  factory WakeAlarm.fresh(AlarmKind kind, String id, DateTime now) {
    final DateTime soon = now.add(const Duration(hours: 1));
    return switch (kind) {
      AlarmKind.wake => WakeAlarm(id: id, hour: 7, minute: 0),
      AlarmKind.alarm => WakeAlarm(
          id: id,
          kind: kind,
          hour: soon.hour,
          minute: 0,
          smartMinutes: 0,
          sunrise: false,
          toneName: 'Classic',
          tonePath: 'assets/sounds/classic.wav',
          rampSeconds: 0,
          snoozeMinutes: 10,
        ),
      AlarmKind.reminder => WakeAlarm(
          id: id,
          kind: kind,
          hour: soon.hour,
          minute: 0,
          smartMinutes: 0,
          sunrise: false,
          rampSeconds: 0,
          volume: 60,
          vibration: VibrationPreset.short,
          snoozeMinutes: 10,
          maxSnoozes: 5,
        ),
      AlarmKind.app => WakeAlarm(
          id: id,
          kind: kind,
          hour: 0,
          minute: 0,
          smartMinutes: 0,
          sunrise: false,
          toneName: 'Classic',
          tonePath: 'assets/sounds/classic.wav',
          rampSeconds: 0,
          snoozeMinutes: 5,
          trigger: const AppTrigger(),
        ),
    };
  }

  factory WakeAlarm.fromJson(Map<String, dynamic> j) {
    int integer(String key, int fallback) =>
        (j[key] as num?)?.toInt() ?? fallback;
    DateTime? moment(String key) {
      final int ms = integer(key, 0);
      return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    }

    final String id = j['id'] as String;
    if (id.isEmpty) throw const FormatException('alarm without an id');
    final AlarmKind kind = AlarmKind.parse(j['kind']);
    return WakeAlarm(
      id: id,
      kind: kind,
      trigger: kind == AlarmKind.app
          ? AppTrigger.fromJson(j['trigger'] as Map<String, dynamic>)
          : null,
      rangAt: moment('rangAt'),
      appMissing: j['missing'] as bool? ?? false,
      note: j['note'] as String? ?? '',
      date: _parseDate(j['date']),
      output: RingOutput.parse(j['output']),
      insist: j['insist'] as bool? ?? false,
      hour: integer('hour', 7).clamp(0, 23),
      minute: integer('minute', 0).clamp(0, 59),
      label: j['label'] as String? ?? '',
      enabled: j['enabled'] as bool? ?? true,
      days: <int>{
        for (final Object? d in j['days'] as List<dynamic>? ?? const [])
          if (d is num && d >= 1 && d <= 7) d.toInt(),
      },
      dateMillis: (j['dateMillis'] as num?)?.toInt(),
      nap: j['nap'] as bool? ?? false,
      skipUntil: integer('skipUntil', 0),
      smartMinutes: integer('smartMinutes', 0),
      smartOnly: j['smartOnly'] as bool? ?? false,
      toneSource: _sources[j['toneSource']] ?? RingtoneSource.bundled,
      toneName: j['toneName'] as String? ?? 'Chime',
      // Classic was an .mp3 before it was synthesised.
      tonePath: (j['tonePath'] as String?)
          ?.replaceFirst('sounds/classic.mp3', 'sounds/classic.wav'),
      rampSeconds: integer('rampSeconds', 60),
      volume: integer('volume', 80).clamp(10, 100),
      vibration: VibrationPreset.values.asNameMap()[j['vibrationName']] ??
          VibrationPreset.long,
      snoozeMinutes: integer('snoozeMinutes', 9),
      maxSnoozes: integer('maxSnoozes', 3),
      puzzle: WakePuzzle.parse(j['puzzle']),
      puzzleLevel: integer('puzzleLevel', 1).clamp(0, 2),
      wakeCheck: j['wakeCheck'] as bool? ?? false,
      sunrise: j['sunrise'] as bool? ?? true,
      nextAt: moment('nextAt'),
      snoozedUntil: moment('snoozedUntil'),
    );
  }

  static const Map<String, RingtoneSource> _sources = <String, RingtoneSource>{
    'bundled': RingtoneSource.bundled,
    'device': RingtoneSource.deviceDefault,
    'file': RingtoneSource.customFile,
    'none': RingtoneSource.none,
  };

  /// Strict: `DateTime.parse` would turn 2026-02-31 into the 3rd of March.
  static DateTime? _parseDate(Object? raw) {
    final DateTime? d = raw is String ? DateTime.tryParse(raw) : null;
    return d == null || isoDateLabel(d) != raw
        ? null
        : DateTime(d.year, d.month, d.day);
  }

  final String id;
  final AlarmKind kind;

  /// Shown under the label while it rings (alarms and reminders).
  final String note;

  /// Rings once, on this day. Only without [days].
  final DateTime? date;
  final RingOutput output;

  /// A reminder that snoozes itself until somebody presses Done.
  final bool insist;
  final int hour;
  final int minute;
  final String label;
  final bool enabled;

  /// ISO weekdays, 1 = Monday. Empty = rings once.
  final Set<int> days;

  /// Naps ring at a moment, not at a time of day.
  final int? dateMillis;
  final bool nap;

  /// Occurrences up to this moment are skipped (epoch ms).
  final int skipUntil;

  /// While sleep is tracked, may ring this many minutes early if the sleeper
  /// is stirring anyway. 0 = exactly on time.
  final int smartMinutes;

  /// Stays silent if light sleep never came. Rings on time all the same when
  /// the night was not watched: see `SmartWake` in SleepDetector.kt.
  final bool smartOnly;

  bool get onlyInLightSleep => isWake && smartMinutes > 0 && smartOnly;

  final RingtoneSource toneSource;
  final String toneName;
  final String? tonePath;
  final int rampSeconds;
  final int volume;
  final VibrationPreset vibration;
  final int snoozeMinutes;
  final int maxSnoozes;
  final WakePuzzle puzzle;

  /// 0 easy, 1 medium, 2 hard.
  final int puzzleLevel;

  /// Ask "still up?" five minutes later, and ring again without an answer.
  final bool wakeCheck;

  /// The ring screen brightens like a sunrise.
  final bool sunrise;

  /// Filled in by the engine; never written back.
  final DateTime? nextAt;
  final DateTime? snoozedUntil;

  /// Only and always for [AlarmKind.app].
  final AppTrigger? trigger;

  /// Filled in by the engine for app alarms: when it last rang, and whether
  /// its app is no longer on the phone.
  final DateTime? rangAt;
  final bool appMissing;

  bool get isWake => kind == AlarmKind.wake;
  bool get isReminder => kind == AlarmKind.reminder;
  bool get isApp => kind == AlarmKind.app;
  bool get repeats => days.isNotEmpty && dateMillis == null && date == null;

  /// What to call it when it has no label.
  String get title => label.isNotEmpty
      ? label
      : switch (kind) {
          AlarmKind.wake => nap ? 'Nap' : 'Wake alarm',
          AlarmKind.alarm => 'Alarm',
          AlarmKind.reminder => 'Reminder',
          AlarmKind.app => trigger?.name ?? 'App alarm',
        };

  /// Switching on an alarm whose day has passed makes it ring at the next
  /// such time instead of never.
  WakeAlarm switched({required bool on, required DateTime now}) {
    final WakeAlarm a = copyWith(enabled: on, skipUntil: 0);
    return on && a.date != null && a.nextRing(now) == null
        ? a.copyWith(date: () => null)
        : a;
  }

  bool get isSkipping => (nextAt != null) && skipUntil > 0 && repeats;
  String get time => clockLabel(hour, minute);

  static const List<String> dayNames = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<String> _months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// `Thu 25 Dec`, with the year when it is not [now]'s.
  static String dateLabel(DateTime d, DateTime now) =>
      '${dayNames[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}'
      '${d.year == now.year ? '' : ' ${d.year}'}';

  String get daysLabel {
    if (date != null) return dateLabel(date!, DateTime.now());
    if (days.isEmpty) return 'Once';
    if (days.length == 7) return 'Every day';
    if (setEquals(days, const <int>{1, 2, 3, 4, 5})) return 'Weekdays';
    if (setEquals(days, const <int>{6, 7})) return 'Weekends';
    final List<int> sorted = days.toList()..sort();
    return sorted.map((int d) => dayNames[d - 1]).join(' ');
  }

  /// First ring strictly after [after]; the Dart twin of `WakeTime.next` in
  /// Kotlin, used to preview an alarm that is still being edited.
  DateTime? nextRing(DateTime after) {
    if (isApp) return null;
    if (dateMillis != null) {
      final DateTime at = DateTime.fromMillisecondsSinceEpoch(dateMillis!);
      return at.isAfter(after) ? at : null;
    }
    if (date case final DateTime d) {
      final DateTime at = DateTime(d.year, d.month, d.day, hour, minute);
      return at.isAfter(after) ? at : null;
    }
    for (int i = 0; i <= 8; i++) {
      final DateTime at =
          DateTime(after.year, after.month, after.day + i, hour, minute);
      if (!at.isAfter(after)) continue;
      if (days.isEmpty || days.contains(at.weekday)) return at;
    }
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind.name,
        if (note.isNotEmpty) 'note': note,
        if (date != null) 'date': isoDateLabel(date!),
        'output': output.name,
        'insist': insist,
        'hour': hour,
        'minute': minute,
        'label': label,
        'enabled': enabled,
        'days': days.toList()..sort(),
        if (dateMillis != null) 'dateMillis': dateMillis,
        'nap': nap,
        'skipUntil': skipUntil,
        'smartMinutes': smartMinutes,
        'smartOnly': smartOnly,
        'toneSource': _sources.entries
            .firstWhere(
              (MapEntry<String, RingtoneSource> e) => e.value == toneSource,
            )
            .key,
        'toneName': toneName,
        if (tonePath != null) 'tonePath': tonePath,
        'rampSeconds': rampSeconds,
        'volume': volume,
        'vibrationName': vibration.name,
        'vibration': vibration.pattern,
        'snoozeMinutes': snoozeMinutes,
        'maxSnoozes': maxSnoozes,
        'puzzle': puzzle.name,
        'puzzleLevel': puzzleLevel,
        'wakeCheck': wakeCheck,
        'sunrise': sunrise,
        if (trigger != null) 'trigger': trigger!.toJson(),
      };

  WakeAlarm copyWith({
    String? id,
    String? note,
    DateTime? Function()? date,
    RingOutput? output,
    bool? insist,
    int? hour,
    int? minute,
    String? label,
    bool? enabled,
    Set<int>? days,
    int? skipUntil,
    int? smartMinutes,
    bool? smartOnly,
    int? rampSeconds,
    int? volume,
    VibrationPreset? vibration,
    int? snoozeMinutes,
    int? maxSnoozes,
    WakePuzzle? puzzle,
    int? puzzleLevel,
    bool? wakeCheck,
    bool? sunrise,
    AppTrigger? trigger,
    (RingtoneSource, String, String?)? tone,
  }) =>
      WakeAlarm(
        id: id ?? this.id,
        kind: kind,
        note: note ?? this.note,
        date: date == null ? this.date : date(),
        output: output ?? this.output,
        insist: insist ?? this.insist,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
        label: label ?? this.label,
        enabled: enabled ?? this.enabled,
        days: days ?? this.days,
        dateMillis: dateMillis,
        nap: nap,
        skipUntil: skipUntil ?? this.skipUntil,
        smartMinutes: smartMinutes ?? this.smartMinutes,
        smartOnly: smartOnly ?? this.smartOnly,
        toneSource: tone == null ? toneSource : tone.$1,
        toneName: tone == null ? toneName : tone.$2,
        tonePath: tone == null ? tonePath : tone.$3,
        rampSeconds: rampSeconds ?? this.rampSeconds,
        volume: volume ?? this.volume,
        vibration: vibration ?? this.vibration,
        snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
        maxSnoozes: maxSnoozes ?? this.maxSnoozes,
        puzzle: puzzle ?? this.puzzle,
        puzzleLevel: puzzleLevel ?? this.puzzleLevel,
        wakeCheck: wakeCheck ?? this.wakeCheck,
        sunrise: sunrise ?? this.sunrise,
        nextAt: nextAt,
        snoozedUntil: snoozedUntil,
        trigger: trigger ?? this.trigger,
        rangAt: rangAt,
        appMissing: appMissing,
      );

  WakeAlarm withTone(RingtoneSource source, String name, String? path) =>
      copyWith(tone: (source, name, path));
}
