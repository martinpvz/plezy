import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/dpad_navigator.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/player/tv_pause_card.dart';
import 'package:plezy/kinora/tv/player/tv_player_title.dart';
import 'package:plezy/kinora/tv/player/tv_video_controls.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/video_controls.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';
import 'package:plezy/widgets/video_controls/widgets/skip_marker_button.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/theme.dart';
import '../../test_helpers/watch_together_fakes.dart';
import 'tv_old_look_harness.dart' show expectReadable;

class _Player extends FakeSyncPlayer {
  _Player()
    : super(
        playing: true,
        position: const Duration(minutes: 5),
        duration: const Duration(minutes: 49),
        hasRenderedFrame: true,
      );

  final positions = StreamController<Duration>.broadcast(); // ignore: close_sinks

  @override
  PlayerStreams get streams {
    final s = super.streams;
    return PlayerStreams(
      playing: s.playing,
      completed: s.completed,
      buffering: s.buffering,
      position: positions.stream,
      duration: s.duration,
      seekable: s.seekable,
      buffer: s.buffer,
      volume: s.volume,
      rate: s.rate,
      tracks: s.tracks,
      track: s.track,
      log: s.log,
      error: s.error,
      audioDevice: s.audioDevice,
      audioDevices: s.audioDevices,
      bufferRanges: s.bufferRanges,
      playbackRestart: s.playbackRestart,
      fileStarted: s.fileStarted,
      backendSwitched: s.backendSwitched,
    );
  }
}

