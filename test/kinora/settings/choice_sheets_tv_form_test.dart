import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/kinora/settings/value_sheet.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';

void main() {
  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    PlatformDetector.debugSetIsDesktopOSOverride(null);
  });

  testWidgets('on TV the form field is 76 px high with 28 px text; Save is the 68 px TV button', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: MaterialApp(
            theme: monoTheme(MonoPalette.kinora),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showKFormSheet<String>(
                  context,
                  title: 'Name',
                  contentBuilder: (_, _, _) => const TextField(decoration: InputDecoration(hintText: 'List')),
                  onSave: (_) async => true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final field = tester.getSize(find.byType(TextField));
    expect(field.height, closeTo(76, 4));
    final text = tester.widget<EditableText>(find.byType(EditableText));
    expect(text.style.fontSize, 28);
    expect(tester.getSize(find.byKey(const ValueKey('kform-save'))).height, 68);
  });

  testWidgets('on TV the D-pad walks the whole value panel: "+", the presets, then Save', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    int? saved;
    Future<void> open(int value) async {
      await tester.pumpWidget(
        TranslationProvider(
          child: InputModeTracker(
            child: MaterialApp(
              key: ValueKey(value),
              theme: monoTheme(MonoPalette.kinora),
              home: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showKValueSheet(
                    context,
                    title: 'Skip',
                    min: 5,
                    max: 120,
                    value: value,
                    presets: const [10, 30, 60, 90],
                    onSave: (v) async => saved = v,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    bool focused(Finder finder) {
      final node = FocusManager.instance.primaryFocus!.context!;
      return find.descendant(of: finder, matching: find.byWidget(node.widget)).evaluate().isNotEmpty;
    }

    String value() => tester.widget<Text>(find.byKey(const ValueKey('value-sheet-value'))).data!;
    final plus = find.byKey(const ValueKey('value-sheet-plus'));
    final minus = find.byKey(const ValueKey('value-sheet-minus'));

    await open(30);
    expect(focused(plus), isTrue);
    await press(LogicalKeyboardKey.select);
    expect(value(), '31');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(focused(minus), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    expect(value(), '10', reason: 'the slider is passed over: the preset under "-" has the focus');
    await press(LogicalKeyboardKey.arrowDown);
    expect(focused(find.byKey(const ValueKey('value-sheet-save'))), isTrue);
    await press(LogicalKeyboardKey.select);
    expect(saved, 10);

    await open(120);
    expect(focused(minus), isTrue, reason: 'nothing left to add');

    // Holding OK keeps stepping, as holding the button does on a phone.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(value(), '115');

    // An OK still held from the row that opened the panel is not a press of its buttons.
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(value(), '115');
  });
}
