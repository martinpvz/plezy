import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_list.dart';
import 'package:plezy/utils/platform_detector.dart';

/// One settings style on TV: the same switch, row and group in the pane and in every page and panel it opens.
void main() {
  setUp(() {
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });
  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  Color? trackOf(WidgetTester tester) {
    final box = find.descendant(of: find.byType(KSettingsSwitch), matching: find.byType(Container)).first;
    return (tester.widget<Container>(box).decoration as BoxDecoration).color;
  }

  Future<void> pumpSwitch(WidgetTester tester, {required bool on, bool rowFocused = false}) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: KTvRowFocused(
          focused: rowFocused,
          child: KSettingsSwitch(value: on, onChanged: (_) {}),
        ),
      ),
    ),
  );

  testWidgets('white when on, grey when off, 68 x 40, no green', (tester) async {
    await pumpSwitch(tester, on: true);
    expect(trackOf(tester), const Color(0xFFFFFFFF));
    expect(tester.getSize(find.byType(KSettingsSwitch)), const Size(68, 40));
    await pumpSwitch(tester, on: false);
    expect(trackOf(tester), const Color(0x40FFFFFF));
  });

  testWidgets('inverted on a focused white row so it stays readable', (tester) async {
    await pumpSwitch(tester, on: true, rowFocused: true);
    expect(trackOf(tester), const Color(0xFF000000));
    await pumpSwitch(tester, on: false, rowFocused: true);
    expect(trackOf(tester), const Color(0x40000000));
  });

  testWidgets('a row and a group outside the pane use the pane measures', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KSettingsGroupBox(
            children: [
              KSettingsRow(title: const Text('Uno'), onTap: () {}),
              KSettingsRow(title: const Text('Dos'), subtitle: const Text('x'), value: const Text('v'), onTap: () {}),
            ],
          ),
        ),
      ),
    );
    final text = tester.widget<DefaultTextStyle>(
      find.ancestor(of: find.text('Uno'), matching: find.byType(DefaultTextStyle)).first,
    );
    expect(text.style.fontSize, 26);
    expect(tester.getSize(find.ancestor(of: find.text('Uno'), matching: find.byType(Container)).first).height, 84);
    final clip = tester.widget<ClipRRect>(find.byType(ClipRRect).first);
    expect(clip.borderRadius, BorderRadius.circular(24));
  });

  group('KSettingsChoiceMark', () {
    Future<void> pumpMark(WidgetTester tester, {required bool selected, bool rowFocused = false}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvRowFocused(
            focused: rowFocused,
            child: KSettingsChoiceMark(selected: selected, color: Colors.white),
          ),
        ),
      ),
    );

    testWidgets('TV: a check on the chosen option only, black on the focused white row', (tester) async {
      await pumpMark(tester, selected: true, rowFocused: true);
      expect(tester.widget<AppIcon>(find.byType(AppIcon)).color, const Color(0xFF000000));
      expect(tester.widget<AppIcon>(find.byType(AppIcon)).icon, Symbols.check_rounded);
      await pumpMark(tester, selected: true);
      expect(tester.widget<AppIcon>(find.byType(AppIcon)).color, const Color(0xFFFFFFFF));
      await pumpMark(tester, selected: false, rowFocused: true);
      expect(find.byType(AppIcon), findsNothing);
    });

    testWidgets('outside TV it stays the radio glyph', (tester) async {
      debugKinoraTvLookOverride = false;
      TvDetectionService.debugReset();
      await pumpMark(tester, selected: false);
      expect(tester.widget<AppIcon>(find.byType(AppIcon)).icon, Symbols.radio_button_unchecked_rounded);
    });
  });

  testWidgets('the TV slider row steps with Left and Right and stays within its ends', (tester) async {
    var value = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => KTvSettingsSliderRow(
              icon: Icons.tune,
              title: 'Density',
              value: value,
              min: 1,
              max: 3,
              minLabel: 'Less',
              maxLabel: 'More',
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ),
      ),
    );
    Focus.of(tester.element(find.text('Density'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(value, 1);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(value, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(value, 2);
  });
}
