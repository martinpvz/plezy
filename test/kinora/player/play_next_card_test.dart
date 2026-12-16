import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/player/play_next_card.dart';
import 'package:plezy/kinora/pressable.dart';
import 'package:plezy/kinora/tv/player/tv_play_next.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/screens/video_player/widgets/player_prompt_overlays.dart';
import 'package:plezy/services/pip_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

Finder _fill() => find.byWidgetPredicate((w) => w is ColoredBox && w.color == kPromptCountdownFill);

void main() {
  late ValueNotifier<int> countdown;
  late PlayerChromeController chrome;
  late FocusNode cancel;
  late FocusNode confirm;
  var played = 0;
  var cancelled = 0;

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    PipService().isPipActive.value = false;
    countdown = ValueNotifier<int>(5);
    chrome = PlayerChromeController();
    cancel = FocusNode();
    confirm = FocusNode();
    played = 0;
    cancelled = 0;
    debugKinoraPhoneLayoutOverride = true;
    debugKinoraDesktopOverride = false;
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraDesktopOverride = null;
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    countdown.dispose();
    chrome.dispose();
    cancel.dispose();
    confirm.dispose();
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(915, 412));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PlaybackStateProvider(),
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                VideoPlayerPlayNextOverlay(
                  visible: true,
                  nextEpisode: testMediaItem(
                    id: 'e2',
                    backend: MediaBackend.plex,
                    kind: MediaKind.episode,
                    title: 'The Next One',
                  ),
                  autoPlayCountdown: countdown,
                  cancelFocusNode: cancel,
                  confirmFocusNode: confirm,
                  chromeController: chrome,
                  onCancel: () => cancelled++,
                  onPlayNext: () => played++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('the Kinora gate shows the glass card, not the Plezy shell', (tester) async {
    await pump(tester);
    expect(find.byType(KPlayNextCard), findsOneWidget);
    expect(find.byType(GlassSurface), findsWidgets);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('The Next One'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('the fill follows the countdown and the label shows no number', (tester) async {
    await pump(tester);
    expect(find.text('5'), findsNothing);
    final pill = find.ancestor(of: _fill(), matching: find.byType(GlassSurface)).first;
    final width = tester.getSize(pill).width;
    // 0.4 s into the 5 s countdown (the pump's settle time), then 0.9 s.
    expect(tester.getSize(_fill()).width, closeTo(width * 0.08, 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getSize(_fill()).width, closeTo(width * 0.18, 2));
    // The tick to 3 puts the fill at 2/5, then it keeps growing.
    countdown.value = 3;
    await tester.pump();
    expect(tester.getSize(_fill()).width, closeTo(width * 0.4, 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getSize(_fill()).width, closeTo(width * 0.5, 2));
    expect(find.text('3'), findsNothing);
  });

  testWidgets('no fill when auto-play is off or interrupted', (tester) async {
    await pump(tester);
    expect(_fill(), findsOneWidget);
    countdown.value = -1;
    await tester.pump();
    expect(_fill(), findsNothing);
    expect(find.text('Next Episode'), findsWidgets);
  });

  testWidgets('semantics carry the seconds left', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(find.bySemanticsLabel('Next Episode (5)'), findsOneWidget);
    countdown.value = 2;
    await tester.pump();
    expect(find.bySemanticsLabel('Next Episode (2)'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('cancel fires its callback', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Cancel'));
    expect(cancelled, 1);
    expect(played, 0);
  });

  testWidgets('tapping the primary pill plays next', (tester) async {
    await pump(tester);
    final pills = find.byType(Pressable);
    await tester.tap(pills.first);
    expect(played, 1);
  });

  testWidgets('reduced motion jumps the fill per second', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pump(tester);
    final pill = find.ancestor(of: _fill(), matching: find.byType(GlassSurface)).first;
    final width = tester.getSize(pill).width;
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getSize(_fill()).width, closeTo(0, 1));
    countdown.value = 4;
    await tester.pump();
    expect(tester.getSize(_fill()).width, closeTo(width * 0.2, 2));
  });

  testWidgets('the TV path keeps its own card', (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    await pump(tester);
    expect(find.byType(KTvPlayNextCard), findsOneWidget);
    expect(find.byType(KPlayNextCard), findsNothing);
  });

  testWidgets("Plezy's layout keeps the Plezy card", (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    await pump(tester);
    expect(find.byType(KPlayNextCard), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('still watching on the Kinora gate: glass card, fill, no number', (tester) async {
    final still = ValueNotifier<int>(30);
    addTearDown(still.dispose);
    final pause = FocusNode();
    final cont = FocusNode();
    addTearDown(pause.dispose);
    addTearDown(cont.dispose);
    var continued = 0;
    await tester.binding.setSurfaceSize(const Size(915, 412));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              VideoPlayerStillWatchingOverlay(
                visible: true,
                countdown: still,
                pauseFocusNode: pause,
                continueFocusNode: cont,
                chromeController: chrome,
                onPause: () {},
                onContinue: () => continued++,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(KStillWatchingCard), findsOneWidget);
    expect(find.text('30'), findsNothing);
    still.value = 15;
    await tester.pump();
    final pill = find.ancestor(of: _fill(), matching: find.byType(GlassSurface)).first;
    expect(tester.getSize(_fill()).width, closeTo(tester.getSize(pill).width * 0.5, 2));
    await tester.tap(find.text('Continue'));
    expect(continued, 1);
  });
}
