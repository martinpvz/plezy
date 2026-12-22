import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/player/player_glass.dart';
import 'package:plezy/kinora/splash/font_warmup.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/framework_back_sync.dart';

void main() {
  testWidgets('font warm-up lays its paragraphs out without painting, once', (tester) async {
    KFontWarmup.debugReset();
    KFontWarmup.run();
    KFontWarmup.run();
    expect(tester.takeException(), isNull);
  });

  test('TV font warm-up never lists the bundled Go Noto families (16.7 MB), the other looks keep them', () {
    bool usesNoto(TextStyle s) => (s.fontFamilyFallback ?? const []).any((f) => f.startsWith('Go Noto'));
    final tv = KFontWarmup.textStyles(tv: true);
    expect(tv, isNotEmpty);
    expect(tv.any(usesNoto), isFalse);
    expect(tv.every((s) => s.fontFamily == 'Inter'), isTrue);
    final other = KFontWarmup.textStyles(tv: false);
    expect(other.any(usesNoto), isTrue);
    expect(other.length, tv.length * 2);

    // The TV theme itself carries no fallback, so no TV text can reach them.
    debugKinoraPhoneLookOverride = false;
    addTearDown(() => debugKinoraPhoneLookOverride = null);
    expect(monoTheme(MonoPalette.oled).textTheme.bodyMedium?.fontFamilyFallback, isNull);
  });

  testWidgets('TV warm-up lays out without error', (tester) async {
    KFontWarmup.debugReset();
    KFontWarmup.run(tv: true);
    expect(tester.takeException(), isNull);
    KFontWarmup.debugReset();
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
