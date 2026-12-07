import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/motion/bitmap_scale.dart';
import 'package:plezy/kinora/pressable.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: Pressable(onTap: () {}, child: child),
      ),
    ),
  );

  KBitmapScale scale(WidgetTester tester) => tester.widget<KBitmapScale>(find.byType(KBitmapScale));
  FilterQuality? filter(WidgetTester tester) => tester
      .widget<Transform>(find.descendant(of: find.byType(KBitmapScale), matching: find.byType(Transform)))
      .filterQuality;

  testWidgets('a pressed button with text is scaled as a bitmap, and has no layer at rest', (tester) async {
    await pump(tester, const SizedBox(width: 160, height: 48, child: Text('Reproducir')));
    expect(filter(tester), isNull);

    final gesture = await tester.startGesture(tester.getCenter(find.text('Reproducir')));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 16));
    expect(scale(tester).scale, lessThan(1));
    expect(filter(tester), FilterQuality.low);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(scale(tester).scale, 1, reason: 'exactly 1 at rest, not the spring tolerance away from it');
    expect(filter(tester), isNull);
  });

  testWidgets('a pressed glass control keeps the plain transform: it still reads its backdrop', (tester) async {
    await pump(
      tester,
      ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 4, sigmaY: 4),
          child: const SizedBox(width: 48, height: 48, child: Text('x')),
        ),
      ),
    );
    final gesture = await tester.startGesture(tester.getCenter(find.text('x')));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 16));
    expect(scale(tester).scale, lessThan(1));
    expect(filter(tester), isNull);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
