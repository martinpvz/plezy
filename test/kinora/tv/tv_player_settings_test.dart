import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/player/tv_settings_panel.dart';
import 'package:plezy/kinora/tv/player/tv_video_controls.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/sleep_timer_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/theme.dart';
import '../../test_helpers/watch_together_fakes.dart';

class _Player extends FakeSyncPlayer {
  @override
  Future<bool> isHdrOutputSupported() async => false;

  @override
  Future<void> setAudioNormalization(bool enabled) async {}
}

void main() {
  late PlayerChromeController chrome;
  late List<double> rates;
  var zooms = <double>[];
  var cancels = 0;
  var starts = 0;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    SleepTimerService().cancelTimer();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    chrome = PlayerChromeController();
    rates = [];
    zooms = [];
    cancels = 0;
    starts = 0;
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    SleepTimerService().cancelTimer();
    chrome.dispose();
  });

  Future<void> pumpOsd(WidgetTester tester, {bool live = false, bool canControl = true}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokensAnimated]),
        home: OverlaySheetHost(
          child: Scaffold(
            backgroundColor: Colors.black,
            body: KTvVideoControls(
              player: _Player(),
              metadata: testMediaItem(id: 'm1', kind: MediaKind.movie, title: 'Aguas quietas'),
              onPlayPause: () {},
              chapters: const [],
              seekTimeSmall: 10,
              onSeekEnd: (_) {},
              getReplayIcon: (_) => Icons.replay_10,
              getForwardIcon: (_) => Icons.forward_10,
              onBack: () {},
              onContentStripVisibilityChanged: chrome.setContentStripVisible,
              chromeController: chrome,
              trackControlsState: TrackControlsState(
                canControl: canControl,
                isLive: live,
                onVideoZoomChanged: zooms.add,
                onRateRequested: (rate) async => rates.add(rate),
              ),
              onCancelAutoHide: () => cancels++,
              onStartAutoHide: () => starts++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> openSettings(WidgetTester tester) async {
    tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls)).requestPlayPauseFocus();
    await tester.pump();
    // The last button of the row.
    for (var i = 0; i < 6; i++) {
      await key(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvOsd.settings');
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The label of the panel row that holds focus.
  String? focusedRow() =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvSettingRow>()?.label;

  testWidgets('opens as the side panel: grouped rows with their values, the first one focused', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);

    expect(find.byType(KTvSettingsPage), findsOneWidget);
    expect(find.byType(KTvSettingsGroup), findsWidgets);
    expect(find.text(t.videoControls.settingsButton), findsWidgets);
    for (final label in [
      t.videoSettings.playbackSpeed,
      t.videoSettings.zoom,
      t.videoSettings.sleepTimer,
      t.videoSettings.audioSync,
      t.videoSettings.subtitleSync,
      t.settings.audioChannelLimit,
      t.videoSettings.audioNormalization,
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The current values sit on the rows.
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(focusedRow(), t.videoSettings.playbackSpeed);
    // The OSD's auto-hide stays cancelled while the panel is up.
    expect(cancels, 1);
    expect(starts, 0);
  });

  testWidgets('live TV hides the playback speed row', (tester) async {
    await pumpOsd(tester, live: true);
    await openSettings(tester);
    expect(find.text(t.videoSettings.playbackSpeed), findsNothing);
    expect(focusedRow(), t.videoSettings.zoom);
  });

  testWidgets('Up and Down move between rows', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedRow(), t.videoSettings.zoom);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedRow(), t.videoSettings.sleepTimer);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedRow(), t.videoSettings.zoom);
  });

  testWidgets('selecting a speed applies it, closes the panel and hands focus back to the button', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.select);
    // The speed list: the current one checked and focused.
    expect(find.text('0.5x'), findsOneWidget);
    expect(find.text('2x'), findsOneWidget);
    expect(focusedRow(), 'Normal');
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedRow(), '1.25x');
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 600));

    expect(rates, [1.25]);
    expect(find.byType(KTvSettingsPage), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvOsd.settings');
    expect(starts, 1);
  });

  testWidgets('the speed button opens the speeds, and has the focus again after one is picked', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 600));
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvOsd.speed');
    expect(find.text('1×'), findsOneWidget, reason: 'the button shows the speed');

    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(focusedRow(), 'Normal');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 600));
    expect(rates, [1.25]);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvOsd.speed');
  });

  testWidgets('Back from the speeds opened on their own closes the panel', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 600));
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(KTvSettingsPage), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvOsd.speed');
  });

  testWidgets('Back leaves a sub-page for the list, on the row it came from; Back on the list closes', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text(t.common.reset), findsOneWidget);

    await key(tester, LogicalKeyboardKey.escape);
    expect(find.byType(KTvSettingsPage), findsOneWidget);
    expect(find.text('50%'), findsNothing);
    expect(focusedRow(), t.videoSettings.zoom);

    await key(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(KTvSettingsPage), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvOsd.settings');
    expect(starts, 1);
  });

  testWidgets('Left also goes back, and closes from the list', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('0.5x'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('0.5x'), findsNothing);
    expect(focusedRow(), t.videoSettings.playbackSpeed);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(KTvSettingsPage), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvOsd.settings');
  });

  testWidgets('zoom picks stay in the panel and check the chosen one', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(focusedRow(), '100%');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(zooms, [1.1]);
    expect(find.byType(KTvSettingsPage), findsOneWidget);
    expect(tester.widget<KTvSettingRow>(find.widgetWithText(KTvSettingRow, '110%')).selected, isTrue);
    expect(tester.widget<KTvSettingRow>(find.widgetWithText(KTvSettingRow, '100%')).selected, isFalse);
  });

  testWidgets('a toggle row flips its preference', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    expect(SettingsService.instance.read(SettingsService.audioNormalization), isFalse);
    // Walk down to the loudness toggle.
    for (var i = 0; i < 12 && focusedRow() != t.videoSettings.audioNormalization; i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedRow(), t.videoSettings.audioNormalization);
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 100));
    expect(SettingsService.instance.read(SettingsService.audioNormalization), isTrue);
  });

  testWidgets('the sleep timer page arms a timer and closes', (tester) async {
    await pumpOsd(tester);
    await openSettings(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text(t.videoControls.sleepTimerEndOfVideo), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);
    expect(find.text('1 h 30 min'), findsOneWidget);
    await tester.tap(find.text('30 min'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 5));
    expect(SleepTimerService().isActive, isTrue);
    expect(SleepTimerService().originalDuration, const Duration(minutes: 30));
    expect(find.byType(KTvSettingsPage), findsNothing);
    SleepTimerService().cancelTimer();
  });
}
