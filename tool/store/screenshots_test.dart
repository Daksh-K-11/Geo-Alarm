// Renders the store screenshots and the feature graphic from the real app
// screens, with demo data (never anyone's real places).
//
//   flutter test tool/store/screenshots_test.dart
//
// Writes store/screenshots/*.png (1080 x 2160, Google Play's phone format)
// and store/feature_graphic.png (1024 x 500).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/theme/app_theme.dart';
import 'package:geo_alarm/core/theme/survey.dart';
import 'package:geo_alarm/features/alarms/application/alarm_controller.dart';
import 'package:geo_alarm/features/alarms/application/monitor_status_provider.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';
import 'package:geo_alarm/features/alarms/presentation/alarm_ring_screen.dart';
import 'package:geo_alarm/features/alarms/presentation/home_screen.dart';
import 'package:geo_alarm/features/onboarding/onboarding_screen.dart';
import 'package:geo_alarm/features/settings/application/settings_controller.dart';
import 'package:geo_alarm/features/settings/presentation/settings_screen.dart';
import 'package:geo_alarm/features/sleep/application/sleep_controller.dart';
import 'package:geo_alarm/features/sleep/domain/app_trigger.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_night.dart';
import 'package:geo_alarm/features/sleep/domain/sleep_state.dart';
import 'package:geo_alarm/features/sleep/domain/wake_alarm.dart';
import 'package:geo_alarm/features/sleep/presentation/alarms_screen.dart';
import 'package:geo_alarm/features/sleep/presentation/journal_screen.dart';
import 'package:geo_alarm/features/sleep/presentation/tonight_screen.dart';
import 'package:geo_alarm/features/sleep/presentation/wake_editor_screen.dart';
import 'package:geo_alarm/features/sleep/presentation/wake_ring_screen.dart';
import 'package:geo_alarm/core/constants/app_constants.dart';
import 'package:geo_alarm/providers/app_providers.dart';
import 'package:geo_alarm/services/permission_service.dart';

import '../../test/support/fakes.dart';
import '../app_icon/icon_geometry.dart';

const Size _logical = Size(400, 800);
const double _dpr = 2.7; // -> 1080 x 2160

Alarm _demo(
  String id,
  String title,
  String address, {
  double radius = 1000,
  AlarmState state = AlarmState.monitoring,
  bool enabled = true,
  ScheduleType schedule = ScheduleType.always,
  RepeatMode repeat = RepeatMode.once,
}) =>
    Alarm(
      id: id,
      title: title,
      latitude: 12.97,
      longitude: 77.57,
      address: address,
      triggerDistance: radius,
      isEnabled: enabled,
      state: enabled ? state : AlarmState.idle,
      scheduleType: schedule,
      repeatMode: repeat,
      ringtoneName: 'Chime',
      lastTriggeredAt: state == AlarmState.ringing ? DateTime.now() : null,
      ringDistanceMetres: state == AlarmState.ringing ? 940 : null,
      createdAt: DateTime(2026, 12, 1),
    );

final List<Alarm> _alarms = <Alarm>[
  _demo('a', 'Central Station', 'Platform 4, Central Station'),
  _demo(
    'b',
    'Office',
    'Tech Park, Outer Ring Road',
    radius: 500,
    schedule: ScheduleType.repeating,
    repeat: RepeatMode.weekdays,
  ),
  _demo('c', 'Airport T2', 'Terminal 2, Departures', radius: 5000),
  _demo('d', "Mom's place", 'Lake View Road', radius: 300, enabled: false),
];

WakeAlarm _timer(
  AlarmKind kind,
  String id,
  int hour,
  int minute,
  String label, {
  String note = '',
  Set<int> days = const <int>{},
  RingOutput output = RingOutput.speaker,
  bool insist = false,
}) {
  final WakeAlarm a =
      WakeAlarm.fresh(kind, id, DateTime(2026, 12, 25, 12)).copyWith(
    hour: hour,
    minute: minute,
    label: label,
    note: note,
    days: days,
    output: output,
    insist: insist,
  );
  return WakeAlarm.fromJson(<String, dynamic>{
    ...a.toJson(),
    'nextAt': a.nextRing(DateTime.now())!.millisecondsSinceEpoch,
  });
}

final WakeAlarm _pills = _timer(
  AlarmKind.reminder,
  'r1',
  20,
  30,
  'Call Grandma',
  note: 'Ask about the garden, and Sunday lunch',
  output: RingOutput.earphones,
  insist: true,
);

