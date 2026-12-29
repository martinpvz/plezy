import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/kinora/tv/tv_button.dart';
import 'package:plezy/kinora/update/app_update.dart';
import 'package:plezy/kinora/update/update_box.dart';
import 'package:plezy/kinora/update/update_downloader.dart';
import 'package:plezy/kinora/update/update_platform.dart';
import 'package:plezy/kinora/update/update_store.dart';
import 'package:plezy/navigation/settings_shortcut.dart';
import 'package:plezy/providers/account_preferences_controller.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/providers/trackers_provider.dart';
import 'package:plezy/screens/main_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/supporter/supporter_mode.dart';
import 'package:plezy/services/supporter/supporter_service.dart';
import 'package:plezy/utils/navigation_transitions.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../tv/tv_old_look_harness.dart';
import 'fakes.dart';

void main() {
  late TvMainHarness harness;
  setUp(() async {
    harness = TvMainHarness();
    await LocaleSettings.setLocale(AppLocale.en);
    await harness.setUp();
    await SettingsService.getInstance();
  });
  tearDown(() async {
    KAppUpdate.debugReset();
    await harness.dispose();
  });

  /// The preferences were loaded outside the test's fake clock, so what waits
  /// on them needs a turn of the real event loop.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The harness's shell, with what the Settings screen reads on top.
  Widget shell() => MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) =>
            ThemeProvider(supporter: SupporterService.forTesting(availability: SupporterAvailability.hidden)),
      ),
      ChangeNotifierProvider(create: (_) => SeerrAccountProvider()),
      ChangeNotifierProvider(create: (_) => TrackersProvider()),
      ChangeNotifierProvider(create: (_) => AccountPreferencesController()),
    ],
    child: harness.widget(),
  );

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(shell());
    await settle(tester);
  }

  Future<void> usePhone(WidgetTester tester) async {
    debugKinoraPhoneLayoutOverride = true;
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      debugKinoraPhoneLayoutOverride = null;
      PlatformDetector.debugSetIsDesktopOSOverride(null);
      tester.view.reset();
    });
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  Future<void> resume(WidgetTester tester) async {
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
  }

  Finder button(String label) => find.widgetWithText(KTvButton, label);

  Future<void> openSettings(WidgetTester tester) async {
    unawaited(Navigator.of(tester.element(find.byType(MainScreen))).push(buildSettingsRoute()));
    await settle(tester);
  }

  group('TV', () {
    testWidgets('Settings has the row, which answers when asked by hand', (tester) async {
      await useTv(tester);
      final fakes = installFakes(status: 404);
      await start(tester);
      await openSettings(tester);
      final version = t.appUpdate.currentVersion(version: '2.26.0 (160)');
      // Down the section list to "Updates", then into its pane.
      for (var i = 0; i < 12 && find.text(version).evaluate().isEmpty; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(find.text(version), findsOneWidget);
      expect(find.text(t.settings.autoCheckUpdatesOnStartup), findsOneWidget);
      expectReadable(tester);

      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.appUpdate.upToDate), findsOneWidget);
      // Asked by hand: the six hours do not apply.
      expect(fakes.requests, hasLength(2));
      await tester.pump(const Duration(seconds: 12));

      installFakes(status: 500);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.appUpdate.checkFailed), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));

      // Found by hand: the same box, "Later" or not.
      installFakes();
      await tester.runAsync(() => KUpdateStore.snooze(161, DateTime.now()));
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.appUpdate.title), findsOneWidget);
      await back(tester);
      expect(find.text(version), findsOneWidget);
      await harness.unmount(tester);
    });

    testWidgets('offer, download with progress, install; arrows and select drive it', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await start(tester);
      expect(find.text(t.appUpdate.title), findsOneWidget);
      expect(find.text('Fixes.'), findsOneWidget);
      expectReadable(tester);

      // "Later" is one press to the right, and "Update now" is back under the D-pad to the left.
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.appUpdate.downloading), findsOneWidget);
      fakes.downloader.progress!(62000000);
      await tester.pump();
      expect(find.text('62 of 100 MB'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.62);
      expectReadable(tester);

      fakes.downloader.finish();
      await settle(tester);
      expect(find.text(t.appUpdate.installingBody), findsOneWidget);
      expect(fakes.platform.installed, ['/nowhere/updates/kinora-161.apk']);
      expect(fakes.platform.awake, [true, false]);
      expectReadable(tester);
      // Leaving gives up on the install: nothing of it shows up later.
      expect(fakes.platform.cancelled, 0);
      await back(tester);
      expect(find.text(t.appUpdate.installing), findsNothing);
      expect(fakes.platform.cancelled, 1);
      await harness.unmount(tester);
    });

    testWidgets('leaving gives up on the install at once, not when the box has faded', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await start(tester);
      await press(tester, LogicalKeyboardKey.select);
      fakes.downloader.finish();
      await settle(tester);
      expect(find.text(t.appUpdate.installingBody), findsOneWidget);
      await tester.binding.handlePopRoute();
      expect(fakes.platform.cancelled, 1);
      await settle(tester);
      expect(find.text(t.appUpdate.installing), findsNothing);
      expect(fakes.platform.cancelled, 1, reason: 'once is enough');
      await harness.unmount(tester);
    });

    testWidgets("Android's own installer leaves the offer behind it", (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      fakes.platform.status = KInstallStatus.external;
      await start(tester);
      await press(tester, LogicalKeyboardKey.select);
      fakes.downloader.finish();
      await settle(tester);
      expect(fakes.platform.installed, hasLength(1));
      expect(find.text(t.appUpdate.title), findsOneWidget);
      await press(tester, LogicalKeyboardKey.select);
      expect(fakes.downloader.started, 2);
      await back(tester);
      expect(fakes.platform.cancelled, 0);
      await harness.unmount(tester);
    });

    testWidgets('no room says how much to free', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await start(tester);
      await press(tester, LogicalKeyboardKey.select);
      fakes.downloader.fail(const KDownloadFailure(KDownloadError.noSpace, missingBytes: 41200000));
      await settle(tester);
      expect(find.text(t.appUpdate.noSpace(mb: '42')), findsOneWidget);
      await harness.unmount(tester);
    });

    testWidgets('Back cancels a download', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await start(tester);
      await press(tester, LogicalKeyboardKey.select);
      await back(tester);
      expect(fakes.downloader.token!.isCancelled, isTrue);
      expect(find.text(t.appUpdate.downloading), findsNothing);
      expect(find.byType(MainScreen), findsOneWidget);
      expect(fakes.platform.installed, isEmpty);
      expect(await tester.runAsync(() => KUpdateStore.isSnoozed(161, DateTime.now())), isFalse);
      await harness.unmount(tester);
    });

    testWidgets('"Later" keeps it quiet, also after a new check', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await start(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.appUpdate.title), findsNothing);
      expect(await tester.runAsync(() => KUpdateStore.isSnoozed(161, DateTime.now())), isTrue);

      await tester.runAsync(KUpdateStore.forgetLastCheck);
      await resume(tester);
      expect(fakes.requests, hasLength(2));
      expect(find.text(t.appUpdate.title), findsNothing);
      await harness.unmount(tester);
    });

    testWidgets('without the permission it explains, opens settings and carries on by itself', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      fakes.platform
        ..allowed = false
        ..amazon = true;
      await start(tester);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.appUpdate.permissionTitle), findsOneWidget);
      expect(find.textContaining('My Fire TV'), findsOneWidget);
      expectReadable(tester);
      await press(tester, LogicalKeyboardKey.select);
      expect(fakes.platform.settingsOpened, 1);
      expect(await tester.runAsync(() => KUpdateStore.checkDue(DateTime.now())), isTrue);

      fakes.platform.allowed = true;
      await resume(tester);
      expect(find.text(t.appUpdate.downloading), findsOneWidget);
      await back(tester);
      await harness.unmount(tester);
    });

    testWidgets('a failed download offers retry; a cancelled install goes back to the offer', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await start(tester);
      await press(tester, LogicalKeyboardKey.select);
      fakes.downloader.fail();
      await settle(tester);
      expect(find.text(t.appUpdate.downloadFailed), findsOneWidget);
      expectReadable(tester);

      fakes.platform.status = KInstallStatus.aborted;
      await press(tester, LogicalKeyboardKey.select);
      expect(fakes.downloader.started, 2);
      fakes.downloader.finish();
      await settle(tester);
      expect(find.text(t.appUpdate.title), findsOneWidget);

      fakes.platform.status = KInstallStatus.conflict;
      await press(tester, LogicalKeyboardKey.select);
      fakes.downloader.finish();
      await settle(tester);
      expect(find.text(t.appUpdate.conflict), findsOneWidget);
      expect(button(t.common.retry), findsNothing);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.appUpdate.failedTitle), findsNothing);
      await harness.unmount(tester);
    });

    testWidgets('never over playback: waits until the main screen is back on top', (tester) async {
      await useTv(tester);
      installFakes();
      // The "player" is pushed before the check can show anything.
      await tester.pumpWidget(shell());
      unawaited(
        Navigator.of(
          tester.element(find.byType(MainScreen)),
        ).push(fadeRoute<void>(const Scaffold(body: Text('player')))),
      );
      await settle(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(find.text(t.appUpdate.title), findsNothing);

      Navigator.of(tester.element(find.text('player'))).pop();
      await settle(tester);
      await tester.pump(const Duration(seconds: 4));
      await settle(tester);
      expect(find.text(t.appUpdate.title), findsOneWidget);
      await back(tester);
      await harness.unmount(tester);
    });

    testWidgets('a page opened during the download holds the install back', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await start(tester);
      await press(tester, LogicalKeyboardKey.select);
      final navigator = Navigator.of(tester.element(find.byType(MainScreen)), rootNavigator: true);
      unawaited(navigator.push(fadeRoute<void>(const Scaffold(body: Text('player')))));
      await settle(tester);
      fakes.downloader.finish();
      await settle(tester);
      expect(fakes.platform.installed, isEmpty);

      navigator.pop();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(fakes.platform.installed, hasLength(1));
      await back(tester);
      await harness.unmount(tester);
    });

    testWidgets('the automatic check off means no box and no request', (tester) async {
      await useTv(tester);
      final fakes = installFakes();
      await tester.runAsync(() => SettingsService.instance.write(SettingsService.autoCheckUpdatesOnStartup, false));
      await start(tester);
      await resume(tester);
      expect(fakes.requests, isEmpty);
      expect(find.text(t.appUpdate.title), findsNothing);
      await harness.unmount(tester);
    });

    testWidgets('a second resume within six hours does not ask again', (tester) async {
      await useTv(tester);
      final fakes = installFakes(status: 404);
      await start(tester);
      await resume(tester);
      expect(fakes.requests, hasLength(1));
      await harness.unmount(tester);
    });

    testWidgets('a look that failed is repeated on the next resume', (tester) async {
      await useTv(tester);
      final fakes = installFakes(status: 500);
      await start(tester);
      await resume(tester);
      expect(fakes.requests, hasLength(2));
      await harness.unmount(tester);
    });
  });

  group('phone', () {
    testWidgets('Settings has the row and it opens the sheet', (tester) async {
      await usePhone(tester);
      installFakes(status: 404);
      await start(tester);
      installFakes();
      await openSettings(tester);
      await tester.scrollUntilVisible(
        find.text(t.settings.checkForUpdates),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await settle(tester);
      expect(find.text(t.appUpdate.currentVersion(version: '2.26.0 (160)')), findsOneWidget);
      await tester.tap(find.text(t.settings.checkForUpdates));
      await settle(tester);
      expect(find.text(t.appUpdate.title), findsOneWidget);
      await back(tester);
      await harness.unmount(tester);
    });

    testWidgets('the sheet: offer, progress, cancel', (tester) async {
      await usePhone(tester);
      final fakes = installFakes();
      await start(tester);
      expect(find.byType(KSheetCapsule), findsNWidgets(2));
      expect(find.text('Fixes.'), findsOneWidget);
      await tester.tap(find.text(t.appUpdate.now));
      await settle(tester);
      fakes.downloader.progress!(62000000);
      await tester.pump();
      expect(find.text('62 of 100 MB'), findsOneWidget);
      await tester.tap(find.text(t.common.cancel));
      await settle(tester);
      expect(fakes.downloader.token!.isCancelled, isTrue);
      expect(KUpdateBox.isOpen, isFalse);
      await harness.unmount(tester);
    });

    testWidgets('Back on the offer is "Later"', (tester) async {
      await usePhone(tester);
      installFakes();
      await start(tester);
      await back(tester);
      expect(find.text(t.appUpdate.title), findsNothing);
      expect(await tester.runAsync(() => KUpdateStore.isSnoozed(161, DateTime.now())), isTrue);
      await harness.unmount(tester);
    });
  });
}
