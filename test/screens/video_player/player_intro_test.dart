import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player/player_intro.dart';

Future<PlayerIntro> _intro(WidgetTester tester) async {
  final images = await tester.runAsync(() async => [await createTestImage(), await createTestImage()]);
  return PlayerIntro(backdrop: images![0], foreground: images[1]);
}

Widget _host(
  PlayerIntro intro,
  ValueNotifier<bool> ready, {
  bool failed = false,
  Listenable? skip,
  VoidCallback? onDissolved,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: PlayerIntroOverlay(intro: intro, ready: ready, failed: failed, skip: skip, onDissolved: onDissolved),
);

/// The opacity the [index]-th still (0 backdrop, 1 foreground) is painted at;
/// null once it is no longer in the tree.
double? _opacity(WidgetTester tester, int index) {
  final fades = find.byType(FadeTransition);
  if (fades.evaluate().length <= index) return null;
  return tester.widget<FadeTransition>(fades.at(index)).opacity.value;
}

void main() {
  testWidgets('dissolves after the first frame and then releases the stills', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    var dissolved = 0;
    await tester.pumpWidget(_host(intro, ready, onDissolved: () => dissolved++));
    expect(find.byType(RawImage), findsNWidgets(2));

    ready.value = true;
    await tester.pump();
    await tester.pump(kPlayerIntroDissolve + const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(intro.isDisposed, isTrue);
    expect(dissolved, 1);
  });

  testWidgets('holds the page untouched until the first frame', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(_host(intro, ready));
    await tester.pump(const Duration(seconds: 3));
    expect(_opacity(tester, 0), 1);
    expect(_opacity(tester, 1), 1);
  });

  testWidgets('backdrop first (gone by ~1.5 s), foreground slow (still there at 3 s, gone by ~5 s)', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(_host(intro, ready));
    ready.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_opacity(tester, 0)!, lessThan(1));
    expect(_opacity(tester, 1), 1, reason: 'the foreground has not started yet');

    // ~0.7 s: the film is clearly playing behind the page.
    await tester.pump(const Duration(milliseconds: 400));
    expect(_opacity(tester, 0)!, lessThan(0.6));
    expect(_opacity(tester, 1)!, greaterThan(0.9));

    // ~1.5 s: backdrop gone, foreground barely started.
    await tester.pump(const Duration(milliseconds: 800));
    expect(_opacity(tester, 0), 0);
    expect(_opacity(tester, 1)!, greaterThan(0.8));

    // ~3 s: the foreground is partly visible.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(_opacity(tester, 1)!, allOf(greaterThan(0.15), lessThan(0.85)));

    // ~5 s: only the film.
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('a failed open fades the stills at once so the error shows', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(_host(intro, ready));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(RawImage), findsNWidgets(2));

    await tester.pumpWidget(_host(intro, ready, failed: true));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(intro.isDisposed, isTrue);
  });

  testWidgets('OK / play-pause (skip) brings the film up quickly, mid-dissolve too', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    final skip = ValueNotifier(0);
    await tester.pumpWidget(_host(intro, ready, skip: skip));
    ready.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(RawImage), findsNWidgets(2));

    skip.value++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('reduced motion: keeps full 5 s staggered opacity dissolve without scale/slide drift', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final intro = await _intro(tester);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(MediaQuery.fromView(view: tester.view, child: _host(intro, ready)));
    ready.value = true;
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(SlideTransition), findsNothing);
    expect(find.byType(ScaleTransition), findsNothing);
    expect(_opacity(tester, 0)!, lessThan(0.6), reason: 'backdrop dissolves first');
    expect(_opacity(tester, 1), 1, reason: 'controls wait a full second before fading');

    await tester.pump(const Duration(milliseconds: 2300)); // ~3.0 s
    expect(_opacity(tester, 0), 0);
    expect(_opacity(tester, 1)!, allOf(greaterThan(0.15), lessThan(0.85)), reason: 'controls still visibly dissolving');

    await tester.pump(const Duration(milliseconds: 2100)); // ~5.1 s
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(intro.isDisposed, isTrue);
  });

  testWidgets('mounted with the first frame already up: no lookup in initState, still dissolves', (tester) async {
    final intro = await _intro(tester);
    final ready = ValueNotifier(true);
    await tester.pumpWidget(MediaQuery(data: const MediaQueryData(), child: _host(intro, ready)));
    expect(tester.takeException(), isNull);
    await tester.pump();
    await tester.pump(kPlayerIntroDissolve + const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
  });
}
