import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_controls.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/tokens.dart';

/// The phone detail page's fixed top bar is held (not flat) while the route
/// flies in, so that when it lands the glass eases in over the same widgets.
void main() {
  Widget bar({required bool held}) => MaterialApp(
    home: Scaffold(
      body: GlassHold(
        held: held,
        child: KDetailTopBar(
          revealed: ValueNotifier<bool>(false),
          title: 'Title',
          onBack: () {},
          trailing: KGlassIconButton(icon: Icons.share, size: 42, onTap: () {}),
        ),
      ),
    ),
  );

  Color tint(WidgetTester tester) {
    final decorations = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: find.byType(GlassSurface).first, matching: find.byType(DecoratedBox)),
        )
        .map((b) => b.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.color != null && d.boxShadow == null);
    return decorations.first.color!;
  }

  testWidgets('landing keeps the filter elements and eases the tint over several frames', (tester) async {
    await tester.pumpWidget(bar(held: true));
    final filters = find.byType(BackdropFilter);
    expect(filters, findsWidgets);
    final before = tester.elementList(filters).toList();
    expect(tester.widgetList<BackdropFilter>(filters).every((f) => !f.enabled), isTrue);
    expect(tint(tester), GlassSurface.flatTint(KColors.glassTint));

    await tester.pumpWidget(bar(held: false));
    final after = tester.elementList(filters).toList();
    expect(after, hasLength(before.length));
    for (var i = 0; i < before.length; i++) {
      expect(identical(before[i], after[i]), isTrue, reason: 'the glass subtree is not rebuilt from scratch');
    }
    expect(tester.widgetList<BackdropFilter>(filters).every((f) => f.enabled), isTrue);

    final tints = <Color>[];
    for (var i = 0; i < 40; i++) {
      tints.add(tint(tester));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await tester.pump(GlassSurface.settleDuration);
    tints.add(tint(tester));
    expect(tints.toSet().length, greaterThan(10), reason: 'a fade over many frames, not a pop');
    for (var i = 1; i < tints.length; i++) {
      expect(tints[i].a, lessThanOrEqualTo(tints[i - 1].a));
    }
    expect(tints.last, KColors.glassTint);
    // The elements are still the same ones at the end.
    expect(identical(tester.elementList(filters).first, before.first), isTrue);
  });
}
