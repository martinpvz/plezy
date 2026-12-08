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

  testWidgets('released, the filter is the rest filter at once and only the tint eases', (tester) async {
    await tester.pumpWidget(glass(held: true));
    final held = filter(tester).filter;
    final cached = GlassSurface.debugFilterCount;
    await tester.pumpWidget(glass(held: false));

    final seen = <ui.ImageFilter?>{};
    final tints = <Color>[];
    for (var t = 0; t < 50; t++) {
      seen.add(filter(tester).filter);
      tints.add(tint(tester));
      expect(filter(tester).enabled, isTrue);
      await tester.pump(const Duration(milliseconds: 8));
    }
    // One filter on every frame, the one the surface has at rest (and had,
    // disabled, while held): no blur of another sigma, nothing new cached.
    expect(seen, hasLength(1));
    expect(identical(seen.single, held), isTrue);
    expect(identical(seen.single, filter(tester).filter), isTrue);
    expect(GlassSurface.debugFilterCount, cached, reason: 'the settle makes no filter');
    expect(
      identical(seen.single, GlassSurface.filterFor(14, 2.1)),
      isFalse,
      reason: 'its own slot, not the shared filter',
    );

    // The tint moves from flat to the glass tint, a little every frame.
    expect(tints.first, GlassSurface.flatTint(KColors.glassTint));
    expect(tints.toSet().length, greaterThan(8));
    for (var i = 1; i < tints.length; i++) {
      expect(tints[i].a, lessThanOrEqualTo(tints[i - 1].a));
    }
    expect(tints.last, KColors.glassTint);
    // An eased fade, not a pop: the first frames move only a little.
    expect(tints[2].a, greaterThan(tints.first.a - (tints.first.a - KColors.glassTint.a) * 0.5));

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
