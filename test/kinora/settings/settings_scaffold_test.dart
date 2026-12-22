import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/kinora/settings/value_sheet.dart';
import 'package:plezy/widgets/settings_section.dart';

Widget _app() => MaterialApp(
  theme: ThemeData(platform: TargetPlatform.android, brightness: Brightness.dark),
  home: KinoraSettingsScaffold(
    title: const Text('Video Playback'),
    slivers: [
      SliverToBoxAdapter(
        child: KSettingsGroupBox(
          children: [
            for (var i = 0; i < 30; i++)
              SegmentedSetting<String>(
                key: ValueKey('row$i'),
                icon: Icons.play_arrow,
                title: 'Row $i',
                segments: const [
                  ButtonSegment(value: 'a', label: Text('Always')),
                  ButtonSegment(value: 'b', label: Text('Wi-Fi only')),
                  ButtonSegment(value: 'c', label: Text('Never')),
                ],
                selected: 'a',
                onChanged: (_) {},
              ),
          ],
        ),
      ),
    ],
  ),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('first content row starts below the large title', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app());
    final title = tester.getRect(find.text('Video Playback').first);
    final row = tester.getRect(find.byKey(const ValueKey('row0')));
    expect(row.top, greaterThanOrEqualTo(title.bottom));
  });

  testWidgets('the soft edge under the bar is invisible at rest and full after 16 px', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app());
    double edgeAlpha() {
      final scrim = find.byKey(kinoraSettingsTopScrimKey);
      final gradient = (tester.widget<DecoratedBox>(scrim).decoration as BoxDecoration).gradient! as LinearGradient;
      return gradient.colors[2].a;
    }

    // At rest the title must not start inside a fade.
    expect(edgeAlpha(), 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -28));
    await tester.pump();
    // Part way (the drag slop eats the first pixels).
    expect(edgeAlpha(), allOf(greaterThan(0), lessThan(1)));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(edgeAlpha(), 1);
  });

  testWidgets('scrolled rows hide behind an opaque scrim under the bar and its title', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app());
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();

    final scrim = find.byKey(kinoraSettingsTopScrimKey);
    final scrimRect = tester.getRect(scrim);
    final gradient = (tester.widget<DecoratedBox>(scrim).decoration as BoxDecoration).gradient! as LinearGradient;
    // Opaque from the top edge through the whole bar (and its collapsed title).
    expect(gradient.colors.first.a, 1.0);
    expect(gradient.colors[1].a, 1.0);
    final collapsedTitle = tester.getRect(find.text('Video Playback').last);
    final opaqueBottom = scrimRect.top + scrimRect.height * gradient.stops![1];
    expect(opaqueBottom, greaterThanOrEqualTo(collapsedTitle.bottom));
    expect(scrimRect.top, 0);

    // Rows do scroll up under that area (so the scrim is what hides them).
    final scrolled = tester.getRect(find.byKey(const ValueKey('row1')));
    expect(scrolled.top, lessThan(opaqueBottom));
  });

  testWidgets('segmented setting renders pill chips inside the group, selected one white', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app());
    expect(find.byType(KPillChips<ButtonSegment<String>>), findsWidgets);
    final chip = tester.firstWidget<Container>(
      find.ancestor(of: find.text('Always').first, matching: find.byType(Container)),
    );
    expect((chip.decoration! as BoxDecoration).color, const Color(0xFFFFFFFF));
    final chipRect = tester.getRect(find.text('Always').first);
    final row = tester.getRect(find.byKey(const ValueKey('row0')));
    expect(row.contains(chipRect.center), isTrue);
  });
}
