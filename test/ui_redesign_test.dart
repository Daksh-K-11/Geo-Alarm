import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/constants/app_constants.dart';
import 'package:geo_alarm/core/theme/app_theme.dart';
import 'package:geo_alarm/core/ui/hold_to_stop.dart';
import 'package:geo_alarm/core/ui/radius_dial.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/alarm_card.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/distance_selector.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/ringtone_selector.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/schedule_selector.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/vibration_selector.dart';

/// Renders the redesigned UI on a small (360 x 740 dp) phone in both themes.
/// Any RenderFlex overflow or build error fails the test.

Alarm _alarm({
  bool enabled = true,
  ScheduleType schedule = ScheduleType.always,
  RepeatMode repeat = RepeatMode.once,
  AlarmState state = AlarmState.monitoring,
  bool window = false,
  String title = 'Bengaluru City Railway Station, Platform 7',
}) =>
    Alarm(
      id: 'a1',
      title: title,
      latitude: 12.9767,
      longitude: 77.5713,
      address: 'Gubbi Thotadappa Rd, Sevashrama, Bengaluru, Karnataka 560023',
      triggerDistance: 1500,
      isEnabled: enabled,
      state: state,
      scheduleType: schedule,
      repeatMode: repeat,
      hasTimeWindow: window,
      startTimeHour: window ? 9 : null,
      startTimeMinute: window ? 0 : null,
      endTimeHour: window ? 17 : null,
      endTimeMinute: window ? 30 : null,
      scheduledDate:
          schedule == ScheduleType.specificDate ? DateTime(2030, 1, 15) : null,
      createdAt: DateTime(2026),
    );

Future<void> _render(
  WidgetTester tester,
  Widget child, {
  required bool dark,
}) async {
  tester.view
    ..physicalSize = const Size(360 * 3, 740 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    ),
  );
  // Let staggered reveals and implicit animations finish (several widgets
  // repeat forever, so pumpAndSettle would never return).
  await tester.pump(const Duration(milliseconds: 900));
  await tester.pump(const Duration(milliseconds: 900));
  expect(tester.takeException(), isNull);
}

