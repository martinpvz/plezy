import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/key_event_utils.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/screens/watch_together_screen.dart';
import 'package:plezy/watch_together/widgets/watch_labels.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/watch_room_harness.dart';

/// The Ver juntos page in the Kinora look: grouped rows, "Finalizar sala" last
/// and red, leave and end confirm, and our own client reads "Kinora".
void main() {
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
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    TvDetectionService.debugSetAppleTVOverride(null);
    BackKeyCoordinator.clear();
  });

  Future<void> room(
    WidgetTester tester,
    Future<void> Function(WatchRoomHarness world, WatchTogetherProviderPair p) body,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1800);
    addTearDown(tester.view.reset);
    final world = WatchRoomHarness(tester);
    try {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await body(world, (host: host, guest: guest));
    } finally {
      await world.close();
    }
  }

  Future<void> open(WidgetTester tester, WatchTogetherProvider provider) async {
    await tester.pumpWidget(
      watchTestApp(provider, kinora: true, home: const WatchTestLauncher(screen: WatchTogetherScreen())),
    );
    await tester.tap(find.text(WatchTestLauncher.label));
    await settleWatchFrames(tester);
  }

  Future<void> tapRow(WidgetTester tester, String label) async {
    final f = find.text(label);
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settleWatchFrames(tester);
  }

  testWidgets('the host page: Copy code and Share, rows, End room is the last row and red', (tester) async {
    await room(tester, (world, p) async {
      await open(tester, p.host);
      expect(find.text(t.watchTogether.copyCode), findsOneWidget);
      expect(find.text(t.watchTogether.shareInvite), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
      final rows = tester.widgetList<KSettingsRow>(find.byType(KSettingsRow)).toList();
      expect(rows.last.destructive, isTrue);
      expect((rows.last.title as Text).data, t.watchTogether.endRoom);
      expect((rows[rows.length - 2].title as Text).data, t.watchTogether.leaveRoom);
    });
  });

  testWidgets('a guest has Leave but no End room', (tester) async {
    await room(tester, (world, p) async {
      await open(tester, p.guest);
      expect(find.text(t.watchTogether.leaveRoom), findsOneWidget);
      expect(find.text(t.watchTogether.endRoom), findsNothing);
    });
  });

  testWidgets('Leave asks first: Cancel stays, Leave goes back to the lobby', (tester) async {
    await room(tester, (world, p) async {
      await open(tester, p.guest);
      await tapRow(tester, t.watchTogether.leaveRoom);
      expect(find.text(t.watchTogether.leaveRoomQuestion), findsOneWidget);
      await tester.tap(find.text(t.common.cancel));
      await settleWatchFrames(tester);
      expect(p.guest.isConnected, isTrue);

      await tapRow(tester, t.watchTogether.leaveRoom);
      await tester.tap(find.text(t.watchTogether.leave));
      await world.until(() => !p.guest.isInSession, 'the guest is out');
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.createRoom), findsOneWidget);
    });
  });

  testWidgets('End asks first: Esc keeps the room, End closes it for everyone', (tester) async {
    await room(tester, (world, p) async {
      await open(tester, p.host);
      await tapRow(tester, t.watchTogether.endRoom);
      expect(find.text(t.watchTogether.endRoomQuestion), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.endRoomQuestion), findsNothing);
      expect(p.host.isInSession, isTrue);

      await tapRow(tester, t.watchTogether.endRoom);
      await tester.tap(find.text(t.watchTogether.end));
      await world.until(() => !p.host.isInSession && !p.guest.isInSession, 'the room is over');
    });
  });

  testWidgets('people see our own client as Kinora, not Plezy', (tester) async {
    await room(tester, (world, p) async {
      await open(tester, p.host);
      expect(find.textContaining('Kinora ·'), findsWidgets);
      expect(find.textContaining('Plezy'), findsNothing);
      expect(watchClientApp('Plezy/1.0'), 'Kinora');
    });
  });

  testWidgets('TV: the same page with 76 px capsules; End room is still last and red', (tester) async {
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    addTearDown(() => debugKinoraTvLookOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    final world = WatchRoomHarness(tester);
    try {
      final host = world.host();
      await world.settle(host.createRoom());
      await open(tester, host);
      expect(
        tester
            .getSize(find.ancestor(of: find.text(t.watchTogether.copyCode), matching: find.byType(Container)).first)
            .height,
        76,
      );
      final rows = tester.widgetList<KSettingsRow>(find.byType(KSettingsRow)).toList();
      expect(rows.last.destructive, isTrue);
      expect((rows.last.title as Text).data, t.watchTogether.endRoom);
    } finally {
      await world.close();
    }
  });
}

typedef WatchTogetherProviderPair = ({WatchTogetherProvider host, WatchTogetherProvider guest});
