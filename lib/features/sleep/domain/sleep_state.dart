import 'package:flutter/foundation.dart';

import 'app_trigger.dart';
import 'wake_alarm.dart';

/// Preferences of the sleep side (kept by the native engine, which needs them
/// while Flutter is not running).
@immutable
class SleepSettings {
  const SleepSettings({
    this.goalMinutes = 480,
    this.bedtimeReminder = true,
    this.bedtimeLead = 30,
    this.trackSound = false,
    this.keepClips = true,
    this.clipDays = 30,
    this.snoreNudge = false,
    this.fadeOnSleep = true,
    this.ringMinutes = 10,
  });

  factory SleepSettings.fromJson(Map<String, dynamic> j) {
    const SleepSettings d = SleepSettings();
    int integer(String key, int fallback) =>
        (j[key] as num?)?.toInt() ?? fallback;
    return SleepSettings(
      goalMinutes: integer('goalMinutes', d.goalMinutes).clamp(240, 720),
      bedtimeReminder: j['bedtimeReminder'] as bool? ?? d.bedtimeReminder,
      bedtimeLead: integer('bedtimeLead', d.bedtimeLead),
      trackSound: j['trackSound'] as bool? ?? d.trackSound,
      keepClips: j['keepClips'] as bool? ?? d.keepClips,
      clipDays: integer('clipDays', d.clipDays),
      snoreNudge: j['snoreNudge'] as bool? ?? d.snoreNudge,
      fadeOnSleep: j['fadeOnSleep'] as bool? ?? d.fadeOnSleep,
      ringMinutes: integer('ringMinutes', d.ringMinutes),
    );
  }

  final int goalMinutes;
  final bool bedtimeReminder;
  final int bedtimeLead;

  /// Use the microphone at night (snoring, talking). Off until asked for.
  final bool trackSound;
  final bool keepClips;

  /// Sound clips are deleted after this many days.
  final int clipDays;
  final bool snoreNudge;
  final bool fadeOnSleep;
  final int ringMinutes;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'goalMinutes': goalMinutes,
        'bedtimeReminder': bedtimeReminder,
        'bedtimeLead': bedtimeLead,
        'trackSound': trackSound,
        'keepClips': keepClips,
        'clipDays': clipDays,
        'snoreNudge': snoreNudge,
        'fadeOnSleep': fadeOnSleep,
        'ringMinutes': ringMinutes,
      };

  SleepSettings copyWith({
    int? goalMinutes,
    bool? bedtimeReminder,
    int? bedtimeLead,
    bool? trackSound,
    bool? keepClips,
    int? clipDays,
    bool? snoreNudge,
    bool? fadeOnSleep,
    int? ringMinutes,
  }) =>
      SleepSettings(
        goalMinutes: goalMinutes ?? this.goalMinutes,
        bedtimeReminder: bedtimeReminder ?? this.bedtimeReminder,
        bedtimeLead: bedtimeLead ?? this.bedtimeLead,
        trackSound: trackSound ?? this.trackSound,
        keepClips: keepClips ?? this.keepClips,
        clipDays: clipDays ?? this.clipDays,
        snoreNudge: snoreNudge ?? this.snoreNudge,
        fadeOnSleep: fadeOnSleep ?? this.fadeOnSleep,
        ringMinutes: ringMinutes ?? this.ringMinutes,
      );
}

/// The alarm or reminder that is ringing now.
@immutable
class RingState {
  const RingState({
    required this.alarm,
    required this.snoozesUsed,
    required this.startedAt,
  });

  final WakeAlarm alarm;
  final int snoozesUsed;
  final DateTime startedAt;

  int get snoozesLeft => (alarm.maxSnoozes - snoozesUsed).clamp(0, 99);
}

/// A snoozed ring, waiting to ring again.
@immutable
class SnoozeState {
  const SnoozeState({required this.alarm, required this.until});
  final WakeAlarm alarm;
  final DateTime until;
}

/// The night being recorded.
@immutable
class TrackingState {
  const TrackingState({
    required this.startedAt,
    this.running = true,
    this.asleep = false,
    this.listening = false,
    this.activity = const <double>[],
  });

  final DateTime startedAt;

  /// False if Android stopped the recorder (it is restarted when possible).
  final bool running;
  final bool asleep;
  final bool listening;

  /// Movement per 30 s, newest last.
  final List<double> activity;
}

/// The soundscape playing now.
@immutable
class SoundState {
  const SoundState({required this.mix, this.endsAt, this.fading = false});
  final Map<String, double> mix;
  final DateTime? endsAt;
  final bool fading;
}

