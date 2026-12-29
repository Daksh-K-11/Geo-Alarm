import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/router/app_router.dart';
import 'package:geo_alarm/core/theme/app_theme.dart';
import 'package:geo_alarm/core/ui/hold_to_stop.dart';
import 'package:geo_alarm/core/ui/controls.dart';
import 'package:geo_alarm/features/alarms/application/alarm_controller.dart';
import 'package:geo_alarm/features/alarms/application/monitor_status_provider.dart';
import 'package:geo_alarm/features/alarms/application/ringing_alarm_provider.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/settings/application/settings_controller.dart';
import 'package:geo_alarm/features/settings/domain/app_settings.dart';
import 'package:geo_alarm/features/sleep/application/sleep_controller.dart';
import 'package:geo_alarm/features/sleep/domain/app_trigger.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_night.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_state.dart';
import 'package:geo_alarm/features/sleep/domain/wake_alarm.dart';
import 'package:geo_alarm/features/sleep/presentation/widgets/puzzles.dart';
import 'package:geo_alarm/providers/app_providers.dart';
import 'package:geo_alarm/services/permission_service.dart';
import 'package:go_router/go_router.dart';

import 'support/fakes.dart';

/// The sleep screens through the real router, on every size and theme.
/// SHOTS=<dir> in the environment also writes a picture of each.
const Map<String, Size> _sizes = <String, Size>{
  'small phone': Size(320, 568),
  'phone': Size(393, 852),
  'phone landscape': Size(740, 360),
  'tablet': Size(800, 1280),
};

WakeAlarm _alarm({WakePuzzle puzzle = WakePuzzle.none}) {
  final DateTime now = DateTime.now();
  return WakeAlarm(
    id: 'w1',
    hour: 7,
    minute: 0,
    label: 'Work, the early shift with the long commute',
    days: const <int>{1, 2, 3, 4, 5},
    puzzle: puzzle,
    puzzleLevel: 0,
    nextAt: DateTime(now.year, now.month, now.day + 1, 7),
  );
}

WakeAlarm _reminder({String id = 'r1'}) => WakeAlarm.fromJson(
      <String, dynamic>{
        ...WakeAlarm.fresh(AlarmKind.reminder, id, DateTime(2026, 12, 25, 12))
            .copyWith(
              label: 'Call the dentist',
              note: 'Ask about Tuesday, and whether they take cards',
              insist: true,
            )
            .toJson(),
        'nextAt':
            DateTime.now().add(const Duration(hours: 3)).millisecondsSinceEpoch,
      },
    );

WakeAlarm _appAlarm() {
  final WakeAlarm a =
      WakeAlarm.fresh(AlarmKind.app, 'x1', DateTime(2026, 12, 25, 12));
  return WakeAlarm.fromJson(<String, dynamic>{
    ...a
        .copyWith(
          label: 'The website is down again, get up',
          days: <int>{1, 2, 3, 4, 5},
          trigger: const AppTrigger(
            package: 'demo.watch',
            name: 'Server Watch',
            match: AppMatch.words,
            words: <String>['server down', 'critical', 'out of memory'],
            except: <String>['test'],
            exceptFrom: <String>['Staging', 'Night shift robot'],
            calls: true,
            from: 22 * 60,
            to: 7 * 60,
          ),
        )
        .toJson(),
    'rangAt':
        DateTime.now().subtract(const Duration(days: 2)).millisecondsSinceEpoch,
  });
}

SleepSnapshot _snapshot({
  RingState? ring,
  TrackingState? tracking,
  AppAccess appAccess = const AppAccess(granted: true, consent: true),
}) =>
    SleepSnapshot(
      appAccess: appAccess,
      alarms: <WakeAlarm>[
        _alarm(),
        const WakeAlarm(id: 'w2', hour: 9, minute: 30, enabled: false),
        WakeAlarm.fresh(AlarmKind.alarm, 'a1', DateTime(2026, 12, 25, 12))
            .copyWith(
          label: 'Take the bread out of the oven before it burns',
          output: RingOutput.earphones,
        ),
        _appAlarm(),
        _reminder(),
        _reminder(id: 'r2').copyWith(enabled: false),
      ],
      ring: ring,
      tracking: tracking,
    );

