import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/theme/app_theme.dart';
import 'package:geo_alarm/features/about/legal.dart';
import 'package:geo_alarm/features/about/legal_screen.dart';
import 'package:geo_alarm/features/alarms/application/alarm_controller.dart';
import 'package:geo_alarm/features/alarms/application/monitor_status_provider.dart';
import 'package:geo_alarm/features/alarms/domain/alarm.dart';
import 'package:geo_alarm/features/alarms/domain/alarm_enums.dart';
import 'package:geo_alarm/features/alarms/presentation/alarm_editor_screen.dart';
import 'package:geo_alarm/features/alarms/presentation/alarm_ring_screen.dart';
import 'package:geo_alarm/features/alarms/presentation/home_screen.dart';
import 'package:geo_alarm/features/onboarding/onboarding_screen.dart';
import 'package:geo_alarm/features/settings/application/settings_controller.dart';
import 'package:geo_alarm/features/settings/presentation/settings_screen.dart';
import 'package:geo_alarm/providers/app_providers.dart';
import 'package:geo_alarm/services/permission_service.dart';

import 'support/fakes.dart';

/// Every main screen on a small phone, a phone on its side, a tablet and a
/// tablet on its side, in both themes, with large text on the small phone.
/// Any overflow or build error fails the test.
const Map<String, Size> _sizes = <String, Size>{
  'small phone': Size(320, 568),
  'phone landscape': Size(740, 360),
  'tablet': Size(800, 1280),
  'tablet landscape': Size(1280, 800),
};

Alarm _alarm(String id, {AlarmState state = AlarmState.monitoring}) => Alarm(
      id: id,
      title: 'Bengaluru City Railway Station, Platform 7',
      latitude: 12.97,
      longitude: 77.57,
      address: 'Gubbi Thotadappa Rd, Sevashrama, Bengaluru, Karnataka 560023',
      triggerDistance: 1500,
      state: state,
      repeatMode: RepeatMode.daily,
      scheduleType: ScheduleType.repeating,
      lastTriggeredAt: state == AlarmState.ringing ? DateTime.now() : null,
      ringDistanceMetres: state == AlarmState.ringing ? 1400 : null,
      createdAt: DateTime(2026),
    );

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  required Size size,
  required bool dark,
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final MemoryAlarms alarms = MemoryAlarms();
  await alarms.save(_alarm('a1'));
  await alarms.save(_alarm('ring', state: AlarmState.ringing));

  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        alarmRepositoryProvider.overrideWithValue(alarms),
        settingsRepositoryProvider.overrideWithValue(MemorySettings()),
        alarmListProvider.overrideWith(
          (Ref ref) => Stream<List<Alarm>>.value(
            <Alarm>[_alarm('a1'), _alarm('ring', state: AlarmState.ringing)],
          ),
        ),
        monitorStatusProvider.overrideWith(
          (Ref ref) =>
              Stream<MonitorStatus>.value(const MonitorStatus.stopped()),
        ),
        permissionStatusProvider.overrideWith(
          (Ref ref) async => const PermissionStatusSnapshot(
            locationWhenInUse: true,
            locationAlways: false,
            notifications: true,
            ignoringBatteryOptimizations: false,
            locationServiceEnabled: true,
            fullScreenIntent: true,
          ),
        ),
        appVersionProvider.overrideWith((Ref ref) async => '1.0.0 (1)'),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: screen,
      ),
    ),
  );
  // Animations repeat forever, so settle by time, not pumpAndSettle.
  for (int i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void main() {
  final Map<String, Widget Function()> screens = <String, Widget Function()>{
    'onboarding': () => const OnboardingScreen(),
    'home': () => const HomeScreen(),
    'editor': () => const AlarmEditorScreen(alarmId: 'a1'),
    'settings': () => const SettingsScreen(),
    'ringing': () => const AlarmRingScreen(alarmId: 'ring'),
    'privacy': () => LegalScreen(document: privacyPolicy()),
  };

  for (final MapEntry<String, Widget Function()> screen in screens.entries) {
    for (final MapEntry<String, Size> size in _sizes.entries) {
      for (final bool dark in <bool>[false, true]) {
        final bool large = size.key == 'small phone';
        testWidgets(
            '${screen.key} · ${size.key} · ${dark ? 'night' : 'paper'}'
            '${large ? ' · 130% text' : ''}', (WidgetTester tester) async {
          await _pump(
            tester,
            screen.value(),
            size: size.value,
            dark: dark,
            textScale: large ? 1.3 : 1,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('onboarding: every page fits a small phone', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      const OnboardingScreen(),
      size: const Size(320, 568),
      dark: false,
      textScale: 1.3,
    );
    for (int i = 0; i < 3; i++) {
      await tester.tap(find.text('Next'));
      for (int k = 0; k < 4; k++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Get started'), findsOneWidget);
    expect(find.textContaining('even when the app is closed'), findsOneWidget);
    expect(find.textContaining('Terms', findRichText: true), findsOneWidget);
  });
}
