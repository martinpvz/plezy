import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/player/tv_pause_card.dart';
import 'package:plezy/kinora/tv/player/tv_player_title.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/watch_together_fakes.dart';
import 'tv_old_look_harness.dart' show expectReadable;

void main() {
  late FakeSyncPlayer player;
  late PlayerChromeController chrome;
  late ValueNotifier<bool> frame;
  var canShow = true;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    player = FakeSyncPlayer(
      playing: true,
      duration: const Duration(minutes: 49),
      position: const Duration(minutes: 20),
    );
    // As the player sets it for a D-pad: the controls of a paused film do not leave on their own.
    chrome = PlayerChromeController()..configure(directionalNavigation: true);
    frame = ValueNotifier(true);
    canShow = true;
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    chrome.dispose();
    frame.dispose();
  });

  Future<void> pumpCard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Focus(
            autofocus: true,
            child: KTvPauseCard(
              player: player,
              item: testMediaItem(
                id: 'e5',
                kind: MediaKind.episode,
                title: 'Aguas quietas',
                grandparentTitle: 'Marea Alta',
                parentIndex: 1,
                index: 5,
                summary: 'Noa encuentra el cuaderno.',
              ),
              chrome: chrome,
              canShow: () => canShow,
              hasFirstFrame: frame,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> pause(WidgetTester tester) async {
    await player.pause();
    chrome.show();
    await tester.pump();
  }

  Future<void> wait(WidgetTester tester, [Duration time = const Duration(seconds: 7)]) async {
    await tester.pump(time);
    await tester.pump(const Duration(milliseconds: 600));
  }

  KTvPauseCardState card(WidgetTester tester) => tester.state(find.byType(KTvPauseCard));
  Finder shown() => find.byType(KTvPlayerTitle);

  testWidgets('comes when nobody touches the remote, takes the controls away and says what is playing', (tester) async {
    await pumpCard(tester);
    await wait(tester);
    expect(shown(), findsNothing, reason: 'it is playing');

    await pause(tester);
    await wait(tester, const Duration(seconds: 5));
    expect(shown(), findsNothing);
    await wait(tester, const Duration(seconds: 1));
    expect(shown(), findsOneWidget);
    expect(chrome.controlsVisible, isFalse);
    expect(find.text(t.kinoraPlayer.watching), findsOneWidget);
    expect(find.text('Marea Alta'), findsOneWidget);
    expect(find.text('S1 E5 · Aguas quietas'), findsOneWidget);
    expect(find.text('Noa encuentra el cuaderno.'), findsOneWidget);
    expectReadable(tester);
  });

  testWidgets('comes for a film that was already paused when the controls were built', (tester) async {
    await player.pause();
    await pumpCard(tester);
    chrome.show();
    await wait(tester);
    expect(find.text(t.kinoraPlayer.watching), findsOneWidget);
  });

  testWidgets('a key starts the wait again and takes it away', (tester) async {
    await pumpCard(tester);
    await pause(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await wait(tester, const Duration(seconds: 5));
    expect(shown(), findsNothing);
    await wait(tester, const Duration(seconds: 1));
    expect(shown(), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(shown(), findsNothing);
    // Nothing was touched again: it comes back.
    await wait(tester);
    expect(shown(), findsOneWidget);
  });

  testWidgets('playing takes it away', (tester) async {
    await pumpCard(tester);
    await pause(tester);
    await wait(tester);
    expect(shown(), findsOneWidget);
    await player.play();
    await tester.pump();
    await wait(tester, const Duration(seconds: 20));
    expect(shown(), findsNothing);
  });

  testWidgets('Back leaves the picture clear until the controls are up again', (tester) async {
    await pumpCard(tester);
    await pause(tester);
    await wait(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(card(tester).isShown, isTrue, reason: 'the player closes it: Back must not also leave the film');
    card(tester).dismiss();
    await wait(tester, const Duration(seconds: 30));
    expect(shown(), findsNothing);

    chrome.show();
    await tester.pump();
    await wait(tester);
    expect(shown(), findsOneWidget);
  });

  testWidgets('does not come over a picture cleared by hand', (tester) async {
    await pumpCard(tester);
    await pause(tester);
    chrome.hide();
    await wait(tester, const Duration(seconds: 30));
    expect(shown(), findsNothing);
  });

  testWidgets('waits for a panel, a prompt or a film still opening', (tester) async {
    await pumpCard(tester);
    await pause(tester);
    chrome.setContentStripVisible(true);
    await wait(tester, const Duration(seconds: 13));
    expect(shown(), findsNothing);
    chrome.setContentStripVisible(false);
    canShow = false;
    await wait(tester, const Duration(seconds: 13));
    expect(shown(), findsNothing);
    canShow = true;
    frame.value = false;
    await wait(tester, const Duration(seconds: 13));
    expect(shown(), findsNothing);
    frame.value = true;
    await wait(tester);
    expect(shown(), findsOneWidget);
  });
}
