import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player/player_intro.dart';

Future<PlayerIntro> _intro(WidgetTester tester) async {
  final images = await tester.runAsync(() async => [await createTestImage(), await createTestImage()]);
  return PlayerIntro(backdrop: images![0], foreground: images[1]);
}

Widget _host(PlayerIntro intro, ValueNotifier<bool> ready, {bool failed = false}) => Directionality(
  textDirection: TextDirection.ltr,
  child: PlayerIntroOverlay(intro: intro, ready: ready, failed: failed),
);

void main() {
  testWidgets('dissolves after the first frame and then releases the stills', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(_host(intro, ready));
    expect(find.byType(RawImage), findsNWidgets(2));

    ready.value = true;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(kPlayerIntroDissolve + const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(intro.isDisposed, isTrue);
  });

  testWidgets('a failed open fades the stills at once so the error shows', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(_host(intro, ready));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(RawImage), findsNWidgets(2));

    await tester.pumpWidget(_host(intro, ready, failed: true));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(intro.isDisposed, isTrue);
  });

  testWidgets('reduced motion: gone as soon as the first frame is up', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(MediaQuery.fromView(view: tester.view, child: _host(intro, ready)));
    ready.value = true;
    await tester.pump();
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('mounted with the first frame already up: no lookup in initState, still dissolves', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(true);
    await tester.pumpWidget(MediaQuery(data: const MediaQueryData(), child: _host(intro, ready)));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(kPlayerIntroDissolve + const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
  });
}
