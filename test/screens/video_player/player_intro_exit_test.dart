import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
