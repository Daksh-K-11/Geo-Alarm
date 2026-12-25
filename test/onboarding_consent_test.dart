import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/theme/app_theme.dart';
import 'package:geo_alarm/features/onboarding/onboarding_screen.dart';
import 'package:geo_alarm/providers/app_providers.dart';

import 'support/fakes.dart';

/// Agreeing only counts if people could see what they agreed to: the whole
/// sentence must be on screen together with both buttons, without scrolling.
void main() {
  setUpAll(() async {
    // The test font is far wider than the real ones.
    for (final (String family, String file) in const <(String, String)>[
      ('InstrumentSans', 'InstrumentSans-Medium'),
      ('BigShouldersDisplay', 'BigShouldersDisplay-Bold'),
      ('JetBrainsMono', 'JetBrainsMono-Medium'),
    ]) {
      final Uint8List bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(family)
            ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes))))
          .load();
    }
  });

  for (final (Size size, double text) in const <(Size, double)>[
    (Size(393, 852), 1),
    (Size(360, 640), 1),
    (Size(320, 720), 1.3),
    (Size(320, 568), 1.3),
    (Size(740, 360), 1),
  ]) {
    testWidgets('the agreement is visible at $size, text x$text',
        (WidgetTester tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final GlobalKey key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            settingsRepositoryProvider.overrideWithValue(MemorySettings()),
          ],
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: AppTheme.light(),
              builder: (BuildContext context, Widget? child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(text)),
                child: child!,
              ),
              home: const OnboardingScreen(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      for (int i = 0; i < 4; i++) {
        await tester.tap(find.text('Next'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      final String? out = Platform.environment['OUT'];
      if (out != null) {
        await tester.runAsync(() async {
          final ui.Image img = await (key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
          final ByteData? png =
              await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/${size.width}.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
      final Rect line = tester.getRect(
        find.textContaining('guardian', findRichText: true).last,
      );
      // What the scrolling area shows, not just where the text would be.
      final Rect seen = tester.getRect(find.byType(SingleChildScrollView).last);
      final Rect title = tester.getRect(find.textContaining('Ready when'));
      expect(title.top, greaterThanOrEqualTo(seen.top));
      expect(line.bottom, lessThanOrEqualTo(seen.bottom));
      expect(find.text('Accept without location'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
