import 'package:drift/native.dart';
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
import 'package:plezy/kinora/player/player_glass.dart';
import 'package:plezy/kinora/player/transport_buttons.dart';
import 'package:plezy/kinora/player/transport_feedback.dart';
import 'package:plezy/widgets/video_controls/widgets/transport_feedback_indicator.dart';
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

  Future<void> pumpControls(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    double dpr = 1.0,
    bool disableAnimations = false,
    TargetPlatform platform = TargetPlatform.linux,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    final current = testMediaItem(id: 'fb', title: 'Feedback');
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: database),
          ChangeNotifierProvider<PlaybackStateProvider>.value(value: playbackState),
          ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: platform, extensions: const [testMonoTokens]),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
            child: child!,
          ),
          home: Scaffold(
            body: PlexVideoControls(
              player: player,
              volumeController: volume,
              metadata: current,
              toastController: toast,
              chromeController: chrome,
              hasFirstFrame: hasFirstFrame,
              canNavigateMediaItems: false,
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

  Future<void> hideChrome(WidgetTester tester) async {
    chrome.hide();
    chrome.markControlsHidden();
    await tester.pumpAndSettle();
  }

  testWidgets('Kinora look: hidden-chrome pause shows glass feedback on the centre button', (tester) async {
    await pumpControls(tester);
    final button = tester.getCenter(find.byType(PlayerPlayPauseButton));
    await hideChrome(tester);

    toast.showTransport(Symbols.pause_rounded, 'Paused');
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(TransportFeedbackIndicator), findsNothing);
    expect(find.byType(PlayerTransportFeedback), findsOneWidget);
    final circle = find.descendant(of: find.byType(PlayerTransportFeedback), matching: find.byType(PlayerGlassCircle));
    expect(tester.widget<PlayerGlassCircle>(circle).size, 92);
    expect(tester.getCenter(circle).dx, closeTo(button.dx, 0.5));
    expect(tester.getCenter(circle).dy, closeTo(button.dy, 0.5));
    expect(find.bySemanticsLabel('Paused'), findsOneWidget);

    await tester.pump(PlayerTransportFeedback.totalDuration);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(PlayerTransportFeedback), findsNothing);
    await unmount(tester);
  });

  testWidgets('Kinora phone look: feedback uses the phone centre size', (tester) async {
    debugKinoraDesktopOverride = false;
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    await pumpControls(tester, size: const Size(412, 915), platform: TargetPlatform.android);
    await hideChrome(tester);
    toast.showTransport(Symbols.play_arrow_rounded, 'Playing');
    await tester.pump(const Duration(milliseconds: 300));
    final circle = find.descendant(of: find.byType(PlayerTransportFeedback), matching: find.byType(PlayerGlassCircle));
    expect(tester.widget<PlayerGlassCircle>(circle).size, 78);
    await unmount(tester);
  });

  testWidgets('a new pulse replays the pop', (tester) async {
    await pumpControls(tester);
    await hideChrome(tester);
    toast.showTransport(Symbols.pause_rounded, 'Paused');
    await tester.pump(const Duration(milliseconds: 600));
    toast.showTransport(Symbols.pause_rounded, 'Paused');
    await tester.pump(const Duration(milliseconds: 20));
    final fade = tester.widget<FadeTransition>(
      find.descendant(of: find.byType(PlayerTransportFeedback), matching: find.byType(FadeTransition)).first,
    );
    expect(fade.opacity.value, lessThan(0.5), reason: 'restarted from the fade-in');
    await unmount(tester);
  });

  testWidgets('Plezy classic look keeps the black disc and pill', (tester) async {
    debugKinoraDesktopOverride = false;
    await pumpControls(tester);
    await hideChrome(tester);
    toast.showTransport(Symbols.pause_rounded, 'Paused');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TransportFeedbackIndicator), findsOneWidget);
    expect(find.byType(PlayerTransportFeedback), findsNothing);

    toast.show(Symbols.speed_rounded, '2x');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PlayerToastIndicator), findsOneWidget);
    expect(find.byType(PlayerNoticePill), findsNothing);
    await unmount(tester);
  });

  testWidgets('Kinora look: notice is a glass capsule at the top centre', (tester) async {
    await pumpControls(tester);
    await hideChrome(tester);
    toast.show(Symbols.speed_rounded, '2x');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PlayerToastIndicator), findsNothing);
    final pill = find.byType(PlayerNoticePill);
    expect(pill, findsOneWidget);
    expect(find.descendant(of: pill, matching: find.byType(PlayerGlassCapsule)), findsOneWidget);
    expect(find.descendant(of: pill, matching: find.text('2x')), findsOneWidget);
    expect(tester.getCenter(pill).dx, closeTo(720, 1));
    expect(tester.getTopLeft(pill).dy, lessThan(120));
    expect(find.bySemanticsLabel('2x'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('reduced motion: no scale, plain fade', (tester) async {
    await pumpControls(tester, disableAnimations: true);
    await hideChrome(tester);
    toast.showTransport(Symbols.pause_rounded, 'Paused');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(of: find.byType(PlayerTransportFeedback), matching: find.byType(ScaleTransition)),
      findsNothing,
    );
    expect(
      find.descendant(of: find.byType(PlayerTransportFeedback), matching: find.byType(FadeTransition)),
      findsWidgets,
    );
    toast.show(Symbols.speed_rounded, '2x');
    await tester.pump();
    expect(find.descendant(of: find.byType(PlayerNoticePill), matching: find.byType(SlideTransition)), findsNothing);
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
  Future<void> setVolume(double volume) async => volumes.add(volume);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
