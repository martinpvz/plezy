import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/kinora/tv/browse/tv_downloads_page.dart';
import 'package:plezy/kinora/tv/player/tv_still_watching.dart';
import 'package:plezy/kinora/tv/tv_deletion_progress.dart';
import 'package:plezy/kinora/tv/tv_library_manage.dart';
import 'package:plezy/kinora/tv/tv_loading.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/kinora/tv/tv_state_message.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/settings/account_preferences_screen.dart';
import 'package:plezy/screens/settings/add_connection_screen.dart';
import 'package:plezy/screens/settings/licenses_screen.dart';
import 'package:plezy/screens/video_player/widgets/player_prompt_overlays.dart';
import 'package:plezy/services/media_list_playback_launcher.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/utils/snackbar_helper.dart';
import 'package:plezy/widgets/auth_error_banner.dart';
import 'package:plezy/widgets/deletion_progress_dialog.dart';
import 'package:plezy/widgets/library_management_sheet.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import '../../test_helpers/multi_server_fixtures.dart';
import '../../test_helpers/prefs.dart';
import 'tv_old_look_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('main screen', () {
    late TvMainHarness harness;

    setUp(() async {
      harness = TvMainHarness();
      await harness.setUp();
    });
    tearDown(() => harness.dispose());

    testWidgets('a TV tab with its own canvas is not pushed down by the top bar', (tester) async {
      await useTv(tester);
      await harness.pump(tester);

      expect(tester.getRect(find.byType(KTvDownloadsPage)), const Rect.fromLTWH(0, 0, 960, 540));
      await harness.unmount(tester);
    });

    testWidgets('a refused account is a toast and a line of the avatar menu, not a banner', (tester) async {
      await useTv(tester);
      harness.multiServer.signIn = [(serverId: ServerId('a'), displayName: 'Casa')];
      await harness.pump(tester);
      final message = t.connections.sessionExpiredOne(name: 'Casa');

      // Nothing squashes the page, and the refusal is said in the toast.
      expect(tester.getRect(find.byType(KTvDownloadsPage)).size, const Size(960, 540));
      expect(find.byType(AuthErrorBanner), findsNothing);
      expect(find.byKey(const ValueKey('ktv-toast')), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(find.byKey(const ValueKey('ktv-auth-dot')), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));

      // Up to the bar, across to the avatar, open its menu: "Sign in again" is under the D-pad.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 500));
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(t.connections.signInAgain), findsOneWidget);
      expect(find.text(message), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(AddConnectionScreen), findsOneWidget);
      await harness.unmount(tester);
    });
  });

  group('pushed pages and dialogs', () {
    setUp(() {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
    });

    testWidgets('a toast is the TV pill, inside the safe area, and takes no focus', (tester) async {
      final context = await _open(tester);
      final focus = FocusManager.instance.primaryFocus;
      showErrorSnackBar(context, 'Nope');
      await tester.pump(const Duration(milliseconds: 300));

      final pill = tester.getRect(find.byKey(const ValueKey('ktv-toast')));
      expect(pill.top, 70);
      expect(pill.center.dx, 480);
      expect(pill.bottom, lessThan(200));
      expect(FocusManager.instance.primaryFocus, focus);
      await _close(tester);
    });

    testWidgets('managing libraries is a side panel, and Move down reorders', (tester) async {
      final libraries = LibrariesProvider();
      addTearDown(libraries.dispose);
      await libraries.updateLibraryOrder(const [
        MediaLibrary(id: '1', backend: MediaBackend.plex, title: 'Movies', kind: MediaKind.movie, serverId: 'a'),
        MediaLibrary(id: '2', backend: MediaBackend.plex, title: 'Shows', kind: MediaKind.show, serverId: 'a'),
      ]);
      final hidden = HiddenLibrariesProvider();
      addTearDown(hidden.dispose);
      await hidden.ensureInitialized();
      final manager = MultiServerManager();
      final servers = testMultiServerProvider(manager);
      addTearDown(manager.dispose);
      addTearDown(servers.dispose);
      final context = await _open(
        tester,
        providers: [
          ChangeNotifierProvider<LibrariesProvider>.value(value: libraries),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hidden),
          ChangeNotifierProvider<MultiServerProvider>.value(value: servers),
        ],
      );
      unawaited(showLibraryManagementSheet(context, canAdministerLibrary: (_) => false));
      await _settle(tester);
      expect(find.byType(KTvLibraryManagePanel), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);

      // Movies is focused: open it, and go down past Hide and Move up to Move down.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester);
      expect(libraries.libraries.map((library) => library.id), ['2', '1']);
      await _close(tester);
    });

    testWidgets('preparing playback is the TV card, and Back cancels it', (tester) async {
      final context = await _open(tester);
      final abort = AbortController();
      final work = Completer<PlayQueueResult>();
      final result = _Launcher().run(context, abort, work.future);
      await _settle(tester);
      expect(find.byType(KTvLoadingDialog), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(abort.isAborted, isTrue);
      expect(find.byType(KTvLoadingDialog), findsNothing);
      work.complete(const PlayQueueCancelled());
      expect(await result, isA<PlayQueueCancelled>());
      await _close(tester);
    });

    testWidgets('a settings page without its own canvas is drawn on it; a licence opens in the panel', (tester) async {
      LicenseRegistry.addLicense(
        () => Stream.value(const LicenseEntryWithLineBreaks(['aaa'], 'Permission is hereby granted.')),
      );
      final context = await _open(tester);
      await _push(tester, context, const LicensesScreen());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await _settle(tester);
      expect(find.byType(KinoraSettingsScaffold), findsOneWidget);
      // 14 px of Material text drawn at half size would be 7 dp tall.
      expect(tester.getRect(find.text('aaa')).height, greaterThan(14));

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _settle(tester);
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      expect(find.text('Permission is hereby granted.'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.byType(KTvPanelScaffold), findsNothing);
      await _close(tester);
    });

    testWidgets('an empty settings page says so at TV size', (tester) async {
      final context = await _open(tester);
      await _push(tester, context, const AccountPreferencesScreen(targets: []));
      expect(find.byType(KTvStateMessage), findsOneWidget);
      await _close(tester);
    });

    testWidgets('still watching is the TV card with Continue under the D-pad', (tester) async {
      var continued = false;
      var paused = false;
      final chrome = PlayerChromeController(initiallyVisible: false);
      final pauseNode = FocusNode();
      final continueNode = FocusNode();
      final countdown = ValueNotifier(24);
      addTearDown(chrome.dispose);
      addTearDown(pauseNode.dispose);
      addTearDown(continueNode.dispose);
      addTearDown(countdown.dispose);
      final context = await _open(tester);
      await _push(
        tester,
        context,
        Scaffold(
          body: Stack(
            children: [
              VideoPlayerStillWatchingOverlay(
                visible: true,
                countdown: countdown,
                pauseFocusNode: pauseNode,
                continueFocusNode: continueNode,
                chromeController: chrome,
                onPause: () => paused = true,
                onContinue: () => continued = true,
              ),
            ],
          ),
        ),
      );
      continueNode.requestFocus();
      await _settle(tester);
      expect(find.byType(KTvStillWatchingCard), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(continued, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(paused, isTrue);
      await _close(tester);
    });

    testWidgets('deletion progress is the TV card', (tester) async {
      final context = await _open(tester);
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const DeletionProgressDialog(
            progress: DeletionProgress(globalKey: 'a', itemTitle: 'Show', currentItem: 3, totalItems: 10),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byType(KTvDeletionProgress), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await _close(tester);
    });
  });
}

/// A TV with the app's root shell and nothing on screen; returns a context under its navigator.
Future<BuildContext> _open(WidgetTester tester, {List<SingleChildWidget> providers = const []}) async {
  await SettingsService.getInstance();
  await useTv(tester);
  late BuildContext launcher;
  Widget app = tvApp(
    Builder(
      builder: (context) {
        launcher = context;
        return const Scaffold(body: Focus(autofocus: true, child: SizedBox.expand()));
      },
    ),
  );
  if (providers.isNotEmpty) app = MultiProvider(providers: providers, child: app);
  await tester.pumpWidget(app);
  await tester.pump();
  return launcher;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _push(WidgetTester tester, BuildContext context, Widget page) async {
  unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)));
  await _settle(tester);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 20));
}

class _Launcher extends MediaListPlaybackLauncher {
  Future<PlayQueueResult> run(BuildContext context, AbortController abort, Future<PlayQueueResult> work) =>
      executeWithLoading(
        context: context,
        showLoading: true,
        actionLabel: 'Shuffle',
        abort: abort,
        execute: (_) => work,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