void main() {
  group('RadiusDial mapping', () {
    test('ends of the dial are the configured limits', () {
      expect(RadiusDial.toT(AppConstants.minTriggerDistance), 0);
      expect(RadiusDial.toT(AppConstants.maxTriggerDistance), 1);
      expect(RadiusDial.fromT(0), AppConstants.minTriggerDistance);
      expect(RadiusDial.fromT(1), AppConstants.maxTriggerDistance);
    });

    test('preset distances survive a round trip through the dial', () {
      for (final double m in <double>[200, 500, 1000, 2000, 5000]) {
        expect(RadiusDial.fromT(RadiusDial.toT(m)), m);
      }
    });

    test('snapping uses readable steps and stays in range', () {
      expect(RadiusDial.snap(123), 125);
      expect(RadiusDial.snap(733), 730);
      expect(RadiusDial.snap(2420), 2400);
      expect(RadiusDial.snap(3333), 3300);
      expect(RadiusDial.snap(12345), 12500);
      expect(RadiusDial.snap(1), AppConstants.minTriggerDistance);
      expect(RadiusDial.snap(99999), AppConstants.maxTriggerDistance);
    });
  });

  for (final bool dark in <bool>[false, true]) {
    final String theme = dark ? 'night' : 'paper';

    testWidgets('alarm cards render in every state ($theme)', (
      WidgetTester tester,
    ) async {
      await _render(
        tester,
        Column(
          children: <Widget>[
            for (final Alarm a in <Alarm>[
              _alarm(),
              _alarm(enabled: false, state: AlarmState.idle),
              _alarm(
                schedule: ScheduleType.repeating,
                repeat: RepeatMode.weekdays,
                window: true,
              ),
              _alarm(state: AlarmState.ringing, title: 'Home'),
              _alarm(schedule: ScheduleType.specificDate),
            ])
              AlarmCard(
                alarm: a,
                index: 1,
                onTap: () {},
                onToggle: (_) {},
                onDelete: () {},
                onDuplicate: () {},
                onMore: () {},
              ),
          ],
        ),
        dark: dark,
      );
      expect(find.byType(AlarmCard), findsNWidgets(5));
    });

    testWidgets('schedule selector renders every mode ($theme)', (
      WidgetTester tester,
    ) async {
      await _render(
        tester,
        Column(
          children: <Widget>[
            for (final Alarm a in <Alarm>[
              _alarm(),
              _alarm(schedule: ScheduleType.specificDate, window: true),
              _alarm(
                schedule: ScheduleType.repeating,
                repeat: RepeatMode.custom,
                window: true,
              ),
            ])
              ScheduleSelector(alarm: a, onChanged: (_) {}),
          ],
        ),
        dark: dark,
      );
    });

    testWidgets('radius, sound and haptics sections render ($theme)', (
      WidgetTester tester,
    ) async {
      await _render(
        tester,
        Column(
          children: <Widget>[
            DistanceSelector(value: 750, onChanged: (_) {}),
            RingtoneSelector(
              choice: const RingtoneChoice(
                source: RingtoneSource.bundled,
                name: 'Classic',
                path: 'assets/sounds/classic.mp3',
              ),
              onChanged: (_) {},
              onPreview: () {},
              onStopPreview: () {},
              isPreviewing: true,
            ),
            VibrationSelector(
              preset: VibrationPreset.values.first,
              onChanged: (_) {},
            ),
          ],
        ),
        dark: dark,
      );
    });
  }

  testWidgets('choosing "Repeat" never leaves a one-time repeat mode', (
    WidgetTester tester,
  ) async {
    Alarm? changed;
    await _render(
      tester,
      ScheduleSelector(
        alarm: _alarm(),
        onChanged: (Alarm a) => changed = a,
      ),
      dark: false,
    );
    await tester.tap(find.text('Repeat'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(changed?.scheduleType, ScheduleType.repeating);
    expect(changed?.repeatMode, RepeatMode.daily);
    expect(changed?.isRepeating, isTrue);
  });

  testWidgets('removing the last repeat day is refused', (
    WidgetTester tester,
  ) async {
    Alarm? changed;
    final Alarm only = _alarm(
      schedule: ScheduleType.repeating,
      repeat: RepeatMode.custom,
    ).copyWith(repeatDays: <int>[3]);
    await _render(
      tester,
      ScheduleSelector(alarm: only, onChanged: (Alarm a) => changed = a),
      dark: false,
    );
    await tester.tap(find.bySemanticsLabel('Wed'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(changed?.effectiveRepeatDays, <int>[3]);
  });

  testWidgets('a radius preset sets that exact distance', (
    WidgetTester tester,
  ) async {
    double? value;
    await _render(
      tester,
      DistanceSelector(value: 750, onChanged: (double v) => value = v),
      dark: false,
    );
    await tester.tap(find.text('1 KM'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(value, 1000);
  });

  group('HoldToStop', () {
    Future<int> hold(WidgetTester tester, Duration duration) async {
      int confirmed = 0;
      await _render(
        tester,
        Center(
          child: HoldToStop(
            color: Colors.black,
            onColor: Colors.white,
            onConfirmed: () => confirmed++,
          ),
        ),
        dark: false,
      );
      final TestGesture g =
          await tester.startGesture(tester.getCenter(find.byType(HoldToStop)));
      for (int i = 0; i < duration.inMilliseconds ~/ 50; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await g.up();
      await tester.pump(const Duration(milliseconds: 900));
      return confirmed;
    }

    testWidgets('a quick tap does not stop the alarm', (
      WidgetTester tester,
    ) async {
      expect(await hold(tester, const Duration(milliseconds: 200)), 0);
    });

    testWidgets('holding past the threshold stops it exactly once', (
      WidgetTester tester,
    ) async {
      expect(await hold(tester, const Duration(milliseconds: 1500)), 1);
    });
  });
}