List<SleepNight> _nights() {
  final DateTime now = DateTime.now();
  return <SleepNight>[
    for (int i = 0; i < 24; i++)
      if (i % 7 != 5)
        sampleNight(
          'n$i',
          DateTime(now.year, now.month, now.day - i, 6, 30 + (i * 7) % 40),
          tags: i % 3 == 0 ? <String>['caffeine'] : null,
        ),
  ];
}

class _App {
  _App(this.engine, this.nights, this.router);
  final FakeSleepEngine engine;
  final MemoryNights nights;
  final GoRouter router;
}

final GlobalKey _shot = GlobalKey();

Future<_App> _pump(
  WidgetTester tester, {
  String path = '/',
  Size size = const Size(393, 852),
  bool dark = false,
  double text = 1,
  SleepSnapshot? state,
  List<SleepNight>? nights,
  bool notifications = false,
}) async {
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final FakeSleepEngine engine = FakeSleepEngine(state ?? _snapshot());
  final MemoryNights store = MemoryNights(nights ?? _nights());
  late GoRouter router;
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        sleepEngineProvider.overrideWithValue(engine),
        sleepRepositoryProvider.overrideWithValue(store),
        alarmRepositoryProvider.overrideWithValue(MemoryAlarms()),
        alarmListProvider
            .overrideWith((Ref ref) => Stream<List<Alarm>>.value(<Alarm>[])),
        ringingAlarmIdProvider
            .overrideWith((Ref ref) => Stream<String?>.value(null)),
        settingsRepositoryProvider.overrideWithValue(
          MemorySettings(const AppSettings(onboardingDone: true)),
        ),
        showOnboardingProvider.overrideWithValue(false),
        monitorStatusProvider.overrideWith(
          (Ref ref) =>
              Stream<MonitorStatus>.value(const MonitorStatus.stopped()),
        ),
        permissionStatusProvider.overrideWith(
          (Ref ref) async => PermissionStatusSnapshot(
            locationWhenInUse: true,
            locationAlways: true,
            notifications: notifications,
            ignoringBatteryOptimizations: true,
            locationServiceEnabled: true,
            fullScreenIntent: true,
          ),
        ),
      ],
      child: Consumer(
        builder: (BuildContext context, WidgetRef ref, _) {
          router = ref.watch(routerProvider);
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            routerConfig: router,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(text)),
              child: RepaintBoundary(key: _shot, child: child),
            ),
          );
        },
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  if (path != '/') router.go(path);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 700));
  expect(tester.takeException(), isNull);
  return _App(engine, store, router);
}

String _path(_App app) =>
    app.router.routerDelegate.currentConfiguration.uri.path;

