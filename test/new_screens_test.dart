import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/theme/app_theme.dart';
import 'package:geo_alarm/features/about/legal.dart';
import 'package:geo_alarm/features/about/legal_screen.dart';
import 'package:geo_alarm/features/alarms/presentation/widgets/distance_selector.dart';

/// The screens added for snooze and the legal pages, on a small (360 x 740)
/// phone in both themes and at a large text size. Overflows fail the test.
Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required bool dark,
  double textScale = 1,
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
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  expect(tester.takeException(), isNull);
}

void main() {
  for (final bool dark in <bool>[false, true]) {
    final String theme = dark ? 'night' : 'paper';

    testWidgets(
        'snooze selector: options are metres inside the radius ($theme)',
        (WidgetTester tester) async {
      double? picked;
      await _pump(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: SnoozeSelector(
              radius: 1000,
              fraction: 0.5,
              onChanged: (double f) => picked = f,
            ),
          ),
        ),
        dark: dark,
      );
      expect(find.text('OFF'), findsOneWidget);
      expect(find.text('250 M'), findsOneWidget);
      expect(find.text('500 M'), findsOneWidget);
      expect(find.text('750 M'), findsOneWidget);
      await tester.tap(find.text('250 M'));
      expect(picked, 0.25);
      await tester.tap(find.text('OFF'));
      expect(picked, 0);
    });

    testWidgets(
        'snooze selector explains a radius too small to snooze ($theme)',
        (WidgetTester tester) async {
      await _pump(
        tester,
        Scaffold(
          body: SnoozeSelector(radius: 50, fraction: 0.25, onChanged: (_) {}),
        ),
        dark: dark,
      );
      // 50 m: only the 30 m ring (from 50 % / 75 %) is meaningful.
      expect(find.text('30 M'), findsWidgets);
    });

    for (final LegalDocument doc in <LegalDocument>[
      privacyPolicy(),
      termsOfUse(),
    ]) {
      testWidgets('${doc.title} renders and scrolls to the end ($theme)',
          (WidgetTester tester) async {
        await _pump(
          tester,
          LegalScreen(document: doc),
          dark: dark,
          textScale: 1.3,
        );
        expect(find.text(doc.title), findsOneWidget);
        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, -20000),
          4000,
        );
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        expect(find.text(doc.sections.last.heading), findsOneWidget);
      });
    }
  }

  test('legal texts never contain a placeholder', () {
    for (final LegalDocument doc in <LegalDocument>[
      privacyPolicy(),
      termsOfUse(),
    ]) {
      final String all = <String>[
        doc.summary,
        for (final LegalSection s in doc.sections) ...s.paragraphs,
      ].join('\n');
      expect(all, isNot(contains('TODO')));
      expect(all, isNot(contains('[')));
      expect(all, contains(LegalInfo.contactLine));
      expect(all, contains(LegalInfo.who));
    }
  });
}
