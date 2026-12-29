import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/transport_keys.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/player/episodes_panel.dart';
import 'package:plezy/kinora/player/player_glass.dart';
import 'package:plezy/kinora/player/scrubber.dart';
import 'package:plezy/kinora/player/transport_buttons.dart';
import 'package:plezy/kinora/player/volume_capsule.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/play_queue.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/widgets/video_controls/sheets/track_sheet.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/services/playback_subtitle_resolver.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/fullscreen_state_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/desktop_video_controls.dart';
import 'package:plezy/widgets/video_controls/mobile_video_controls.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/video_controls.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/player_streams.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/theme.dart';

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

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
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
          theme: ThemeData(platform: TargetPlatform.linux, extensions: const [testMonoTokens]),
          home: Scaffold(
            body: PlexVideoControls(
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
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    chrome.cancelAutoHide();
  }

  Future<void> unmount(WidgetTester tester) async {
    chrome.cancelAutoHide();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('uses the Kinora touch chrome at desktop sizes, not Plezy desktop controls', (tester) async {
    await pumpControls(tester);

    expect(find.byType(MobileVideoControls), findsOneWidget);
    expect(find.byType(DesktopVideoControls), findsNothing);
    final controls = tester.widget<MobileVideoControls>(find.byType(MobileVideoControls));
    expect(controls.desktop, isTrue);

    // 68 / 92 / 68 transport circles and 64 px side margins.
    final circles = tester.widgetList<PlayerGlassCircle>(find.byType(PlayerGlassCircle)).map((c) => c.size).toList();
    expect(circles, containsAll(<double>[68, 92, 46]));
    expect(tester.getTopLeft(find.byType(PlayerScrubber)).dx, closeTo(64, 1));
    // Fullscreen joins the top capsule; no rotation / screen lock on desktop.
    expect(find.byIcon(Symbols.fullscreen_rounded), findsOneWidget);
    expect(find.byIcon(Symbols.screen_rotation_rounded), findsNothing);
    expect(find.byIcon(Symbols.lock_rounded), findsNothing);
    expect(find.byType(PlayerVolumeCapsule), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('the fullscreen button toggles the window', (tester) async {
    await pumpControls(tester);
    await tester.tap(find.byIcon(Symbols.fullscreen_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(windowCalls, contains('setFullScreen'));
    await unmount(tester);
  });

  group('keyboard', () {
    testWidgets('space plays and pauses', (tester) async {
      await pumpControls(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(playPauseRequests, 1);
      await unmount(tester);
    });

    testWidgets('arrows seek 10 seconds', (tester) async {
      await pumpControls(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(seconds: 1));
      expect(seekRequests, isNotEmpty);
      expect(seekRequests.last, const Duration(minutes: 5, seconds: 10));
      await unmount(tester);
    });

    testWidgets('left arrow goes back 10 seconds', (tester) async {
      await pumpControls(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(seconds: 1));
      expect(seekRequests.last, const Duration(minutes: 4, seconds: 50));
      await unmount(tester);
    });

    testWidgets('up / down change the volume, M mutes', (tester) async {
      await pumpControls(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(volume.value, 60);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(volume.value, 40);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(volume.value, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(volume.value, greaterThan(0));
      await unmount(tester);
    });

    testWidgets('F toggles fullscreen', (tester) async {
      await pumpControls(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump(const Duration(milliseconds: 100));
      expect(windowCalls, contains('setFullScreen'));
      await unmount(tester);
    });
  });

  group('mouse', () {
    testWidgets('a click on the video toggles playback and a double click toggles fullscreen', (tester) async {
      await pumpControls(tester);
      await tester.tapAt(const Offset(720, 330));
      await tester.pump(const Duration(milliseconds: 600));
      expect(playPauseRequests, 1);
      expect(windowCalls, isNot(contains('setFullScreen')));

      await tester.tapAt(const Offset(720, 330));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(720, 330));
      await tester.pump(const Duration(milliseconds: 200));
      expect(windowCalls, contains('setFullScreen'));
      await unmount(tester);
    });

    testWidgets('mouse movement shows the chrome, which hides after inactivity with its cursor', (tester) async {
      await pumpControls(tester);
      chrome.hide();
      await tester.pumpAndSettle();
      expect(find.byType(MobileVideoControls), findsNothing);
      final region = tester.widgetList<MouseRegion>(find.byType(MouseRegion)).where((r) => r.onHover != null);
      expect(region.any((r) => r.cursor == SystemMouseCursors.none), isTrue);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(100, 100));
      await mouse.moveTo(const Offset(300, 300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(chrome.controlsVisible, isTrue);
      expect(find.byType(MobileVideoControls), findsOneWidget);

      // Playing: the auto-hide timer runs and takes the chrome away again.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(chrome.controlsVisible, isFalse);
      expect(find.byType(MobileVideoControls), findsNothing);
      await mouse.removePointer();
      await unmount(tester);
    });

    testWidgets('the mouse wheel drives the player volume', (tester) async {
      await pumpControls(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.byType(PlayerVolumeCapsule)));
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(PlayerVolumeCapsule)),
          scrollDelta: const Offset(0, -40),
        ),
      );
      await tester.pump();
      expect(volume.value, greaterThan(50));
      await mouse.removePointer();
      await unmount(tester);
    });

    testWidgets('the volume capsule drives the player volume, and a click on the speaker mutes', (tester) async {
      await pumpControls(tester);
      final capsule = find.byType(PlayerVolumeCapsule);
      expect(volume.value, 50);
      // Click near the right end of the 110 px bar.
      final bar = tester.getRect(find.descendant(of: capsule, matching: find.byType(GestureDetector)).last);
      await tester.tapAt(Offset(bar.right - 4, bar.center.dy));
      await tester.pump();
      expect(volume.value, greaterThan(90));
      await tester.tap(find.descendant(of: capsule, matching: find.byIcon(Symbols.volume_up_rounded)));
      await tester.pump();
      expect(volume.value, 0);
      await unmount(tester);
    });
  });

  testWidgets('hovering the scrubber shows the preview and time capsule without seeking', (tester) async {
    await pumpControls(tester);
    final scrubber = find.byType(PlayerScrubber);
    final rect = tester.getRect(scrubber);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(Offset(rect.left + rect.width / 2, rect.center.dy));
    await tester.pumpAndSettle();

    // The time capsule rides over the hovered spot, next to the elapsed time.
    final times = find.textContaining(RegExp(r'^\d+:\d\d$'));
    expect(times, findsNWidgets(2));
    final hovered = tester.widgetList<Text>(times).map((t) => t.data!).firstWhere((t) => t != '5:00');
    expect(seekRequests, isEmpty);

    await mouse.moveTo(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text(hovered), findsNothing);
    await mouse.removePointer();
    await unmount(tester);
  });

  testWidgets('Episodes opens the glass side panel and it closes', (tester) async {
    await pumpControls(tester, queue: true);
    expect(find.byType(PlayerEpisodesPanel), findsNothing);

    await tester.tap(find.text('Episodes'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerEpisodesPanel), findsOneWidget);
    expect(tester.getSize(find.byType(PlayerEpisodesPanel)).width, 400);
    expect(find.text('Season 1'), findsOneWidget);
    expect(find.text('Episode title 3'), findsOneWidget);
    expect(find.textContaining('47'), findsWidgets);
    expect(chrome.contentStripVisible, isTrue, reason: 'the panel holds the chrome up');

    // The wheel scrolls the list, it is not a volume change.
    final before = volume.value;
    await tester.sendEventToBinding(
      PointerScrollEvent(position: const Offset(1200, 400), scrollDelta: const Offset(0, 40)),
    );
    await tester.pump();
    expect(volume.value, before);

    await tester.tap(find.byTooltip(t.common.close).last);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerEpisodesPanel), findsNothing);
    expect(chrome.contentStripVisible, isFalse);

    // And again, closed by Escape.
    await tester.tap(find.text('Episodes'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerEpisodesPanel), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerEpisodesPanel), findsNothing);
    await unmount(tester);
  });

  testWidgets('the episodes panel goes when the chrome lets go of the strip (hide)', (tester) async {
    await pumpControls(tester, queue: true);
    await tester.tap(find.text('Episodes'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerEpisodesPanel), findsOneWidget);

    chrome.hide(ignoreHolds: true);
    expect(chrome.contentStripVisible, isFalse);
    // The mouse comes back during the fade-out: the chrome is up again and
    // the panel must not have survived with its hold released.
    chrome.show(restartAutoHide: false);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerEpisodesPanel), findsNothing);
    await unmount(tester);
  });

  testWidgets('chrome under the episodes panel fades out while it is open', (tester) async {
    await pumpControls(tester, queue: true);
    final volumeCapsule = find.byType(PlayerVolumeCapsule);
    double opacityOf(Finder f) =>
        tester.widget<AnimatedOpacity>(find.ancestor(of: f, matching: find.byType(AnimatedOpacity)).first).opacity;
    bool ignoring(Finder f) =>
        tester.widget<IgnorePointer>(find.ancestor(of: f, matching: find.byType(IgnorePointer)).first).ignoring;
    expect(opacityOf(volumeCapsule), 1);
    expect(ignoring(volumeCapsule), isFalse);

    await tester.tap(find.text('Episodes'));
    await tester.pumpAndSettle();
    expect(opacityOf(volumeCapsule), 0);
    expect(ignoring(volumeCapsule), isTrue);
    final subtitles = find.byIcon(Symbols.subtitles_off_rounded);
    expect(opacityOf(subtitles), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(opacityOf(volumeCapsule), 1);
    expect(opacityOf(subtitles), 1);
    await unmount(tester);
  });

  testWidgets('chrome buttons show the pointer cursor and grow a little under the mouse', (tester) async {
    await pumpControls(tester);
    final play = find.byIcon(Symbols.fullscreen_rounded);
    final scale = find.ancestor(of: play, matching: find.byType(AnimatedScale)).first;
    expect(tester.widget<AnimatedScale>(scale).scale, 1);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await mouse.moveTo(tester.getCenter(play));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, greaterThan(1));
    expect(
      tester
          .widgetList<MouseRegion>(find.ancestor(of: play, matching: find.byType(MouseRegion)))
          .any((r) => r.cursor == SystemMouseCursors.click),
      isTrue,
    );

    await mouse.moveTo(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    await mouse.removePointer();
    await unmount(tester);
  });

  testWidgets('phones are unchanged: touch sizes, no fullscreen button, device volume', (tester) async {
    debugKinoraDesktopOverride = false;
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    final controls = MobileVideoControls(
      player: player,
      metadata: testMediaItem(id: 'phone', title: 'Phone'),
      chapters: const [],
      chaptersLoaded: true,
      seekTimeSmall: 10,
      onSeek: (_) {},
      onSeekEnd: (_) {},
      onPlayPause: () {},
    );
    tester.view.physicalSize = const Size(900, 412);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether)],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android, extensions: const [testMonoTokens]),
          home: Scaffold(body: controls),
        ),
      ),
    );
    await tester.pump();
    expect(controls.desktop, isFalse);
    final circles = tester.widgetList<PlayerGlassCircle>(find.byType(PlayerGlassCircle)).map((c) => c.size).toList();
    expect(circles, containsAll(<double>[42, 58, 78]));
    expect(circles, isNot(contains(92)));
    expect(tester.widget<PlayerPlayPauseButton>(find.byType(PlayerPlayPauseButton)).size, 78);
    expect(tester.widget<PlayerSeekButton>(find.byType(PlayerSeekButton).first).size, 58);
    expect(find.byIcon(Symbols.fullscreen_rounded), findsNothing);
    expect(tester.getTopLeft(find.byType(PlayerScrubber)).dx, closeTo(24, 1));
    expect(tester.widget<PlayerScrubber>(find.byType(PlayerScrubber)).hoverPreview, isFalse);
    expect(tester.widget<PlayerVolumeCapsule>(find.byType(PlayerVolumeCapsule)).volumeController, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the subtitle and audio buttons open different lists, and burned-in subtitles count as on', (
    tester,
  ) async {
    debugKinoraDesktopOverride = false;
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    tester.view.physicalSize = const Size(900, 412);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Future<void> pump(PlaybackSourceSubtitleChoice choice) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether)],
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.android, extensions: const [testMonoTokens]),
            home: OverlaySheetHost(
              child: Scaffold(
                body: MobileVideoControls(
                  player: player,
                  metadata: testMediaItem(id: 'phone', title: 'Phone'),
                  chapters: const [],
                  chaptersLoaded: true,
                  seekTimeSmall: 10,
                  onSeek: (_) {},
                  onSeekEnd: (_) {},
                  onPlayPause: () {},
                  trackControlsState: TrackControlsState(
                    isTranscoding: true,
                    sourceSubtitleTracks: [MediaSubtitleTrack(id: 4, codec: 'pgs', selected: true, forced: false)],
                    selectedSubtitleChoice: choice,
                    onSwitchSubtitle: (_) async {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pump(const PlaybackSourceSubtitleChoice.off());
    expect(find.byIcon(Symbols.subtitles_off_rounded), findsOneWidget);
    await pump(const PlaybackSourceSubtitleChoice.source(4));
    expect(find.byIcon(Symbols.subtitles_off_rounded), findsNothing);

    TrackSheetList? opened() => tester.widget<TrackSheet>(find.byType(TrackSheet)).only;
    await tester.tap(find.byIcon(Symbols.graphic_eq_rounded));
    await tester.pumpAndSettle();
    expect(opened(), TrackSheetList.audio);
    OverlaySheetController.of(tester.element(find.byType(TrackSheet))).close();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Symbols.subtitles_rounded));
    await tester.pumpAndSettle();
    expect(opened(), TrackSheetList.subtitles);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

/// Minimal playing [Player] that records its volume.
class _FakePlayer implements Player {
  final List<double> volumes = [];

  @override
  String get playerType => 'mpv';

  @override
  bool get supportsSecondarySubtitles => false;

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
  Future<void> setVolume(double volume) async => volumes.add(volume);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
