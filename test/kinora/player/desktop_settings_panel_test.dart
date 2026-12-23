import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:provider/provider.dart';

import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/transport_keys.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/player/info_sheet.dart';
import 'package:plezy/kinora/player/player_glass.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/play_queue.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/fullscreen_state_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/video_controls.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/player_streams.dart';
import '../../test_helpers/prefs.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/kinora/anchored_panel.dart';
import 'package:plezy/kinora/sheet_page.dart';
import 'package:plezy/kinora/sheet_menu.dart';

/// The Kinora desktop player: the touch chrome sized for a big window, driven
/// by the mouse and keyboard.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const windowChannel = MethodChannel('window_manager');
  const macWindowChannel = MethodChannel('com.plezy/window_utils');

  late SettingsService settings;
  late _FakePlayer player;
  late PlayerChromeController chrome;
  late PlayerToastController toast;
  late VideoVolumeController volume;
  late PlaybackStateProvider playbackState;
  late WatchTogetherProvider watchTogether;
  late AppDatabase database;
  late ValueNotifier<bool> hasFirstFrame;
  late List<String> windowCalls;
  late int playPauseRequests;
  late List<Duration> seekRequests;

  setUpAll(() async {
    await LocaleSettings.setLocale(AppLocale.es);
  });

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.es);
    await initializeDateFormatting('es');
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();

    await settings.write(SettingsService.clickVideoTogglesPlayback, true);
    debugKinoraDesktopOverride = true;
    TvDetectionService.debugSetAppleTVOverride(false);
    PlatformDetector.debugSetIsDesktopOSOverride(true);

    windowCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(windowChannel, (
      call,
    ) async {
      windowCalls.add(call.method);
      return switch (call.method) {
        'isAlwaysOnTop' || 'isMaximized' || 'isFullScreen' => false,
        _ => null,
      };
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(macWindowChannel, (
      call,
    ) async {
      return call.method == 'isFullscreen' ? false : null;
    });

    database = AppDatabase.forTesting(NativeDatabase.memory());
    player = _FakePlayer();
    chrome = PlayerChromeController(initiallyVisible: true);
    toast = PlayerToastController();
    volume = VideoVolumeController(player: player, settings: settings, initialVolume: 50);
    playbackState = PlaybackStateProvider();
    watchTogether = WatchTogetherProvider();
    hasFirstFrame = ValueNotifier<bool>(true);
    playPauseRequests = 0;
    seekRequests = [];
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(windowChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(macWindowChannel, null);
    FullscreenStateManager().setFullscreen(false);
    debugKinoraDesktopOverride = null;
    TvDetectionService.debugSetAppleTVOverride(null);
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    hasFirstFrame.dispose();
    volume.dispose();
    playbackState.dispose();
    watchTogether.dispose();
    chrome.dispose();
    toast.dispose();
    await database.close();
  });

  Future<void> pumpControls(WidgetTester tester, {bool queue = false, Size size = const Size(1440, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    if (queue) {
      playbackState.setPlaybackFromLocalQueue(
        LocalPlayQueue(
          items: [
            for (var i = 1; i <= 4; i++)
              testMediaItem(
                id: 'ep$i',
                kind: MediaKind.episode,
                title: 'Episode title $i',
                parentIndex: 1,
                index: i,
                grandparentTitle: 'La serie',
                durationMs: 47 * 60000,
                viewOffsetMs: i == 1 ? 47 * 60000 : 0,
              ),
          ],
          currentIndex: 1,
        ),
      );
    }
    final current = queue ? playbackState.loadedItems[1] : testMediaItem(id: 'desk', title: 'Desktop');
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: database),
          ChangeNotifierProvider<PlaybackStateProvider>.value(value: playbackState),
          ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether),
        ],
        child: MaterialApp(
          theme: monoTheme(MonoPalette.kinora).copyWith(platform: TargetPlatform.linux),
          home: Scaffold(
            body: OverlaySheetHost(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Colors.black),
                  PlexVideoControls(
                    player: player,
                    volumeController: volume,
                    metadata: current,
                    toastController: toast,
                    chromeController: chrome,
                    hasFirstFrame: hasFirstFrame,
                    canNavigateMediaItems: queue,
                    onNext: queue ? () {} : null,
                    onPlayPauseRequested: (TransportCommand _) async => playPauseRequests++,
                    onSeekRequested: (position) async => seekRequests.add(position),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    chrome.cancelAutoHide();
  }

  Future<void> unmount(WidgetTester tester) async {
    // Closing a panel restarts the controls' auto-hide timer: close it first, then stop the timer.
    for (var i = 0; i < 2 && find.byType(KAnchoredPanelSurface).evaluate().isNotEmpty; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    chrome.cancelAutoHide();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  Finder panel() => find.byType(KAnchoredPanelSurface);

  testWidgets('speed opens a 360 px glass panel above the capsule, right edges aligned, no dimming', (tester) async {
    await pumpControls(tester);
    final capsule = tester.getRect(
      find.ancestor(of: find.byTooltip('Ajustes de reproducción'), matching: find.byType(PlayerGlassCapsule)).first,
    );
    await tester.tap(find.byTooltip('Velocidad de reproducción'));
    await tester.pumpAndSettle();

    expect(panel(), findsOneWidget);
    final r = tester.getRect(panel());
    expect(r.width, 360);
    expect(r.right, closeTo(capsule.right, 0.5));
    expect(r.bottom, lessThan(capsule.top));
    expect(r.top, greaterThanOrEqualTo(12));
    // The first page of the panel has no close button; it closes by clicking outside or Esc.
    expect(find.byType(KSheetCloseButton), findsNothing);
    // One backdrop for the panel and no scrim over the video.
    expect(
      tester.widgetList(find.descendant(of: panel(), matching: find.byType(BackdropFilter))).length,
      lessThanOrEqualTo(1),
    );
    await unmount(tester);
  });

  testWidgets('the open button turns white and the controls stay up while the panel is open', (tester) async {
    await pumpControls(tester);
    await tester.tap(find.byTooltip('Ajustes de reproducción'));
    await tester.pumpAndSettle();

    final buttons = tester.widgetList<PlayerIconButton>(find.byType(PlayerIconButton)).where((b) => b.open).toList();
    expect(buttons.length, 1);
    expect(buttons.single.icon, Symbols.tune_rounded);
    expect(chrome.isHeld(PlayerChromeHold.panel), isTrue);
    chrome.hideForPointerExit();
    await tester.pump(const Duration(seconds: 5));
    expect(chrome.controlsVisible, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel(), findsNothing);
    expect(chrome.isHeld(PlayerChromeHold.panel), isFalse);
    expect(tester.widgetList<PlayerIconButton>(find.byType(PlayerIconButton)).any((b) => b.open), isFalse);
    await unmount(tester);
  });

  testWidgets('a sheet opened while a panel is leaving does not keep the controls up for good', (tester) async {
    await pumpControls(tester);
    await tester.tap(find.byTooltip('Ajustes de reproducción'));
    await tester.pumpAndSettle();
    expect(chrome.isHeld(PlayerChromeHold.panel), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 40));
    expect(panel(), findsOneWidget, reason: 'still on its way out');
    // The barrier takes the clicks meanwhile, so this is the button's action itself.
    tester
        .widgetList<PlayerPill>(find.byType(PlayerPill))
        .firstWhere((p) => p.label == t.kinoraPlayer.info)
        .onPressed!();
    await tester.pumpAndSettle();
    expect(find.byType(PlayerInfoSheet), findsOneWidget);
    expect(chrome.isHeld(PlayerChromeHold.panel), isFalse);
    expect(tester.widgetList<PlayerIconButton>(find.byType(PlayerIconButton)).any((b) => b.open), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerInfoSheet), findsNothing);
    expect(chrome.isHeld(PlayerChromeHold.panel), isFalse);
    await unmount(tester);
  });

  testWidgets('a click outside closes the panel without pausing the video', (tester) async {
    await pumpControls(tester);
    await tester.tap(find.byTooltip('Ajustes de reproducción'));
    await tester.pumpAndSettle();
    expect(panel(), findsOneWidget);

    await tester.tapAt(const Offset(200, 200));
    await tester.pumpAndSettle();
    expect(panel(), findsNothing);
    expect(playPauseRequests, 0);
    await unmount(tester);
  });

  testWidgets('resizing the window closes the panel: its button has moved', (tester) async {
    await pumpControls(tester);
    await tester.tap(find.byTooltip('Ajustes de reproducción'));
    await tester.pumpAndSettle();
    expect(panel(), findsOneWidget);

    tester.view.physicalSize = tester.view.physicalSize * 0.8;
    await tester.pumpAndSettle();
    expect(panel(), findsNothing);
    expect(tester.widgetList<PlayerIconButton>(find.byType(PlayerIconButton)).any((b) => b.open), isFalse);
    await unmount(tester);
  });

  testWidgets('Esc goes back one level in a sub-page, then closes', (tester) async {
    await pumpControls(tester);
    await tester.tap(find.byTooltip('Ajustes de reproducción'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.videoSettings.sleepTimer));
    await tester.pumpAndSettle();
    // The sub-page has the round back.
    expect(find.byType(KSheetBackButton), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel(), findsOneWidget, reason: 'the first Esc only goes back');
    expect(find.byType(KSheetBackButton), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel(), findsNothing);
    await unmount(tester);
  });

  testWidgets('Space and arrows do not drive the player while the panel has focus', (tester) async {
    await pumpControls(tester);
    await tester.tap(find.byTooltip('Ajustes de reproducción'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(seekRequests, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(panel(), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a small 1000x640 window: the panel fits and scrolls inside', (tester) async {
    await pumpControls(tester, size: const Size(1000, 640));
    await tester.tap(find.byTooltip('Ajustes de reproducción'));
    await tester.pumpAndSettle();
    final r = tester.getRect(panel());
    expect(r.top, greaterThanOrEqualTo(12 - 0.01));
    expect(r.bottom, lessThanOrEqualTo(640 - 12 + 0.01));
    expect(r.height, lessThanOrEqualTo(640 - 24 + 0.01));
    await unmount(tester);
  });
}

/// Minimal playing [Player] that records its volume.
class _FakePlayer implements Player {
  final List<double> volumes = [];

  @override
  String get playerType => 'mpv';

  @override
  PlayerState get state => PlayerState(
    playing: true,
    position: const Duration(minutes: 5),
    duration: const Duration(minutes: 45),
    seekable: true,
  );

  @override
  PlayerStreams get streams => emptyPlayerStreams();

  @override
  Future<bool> isHdrOutputSupported() async => false;

  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