/// Everything the native engine knows, as one immutable snapshot.
@immutable
class SleepSnapshot {
  const SleepSnapshot({
    this.alarms = const <WakeAlarm>[],
    this.snoozes = const <SnoozeState>[],
    this.settings = const SleepSettings(),
    this.ring,
    this.tracking,
    this.sound,
    this.checkAsked = false,
    this.silenced = false,
    this.exact = true,
    this.appAccess = const AppAccess(),
  });

  factory SleepSnapshot.fromJson(Map<String, dynamic> j) {
    DateTime at(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch((ms as num?)?.toInt() ?? 0);
    Map<String, dynamic>? map(Object? o) =>
        o is Map<String, dynamic> ? o : null;
    WakeAlarm alarm(Object? o) =>
        WakeAlarm.fromJson(o! as Map<String, dynamic>);

    final Map<String, dynamic>? ring = map(j['ring']);
    final Map<String, dynamic>? tracking = map(j['tracking']);
    final Map<String, dynamic>? sound = map(j['sound']);
    final int soundEnds = (sound?['endsAt'] as num?)?.toInt() ?? 0;
    return SleepSnapshot(
      alarms: <WakeAlarm>[
        // One unreadable alarm must not hide the others.
        for (final Object? a in j['alarms'] as List<dynamic>? ?? const [])
          if (_tryAlarm(a) case final WakeAlarm w) w,
      ],
      snoozes: <SnoozeState>[
        for (final Object? s in j['snoozes'] as List<dynamic>? ?? const [])
          if (map(s) case final Map<String, dynamic> m)
            SnoozeState(alarm: alarm(m['alarm']), until: at(m['until'])),
      ],
      settings: SleepSettings.fromJson(map(j['settings']) ?? const {}),
      ring: ring == null
          ? null
          : RingState(
              alarm: alarm(ring['alarm']),
              snoozesUsed: (ring['snoozes'] as num?)?.toInt() ?? 0,
              startedAt: at(ring['startedAt']),
            ),
      tracking: tracking == null
          ? null
          : TrackingState(
              startedAt: at(tracking['startedAt']),
              running: tracking['running'] as bool? ?? true,
              asleep: tracking['asleep'] as bool? ?? false,
              listening: tracking['listening'] as bool? ?? false,
              activity: <double>[
                for (final Object? v
                    in tracking['activity'] as List<dynamic>? ?? const [])
                  (v! as num).toDouble(),
              ],
            ),
      sound: sound == null
          ? null
          : SoundState(
              mix: <String, double>{
                for (final MapEntry<String, dynamic> e
                    in (map(sound['mix']) ?? const {}).entries)
                  e.key: (e.value as num).toDouble(),
              },
              endsAt: soundEnds > 0 ? at(soundEnds) : null,
              fading: sound['fading'] as bool? ?? false,
            ),
      checkAsked: map(j['check'])?['asked'] as bool? ?? false,
      silenced: j['silenced'] as bool? ?? false,
      exact: j['exact'] as bool? ?? true,
      appAccess: AppAccess(
        supported: map(j['appAccess'])?['supported'] as bool? ?? true,
        granted: map(j['appAccess'])?['granted'] as bool? ?? false,
        consent: map(j['appAccess'])?['consent'] as bool? ?? false,
      ),
    );
  }

  static WakeAlarm? _tryAlarm(Object? raw) {
    try {
      return WakeAlarm.fromJson(raw! as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  final List<WakeAlarm> alarms;
  final List<SnoozeState> snoozes;
  final SleepSettings settings;
  final RingState? ring;
  final TrackingState? tracking;
  final SoundState? sound;

  /// "Still up?" is waiting for an answer.
  final bool checkAsked;

  /// Do Not Disturb is on "Total silence", which mutes alarms as well.
  final bool silenced;

  /// Android lets the app ring at an exact minute.
  final bool exact;

  final AppAccess appAccess;

  /// Alarms and reminders, without anything to do with sleep.
  List<WakeAlarm> ofKind(AlarmKind kind) => <WakeAlarm>[
        for (final WakeAlarm a in alarms)
          if (a.kind == kind && !a.nap) a,
      ];

  /// The next wake alarm: what tonight is planned around. Naps, plain alarms
  /// and reminders are shown on their own.
  WakeAlarm? get next {
    WakeAlarm? best;
    for (final WakeAlarm a in alarms) {
      if (!a.isWake || a.nap || a.nextAt == null) continue;
      if (best == null || a.nextAt!.isBefore(best.nextAt!)) best = a;
    }
    return best;
  }
}
