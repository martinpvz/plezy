import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/dpad_navigator.dart';
import 'package:plezy/focus/key_event_utils.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/screens/video_player/player_intro.dart';
import 'package:plezy/screens/video_player_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/mock_player_channels.dart';
import '../../test_helpers/prefs.dart';

/// The page's stills are over the film: Back or a D-pad press closes the
/// player and hands the viewer back to the page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

  Future<PlayerIntro> openWithIntro(WidgetTester tester) async {
    final images = await tester.runAsync(() async => [await createTestImage(), await createTestImage()]);
    final intro = PlayerIntro(backdrop: images![0], foreground: images[1]);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PlaybackStateProvider(),
        child: MaterialApp(
          navigatorObservers: [BackKeySuppressorObserver()],
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    PageRouteBuilder<bool>(
                      pageBuilder: (_, _, _) => VideoPlayerScreen(
                        metadata: testMediaItem(title: 'Intro video'),
                        isOffline: true,
                        intro: intro,
                      ),
                    ),
                  ),
                  child: const Text('page'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('page'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(VideoPlayerScreen), findsOneWidget);
    expect(find.byType(PlayerIntroOverlay), findsOneWidget);
    return intro;
  }

  for (final key in [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.escape]) {
    testWidgets('${key.keyLabel}: closes the player during the intro and marks it left early', (tester) async {
      await withMockPlayerChannels(
        methodChannelName: 'com.plezy/mpv_player',
        eventChannelName: 'com.plezy/mpv_player/events',
        testBody: () async {
          final intro = await openWithIntro(tester);
          await tester.sendKeyEvent(key);
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          await tester.pump(const Duration(seconds: 2));
          expect(intro.leftEarly, isTrue);
          expect(find.byType(VideoPlayerScreen), findsNothing);
          expect(find.text('page'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    });
  }

  /// Home → title page → player with the page's stills, on an Android TV (Back
  /// acts when the key is released, unlike an Apple TV).
  Future<PlayerIntro> openFromTitlePage(WidgetTester tester, {required List<String> homeBacks}) async {
    TvDetectionService.debugSetAppleTVOverride(null);
    HardwareKeyboard.instance.addHandler(BackKeyPressTracker.handleKeyEvent);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(BackKeyPressTracker.handleKeyEvent));
    final images = await tester.runAsync(() async => [await createTestImage(), await createTestImage()]);
    final intro = PlayerIntro(backdrop: images![0], foreground: images[1]);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PlaybackStateProvider(),
        child: MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [BackKeySuppressorObserver()],
          home: Focus(
            autofocus: true,
            onKeyEvent: (_, event) => handleBackKeyAction(event, () => homeBacks.add('home')),
            child: const Scaffold(body: Text('home')),
          ),
        ),
      ),
    );
    Route<void> bare(Widget child) => PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => child,
    );
    unawaited(
      navigator.currentState!.push(
        bare(
          Builder(
            builder: (context) => Focus(
              autofocus: true,
              onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
              child: const Scaffold(body: Text('title page')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    intro.onLeavePage = () => navigator.currentState!.pop();
    unawaited(
      navigator.currentState!.push(
        PageRouteBuilder<bool>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => VideoPlayerScreen(
            metadata: testMediaItem(title: 'Intro video'),
            isOffline: true,
            intro: intro,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(PlayerIntroOverlay), findsOneWidget);
    return intro;
  }

  testWidgets('Back before the film shows leaves the player and its page, at once', (tester) async {
    await withMockPlayerChannels(
      methodChannelName: 'com.plezy/mpv_player',
      eventChannelName: 'com.plezy/mpv_player/events',
      testBody: () async {
        final homeBacks = <String>[];
        await openFromTitlePage(tester, homeBacks: homeBacks);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(VideoPlayerScreen), findsNothing, reason: 'no waiting for the cleanup');
        await tester.pump(const Duration(milliseconds: 90));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(find.text('title page'), findsNothing);
        expect(find.text('home'), findsOneWidget);
        // One press, one Back: the release does not also leave the Home.
        expect(homeBacks, isEmpty);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        expect(homeBacks, hasLength(1), reason: 'the next press works');
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  testWidgets('a D-pad press before the film shows goes back to the page, at once', (tester) async {
    await withMockPlayerChannels(
      methodChannelName: 'com.plezy/mpv_player',
      eventChannelName: 'com.plezy/mpv_player/events',
      testBody: () async {
        final intro = await openFromTitlePage(tester, homeBacks: []);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(VideoPlayerScreen), findsNothing);
        expect(find.text('title page'), findsOneWidget);
        expect(intro.leftEarly, isTrue);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  testWidgets('OK during the intro does not close the player', (tester) async {
    await withMockPlayerChannels(
      methodChannelName: 'com.plezy/mpv_player',
      eventChannelName: 'com.plezy/mpv_player/events',
      testBody: () async {
        final intro = await openWithIntro(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump(const Duration(seconds: 2));
        expect(intro.leftEarly, isFalse);
        expect(find.byType(VideoPlayerScreen), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
