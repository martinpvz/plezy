import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/browse/tv_browse_kit.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';

/// Only focus is solid white: the chosen chip of a TV row is a translucent white fill with white text.
void main() {
  setUp(() => debugKinoraTvLookOverride = true);
  tearDown(() => debugKinoraTvLookOverride = null);

  Color? fillOf(WidgetTester tester, String label) {
    final box = find.ancestor(of: find.text(label), matching: find.byType(DecoratedBox)).first;
    return ((tester.widget<DecoratedBox>(box)).decoration as BoxDecoration).color;
  }

  Color? textOf(WidgetTester tester, String label) => tester.widget<Text>(find.text(label)).style?.color;

  testWidgets('chosen chip is translucent, the focused one solid white', (tester) async {
    final nodes = [FocusNode(), FocusNode()];
    addTearDown(() {
      for (final n in nodes) {
        n.dispose();
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvChipRow(
            chips: const [
              KTvChipSpec(label: 'Uno', selected: true),
              KTvChipSpec(label: 'Dos'),
            ],
            nodes: nodes,
            onUp: () {},
            onDown: () {},
          ),
        ),
      ),
    );
    expect(fillOf(tester, 'Uno'), const Color(0x3DFFFFFF));
    expect(textOf(tester, 'Uno'), isNot(const Color(0xFF000000)));
    expect(fillOf(tester, 'Dos'), isNot(const Color(0xFFFFFFFF)));

    nodes[1].requestFocus();
    await tester.pump();
    expect(fillOf(tester, 'Dos'), const Color(0xFFFFFFFF));
    expect(textOf(tester, 'Dos'), const Color(0xFF000000));
    expect(fillOf(tester, 'Uno'), const Color(0x3DFFFFFF));

    nodes[0].requestFocus();
    await tester.pump();
    expect(fillOf(tester, 'Uno'), const Color(0xFFFFFFFF));
  });
}
