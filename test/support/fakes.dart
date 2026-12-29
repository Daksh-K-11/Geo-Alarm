import 'dart:async';
import 'dart:typed_data';

import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_repository.dart';
import 'package:geo_alarm/features/settings/domain/app_settings.dart';
import 'package:geo_alarm/features/settings/domain/settings_repository.dart';
import 'package:geo_alarm/features/sleep/domain/app_trigger.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_engine.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_night.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_repository.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_state.dart';
import 'package:geo_alarm/features/sleep/domain/wake_alarm.dart';

/// In-memory stand-ins for the repositories, shared by the tests.
class MemoryAlarms implements AlarmRepository {
  final Map<String, Alarm> _rows = <String, Alarm>{};

  @override
  Future<List<Alarm>> getAll() async => _rows.values.toList();
  @override
  Stream<List<Alarm>> watchAll() =>
      Stream<List<Alarm>>.value(_rows.values.toList());
  @override
  Future<Alarm?> getById(String id) async => _rows[id];
  @override
  Future<void> save(Alarm alarm) async => _rows[alarm.id] = alarm;
  @override
  Future<void> delete(String id) async => _rows.remove(id);
}

class MemorySettings implements SettingsRepository {
  MemorySettings([this.value = const AppSettings()]);
  AppSettings value;
  @override
  Future<AppSettings> load() async => value;
  @override
  Stream<AppSettings> watch() => Stream<AppSettings>.value(value);
  @override
  Future<void> save(AppSettings settings) async => value = settings;
}

/// Records every command; [push] plays the native side's part.
class FakeSleepEngine implements SleepEngine {
  FakeSleepEngine([this.state = const SleepSnapshot()]);
  SleepSnapshot state;
  final List<String> calls = <String>[];
  final List<WakeAlarm> saved = <WakeAlarm>[];
  SleepSettings? savedSettings;
  List<Map<String, dynamic>> finished = <Map<String, dynamic>>[];
  final StreamController<SleepSnapshot> _out =
      StreamController<SleepSnapshot>.broadcast();
  final StreamController<void> shaken = StreamController<void>.broadcast();

  void push(SleepSnapshot next) {
    state = next;
    _out.add(next);
  }

  @override
  Stream<SleepSnapshot> watch() async* {
    yield state;
    yield* _out.stream;
  }

  Future<void> _call(String name) async => calls.add(name);

  @override
  Future<void> restore() => _call('restore');
  @override
  Future<void> saveAlarm(WakeAlarm alarm) {
    saved.add(alarm);
    return _call('save ${alarm.id}');
  }

  @override
  Future<void> deleteAlarm(String id) => _call('delete $id');
  @override
  Future<void> skipNext(String id) => _call('skip $id');
  @override
  Future<void> saveSettings(SleepSettings settings) {
    savedSettings = settings;
    return _call('settings');
  }

  @override
  Future<bool> snooze() async {
    await _call('snooze');
    return true;
  }

  @override
  Future<void> stop() => _call('stop');
  @override
  Future<void> stopSnoozed(String id) => _call('stopSnoozed $id');
  @override
  Future<void> confirmUp() => _call('confirmUp');
  @override
  Future<void> quiet(Duration time) => _call('quiet');
  @override
  Stream<void> shakes() => shaken.stream;
  @override
  Future<void> startTracking({required bool sound}) => _call('track $sound');
  @override
  Future<void> stopTracking() => _call('stopTracking');
  @override
  Future<List<Map<String, dynamic>>> finishedNights() async => finished;
  @override
  Future<void> forgetNight(String id) => _call('forget $id');
  @override
  Future<void> deleteClips(String id) => _call('clips $id');
  @override
  Future<void> deleteClip(String path) => _call('clip $path');
  @override
  Future<void> dropOrphanClips(List<String> keep) => _call('orphans');
  @override
  Future<void> playSound(Map<String, double> mix, {int? minutes}) =>
      _call('play ${mix.keys.join('+')} $minutes');
  @override
  Future<void> stopSound() => _call('stopSound');
  @override
  Future<String?> takeLaunchAction() async => null;
  @override
  Future<void> eraseAll() => _call('eraseAll');
  @override
  Future<void> setAppConsent({required bool agreed}) =>
      _call('consent $agreed');
  @override
  Future<bool> openAppAccess() async {
    await _call('openAppAccess');
    return true;
  }

