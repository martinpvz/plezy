import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/key_event_utils.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/widgets/join_session_dialog.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/watch_room_harness.dart';

/// The Kinora presentation of the join form (sheet on phones, glass dialog on desktop).
void main() {
  List<bool> results = [];

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraPhoneLayoutOverride = true;
    debugKinoraPhoneLookOverride = true;
    debugKinoraPhoneDeviceOverride = true;
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    TvDetectionService.debugSetAppleTVOverride(false);
    results = [];
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    debugKinoraDesktopOverride = null;
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    TvDetectionService.debugSetAppleTVOverride(null);
    BackKeyCoordinator.clear();
  });

  Future<void> run(
    WidgetTester tester,
    Future<void> Function(WatchRoomHarness world, WatchTogetherProvider guest) body, {
    bool desktop = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);
    if (desktop) {
      PlatformDetector.debugSetIsDesktopOSOverride(true);
      debugKinoraDesktopOverride = true;
    }
    final world = WatchRoomHarness(tester);
    try {
      final guest = world.guest();
      await tester.pumpWidget(
        watchTestApp(
          guest,
          kinora: true,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async => results.add(await showJoinRoomDialog(context)),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await settleWatchFrames(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(KFormSheetBody), findsOneWidget);
      await body(world, guest);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await world.close();
    }
  }

  testWidgets('Paste then Join enters the room and the sheet returns true', (tester) async {
    await run(tester, (world, guest) async {
      final host = world.host();
      await world.settle(host.createRoom());
      mockWatchClipboard(contents: 'enter k7m-q2x');
      await tester.tap(find.text(t.watchTogether.paste));
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'K7M-Q2X');
      await tester.tap(find.text(t.watchTogether.join));
      await settleWatchFrames(tester);
      await world.until(() => guest.isConnected, 'the guest is in');
      await settleWatchFrames(tester);
      expect(find.byType(KFormSheetBody), findsNothing);
      expect(results, [true]);
    });
  });

  testWidgets('Cancel (desktop dialog) returns false and does not join', (tester) async {
    await run(tester, desktop: true, (world, guest) async {
      expect(find.byKey(const ValueKey('kdesktop-dialog')), findsOneWidget);
      await tester.tap(find.text(t.common.cancel));
      await settleWatchFrames(tester);
      expect(results, [false]);
      expect(guest.isInSession, isFalse);
    });
  });

  testWidgets('Esc closes the desktop dialog with false', (tester) async {
    await run(tester, desktop: true, (world, guest) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleWatchFrames(tester);
      expect(results, [false]);
    });
  });

  testWidgets('an impossible code is refused inline and the sheet stays', (tester) async {
    await run(tester, (world, guest) async {
      await tester.enterText(find.byType(TextField), 'K7M-Q0X');
      await tester.pump();
      await tester.tap(find.text(t.watchTogether.join));
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.errors.invalidCode), findsOneWidget);
      expect(find.byType(KFormSheetBody), findsOneWidget);
      expect(world.relay.sent('join'), isEmpty);
    });
  });
}
