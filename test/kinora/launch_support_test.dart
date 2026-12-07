import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/player/player_glass.dart';
import 'package:plezy/kinora/splash/font_warmup.dart';
import 'package:plezy/utils/framework_back_sync.dart';

void main() {
  testWidgets('font warm-up lays its paragraphs out without painting, once', (tester) async {
    KFontWarmup.debugReset();
    KFontWarmup.run();
    KFontWarmup.run();
    expect(tester.takeException(), isNull);
  });

  group('player glass', () {
    Widget app() => MaterialApp(
      home: BackdropGroup(
        child: const Center(child: PlayerGlassCircle(size: 44, child: SizedBox())),
      ),
    );

    testWidgets('Android: no backdrop read over the native video surface', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpWidget(app());
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).backdrop, isFalse);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('elsewhere the video is in the scene and the glass blurs it', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.pumpWidget(app());
      expect(find.byType(BackdropFilter), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('Android hears whether Flutter handles back only when the answer changes', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    FrameworkBackSync.invalidate();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final sent = <bool>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') sent.add(call.arguments as bool);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    for (final canPop in [false, false, true, true, true, false, true]) {
      FrameworkBackSync.onNavigationNotification(NavigationNotification(canHandlePop: canPop));
    }
    expect(sent, [false, true, false, true]);

    // Back from the background: the activity may be new, so say it again.
    FrameworkBackSync.invalidate();
    FrameworkBackSync.onNavigationNotification(const NavigationNotification(canHandlePop: true));
    expect(sent.last, isTrue);
    expect(sent.length, 5);
    debugDefaultTargetPlatformOverride = null;
  });
}
