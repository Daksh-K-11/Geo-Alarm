import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/database/app_database.dart';
import 'package:geo_alarm/features/sleep/application/sleep_controller.dart';
import 'package:geo_alarm/features/sleep/data/drift_sleep_repository.dart';
import 'package:geo_alarm/features/sleep/data/sleep_transfer.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_analyzer.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_night.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_state.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_stats.dart';
import 'package:geo_alarm/features/sleep/domain/wake_alarm.dart';

import 'support/fakes.dart';

final DateTime _start = DateTime(2026, 11, 10, 23);

List<SleepEpoch> _epochs(int minutes, double Function(int minute) activity) =>
    <SleepEpoch>[
      for (int i = 1; i <= minutes * 2; i++)
        SleepEpoch(
          _start.add(Duration(seconds: 30 * i)),
          activity((i - 1) ~/ 2),
        ),
    ];

SleepNight _plain(String id, DateTime end, int asleep, {List<String>? tags}) =>
    SleepNight(
      id: id,
      start: end.subtract(Duration(minutes: asleep)),
      end: end,
      quality: NightQuality.timesOnly,
      tags: tags ?? const <String>[],
      totals: NightTotals(inBed: asleep, asleep: asleep),
    );

void main() {
  group('wake alarm', () {
    const WakeAlarm a = WakeAlarm(id: 'a', hour: 7, minute: 30);

    test('one-off rings today if still ahead, otherwise tomorrow', () {
      expect(
          a.nextRing(DateTime(2026, 12, 1, 6)), DateTime(2026, 12, 1, 7, 30));
      expect(
          a.nextRing(DateTime(2026, 12, 1, 8)), DateTime(2026, 12, 2, 7, 30));
    });

    test('repeats only on its days', () {
      final WakeAlarm w = a.copyWith(days: <int>{DateTime.monday});
      // 1 December 2026 is a Tuesday.
      expect(w.nextRing(DateTime(2026, 12, 1)), DateTime(2026, 12, 7, 7, 30));
    });

    test('survives a trip through JSON', () {
      final WakeAlarm w = a.copyWith(
        label: 'Früh, "schnell"',
        days: <int>{1, 5},
        puzzle: WakePuzzle.sheep,
        puzzleLevel: 2,
        smartMinutes: 0,
        volume: 40,
        wakeCheck: true,
      );
      final WakeAlarm back = WakeAlarm.fromJson(
        jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
      );
      expect(back.toJson(), w.toJson());
    });
  });

  group('analyzer', () {
    test('restless ends and a still middle become awake, then sleep', () {
      final math.Random r = math.Random(4);
      final SleepNight n = SleepAnalyzer.analyse(
        id: 'n',
        start: _start,
        end: _start.add(const Duration(minutes: 420)),
        epochs: _epochs(420, (int m) {
          if (m < 20 || m > 405) return 8 + r.nextDouble() * 6;
          final bool deep = m % 90 > 25 && m % 90 < 65;
          return deep ? 0.02 : (r.nextInt(6) == 0 ? 3 : 0.1);
        }),
      );
      expect(n.quality, NightQuality.good);
      expect(n.stages.first, SleepStage.awake);
      expect(n.totals.latency, inInclusiveRange(12, 35));
      expect(n.totals.asleep, inInclusiveRange(340, 400));
      expect(n.totals.deep, greaterThan(30));
      expect(n.totals.snoring, isNull, reason: 'the microphone was off');
      expect(
        n.totals.asleep + n.totals.awake,
        lessThanOrEqualTo(n.totals.inBed),
      );
    });

    test('a phone on the table gives times, never invented stages', () {
      final SleepNight n = SleepAnalyzer.analyse(
        id: 'n',
        start: _start,
        end: _start.add(const Duration(hours: 7)),
        epochs: _epochs(420, (_) => 0.01),
      );
      expect(n.quality, NightQuality.noMovement);
      expect(n.stages, isEmpty);
      expect(n.totals.deep, isNull);
      expect(n.totals.asleep, 420);
    });

    test('retime keeps the night consistent', () {
      final SleepNight n = sampleNight('n', DateTime(2026, 11, 11, 7));
      final SleepNight cut = SleepAnalyzer.retime(
        n,
        n.start.add(const Duration(minutes: 30)),
        n.end.subtract(const Duration(minutes: 60)),
      );
      expect(cut.totals.inBed, 360);
      expect(cut.stages, hasLength(360));
      expect(cut.totals.asleep, lessThan(n.totals.asleep));
    });
  });

  group('stats', () {
    final DateTime now = DateTime(2026, 11, 20, 12);
    DateTime morning(int back) => DateTime(2026, 11, 20 - back, 7);

    test('score stays within 0-100 and rewards more sleep', () {
      int of(int minutes) =>
          SleepStats.score(_plain('x', morning(0), minutes), 480).value;
      for (final int m in <int>[1, 60, 300, 480, 700, 1200]) {
        expect(of(m), inInclusiveRange(0, 100));
      }
      expect(of(480), greaterThan(of(300)));
    });

    test('debt counts recorded days only', () {
      expect(SleepStats.debt(const <SleepNight>[], 480, now), 0);
      expect(
        SleepStats.debt(<SleepNight>[_plain('a', morning(1), 420)], 480, now),
        60,
      );
    });

    test('mean bedtime around midnight is midnight, not noon', () {
      expect(
        SleepStats.circularMean(<int>[23 * 60 + 30, 30]),
        anyOf(0, 1440),
      );
    });

    test('tags are compared only with three nights on each side', () {
      List<SleepNight> nights(int tagged) => <SleepNight>[
            for (int i = 0; i < tagged; i++)
              _plain('t$i', morning(i), 330, tags: <String>['wine']),
            for (int i = 0; i < 4; i++) _plain('n$i', morning(8 + i), 480),
          ];
      expect(SleepStats.tagEffects(nights(2), 480), isEmpty);
      final TagEffect e = SleepStats.tagEffects(nights(3), 480).single;
      expect(e.minutesDelta, -150);
      expect(e.scoreDelta, isNegative);
    });
  });

  group('transfer', () {
    test('a backup restores nights, alarms and settings exactly', () {
      final SleepNight n =
          sampleNight('n', DateTime(2026, 11, 11, 7), tags: <String>['tea'])
              .copyWith(rating: 4, note: 'a "note", with\nlines');
      const WakeAlarm a = WakeAlarm(id: 'a', hour: 6, minute: 5);
      final SleepImport back = SleepTransfer.parse(
        SleepTransfer.backup(
          nights: <SleepNight>[n],
          alarms: const <WakeAlarm>[a],
          settings: const SleepSettings(goalMinutes: 435),
        ),
      );
      expect(back.nights.single.summaryJson(), n.summaryJson());
      expect(back.nights.single.stages, n.stages);
      expect(back.nights.single.start, n.start);
      expect(back.alarms.single.time, a.time);
      expect(back.settings!.goalMinutes, 435);
    });

    test('CSV neutralises spreadsheet formulas', () {
      final String csv = SleepTransfer.csv(<SleepNight>[
        _plain('x', DateTime(2026, 11, 11, 7), 400)
            .copyWith(note: '=HYPERLINK("http://x")'),
      ]);
      expect(csv, isNot(contains(',"=HYPERLINK')));
      expect(csv, isNot(contains(',=HYPERLINK')));
    });

    test('reads the export of another tracker', () {
      const String text =
          'Id,Tz,From,To,Sched,Hours,Rating,Comment,Framerate,Snore,Noise,Cycles,DeepSleep,LenAdjust,Geo,"16:52","16:57","Event"\n'
          '"1401202375374","Europe/Prague","27. 05. 2014 23:10","28. 05. 2014 6:40","28. 05. 2014 6:45","7.000","3.5","#home Slept, well","10000","600","0.02","4","0.4","0","","1.2","0.3","DEEP_START-1"\n'
          '"","","","","","","","","","","","","","","","0.1","0.2"\n'
          'Id,Tz,From,To,Sched,Hours,Rating,Comment,Framerate,Snore,Noise,Cycles,DeepSleep,LenAdjust,Geo\n'
          '"2","Europe/Prague","broken","28. 05. 2014 6:40","","1","0","","1","-1","-1","-1","-2","0",""\n';
      final SleepImport got = SleepTransfer.parse(text);
      expect(got.skipped, 1);
      final SleepNight n = got.nights.single;
      expect(n.start, DateTime(2014, 5, 27, 23, 10));
      expect(n.end, DateTime(2014, 5, 28, 6, 40));
      expect(n.totals.asleep, 420);
      expect(n.totals.deep, 168);
      expect(n.totals.snoring, 10);
      expect(n.rating, 4);
      expect(n.tags, <String>['home']);
      expect(n.note, 'Slept, well');
    });

    test('an unrelated file is refused with words, not a crash', () {
      for (final String bad in <String>['', 'hello', '{"a":1}', '[1,2]']) {
        expect(() => SleepTransfer.parse(bad), throwsFormatException);
      }
    });
  });

  group('storage and controller', () {
    late AppDatabase db;
    late DriftSleepRepository repo;
    late FakeSleepEngine engine;
    setUp(() {
      db = AppDatabase.forTesting(DatabaseConnection(NativeDatabase.memory()));
      repo = DriftSleepRepository(db);
      engine = FakeSleepEngine();
    });
    tearDown(() => db.close());

    Map<String, dynamic> recording(int minutes) => <String, dynamic>{
          'id': 'night-1',
          'dir': '/data/night-1',
          'startedAt': _start.millisecondsSinceEpoch,
          'endedAt':
              _start.add(Duration(minutes: minutes)).millisecondsSinceEpoch,
          'epochs': <String>[
            for (final SleepEpoch e
                in _epochs(minutes, (int m) => m % 9 == 0 ? 6 : 0.1))
              '${e.at.millisecondsSinceEpoch},${e.activity},0,-55.0',
            '17777,', // cut short by a crash
          ].join('\n'),
          'events':
              '${_start.millisecondsSinceEpoch + 60000},8000,snore,-22,c1.wav\n',
        };

    test('list has no detail, byId has all, summary saves keep detail',
        () async {
      final SleepNight n = sampleNight('n', DateTime(2026, 11, 11, 7));
      await repo.save(n);
      final SleepNight listed = (await repo.watchAll().first).single;
      expect(listed.stages, isEmpty);
      await repo.saveSummary(listed.copyWith(rating: 5));
      final SleepNight full = (await repo.byId('n'))!;
      expect(full.rating, 5);
      expect(full.stages, n.stages);
      expect(full.sounds.single.kind, SoundKind.snore);
    });

    test('a finished recording is stored, then released', () async {
      engine.finished = <Map<String, dynamic>>[recording(300)];
      final SleepController c = SleepController(engine: engine, nights: repo);
      expect(await c.collectNights(), <String>['night-1']);
      expect(engine.calls, <String>['forget night-1']);
      final SleepNight n = (await repo.byId('night-1'))!;
      expect(n.sounds.single.kind, SoundKind.snore);
      expect(n.sounds.single.clipPath, '/data/night-1/c1.wav');
      expect(n.totals.inBed, 300);
      expect(n.noise, isNotEmpty);
    });

    test('a recording that cannot be stored is never thrown away', () async {
      engine.finished = <Map<String, dynamic>>[recording(300)];
      final MemoryNights full = MemoryNights()..failSaves = true;
      final SleepController c = SleepController(engine: engine, nights: full);
      expect(await c.collectNights(), isEmpty);
      expect(engine.calls, isEmpty);
    });

    test('a few minutes are not a night', () async {
      engine.finished = <Map<String, dynamic>>[recording(5)];
      final SleepController c = SleepController(engine: engine, nights: repo);
      expect(await c.collectNights(), isEmpty);
      expect(await repo.getAll(), isEmpty);
      expect(engine.calls, contains('forget night-1'));
    });

    test('old clips are pruned; 0 days keeps them', () async {
      await repo.save(sampleNight('old', DateTime(2026, 9, 1, 7)));
      await repo.save(sampleNight('new', DateTime(2026, 11, 19, 7)));
      final SleepController c = SleepController(
        engine: engine,
        nights: repo,
        clock: () => DateTime(2026, 11, 20),
      );
      await c.pruneClips(0);
      expect(engine.calls, isEmpty);
      await c.pruneClips(30);
      expect(engine.calls, <String>['clips old']);
    });

    test('version 5 databases gain the nights table and keep their data',
        () async {
      final NativeDatabase raw = NativeDatabase.memory(
        setup: (dynamic d) {},
      );
      final AppDatabase first = AppDatabase.forTesting(DatabaseConnection(raw));
      await first.customStatement('DROP TABLE sleep_nights');
      final int alarms = (await first
              .customSelect('SELECT count(*) AS c FROM sqlite_master '
                  "WHERE type='table'")
              .getSingle())
          .read<int>('c');
      expect(alarms, greaterThan(0));
      await first.migration.onUpgrade(first.createMigrator(), 5, 6);
      await DriftSleepRepository(first)
          .save(sampleNight('n', DateTime(2026, 11, 11, 7)));
      expect(await DriftSleepRepository(first).getAll(), hasLength(1));
      await first.close();
    });
  });
}