  List<InstalledApp> apps = const <InstalledApp>[
    InstalledApp('demo.chat', 'Chat'),
    InstalledApp('demo.mail', 'Mail'),
    InstalledApp('demo.watch', 'Server Watch'),
  ];
  Map<String, Uint8List> icons = <String, Uint8List>{};
  @override
  Future<List<InstalledApp>> installedApps() async => apps;
  (int, int)? showing = (3, 1);
  @override
  Future<(int, int)?> tryAppAlarm(WakeAlarm alarm) async {
    await _call('try');
    return showing;
  }

  @override
  Future<Uint8List?> appIcon(String package) async => icons[package];
}

class MemoryNights implements SleepRepository {
  MemoryNights([List<SleepNight> nights = const <SleepNight>[]]) {
    for (final SleepNight n in nights) {
      rows[n.id] = n;
    }
  }
  final Map<String, SleepNight> rows = <String, SleepNight>{};
  bool failSaves = false;

  List<SleepNight> get _sorted => rows.values.toList()
    ..sort((SleepNight a, SleepNight b) => b.end.compareTo(a.end));

  @override
  Stream<List<SleepNight>> watchAll() =>
      Stream<List<SleepNight>>.value(_sorted);
  @override
  Future<List<SleepNight>> getAll({bool withDetail = false}) async => _sorted;
  @override
  Future<SleepNight?> byId(String id) async => rows[id];
  @override
  Future<void> save(SleepNight night) async {
    if (failSaves) throw StateError('disk full');
    rows[night.id] = night;
  }

  @override
  Future<void> saveSummary(SleepNight night) async => rows[night.id] = night;
  @override
  Future<void> delete(String id) async => rows.remove(id);
  @override
  Future<void> deleteAll() async => rows.clear();
}

/// A believable tracked night: seven and a half hours in 90-minute cycles.
SleepNight sampleNight(String id, DateTime end, {List<String>? tags}) {
  const int minutes = 450;
  final DateTime start = end.subtract(const Duration(minutes: minutes));
  final List<SleepStage> stages = <SleepStage>[
    for (int i = 0; i < minutes; i++)
      i < 14 || (i > 236 && i < 243)
          ? SleepStage.awake
          : i % 90 > 30 && i % 90 < 62 && i < 330
              ? SleepStage.deep
              : SleepStage.light,
  ];
  int count(SleepStage s) => stages.where((SleepStage x) => x == s).length;
  return SleepNight(
    id: id,
    start: start,
    end: end,
    stages: stages,
    movement: <double>[
      for (int i = 0; i < minutes; i++)
        switch (stages[i]) {
          SleepStage.awake => 9.0 + i % 7,
          SleepStage.light => i % 11 == 0 ? 5 : 0.3,
          SleepStage.deep => 0.1,
        },
    ],
    noise: <double>[for (int i = 0; i < minutes; i++) -62 + (i % 23) * 0.8],
    sounds: <SoundEvent>[
      SoundEvent(
        at: start.add(const Duration(minutes: 100)),
        duration: const Duration(seconds: 9),
        kind: SoundKind.snore,
        peakDb: -28,
      ),
    ],
    tags: tags ?? const <String>[],
    totals: NightTotals(
      inBed: minutes,
      asleep: count(SleepStage.light) + count(SleepStage.deep),
      deep: count(SleepStage.deep),
      light: count(SleepStage.light),
      awake: count(SleepStage.awake),
      latency: 14,
      awakenings: 1,
      snoring: 12,
    ),
  );
}
