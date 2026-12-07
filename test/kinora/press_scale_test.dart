import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/press_scale.dart';
import 'package:plezy/kinora/motion/bitmap_scale.dart';

void main() {
  Future<void> pumpCard(WidgetTester tester) => tester.pumpWidget(
    const MaterialApp(
      home: Center(
        child: KPressScale(
          child: SizedBox(
            key: ValueKey('card'),
            width: 120,
            height: 180,
            child: ColoredBox(color: Colors.red),
          ),
        ),
      ),
    ),
  );

  double scale(WidgetTester tester) => tester.widget<KBitmapScale>(find.byType(KBitmapScale)).scale;

  testWidgets('a touch that turns into a scroll never starts the press spring', (tester) async {
    await pumpCard(tester);
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('card'))));
    // A scroll: the finger passes the touch slop within a few frames.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      expect(scale(tester), 1);
      expect(tester.binding.transientCallbackCount, 0, reason: 'no ticker runs while the finger starts to scroll');
      await gesture.moveBy(const Offset(0, -8));
    }
    await tester.pump(KPressScale.pressDelay * 2);
    expect(scale(tester), 1);
    expect(tester.binding.transientCallbackCount, 0);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(scale(tester), 1);
  });

  testWidgets('a quick tap does not sink the card', (tester) async {
    await pumpCard(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump(KPressScale.pressDelay * 2);
    expect(scale(tester), 1);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a resting finger sinks the card; lifting it springs back', (tester) async {
    await pumpCard(tester);
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('card'))));
    await tester.pump(KPressScale.pressDelay + const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(scale(tester), closeTo(0.96, 0.01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scale(tester), closeTo(1, 0.001));
  });
}