Future<void> _save(WidgetTester tester, String name) async {
  final String? dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final RenderRepaintBoundary box =
        _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image image = await box.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Whether [what] is there; `.first` throws when it is not.
bool _found(Finder what) {
  try {
    return what.evaluate().isNotEmpty;
  } on StateError {
    return false;
  }
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  // Lazy lists build only what is near the screen.
  for (int i = 0; i < 20 && !_found(what); i++) {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
    await tester.pump(const Duration(milliseconds: 60));
  }
  await tester.ensureVisible(what);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(what);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  final TrackingState tracking = TrackingState(
    startedAt: DateTime.now().subtract(const Duration(hours: 2)),
    running: true,
    asleep: true,
    listening: true,
    activity: <double>[for (int i = 0; i < 120; i++) (i % 13).toDouble()],
  );
  final Map<String, (String, SleepSnapshot)> screens =
      <String, (String, SleepSnapshot)>{
    'tonight': ('/', _snapshot()),
    'journal': ('/journal', _snapshot()),
    'sounds': (
      '/sounds',
      const SleepSnapshot(
        sound: SoundState(mix: <String, double>{'rain': 0.5}),
      ),
    ),
    'places': ('/places', _snapshot()),
    'editor': ('/wake-alarm/w1', _snapshot()),
    'alarms': ('/alarms', _snapshot()),
    'alarms empty': (
      '/alarms',
      const SleepSnapshot(silenced: true, exact: false),
    ),
    'alarm editor': ('/wake-alarm/a1', _snapshot()),
    'reminder editor': ('/wake-alarm/r1', _snapshot()),
    'app alarm editor': ('/wake-alarm/x1', _snapshot()),
    'new app alarm': ('/wake-alarm/new', _snapshot()),
    'app access': ('/app-access', _snapshot(appAccess: const AppAccess())),
    'ring app': (
      '/wake',
      _snapshot(
        ring: RingState(
          alarm: _appAlarm(),
          snoozesUsed: 0,
          startedAt: DateTime.now(),
        ),
      ),
    ),
    'night editor': ('/night/n0/edit', _snapshot()),
    'new night': ('/night/new', _snapshot()),
    'settings': ('/settings', _snapshot()),
    'permissions': ('/settings/permissions', _snapshot()),
    'place settings': ('/settings/places', _snapshot()),
    'help': ('/help', _snapshot()),
    'licences': ('/legal/licences', _snapshot()),
    'ring reminder': (
      '/wake',
      _snapshot(
        ring: RingState(
          alarm: _reminder(),
          snoozesUsed: 0,
          startedAt: DateTime.now(),
        ),
      ),
    ),
    'night': ('/night/n0', _snapshot()),
    'clock': ('/night-clock', _snapshot(tracking: tracking)),
    'sleep settings': ('/settings/sleep', _snapshot()),
    'ring': (
      '/wake',
      _snapshot(
        ring: RingState(
          alarm: _alarm(puzzle: WakePuzzle.math),
          snoozesUsed: 1,
          startedAt: DateTime.now(),
        ),
      ),
    ),
    for (final WakePuzzle p in WakePuzzle.values)
      if (p != WakePuzzle.none)
        'puzzle ${p.name}': ('/puzzle/${p.name}/2', _snapshot()),
  };

  for (final MapEntry<String, (String, SleepSnapshot)> s in screens.entries) {
    for (final MapEntry<String, Size> size in _sizes.entries) {
      for (final bool dark in <bool>[false, true]) {
        testWidgets('${s.key}: ${size.key}, ${dark ? 'night' : 'paper'}',
            (WidgetTester tester) async {
          final _App app = await _pump(
            tester,
            path: s.key == 'new app alarm'
                ? '/wake-alarm/new?kind=app'
                : s.value.$1,
            size: size.value,
            dark: dark,
            text: size.key == 'small phone' ? 1.3 : 1,
            state: s.value.$2,
          );
          expect(_path(app), s.value.$1);
          if (size.key == 'phone') {
            await _save(tester, '${s.key}-${dark ? 'dark' : 'light'}');
          }
          // Lazy lists build the rest only when it scrolls in.
          final Finder list = find.byType(Scrollable).first;
          for (int i = 0; i < 8; i++) {
            await tester.drag(list, const Offset(0, -400), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 60));
            expect(tester.takeException(), isNull);
            if (size.key == 'phone' && (i == 1 || i == 4)) {
              await _save(tester, '${s.key}-${dark ? 'dark' : 'light'}-$i');
            }
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }

  testWidgets('a ring takes over the app and leaves when it ends',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/journal');
    app.engine.push(
      _snapshot(
        ring: RingState(
          alarm: _alarm(),
          snoozesUsed: 0,
          startedAt: DateTime.now(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_path(app), '/wake');
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, find.textContaining('Snooze 9 min'));
    expect(app.engine.calls, contains('snooze'));
    // Trying to navigate away while it rings goes nowhere.
    app.router.go('/sounds');
    await tester.pump(const Duration(milliseconds: 600));
    expect(_path(app), '/wake');
    app.engine.push(_snapshot());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_path(app), '/');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with a puzzle there is no plain Stop, and no last snooze',
      (WidgetTester tester) async {
    final _App app = await _pump(
      tester,
      path: '/wake',
      state: _snapshot(
        ring: RingState(
          alarm: _alarm(puzzle: WakePuzzle.math),
          snoozesUsed: 3,
          startedAt: DateTime.now(),
        ),
      ),
    );
    expect(find.byType(HoldToStop), findsNothing);
    expect(find.textContaining('Snooze'), findsNothing);
    await _tap(tester, find.textContaining('Stop'));
    expect(app.engine.calls, <String>['quiet']);
    expect(find.byType(PuzzleView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ending a snooze early still needs the puzzle',
      (WidgetTester tester) async {
    final _App app = await _pump(
      tester,
      state: SleepSnapshot(
        snoozes: <SnoozeState>[
          SnoozeState(
            alarm: _alarm(puzzle: WakePuzzle.shake),
            until: DateTime.now().add(const Duration(minutes: 5)),
          ),
        ],
      ),
    );
    await _tap(tester, find.text("I'm up"));
    expect(find.byType(PuzzleView), findsOneWidget);
    expect(app.engine.calls, isEmpty);
    for (int i = 0; i < 15; i++) {
      app.engine.shaken.add(null);
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 1));
    expect(app.engine.calls, contains('stopSnoozed w1'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('switching, skipping and napping reach the engine',
      (WidgetTester tester) async {
    final _App app = await _pump(tester);
    await _tap(tester, find.textContaining('Skip '));
    await _tap(tester, find.text('20 min'));
    expect(app.engine.calls.first, 'skip w1');
    final WakeAlarm nap = app.engine.saved.single;
    expect(nap.nap, isTrue);
    expect(nap.dateMillis, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the editor saves what was chosen', (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/wake-alarm/w1');
    await _tap(tester, find.text('Sa'));
    await _tap(tester, find.text(WakePuzzle.sheep.label));
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(seconds: 1));
    expect(app.engine.saved.single.days, <int>{1, 2, 3, 4, 5, 6});
    expect(app.engine.saved.single.puzzle, WakePuzzle.sheep);
    expect(app.engine.saved.single.id, 'w1');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an alarm is saved before the notification question is answered',
      (WidgetTester tester) async {
    const MethodChannel channel =
        MethodChannel('flutter.baseflow.com/permissions/methods');
    final Completer<Object?> answer = Completer<Object?>();
    int asked = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (MethodCall call) {
      if (call.method != 'requestPermissions') return null;
      asked++;
      return answer.future;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final _App app = await _pump(tester, path: '/wake-alarm/w1');
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked, 1);
    expect(app.engine.saved.single.id, 'w1');
    answer.complete(<int, int>{17: 0});
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a reminder gives the screen back; Done ends it',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/journal');
    app.engine.push(
      _snapshot(
        ring: RingState(
          alarm: _reminder(),
          snoozesUsed: 0,
          startedAt: DateTime.now(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_path(app), '/wake');
    expect(find.text('Call the dentist'), findsOneWidget);
    expect(find.textContaining('Ask about Tuesday'), findsOneWidget);
    expect(find.byType(HoldToStop), findsNothing);
    await _tap(tester, find.text('Done'));
    expect(app.engine.calls, contains('stop'));
    app.engine.push(_snapshot());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_path(app), '/journal');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new reminder keeps its words, note and earphones',
      (WidgetTester tester) async {
    final _App app =
        await _pump(tester, path: '/wake-alarm/new?kind=reminder&in=30');
    expect(find.text('REMINDER'), findsOneWidget);
    expect(find.textContaining('Smart wake'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Water the plants');
    await tester.enterText(find.byType(TextField).last, 'Not the cactus');
    await _tap(tester, find.text('Earphones only'));
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(seconds: 1));
    final WakeAlarm got = app.engine.saved.single;
    expect(got.kind, AlarmKind.reminder);
    expect(got.label, 'Water the plants');
    expect(got.note, 'Not the cactus');
    expect(got.output, RingOutput.earphonesOnly);
    final Duration left = got.nextRing(DateTime.now())!.difference(
          DateTime.now(),
        );
    expect(left.inMinutes, inInclusiveRange(28, 30));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no app alarm without agreeing first',
      (WidgetTester tester) async {
    final _App app = await _pump(
      tester,
      path: '/alarms',
      state: _snapshot(appAccess: const AppAccess()),
    );
    expect(app.engine.calls, isEmpty);
    await _tap(tester, find.text('Add an app alarm'));
    // What Google calls a prominent disclosure, with both answers in sight.
    expect(
      find.textContaining('reads your notifications to ring app alarms'),
      findsOneWidget,
    );
    expect(find.textContaining('closed or not in use'), findsOneWidget);
    expect(find.text('Agree').hitTestable(), findsOneWidget);
    expect(find.text('Not now').hitTestable(), findsOneWidget);

    // Leaving, whichever way, is a no.
    await _tap(tester, find.text('Not now'));
    expect(find.text('Agree'), findsNothing);
    await _tap(tester, find.text('Add an app alarm'));
    await _tap(tester, find.byTooltip('Back'));
    expect(find.text('Agree'), findsNothing);
    expect(app.engine.calls, isEmpty);

    // Yes: consent first, Android's switch second.
    await _tap(tester, find.text('Add an app alarm'));
    await _tap(tester, find.text('Agree'));
    expect(app.engine.calls, <String>['consent true', 'openAppAccess']);
    expect(find.text('Still off'), findsOneWidget);
    app.engine.push(_snapshot());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('APP ALARM'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('consent can be taken back in Settings',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/settings');
    await _tap(tester, find.text('App alarms'));
    expect(find.text('App alarms are on.'), findsOneWidget);
    await _tap(tester, find.text('Stop reading notifications'));
    expect(app.engine.calls, <String>['consent false']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new app alarm: app, person, saved',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/wake-alarm/new?kind=app');
    // Nothing chosen yet: it says so and does not save.
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.engine.saved, isEmpty);
    expect(find.text('Choose an app first.'), findsWidgets);

    await _tap(tester, find.text('Choose an app'));
    await tester.enterText(find.byType(TextField).last, 'cha');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Mail'), findsNothing);
    await tester.tap(find.text('Chat'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Rings for any notification.'), findsOneWidget);

    await _tap(tester, find.text('From someone'));
    expect(find.text('Add who it should be from.'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, 'Mum');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 300));
    // Typed but not added: counts all the same.
    await tester.enterText(find.byType(TextField).first, 'Dad');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Rings for notifications from Mum or Dad.'),
      findsOneWidget,
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(seconds: 1));
    final WakeAlarm got = app.engine.saved.single;
    expect(got.kind, AlarmKind.app);
    expect(got.trigger!.package, 'demo.chat');
    expect(got.trigger!.name, 'Chat');
    expect(got.trigger!.match, AppMatch.title);
    expect(got.trigger!.words, <String>['Mum', 'Dad']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an app alarm keeps everything through an edit',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/wake-alarm/x1');
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(seconds: 1));
    expect(app.engine.saved.single.toJson(), _appAlarm().toJson());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wake up always, or only in light sleep',
      (WidgetTester tester) async {
    final _App app =
        await _pump(tester, path: '/wake-alarm/w1', notifications: true);
    await _tap(tester, find.byTooltip('About: Smart wake'));
    expect(find.text('When it cannot tell, it rings'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('may not ring at all'), findsNothing);
    await _tap(tester, find.text('Only in light sleep'));
    expect(find.textContaining('may not ring at all'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(seconds: 1));
    final WakeAlarm got = app.engine.saved.single;
    expect(got.onlyInLightSleep, isTrue);
    expect(WakeAlarm.fromJson(got.toJson()).smartOnly, isTrue);
    // Alarms saved before there was a choice always ring.
    expect(
      WakeAlarm.fromJson(got.toJson()..remove('smartOnly')).smartOnly,
      isFalse,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('saving with a permission missing leads to it, once',
      (WidgetTester tester) async {
    const MethodChannel channel =
        MethodChannel('flutter.baseflow.com/permissions/methods');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (MethodCall call) async =>
          call.method == 'requestPermissions' ? <int, int>{17: 0} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final _App app = await _pump(tester, path: '/alarms');
    Future<void> add() async {
      await _tap(tester, find.text('Add an alarm'));
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    await add();
    expect(app.engine.saved, hasLength(1));
    expect(find.text('Almost ready.'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Background location'), findsNothing);
    await _tap(tester, find.text('Not now'));
    expect(find.text('Almost ready.'), findsNothing);
    expect(find.text('Add an alarm'), findsOneWidget);
    // "Not now" was an answer.
    await add();
    expect(app.engine.saved, hasLength(2));
    expect(find.text('Almost ready.'), findsNothing);
    // Let the messages at the bottom come and go.
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with everything allowed nothing gets in the way',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/alarms', notifications: true);
    expect(find.byTooltip('Settings'), findsOneWidget);
    await _tap(tester, find.byType(PillSwitch).first);
    expect(app.engine.saved, hasLength(1));
    expect(find.text('Almost ready.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Settings, and what is missing, one tap from every screen',
      (WidgetTester tester) async {
    for (final String path in <String>[
      '/',
      '/alarms',
      '/places',
      '/journal',
      '/sounds',
      '/wake-alarm/w1',
      '/wake-alarm/x1',
      '/night/n0',
      '/night/n0/edit',
    ]) {
      final _App app = await _pump(tester, path: path);
      expect(
        find.byTooltip('Settings: a permission is missing'),
        findsWidgets,
        reason: path,
      );
      await tester
          .tap(find.byTooltip('Settings: a permission is missing').last);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Missing: Notifications'), findsOneWidget, reason: path);
      await _tap(tester, find.text('Permissions'));
      expect(find.text('ONLY FOR PLACES'), findsWidgets, reason: path);
      expect(app.engine.saved, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('an app alarm can be tried on what is showing',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/wake-alarm/x1');
    await _tap(tester, find.text('Try it on what is showing now'));
    expect(app.engine.calls, <String>['try']);
    expect(find.textContaining('would ring for 1 of the 3'), findsOneWidget);
    app.engine.showing = (0, 0);
    await _tap(tester, find.text('Try it on what is showing now'));
    expect(find.textContaining('not showing a notification'), findsOneWidget);
    expect(app.engine.saved, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sounds: tap to add, slide for how much',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/sounds');
    expect(find.byType(Slider), findsOneWidget);
    await _tap(tester, find.text('Ocean'));
    expect(find.byType(Slider), findsNWidgets(2));
    await _tap(tester, find.text('Rain'));
    await _tap(tester, find.text('Ocean'));
    expect(find.byType(Slider), findsNothing);
    expect(app.engine.calls, isEmpty);
    await _tap(tester, find.text('Beach'));
    await _tap(tester, find.text('Play'));
    expect(app.engine.calls, <String>['play ocean+wind 30']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaving the editor with changes asks first',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/alarms');
    await _tap(tester, find.text('Add an alarm'));
    expect(find.text('ALARM'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, 'Oven');
    await _tap(tester, find.byTooltip('Back'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await _tap(tester, find.text('Stay'));
    expect(find.text('Leave without saving?'), findsNothing);
    await _tap(tester, find.byTooltip('Back'));
    await _tap(tester, find.text('Leave'));
    expect(_path(app), '/alarms');
    expect(app.engine.saved, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a night can be deleted from the list, and brought back',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/journal');
    final int before = app.nights.rows.length;
    await _tap(tester, find.byTooltip('Edit or delete').first);
    await _tap(tester, find.text('Delete').last);
    expect(app.nights.rows, hasLength(before - 1));
    await _tap(tester, find.text('UNDO'));
    expect(app.nights.rows, hasLength(before));
    await tester.pump(const Duration(seconds: 10));
    expect(
        app.engine.calls.where((String c) => c.startsWith('clips')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('several nights can be selected and deleted',
      (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/journal');
    await _tap(tester, find.text('Select'));
    await _tap(tester, find.text('Select all'));
    await _tap(tester, find.text('Delete ${app.nights.rows.length}'));
    await _tap(tester, find.text('Delete').last);
    expect(app.nights.rows, isEmpty);
    await tester.pump(const Duration(seconds: 10));
    expect(app.engine.calls, contains('clips n0'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one ring limit for every alarm', (WidgetTester tester) async {
    final _App app = await _pump(tester, path: '/settings');
    await _tap(tester, find.text('20 min'));
    expect(app.engine.savedSettings!.ringMinutes, 20);
    await tester.pumpWidget(const SizedBox());
  });

  group('puzzles', () {
    Future<List<int>> host(
      WidgetTester tester,
      WakePuzzle puzzle, {
      Stream<void>? shakes,
    }) async {
      final List<int> solved = <int>[];
      tester.view
        ..physicalSize = const Size(800, 1800)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: PuzzleView(
                puzzle: puzzle,
                level: 0,
                ink: Colors.black,
                field: Colors.white,
                random: math.Random(3),
                shakes: () => shakes ?? const Stream<void>.empty(),
                onSolved: () => solved.add(1),
              ),
            ),
          ),
        ),
      );
      return solved;
    }

    Future<void> enter(WidgetTester tester, int value) async {
      for (final String c in '$value'.split('')) {
        await tester.tap(find.bySemanticsLabel(c).last);
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.tap(find.bySemanticsLabel('OK').last);
      await tester.pump(const Duration(milliseconds: 250));
    }

    testWidgets('sums: a wrong answer does not count, right ones end it',
        (WidgetTester tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final List<int> solved = await host(tester, WakePuzzle.math);
      await enter(tester, 999);
      expect(find.text('Not quite'), findsOneWidget);
      for (int i = 0; i < 2; i++) {
        expect(solved, isEmpty);
        final String sum =
            tester.widgetList<Text>(find.textContaining(' + ')).first.data!;
        final List<int> n = sum.split(' + ').map(int.parse).toList();
        await enter(tester, n[0] + n[1]);
      }
      expect(solved, <int>[1]);
      semantics.dispose();
    });

    testWidgets('sheep: counting them ends it', (WidgetTester tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final List<int> solved = await host(tester, WakePuzzle.sheep);
      await enter(tester, find.text('🐑').evaluate().length);
      expect(solved, <int>[1]);
      semantics.dispose();
    });

    testWidgets('memory: the shown order ends it', (WidgetTester tester) async {
      final List<int> solved = await host(tester, WakePuzzle.memory);
      final List<int> seen = <int>[];
      int? before;
      while (find.text('WATCH').evaluate().isNotEmpty) {
        await tester.pump(const Duration(milliseconds: 175));
        int? lit;
        for (int i = 0; i < 9; i++) {
          final AnimatedContainer c = tester.widget<AnimatedContainer>(
            find.byKey(ValueKey<String>('tile$i')),
          );
          if ((c.decoration! as BoxDecoration).color == Colors.black) lit = i;
        }
        if (lit != null && lit != before) seen.add(lit);
        before = lit;
      }
      expect(seen, hasLength(4));
      for (final int i in seen) {
        await tester.tap(find.byKey(ValueKey<String>('tile$i')));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(solved, <int>[1]);
    });

    testWidgets('typing: capitals and spacing are forgiven',
        (WidgetTester tester) async {
      final List<int> solved = await host(tester, WakePuzzle.typing);
      final String line = tester
          .widgetList<Text>(find.byType(Text))
          .map((Text t) => t.data ?? '')
          .firstWhere((String t) => t.contains(' ') && t != 'TYPE THIS');
      await tester.enterText(find.byType(TextField), ' ${line.toUpperCase()} ');
      expect(solved, <int>[1]);
    });

    testWidgets('every other puzzle can be swapped for sums',
        (WidgetTester tester) async {
      await host(tester, WakePuzzle.memory);
      await tester.tap(find.text('Do sums instead'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('SUM 1'), findsOneWidget);
    });
  });
}
