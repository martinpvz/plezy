import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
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
}
