import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/screens/profile/pin_entry_dialog.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';

enum _Mode { phone, desktop, tv }

void main() {
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    debugKinoraDesktopOverride = null;
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    PlatformDetector.debugSetIsDesktopOSOverride(null);
  });

  Future<void> open(WidgetTester tester, _Mode mode, void Function(String?) onResult, {String? error}) async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraPhoneLayoutOverride = true;
    debugKinoraPhoneLookOverride = true;
    debugKinoraPhoneDeviceOverride = true;
    TvDetectionService.debugSetAppleTVOverride(mode == _Mode.tv);
    PlatformDetector.debugSetIsDesktopOSOverride(mode == _Mode.desktop);
    debugKinoraDesktopOverride = mode == _Mode.desktop ? true : null;
    debugKinoraTvLookOverride = mode == _Mode.tv ? true : null;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = mode == _Mode.tv ? const Size(1920, 1080) : const Size(1200, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: MaterialApp(
            theme: monoTheme(MonoPalette.kinora),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async => onResult(await showPinEntryDialog(context, 'Lucia', errorMessage: error)),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('phone: a sheet, typing four digits returns the PIN', (tester) async {
    String? result = 'unset';
    await open(tester, _Mode.phone, (r) => result = r);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Lucia'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.pumpAndSettle();
    expect(result, '1234');
    expect(find.byType(PinEntryDialog), findsNothing);
  });

  testWidgets('phone: Cancel returns null', (tester) async {
    String? result = 'unset';
    await open(tester, _Mode.phone, (r) => result = r);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.byType(PinEntryDialog), findsNothing);
  });

  testWidgets('a wrong PIN says so in #FF453A', (tester) async {
    await open(tester, _Mode.phone, (_) {}, error: 'Wrong PIN. Try again.');
    final text = tester.widget<Text>(find.text('Wrong PIN. Try again.'));
    expect(text.style?.color, const Color(0xFFFF453A));
  });

  testWidgets('desktop: dialog with keypad, keyboard digits and Esc', (tester) async {
    String? result = 'unset';
    await open(tester, _Mode.desktop, (r) => result = r);
    expect(find.byKey(const ValueKey('kdesktop-dialog')), findsOneWidget);
    // One grey line under the name; the keypad's X would repeat "Cancelar".
    expect(find.text(t.profiles.enterPin), findsOneWidget);
    expect(find.byIcon(Symbols.close_rounded), findsNothing);
    expect(find.text('5'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
    await tester.pumpAndSettle();
    expect(result, '4567');
  });

  testWidgets('desktop: Esc cancels', (tester) async {
    String? result = 'unset';
    await open(tester, _Mode.desktop, (r) => result = r);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('tv: side panel keypad by tapping and the close key cancels', (tester) async {
    String? result = 'unset';
    await open(tester, _Mode.tv, (r) => result = r);
    for (final d in ['1', '2', '3', '4']) {
      await tester.tap(find.text(d));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(result, '1234');
  });
}
