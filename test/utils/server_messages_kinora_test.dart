import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:plezy/utils/platform_detector.dart';

void main() {
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    debugKinoraDesktopOverride = null;
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    TvDetectionService.debugReset();
  });

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext) run, {
    bool desktop = false,
    bool tv = false,
  }) async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraPhoneLayoutOverride = true;
    debugKinoraPhoneLookOverride = true;
    debugKinoraPhoneDeviceOverride = true;
    PlatformDetector.debugSetIsDesktopOSOverride(desktop);
    if (tv) TvDetectionService.setForceTVSync(true);
    debugKinoraDesktopOverride = desktop ? true : null;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: MaterialApp(
            theme: monoTheme(MonoPalette.kinora),
            home: Builder(
              builder: (c) => Scaffold(
                body: TextButton(onPressed: () => run(c), child: const Text('Open')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('limit with the transcode offer: the main capsule returns true, Close false', (tester) async {
    bool? result;
    await open(tester, (c) async => result = await showServerLimitDialog(c, offerTranscode: true));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(t.messages.serverLimitTitle), findsOneWidget);
    await tester.tap(find.text(t.messages.serverLimitTranscode));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    result = null;
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.close));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('limit without the offer has one Close button', (tester) async {
    bool? result;
    await open(tester, (c) async => result = await showServerLimitDialog(c));
    expect(find.text(t.common.close), findsOneWidget);
    expect(find.text(t.common.cancel), findsNothing);
    await tester.tap(find.text(t.common.close));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('busy, unreadable and not allowed: one Close, no Cancel, they complete', (tester) async {
    for (final (fn, title) in <(Future<void> Function(BuildContext), String)>[
      (showServerBusyDialog, t.messages.serverBusyTitle),
      (showMediaUnreadableDialog, t.messages.mediaUnreadableTitle),
      (showPlaybackNotAllowedDialog, t.messages.playbackNotAllowedTitle),
    ]) {
      var done = false;
      await open(tester, (c) async {
        await fn(c);
        done = true;
      });
      expect(find.text(title), findsOneWidget);
      expect(find.text(t.common.cancel), findsNothing);
      await tester.tap(find.text(t.common.close));
      await tester.pumpAndSettle();
      expect(done, isTrue);
    }
  });

  testWidgets('desktop: a centred dialog, Esc closes it, Enter presses the main button', (tester) async {
    var done = false;
    await open(tester, (c) async {
      await showServerBusyDialog(c);
      done = true;
    }, desktop: true);
    expect(find.byKey(const ValueKey('kdesktop-dialog')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(done, isTrue);

    bool? result;
    await open(tester, (c) async => result = await showServerLimitDialog(c, offerTranscode: true), desktop: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  // The next video replaces the player: the refusal of the one before must not
  // stay over it.
  for (final (name, desktop, tv) in [('phone', false, false), ('desktop', true, false), ('TV', false, true)]) {
    testWidgets('replacing the page that opened it closes the message ($name)', (tester) async {
      late BuildContext host;
      var closed = false;
      await open(
        tester,
        (c) async {
          host = c;
          await showServerBusyDialog(c);
          closed = true;
        },
        desktop: desktop,
        tv: tv,
      );
      expect(find.text(t.messages.serverBusyTitle), findsOneWidget);

      dismissDialogsOwnedBy(ModalRoute.of(host)!);
      await tester.pumpAndSettle();
      expect(find.text(t.messages.serverBusyTitle), findsNothing);
      expect(closed, isTrue);
      expect(ModalRoute.of(host)!.isCurrent, isTrue);
    });
  }
}
