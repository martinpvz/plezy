import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/models/trackers/device_code.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/device_code_dialog.dart';
import 'package:plezy/widgets/tag_edit_dialog.dart';

/// Sign-in codes and tags as Kinora sheets (phone) and glass dialogs (desktop).
void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraPhoneLayoutOverride = true;
    debugKinoraPhoneLookOverride = true;
    debugKinoraPhoneDeviceOverride = true;
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    TvDetectionService.debugSetAppleTVOverride(false);
  });
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    debugKinoraDesktopOverride = null;
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    TvDetectionService.debugSetAppleTVOverride(null);
  });

  Future<void> host(WidgetTester tester, Future<void> Function(BuildContext) open, {bool desktop = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = desktop ? const Size(1440, 900) : const Size(412, 915);
    addTearDown(tester.view.reset);
    if (desktop) {
      PlatformDetector.debugSetIsDesktopOSOverride(true);
      debugKinoraDesktopOverride = true;
    }
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: MaterialApp(
            theme: monoTheme(MonoPalette.kinora),
            home: Builder(
              builder: (c) => TextButton(onPressed: () => open(c), child: const Text('Open')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    // The waiting spinner never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  const code = DeviceCode(
    deviceCode: 'd',
    userCode: 'ABCD-1234',
    verificationUrl: 'https://trakt.tv/activate',
    expiresIn: 600,
    interval: 5,
  );

  testWidgets('sign-in code sheet: Cancel aborts once; the code and the address show', (tester) async {
    var cancels = 0;
    await host(
      tester,
      (c) => showScopedDialogOrSheet<void>(
        context: c,
        barrierDismissible: false,
        builder: (_) => DeviceCodeDialog(code: code, serviceName: 'Trakt', onCancel: () => cancels++),
      ),
    );
    expect(find.text('ABCD-1234'), findsOneWidget);
    expect(find.text('trakt.tv/activate'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.byKey(const ValueKey('auth-cancel')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(cancels, 1);
    expect(find.text('ABCD-1234'), findsNothing);
  });

  testWidgets('tags sheet: add, remove, Save returns the list; Cancel returns null', (tester) async {
    List<String>? result = const ['x'];
    await host(tester, (c) async {
      result = await showScopedDialogOrSheet<List<String>>(
        context: c,
        builder: (_) => const TagEditDialog(title: 'Labels', initialTags: ['a', 'b']),
      );
    });
    expect(find.text('Labels'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'c');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('a'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tags-save')));
    await tester.pumpAndSettle();
    expect(result, ['b', 'c']);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tags-cancel')));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('desktop tags dialog closes on Esc without a result', (tester) async {
    List<String>? result = const ['x'];
    await host(tester, (c) async {
      result = await showScopedDialogOrSheet<List<String>>(
        context: c,
        builder: (_) => const TagEditDialog(title: 'Labels', initialTags: ['a']),
      );
    }, desktop: true);
    expect(find.text('Labels'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Labels'), findsNothing);
    expect(result, isNull);
  });
}