final List<WakeAlarm> _timers = <WakeAlarm>[
  _timer(AlarmKind.wake, 'w', 6, 45, '', days: <int>{1, 2, 3, 4, 5, 6, 7}),
  _timer(
    AlarmKind.alarm,
    'a1',
    13,
    30,
    'Back from lunch',
    days: <int>{1, 2, 3, 4, 5},
    output: RingOutput.earphonesOnly,
  ),
  _timer(AlarmKind.alarm, 'a2', 18, 0, 'Leave for training'),
  // Invented people, and a letter instead of the app's own icon.
  WakeAlarm.fresh(AlarmKind.app, 'x1', DateTime(2026, 12, 25, 12)).copyWith(
    trigger: const AppTrigger(
      package: 'demo.mail',
      name: 'Gmail',
      match: AppMatch.title,
      words: <String>['Anita Rao (CEO)'],
    ),
  ),
  _pills,
  _timer(AlarmKind.reminder, 'r2', 21, 0, 'Water the plants'),
];

/// Only for the editor, so that the list of alarms stays short.
final WakeAlarm _teams = WakeAlarm.fresh(
  AlarmKind.app,
  'x2',
  DateTime(2026, 12, 25, 12),
).copyWith(
  trigger: const AppTrigger(
    package: 'demo.work',
    name: 'Microsoft Teams',
    match: AppMatch.title,
    words: <String>['Priya Shah', 'Rahul Verma', 'Neha Iyer'],
  ),
);

List<SleepNight> _nights() {
  final DateTime now = DateTime.now();
  return <SleepNight>[
    for (int i = 0; i < 28; i++)
      if (i % 9 != 5)
        sampleNight(
          'n$i',
          DateTime(now.year, now.month, now.day - i, 6, 30 + (i * 7) % 40),
          tags: i % 3 == 0 ? <String>['late coffee'] : null,
        ),
  ];
}

