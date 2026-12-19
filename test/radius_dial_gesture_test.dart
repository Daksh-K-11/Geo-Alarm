import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_alarm/core/theme/app_theme.dart';
import 'package:geo_alarm/core/ui/radius_dial.dart';

/// The dial sits in a vertically scrolling editor. These drive real gestures
/// on it to prove scrolling past it never changes the radius, while
/// deliberate turns still do.
void main() {
  late double value;
  late ScrollController scroll;

  Future<Rect> pumpDial(WidgetTester tester) async {
    value = 1000;
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) => ListView(
              controller: scroll,
              children: <Widget>[
                const SizedBox(height: 120),
                RadiusDial(
                  value: value,
                  onChanged: (double v) => setState(() => value = v),
                ),
                const SizedBox(height: 1200),
              ],
            ),
          ),
        ),
      ),
    );
    return tester.getRect(find.byType(RadiusDial));
  }

  /// A point on the ring band at [angle] (radians, 0 = right, clockwise).
  Offset onRing(Rect r, double angleDegrees) {
    final double radius = r.shortestSide / 2 - 16 - 8;
    final double a = angleDegrees * 3.141592653589793 / 180;
    return r.center + Offset.fromDirection(a, radius);
  }

  testWidgets('a vertical swipe starting on the ring scrolls, not turns',
      (WidgetTester tester) async {
    final Rect r = await pumpDial(tester);
    // Left side of the ring: here a turn is also a vertical motion, the
    // worst case for telling the two apart.
    await tester.dragFrom(onRing(r, 180), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(value, 1000);
    expect(scroll.offset, greaterThan(150));
  });

  testWidgets('a fling across the top of the ring scrolls, not turns',
      (WidgetTester tester) async {
    final Rect r = await pumpDial(tester);
    await tester.flingFrom(onRing(r, -90), const Offset(12, -300), 2000);
    await tester.pumpAndSettle();
    expect(value, 1000);
    expect(scroll.offset, greaterThan(150));
  });

  testWidgets('a tap on the ring does not change the value',
      (WidgetTester tester) async {
    final Rect r = await pumpDial(tester);
    await tester.tapAt(onRing(r, 160));
    await tester.pumpAndSettle();
    await tester.tapAt(onRing(r, 20));
    await tester.pumpAndSettle();
    expect(value, 1000);
  });

  testWidgets('a resting touch that catches a fling does not grab the dial',
      (WidgetTester tester) async {
    final Rect r = await pumpDial(tester);
    await tester.flingFrom(
      r.bottomCenter + const Offset(0, -4),
      const Offset(0, -150),
      1500,
    );
    await tester.pump(const Duration(milliseconds: 16));
    final double before = value;
    final TestGesture g = await tester.startGesture(onRing(r, 180));
    await tester.pump(const Duration(milliseconds: 300));
    await g.moveBy(const Offset(0, -60));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(value, before);
  });

  testWidgets('sideways drag along the top of the ring turns it',
      (WidgetTester tester) async {
    final Rect r = await pumpDial(tester);
    final TestGesture g = await tester.startGesture(onRing(r, -90));
    for (int i = 0; i < 10; i++) {
      await g.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(value, greaterThan(1000));
    expect(scroll.offset, 0);
  });

  testWidgets('rest then drag turns it, even vertically at the side',
      (WidgetTester tester) async {
    final Rect r = await pumpDial(tester);
    final TestGesture g = await tester.startGesture(onRing(r, 180));
    await tester.pump(const Duration(milliseconds: 250)); // the grab
    for (int i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, -10)); // up the left side = clockwise
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(value, greaterThan(1000));
    expect(scroll.offset, 0);
  });

  testWidgets('turning is relative: grabbing far from the value does not jump',
      (WidgetTester tester) async {
    final Rect r = await pumpDial(tester);
    // 1 km sits near the top; grab at the far bottom-right end (20 km).
    final TestGesture g = await tester.startGesture(onRing(r, 40));
    await tester.pump(const Duration(milliseconds: 250));
    await g.moveBy(const Offset(0, 3));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(value, inInclusiveRange(900, 1100));
  });
}
