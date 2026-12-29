import 'dart:typed_data';

import 'app_trigger.dart';
import 'sleep_state.dart';
import 'wake_alarm.dart';

/// The native side: rings alarms and reminders, records nights, plays soundscapes.
///
/// It works without Flutter, so this is a remote control: commands go in, and
/// [watch] delivers a fresh snapshot after every change.
abstract interface class SleepEngine {
  Stream<SleepSnapshot> watch();
  Future<void> restore();

  Future<void> saveAlarm(WakeAlarm alarm);
  Future<void> deleteAlarm(String id);
  Future<void> skipNext(String id);
  Future<void> saveSettings(SleepSettings settings);

  /// False when no snoozes are left.
  Future<bool> snooze();
  Future<void> stop();
  Future<void> stopSnoozed(String id);
  Future<void> confirmUp();

  /// Keeps the ring soft for a moment while a puzzle is being solved.
  Future<void> quiet(Duration time);
  Stream<void> shakes();

  Future<void> startTracking({required bool sound});
  Future<void> stopTracking();

  /// Raw recordings waiting to be analysed; [forgetNight] when stored.
  Future<List<Map<String, dynamic>>> finishedNights();
  Future<void> forgetNight(String id);
  Future<void> deleteClips(String id);

  /// Deletes one sound clip of a night.
  Future<void> deleteClip(String path);

  /// Deletes the clips of nights that are no longer in the journal.
  Future<void> dropOrphanClips(List<String> keep);

  /// [minutes] null keeps the running timer, 0 plays without one.
  Future<void> playSound(Map<String, double> mix, {int? minutes});
  Future<void> stopSound();

  /// "tonight" when a widget or notification opened the app.
  Future<String?> takeLaunchAction();
  Future<void> eraseAll();

  /// Whether notifications may be read for app alarms; false takes it back.
  Future<void> setAppConsent({required bool agreed});

  /// Android's own switch for it. False if there is no such screen.
  Future<bool> openAppAccess();

  /// Apps in the launcher, only after consent; and one's icon as PNG.
  Future<List<InstalledApp>> installedApps();
  Future<Uint8List?> appIcon(String package);

  /// Of the notifications the app of [alarm] is showing right now: how many
  /// there are and how many would ring. Null if Android did not answer.
  Future<(int, int)?> tryAppAlarm(WakeAlarm alarm);
}
