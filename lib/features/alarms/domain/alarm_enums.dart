/// Enumerations shared by the domain model, the Isar entity and the UI.
///
/// These are persisted by Isar with `@enumerated`, so **never reorder or
/// remove** existing values: append new ones at the end.
library;

/// How often an alarm re-arms itself.
enum RepeatMode {
  once,
  daily,
  weekdays,
  weekends,
  custom;

  String get label => switch (this) {
        RepeatMode.once => 'One time',
        RepeatMode.daily => 'Daily (Every day)',
        RepeatMode.weekdays => 'Weekdays (Mon – Fri)',
        RepeatMode.weekends => 'Weekends (Sat & Sun)',
        RepeatMode.custom => 'Custom days',
      };

  String get subtitle => switch (this) {
        RepeatMode.once => 'Rings once',
        RepeatMode.daily => 'Mon through Sun',
        RepeatMode.weekdays => 'Monday to Friday',
        RepeatMode.weekends => 'Saturday & Sunday',
        RepeatMode.custom => 'Choose specific days',
      };

  bool get isRecurring => this != RepeatMode.once;
}

/// Mode of scheduling for an alarm.
enum ScheduleType {
  always,
  specificDate,
  repeating;

  String get label => switch (this) {
        ScheduleType.always => 'Once',
        ScheduleType.specificDate => 'Specific date',
        ScheduleType.repeating => 'Repeating days',
      };
}

/// Lifecycle of a single alarm.
enum AlarmState {
  /// Saved but disabled.
  idle,

  /// Enabled and being watched by the foreground service.
  monitoring,

  /// Currently ringing.
  ringing,

  /// Temporarily muted; will re-arm at `snoozeUntil`.
  snoozed,

  /// One-time alarm that has already fired and been dismissed.
  completed;

  String get label => switch (this) {
        AlarmState.idle => 'Off',
        AlarmState.monitoring => 'Monitoring',
        AlarmState.ringing => 'Ringing',
        AlarmState.snoozed => 'Snoozed',
        AlarmState.completed => 'Completed',
      };
}

/// Where the ringtone comes from.
enum RingtoneSource { deviceDefault, bundled, customFile, none }

/// Vibration presets. The raw millisecond patterns live in
/// [VibrationPreset.pattern] so the service layer stays dumb.
enum VibrationPreset {
  none,
  short,
  long,
  heartbeat,
  sos,
  continuous;

  String get label => switch (this) {
        VibrationPreset.none => 'Silent',
        VibrationPreset.short => 'Short',
        VibrationPreset.long => 'Long',
        VibrationPreset.heartbeat => 'Heartbeat',
        VibrationPreset.sos => 'SOS',
        VibrationPreset.continuous => 'Continuous',
      };

  /// `[wait, vibrate, wait, vibrate, ...]` in milliseconds.
  List<int> get pattern => switch (this) {
        VibrationPreset.none => const <int>[],
        VibrationPreset.short => const <int>[0, 200, 400],
        VibrationPreset.long => const <int>[0, 800, 600],
        VibrationPreset.heartbeat => const <int>[0, 120, 120, 120, 900],
        VibrationPreset.sos => const <int>[
            0, 200, 150, 200, 150, 200, 350, //
            600, 150, 600, 150, 600, 350, //
            200, 150, 200, 150, 200, 1200,
          ],
        VibrationPreset.continuous => const <int>[0, 2000, 150],
      };
}
