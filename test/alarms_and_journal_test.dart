import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';
import 'package:geo_alarm/features/sleep/application/sleep_controller.dart';
import 'package:geo_alarm/features/sleep/data/sleep_transfer.dart';
import 'package:geo_alarm/features/sleep/domain/app_trigger.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_night.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_state.dart';
import 'package:geo_alarm/features/sleep/domain/wake_alarm.dart';

import 'support/fakes.dart';

WakeAlarm _again(WakeAlarm a) => WakeAlarm.fromJson(
      jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>,
    );

void main() {
  test('an app alarm can leave somebody out', () {
    const AppTrigger family = AppTrigger(
      package: 'demo.chat',
      name: 'Chat',
      match: AppMatch.title,
      words: <String>['Family'],
      exceptFrom: <String>['Dad', 'Uncle Raj'],
    );
    expect(family.problem, isNull);
    expect(family.never, 'never from Dad or Uncle Raj');
    expect(
      AppTrigger.fromJson(family.toJson()).exceptFrom,
      <String>['Dad', 'Uncle Raj'],
    );
    // Alarms saved before there was such a list.
    final Map<String, dynamic> old = family.toJson()..remove('exceptFrom');
    expect(AppTrigger.fromJson(old).exceptFrom, isEmpty);
    // Nor a choice about calls: they stay silent.
    old.remove('calls');
    expect(AppTrigger.fromJson(old).calls, isFalse);
    expect(
      AppTrigger.fromJson(family.copyWith(calls: true).toJson()).calls,
      isTrue,
    );
    // The same name on both sides could never ring.
    expect(
      family.copyWith(words: <String>['dad']).problem,
      'dad cannot both ring and never ring.',
    );
  });

  final DateTime now = DateTime(2026, 12, 25, 10);

  group('kinds of alarm', () {
    test('data from before there were kinds is a wake alarm', () {
      final WakeAlarm a = WakeAlarm.fromJson(
        <String, dynamic>{'id': 'x', 'hour': 7, 'minute': 0},
      );
      expect(a.isWake, isTrue);
      expect(a.output, RingOutput.speaker);
      expect(a.date, isNull);
    });

    test('everything new survives JSON', () {
      final WakeAlarm a = _again(
        WakeAlarm.fresh(AlarmKind.reminder, 'r', now).copyWith(
          note: 'line one\nline "two"',
          date: () => DateTime(2027, 2, 28),
          output: RingOutput.earphonesOnly,
          insist: true,
        ),
      );
      expect(a.kind, AlarmKind.reminder);
      expect(a.note, 'line one\nline "two"');
      expect(a.date, DateTime(2027, 2, 28));
      expect(a.output, RingOutput.earphonesOnly);
      expect(a.insist, isTrue);
    });

    test('a date that does not exist is not a date', () {
      for (final Object? bad in <Object?>['2026-02-31', 'soon', '', 5, null]) {
        final WakeAlarm a =
            WakeAlarm.fromJson(<String, dynamic>{'id': 'x', 'date': bad});
        expect(a.date, isNull, reason: '$bad');
      }
    });

    test('on a date it rings once, that day, and not after', () {
      final WakeAlarm a = WakeAlarm.fresh(AlarmKind.alarm, 'a', now)
          .copyWith(hour: 9, date: () => DateTime(2026, 12, 31));
      expect(a.nextRing(now), DateTime(2026, 12, 31, 9));
      expect(a.nextRing(DateTime(2026, 12, 31, 9)), isNull);
      expect(a.repeats, isFalse);
    });

    test('switching on a past date makes it ring next time instead', () {
      final WakeAlarm a = WakeAlarm.fresh(AlarmKind.alarm, 'a', now)
          .copyWith(hour: 9, date: () => DateTime(2026, 12, 1));
      final WakeAlarm on = a.switched(on: true, now: now);
      expect(on.nextRing(now), DateTime(2026, 12, 26, 9));
      expect(a.switched(on: false, now: now).date, DateTime(2026, 12, 1));
    });

    test('only wake alarms count for the night', () {
      WakeAlarm at(AlarmKind k, int hour) => WakeAlarm.fromJson(
            <String, dynamic>{
              ...WakeAlarm.fresh(k, k.name, now).toJson(),
              'nextAt': DateTime(2026, 12, 26, hour).millisecondsSinceEpoch,
            },
          );
      final SleepSnapshot s = SleepSnapshot(
        alarms: <WakeAlarm>[
          at(AlarmKind.reminder, 5),
          at(AlarmKind.alarm, 6),
          at(AlarmKind.wake, 7),
        ],
      );
      expect(s.next!.kind, AlarmKind.wake);
      expect(s.ofKind(AlarmKind.alarm), hasLength(1));
    });

    test('one unreadable alarm does not hide the others', () {
      final SleepSnapshot s = SleepSnapshot.fromJson(<String, dynamic>{
        'alarms': <Object?>[
          <String, dynamic>{'hour': 7},
          'rubbish',
          null,
          <String, dynamic>{'id': 'ok'},
        ],
      });
      expect(s.alarms.single.id, 'ok');
    });
  });

  group('backup', () {
    test('holds alarms, reminders and places; places come back off', () {
      final Alarm place = Alarm(
        id: 'p',
        title: 'Station',
        latitude: 19,
        longitude: 72.8,
        createdAt: now,
        state: AlarmState.ringing,
        lastTriggeredAt: now,
      );
      final SleepImport got = SleepTransfer.parse(
        SleepTransfer.backup(
          nights: <SleepNight>[],
          alarms: <WakeAlarm>[WakeAlarm.fresh(AlarmKind.reminder, 'r', now)],
          settings: const SleepSettings(),
          places: <Alarm>[place],
        ),
      );
      expect(got.alarms.single.kind, AlarmKind.reminder);
      expect(got.places.single.title, 'Station');
      expect(got.places.single.isEnabled, isFalse);
      expect(got.places.single.state, AlarmState.idle);
      expect(got.skipped, 0);
    });

    test('app alarms survive, but come back switched off', () async {
      final WakeAlarm chat = WakeAlarm.fresh(AlarmKind.app, 'x', now).copyWith(
        trigger: const AppTrigger(
          package: 'demo.chat',
          name: 'Chat',
          match: AppMatch.title,
          words: <String>['Mum'],
          once: true,
        ),
      );
      final String file = SleepTransfer.backup(
        nights: <SleepNight>[],
        alarms: <WakeAlarm>[chat],
        settings: const SleepSettings(),
      );
      // Version 1.0.0 read up to 2, and would take it for a wake alarm.
      expect((jsonDecode(file) as Map<String, dynamic>)['version'], 3);
      final FakeSleepEngine engine = FakeSleepEngine();
      await SleepController(
        engine: engine,
        nights: MemoryNights(),
        clock: () => now,
      ).import(file);
      final WakeAlarm got = engine.saved.single;
      expect(got.enabled, isFalse);
      expect(got.trigger!.toJson(), chat.trigger!.toJson());
    });

    test('without app alarms, older versions can still read it', () {
      final String file = SleepTransfer.backup(
        nights: <SleepNight>[],
        alarms: <WakeAlarm>[WakeAlarm.fresh(AlarmKind.alarm, 'a', now)],
        settings: const SleepSettings(),
      );
      expect((jsonDecode(file) as Map<String, dynamic>)['version'], 2);
    });

    test('an app alarm that could never ring is not read', () {
      for (final Map<String, dynamic>? trigger in <Map<String, dynamic>?>[
        null,
        <String, dynamic>{'match': 'any'},
        <String, dynamic>{
          'package': 'a',
          'match': 'words',
          'words': <String>[]
        },
        <String, dynamic>{'package': 'a', 'match': 'telepathy'},
      ]) {
        expect(
          SleepSnapshot.fromJson(<String, dynamic>{
            'alarms': <Object?>[
              <String, dynamic>{'id': 'x', 'kind': 'app', 'trigger': trigger},
            ],
          }).alarms,
          isEmpty,
        );
      }
    });

    test('an app alarm has no time to ring at', () {
      final WakeAlarm a = WakeAlarm.fresh(AlarmKind.app, 'x', now);
      expect(a.nextRing(now), isNull);
      expect(a.isWake, isFalse);
    });

    test('broken entries are counted, not fatal', () {
      final SleepImport got = SleepTransfer.parse(
        jsonEncode(<String, dynamic>{
          'format': 'geo-alarm-sleep', // written by an older version
          'version': 1,
          'alarms': <Object?>[
            <String, dynamic>{'id': 'ok'},
            <String, dynamic>{'hour': 3},
            7,
          ],
          'nights': <Object?>[
            <String, dynamic>{
              'id': 'backwards',
              'start': '2026-12-02T07:00:00',
              'end': '2026-12-01T07:00:00',
              'summary': <String, dynamic>{},
            },
          ],
          'places': 'nonsense',
        }),
      );
      expect(got.alarms.single.id, 'ok');
      expect(got.nights, isEmpty);
      expect(got.skipped, 3);
    });

    test('damaged and too new files are refused with words', () {
      for (final String bad in <String>[
        '{"format": "alarm-sleep-backup", ',
        '{"format": "alarm-sleep-backup", "version": 99}',
      ]) {
        expect(() => SleepTransfer.parse(bad), throwsFormatException);
      }
    });

    test('an imported alarm whose day has passed is switched off', () async {
      final FakeSleepEngine engine = FakeSleepEngine();
      final SleepController c = SleepController(
        engine: engine,
        nights: MemoryNights(),
        clock: () => now,
      );
      await c.import(
        SleepTransfer.backup(
          nights: <SleepNight>[],
          alarms: <WakeAlarm>[
            WakeAlarm.fresh(AlarmKind.alarm, 'old', now)
                .copyWith(date: () => DateTime(2026, 11, 1)),
            WakeAlarm.fresh(AlarmKind.alarm, 'new', now),
          ],
          settings: const SleepSettings(),
        ),
      );
      expect(
        <bool>[for (final WakeAlarm a in engine.saved) a.enabled],
        <bool>[false, true],
      );
    });
  });

  group('journal', () {
    late FakeSleepEngine engine;
    late MemoryNights nights;
    late SleepController c;
    setUp(() {
      engine = FakeSleepEngine();
      nights = MemoryNights(<SleepNight>[
        sampleNight('a', DateTime(2026, 12, 24, 7), tags: <String>['tea']),
        sampleNight(
          'b',
          DateTime(2026, 12, 23, 7),
          tags: <String>['tea', 'late'],
        ),
      ]);
      c = SleepController(engine: engine, nights: nights, clock: () => now);
    });

    test('nights that cannot be are refused, each with its reason', () {
      String? why(DateTime a, DateTime b, {String? except}) =>
          SleepController.problemWith(
            a,
            b,
            now: now,
            nights: nights.rows.values,
            except: except,
          );
      final DateTime seven = DateTime(2026, 12, 25, 7);
      expect(why(DateTime(2026, 12, 24, 23), seven), isNull);
      expect(why(seven, seven), contains('after'));
      expect(why(seven, DateTime(2026, 12, 25, 11)), contains('not over'));
      expect(why(DateTime(2026, 12, 24, 6, 59), seven), contains('24 hours'));
      expect(why(DateTime(2026, 12, 24, 6), DateTime(2026, 12, 24, 12)),
          contains('overlaps'));
      // Touching is not overlapping, and a night never overlaps itself.
      expect(why(DateTime(2026, 12, 24, 7), DateTime(2026, 12, 24, 8)), isNull);
      expect(
        why(
          DateTime(2026, 12, 23, 23),
          DateTime(2026, 12, 24, 8),
          except: 'a',
        ),
        isNull,
      );
    });

    test('a night by hand can be shorter asleep than in bed', () async {
      final String id = await c.addManual(
        DateTime(2026, 12, 24, 23),
        DateTime(2026, 12, 25, 7),
        asleep: 400,
      );
      expect(nights.rows[id]!.totals.asleep, 400);
      expect(nights.rows[id]!.totals.awake, 80);
      await c.retime(
        nights.rows[id]!,
        DateTime(2026, 12, 25, 1),
        DateTime(2026, 12, 25, 7),
        asleep: 400,
      );
      // Never more asleep than in bed.
      expect(nights.rows[id]!.totals.asleep, 360);
    });

    test('editing times keeps a rating given meanwhile', () async {
      final SleepNight opened = nights.rows['a']!;
      nights.rows['a'] = opened.copyWith(rating: 5, note: 'new');
      await c.retime(
        opened,
        opened.start,
        opened.end.subtract(const Duration(minutes: 30)),
      );
      expect(nights.rows['a']!.rating, 5);
      expect(nights.rows['a']!.note, 'new');
    });

    test('undo brings nights back whole', () async {
      final Future<void> Function() undo =
          await c.deleteNights(<String>['a', 'b', 'gone']);
      expect(nights.rows, isEmpty);
      await undo();
      expect(nights.rows.keys, unorderedEquals(<String>['a', 'b']));
      expect(nights.rows['a']!.stages, isNotEmpty);
    });

    test('deleting a sound updates the snoring, and undo restores it',
        () async {
      final SoundEvent snore = SoundEvent(
        at: DateTime(2026, 12, 24, 3),
        duration: const Duration(minutes: 5),
        kind: SoundKind.snore,
        clipPath: '/x/clip.wav',
      );
      nights.rows['a'] =
          nights.rows['a']!.copyWith(sounds: <SoundEvent>[snore]);
      final Future<void> Function() undo = await c.deleteSound('a', snore);
      expect(nights.rows['a']!.sounds, isEmpty);
      expect(nights.rows['a']!.totals.snoring, 0);
      await undo();
      expect(nights.rows['a']!.sounds, hasLength(1));
      expect(nights.rows['a']!.totals.snoring, 5);
      expect(engine.calls, isEmpty);
    });

    test('tags are renamed, merged and removed everywhere', () async {
      await c.renameTag('late', ' #Tea ');
      expect(nights.rows['b']!.tags, <String>['tea']);
      await c.renameTag('tea', 'chai');
      expect(nights.rows['a']!.tags, <String>['chai']);
      await c.renameTag('chai', '');
      expect(nights.rows['a']!.tags, isEmpty);
    });
  });

  test('no other app is named, and the name lives in one place', () {
    final RegExp rival =
        RegExp('sleep as android|urbandroid', caseSensitive: false);
    for (final String dir in <String>['lib', 'docs', 'test', 'packages']) {
      for (final File f in Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where(
              (File f) => RegExp(r'\.(dart|kt|md|xml|yaml)$').hasMatch(f.path))
          .where((File f) => !f.path.contains('build'))
          .where(
              (File f) => !f.path.endsWith('alarms_and_journal_test.dart'))) {
        final String text = f.readAsStringSync();
        expect(rival.hasMatch(text), isFalse, reason: f.path);
        if (dir == 'lib' && !f.path.endsWith('app_constants.dart')) {
          expect(
            text.split('\n').where(
                  (String l) =>
                      RegExp('Geo Alarm|Vigil').hasMatch(l) &&
                      !l.trim().startsWith('//'),
                ),
            isEmpty,
            reason: f.path,
          );
        }
      }
    }
  });
}