Future<void> _fonts() async {
  Future<void> load(String family, List<String> files) async {
    final FontLoader l = FontLoader(family);
    for (final String f in files) {
      l.addFont(
        Future<ByteData>.value(ByteData.sublistView(File(f).readAsBytesSync())),
      );
    }
    await l.load();
  }

  await load('BigShouldersDisplay', <String>[
    'assets/fonts/BigShouldersDisplay-Bold.ttf',
  ]);
  await load('InstrumentSans', <String>[
    'assets/fonts/InstrumentSans-Regular.ttf',
    'assets/fonts/InstrumentSans-Medium.ttf',
    'assets/fonts/InstrumentSans-SemiBold.ttf',
  ]);
  await load('JetBrainsMono', <String>[
    'assets/fonts/JetBrainsMono-Medium.ttf',
    'assets/fonts/JetBrainsMono-Bold.ttf',
  ]);
  // The icon font ships with the Flutter SDK: walk up from the test runner.
  Directory dir = File(Platform.resolvedExecutable).parent;
  String icons = '';
  for (int i = 0; i < 8; i++) {
    final File f = File(
      '${dir.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    );
    final File g = File(
      '${dir.path}/cache/artifacts/material_fonts/materialicons-regular.otf',
    );
    if (f.existsSync()) icons = f.path;
    if (g.existsSync()) icons = g.path;
    if (icons.isNotEmpty) break;
    dir = dir.parent;
  }
  await load('MaterialIcons', <String>[icons]);
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget screen, {
  bool dark = false,
  bool ringing = false,
  RingState? wakeRing,
  List<WakeAlarm> extra = const <WakeAlarm>[],
  Future<void> Function()? before,
}) async {
  tester.view
    ..physicalSize = _logical * _dpr
    ..devicePixelRatio = _dpr;
  final GlobalKey key = GlobalKey();
  final MemoryAlarms repo = MemoryAlarms();
  for (final Alarm a in _alarms) {
    await repo.save(a);
  }
  final Alarm ringingAlarm = _demo(
    'ring',
    'Central Station',
    'Platform 4, Central Station',
    state: AlarmState.ringing,
  );
  await repo.save(ringingAlarm);

  await tester.pumpWidget(
    ProviderScope(
      // A new container per shot: Riverpod keeps the state of the first one
      // when only the overrides change.
      key: UniqueKey(),
      overrides: <Override>[
        alarmRepositoryProvider.overrideWithValue(repo),
        settingsRepositoryProvider.overrideWithValue(MemorySettings()),
        sleepEngineProvider.overrideWithValue(
          FakeSleepEngine(
            SleepSnapshot(
              alarms: <WakeAlarm>[..._timers, ...extra],
              ring: wakeRing,
              appAccess: const AppAccess(granted: true, consent: true),
            ),
          ),
        ),
        sleepRepositoryProvider.overrideWithValue(MemoryNights(_nights())),
        alarmListProvider.overrideWith(
          (Ref ref) => Stream<List<Alarm>>.value(
            <Alarm>[..._alarms, if (ringing) ringingAlarm],
          ),
        ),
        monitorStatusProvider.overrideWith(
          (Ref ref) => Stream<MonitorStatus>.value(
            MonitorStatus(
              running: true,
              nearestMetres: 1400,
              intervalSeconds: 20,
              accuracyMetres: 8,
              usingGps: true,
              speedMetresPerSecond: 11,
              distances: const <String, double>{
                'a': 1400,
                'b': 8200,
                'c': 21000,
              },
              lastTick: DateTime.now(),
            ),
          ),
        ),
        permissionStatusProvider.overrideWith(
          (Ref ref) async => const PermissionStatusSnapshot(
            locationWhenInUse: true,
            locationAlways: true,
            notifications: true,
            ignoringBatteryOptimizations: true,
            locationServiceEnabled: true,
            fullScreenIntent: true,
          ),
        ),
        appVersionProvider.overrideWith((Ref ref) async => '1.1.0'),
      ],
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: screen,
        ),
      ),
    ),
  );
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 350));
  }
  if (before != null) await before();
  await tester.runAsync(() async {
    final RenderRepaintBoundary b =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image img = await b.toImage(pixelRatio: _dpr);
    final ByteData? png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('store/screenshots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _fonts();
  });

  testWidgets('store screenshots', (WidgetTester tester) async {
    await _shoot(
      tester,
      '1_onboarding',
      const OnboardingScreen(),
      // Until the sun in the picture is up.
      before: () => tester.pump(const Duration(milliseconds: 1300)),
    );
    await _shoot(tester, '2_alarms', const AlarmsScreen());
    await _shoot(
      tester,
      '3_reminder',
      const WakeRingScreen(),
      wakeRing: RingState(
        alarm: _pills,
        snoozesUsed: 0,
        startedAt: DateTime.now(),
      ),
    );
    await _shoot(tester, '4_tonight_night', const TonightScreen(), dark: true);
    await _shoot(tester, '5_journal', const JournalScreen());
    await _shoot(tester, '6_places', const HomeScreen());
    await _shoot(
      tester,
      '7_app_alarm',
      const WakeEditorScreen(alarmId: 'x2'),
      extra: <WakeAlarm>[_teams],
    );
    await _shoot(
      tester,
      '8_arrived',
      const AlarmRingScreen(alarmId: 'ring'),
      ringing: true,
    );
    // Timers of the last screen end with it.
    await tester.pumpWidget(const SizedBox());
    tester.view.reset();
  });

  testWidgets('feature graphic', (WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1024, 500)
      ..devicePixelRatio = 1;
    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const _FeatureGraphic(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 2900));
    await tester.runAsync(() async {
      final RenderRepaintBoundary b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final ui.Image img = await b.toImage();
      final ByteData? png =
          await img.toByteData(format: ui.ImageByteFormat.png);
      File('store/feature_graphic.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
    tester.view.reset();
  });
}

/// 1024 x 500: the mark, the promise, the wordmark.
class _FeatureGraphic extends StatelessWidget {
  const _FeatureGraphic();

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Scaffold(
      backgroundColor: const Color(IconGeometry.background),
      body: Row(
        children: <Widget>[
          const SizedBox(width: 56),
          SizedBox.square(
            dimension: 360,
            child: CustomPaint(painter: _MarkPainter()),
          ),
          const SizedBox(width: 48),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  AppConstants.appName.toUpperCase().split(' ').join(' • '),
                  style: s.mono(
                    18,
                    color: s.ink,
                    weight: FontWeight.w700,
                    tracking: 6,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Right time.\nRight place.',
                  style: s.display(84, color: const Color(IconGeometry.dot)),
                ),
                const SizedBox(height: 16),
                Text(
                  'Wake up. Remember. Arrive. All private.',
                  style: s.sans(24, weight: FontWeight.w500, color: s.inkMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 40),
        ],
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size size) {
    final double k = size.width / 72;
    c.scale(k);
    c.translate(-18, -18);
    // Soft contour rings behind the mark.
    for (int i = 1; i <= 4; i++) {
      c.drawCircle(
        const Offset(IconGeometry.cx, IconGeometry.cy),
        IconGeometry.ringRadius + 6.0 * i,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5
          ..color =
              const Color(IconGeometry.ring).withValues(alpha: 0.22 - i * 0.04),
      );
    }
    c.drawArc(
      Rect.fromCircle(
        center: const Offset(IconGeometry.cx, IconGeometry.cy),
        radius: IconGeometry.ringRadius,
      ),
      IconGeometry.arcStart,
      IconGeometry.arcSweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = IconGeometry.ringStroke
        ..color = const Color(IconGeometry.ring),
    );
    c.drawCircle(
      Offset(IconGeometry.dotX, IconGeometry.dotY),
      IconGeometry.dotRadius,
      Paint()..color = const Color(IconGeometry.dot),
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}
