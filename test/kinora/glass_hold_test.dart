import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/tokens.dart';

void main() {
  Widget glass({required bool held}) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: GlassHold(
        held: held,
        child: const GlassSurface(child: SizedBox(width: 120, height: 44)),
      ),
    ),
  );

  BackdropFilter filter(WidgetTester tester) => tester.widget(find.byType(BackdropFilter));

  Color tint(WidgetTester tester) {
    final box = tester
        .widgetList<DecoratedBox>(find.descendant(of: find.byType(GlassSurface), matching: find.byType(DecoratedBox)))
        .map((b) => b.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.color != null && d.boxShadow == null);
    return box.color!;
  }

  testWidgets('held glass wears the flat tint and reads no backdrop', (tester) async {
    await tester.pumpWidget(glass(held: true));
    expect(filter(tester).enabled, isFalse);
    expect(tint(tester), GlassSurface.flatTint(KColors.glassTint));
  });

  testWidgets('released, the blur eases back in instead of switching on in one frame', (tester) async {
    await tester.pumpWidget(glass(held: true));
    await tester.pumpWidget(glass(held: false));

    final ui.ImageFilter rest = GlassSurface.filterFor(14, 2.1);
    final seen = <ui.ImageFilter?>{};
    final tints = <Color>[];
    for (var t = 0; t < 30; t++) {
      seen.add(filter(tester).filter);
      tints.add(tint(tester));
      expect(filter(tester).enabled, isTrue);
      await tester.pump(const Duration(milliseconds: 8));
    }
    // Several intermediate blurs, and the tint moves from flat to the glass tint.
    expect(seen.length, greaterThan(4));
    expect(tints.first, isNot(KColors.glassTint));
    expect(tints.first.a, greaterThan(tints.last.a));
    expect(tints.last, KColors.glassTint);
    expect(identical(filter(tester).filter, rest), isFalse, reason: 'its own slot, not the shared filter');

    // At rest nothing animates any more.
    await tester.pump(GlassSurface.settleDuration);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('glass never held does not animate', (tester) async {
    await tester.pumpWidget(glass(held: false));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tint(tester), KColors.glassTint);
  });
}