/// The player's own key routing and timers with the TV look, through `PlexVideoControls`.
void main() {
  late _Player player;
  late PlayerChromeController chrome;
  late PlayerToastController toast;
  late VideoVolumeController volume;
  late PlaybackStateProvider playbackState;
  late WatchTogetherProvider watchTogether;
  late AppDatabase database;
  late ValueNotifier<bool> hasFirstFrame;
  late FocusNode screen;
  var backsOut = 0;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    final settings = await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    // An Android TV, where Back acts when the button is released.
    await TvDetectionService.getInstance(forceTv: true);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    database = AppDatabase.forTesting(NativeDatabase.memory());
    player = _Player();
    chrome = PlayerChromeController(initiallyVisible: false);
    toast = PlayerToastController();
    volume = VideoVolumeController(player: player, settings: settings, initialVolume: 100);
    playbackState = PlaybackStateProvider();
    watchTogether = WatchTogetherProvider();
    hasFirstFrame = ValueNotifier(true);
    screen = FocusNode(debugLabel: 'VideoPlayerScreen');
    backsOut = 0;
  });

  tearDown(() async {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    hasFirstFrame.dispose();
    screen.dispose();
    volume.dispose();
    playbackState.dispose();
    watchTogether.dispose();
    chrome.dispose();
    toast.dispose();
    await player.positions.close();
    await database.close();
  });

  Widget shell(Widget child) => InputModeTracker(
    child: MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: database),
        ChangeNotifierProvider<PlaybackStateProvider>.value(value: playbackState),
        ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether),
      ],
      child: MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android, extensions: const [testMonoTokens]),
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Focus(
            focusNode: screen,
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is KeyUpEvent && event.logicalKey.isBackKey) backsOut++;
              return KeyEventResult.ignored;
            },
            child: OverlaySheetHost(child: child),
          ),
        ),
      ),
    ),
  );

  void playerTest(String name, Future<void> Function(WidgetTester tester) body, {List<MediaMarker>? markers}) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(shell(const SizedBox.expand()));
      await tester.pump();
      await tester.pumpWidget(
        shell(
          PlexVideoControls(
            player: player,
            volumeController: volume,
            metadata: testMediaItem(
              id: 'e5',
              kind: MediaKind.episode,
              title: 'Aguas quietas',
              grandparentTitle: 'Marea Alta',
              parentIndex: 1,
              index: 5,
              summary: 'Noa encuentra el cuaderno.',
            ),
            initialMarkers: markers,
            initialChapters: [
              MediaChapter(id: 1, index: 0, startTimeOffset: 0, endTimeOffset: 600000, title: 'Prólogo'),
              MediaChapter(id: 2, index: 1, startTimeOffset: 600000, endTimeOffset: 2940000, title: 'El faro'),
            ],
            toastController: toast,
            chromeController: chrome,
            hasFirstFrame: hasFirstFrame,
            canNavigateMediaItems: false,
            onPlayPauseRequested: (_) async => player.state.playing ? player.pause() : player.play(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 15));
    });
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    // The test keyboard has no Back of its own.
    final physical = key == LogicalKeyboardKey.goBack ? PhysicalKeyboardKey.escape : null;
    await tester.sendKeyDownEvent(key, physicalKey: physical);
    await tester.pump();
    await tester.sendKeyUpEvent(key, physicalKey: physical);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> idle(WidgetTester tester, [int seconds = 7]) async {
    await tester.pump(Duration(seconds: seconds));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 100));
  }

  const ok = LogicalKeyboardKey.select;
  const back = LogicalKeyboardKey.goBack;
  bool card(WidgetTester tester) => tester.state<KTvPauseCardState>(find.byType(KTvPauseCard)).isShown;
  String? focus() => FocusManager.instance.primaryFocus?.debugLabel;

  playerTest('OK pauses with the controls up; untouched, they give way to what is playing', (tester) async {
    await press(tester, ok);
    expect(player.state.playing, isFalse);
    expect(chrome.controlsVisible, isTrue);
    expect(focus(), 'KTvOsd.playPause');
    expect(card(tester), isFalse);
    expectReadable(tester);

    await idle(tester);
    expect(card(tester), isTrue);
    expect(chrome.controlsVisible, isFalse);
    expect(find.byType(KTvVideoControls), findsNothing);
    expect(find.text('Noa encuentra el cuaderno.'), findsOneWidget);
    expectReadable(tester);

    // OK plays, as with the controls hidden.
    await press(tester, ok);
    expect(player.state.playing, isTrue);
    expect(card(tester), isFalse);
    expect(backsOut, 0);
  });

  playerTest('an arrow brings the controls back over the paused picture', (tester) async {
    await press(tester, ok);
    await idle(tester);
    expect(card(tester), isTrue);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(card(tester), isFalse);
    expect(player.state.playing, isFalse);
    expect(chrome.controlsVisible, isTrue);
    expect(find.byType(KTvPlayerTitle), findsOneWidget, reason: 'the controls own title, not the card');
  });

  playerTest('Back: first the card, then the film', (tester) async {
    await press(tester, ok);
    await idle(tester);
    expect(card(tester), isTrue);
    await press(tester, back);
    expect(card(tester), isFalse);
    expect(chrome.controlsVisible, isFalse);
    expect(backsOut, 0, reason: 'still in the film');
    await idle(tester, 30);
    expect(card(tester), isFalse, reason: 'the picture was asked for');
    await press(tester, back);
    expect(backsOut, 1);
  });

  playerTest('the scenes button opens the row over the controls and Back returns to the button', (tester) async {
    await press(tester, ok);
    for (var i = 0; i < 3; i++) {
      await press(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(focus(), 'KTvOsd.episodes');
    expect(find.text(t.kinoraPlayer.scenes), findsOneWidget);
    await press(tester, ok);
    expect(chrome.contentStripVisible, isTrue);
    await idle(tester, 20);
    expect(card(tester), isFalse, reason: 'the viewer is choosing a scene');
    await press(tester, back);
    expect(chrome.contentStripVisible, isFalse);
    expect(focus(), 'KTvOsd.episodes');
    expect(backsOut, 0);
  });

  playerTest(
    'skip intro sits over the bar, away from the title, and the D-pad goes through the bar to it and back',
    markers: [MediaMarker(id: 1, type: 'intro', startTimeOffset: 240000, endTimeOffset: 400000)],
    (tester) async {
      await press(tester, ok);
      player.positions.add(const Duration(minutes: 5, seconds: 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      chrome.show(focusPlayPause: true);
      await tester.pump();
      await tester.pump();
      expect(focus(), 'KTvOsd.playPause');
      expect(
        tester.getRect(find.byType(SkipMarkerButton)).left,
        greaterThan(960 / 2),
        reason: 'the title is at the left',
      );

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focus(), 'KTvOsd.bar');
      expect(
        tester.getRect(find.byType(SkipMarkerButton)).bottom,
        lessThan(FocusManager.instance.primaryFocus!.rect.top),
      );
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focus(), 'SkipMarkerButton');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focus(), 'KTvOsd.bar');
    },
  );
}
