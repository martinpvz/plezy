import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/splash/kinora_launch_reveal.dart';
import 'package:plezy/kinora/splash/kinora_logo.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_perf.dart';
import 'package:plezy/utils/platform_detector.dart';

void main() {
  setUp(KinoraLaunchReveal.debugReset);

  test('the logo path fills its SVG viewBox', () {
    final bounds = KinoraLogoPath.path.getBounds();
    expect(bounds.left, closeTo(KinoraLogoPath.viewBox.left, 3));
    expect(bounds.top, closeTo(KinoraLogoPath.viewBox.top, 3));
    expect(bounds.right, closeTo(KinoraLogoPath.viewBox.right, 3));
    expect(bounds.bottom, closeTo(KinoraLogoPath.viewBox.bottom, 3));
    // The reveal origin sits inside the mark (its middle block).
    final origin = Offset(
      KinoraLogoPath.viewBox.left + KinoraLogoPath.viewBox.width * KinoraLogoPath.revealOrigin.dx,
      KinoraLogoPath.viewBox.top + KinoraLogoPath.viewBox.height * KinoraLogoPath.revealOrigin.dy,
    );
    expect(KinoraLogoPath.path.contains(origin), isTrue);
  });

  test('relative commands match their absolute form', () {
    final abs = parseSvgPathData('M10 10 L20 10 L20 20 Z').getBounds();
    final rel = parseSvgPathData('m10 10 l10 0 v10 z').getBounds();
    expect(rel, abs);
  });

  Widget app() => MaterialApp(
    navigatorObservers: [KinoraLaunchObserver()],
    builder: (context, child) => KinoraLaunchReveal(child: child!),
    home: Builder(
      builder: (context) => TextButton(
        // No transition of its own, as the app's first screen on a phone.
        onPressed: () => Navigator.of(context).push(
          PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => const Text('home'),
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
          ),
        ),
        child: const Text('splash'),
      ),
    ),
  );

  Finder overlay() =>
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_RevealPainter');

  testWidgets('waits for the first real screen, reveals it, then leaves the tree', (tester) async {
    await tester.pumpWidget(app());
    expect(overlay(), findsNothing);

    await tester.tap(find.text('splash'));
    await tester.pump();
    expect(overlay(), findsOneWidget);

    await tester.pumpAndSettle();
    expect(overlay(), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  // The transform the reveal scales the app with.
  Transform appTransform(WidgetTester tester) => tester
      .widgetList<Transform>(
        find.ancestor(of: find.text('splash', skipOffstage: false), matching: find.byType(Transform)),
      )
      .last;

  testWidgets('the cover stays up, still, until the first screen has its content', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    final release = KinoraLaunchReveal.holdForContent();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(overlay(), findsOneWidget);
    expect(appTransform(tester).transform.getMaxScaleOnAxis(), 1, reason: 'the reveal has not started');
    expect(tester.binding.transientCallbackCount, 0, reason: 'no animation runs under the cover');

    release();
    await tester.pumpAndSettle();
    expect(overlay(), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a screen that never reports its content is revealed after the cap', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    KinoraLaunchReveal.holdForContent();
    await tester.pump();
    await tester.pump(KinoraLaunchReveal.contentCap - const Duration(milliseconds: 100));
    expect(appTransform(tester).transform.getMaxScaleOnAxis(), 1);
    await tester.pumpAndSettle();
    expect(overlay(), findsNothing);
  });

  testWidgets('late frames under the cover put the reveal off', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 8));
    // Every frame is late: the screen underneath is still busy.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.binding.transientCallbackCount, 0, reason: 'frame $i');
    }
    // Frames on time again: the reveal starts.
    for (var i = 0; i < KinoraLaunchReveal.quietFrames + 1; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pumpAndSettle();
    expect(overlay(), findsNothing);
  });

  testWidgets('the app settles as a bitmap: live text is never under a changing scale', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 8));
    while (tester.binding.transientCallbackCount == 0) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(appTransform(tester).filterQuality, isNull);
    var scaled = 0;
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      if (overlay().evaluate().isEmpty) break;
      final transform = appTransform(tester);
      final scale = transform.transform.getMaxScaleOnAxis();
      if (scale != 1) {
        scaled++;
        expect(transform.filterQuality, FilterQuality.low, reason: 'scale $scale');
      } else {
        expect(transform.filterQuality, isNull, reason: 'no layer at rest');
      }
    }
    expect(scaled, greaterThan(20));
    await tester.pumpAndSettle();
    expect(appTransform(tester).filterQuality, isNull);
    expect(appTransform(tester).transform.getMaxScaleOnAxis(), 1);
  });

  testWidgets('plays only once per process', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    await tester.pump();
    expect(overlay(), findsNothing);
  });

  group('on a TV', () {
    setUp(() {
      debugKinoraTvLookOverride = true;
      TvDetectionService.debugSetAppleTVOverride(true);
    });
    tearDown(() {
      debugKinoraTvLookOverride = null;
      KTvPerf.debugTightOverride = null;
      TvDetectionService.debugReset();
    });

    /// Plays the reveal and returns (frames with an ImageFilterLayer, frames with the mark over the app).
    Future<(int, int)> play(WidgetTester tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.text('splash'));
      await tester.pump();
      var filtered = 0;
      var covered = 0;
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (overlay().evaluate().isEmpty) break;
        covered++;
        final root = tester.binding.renderViews.first.debugLayer!;
        var found = false;
        void walk(Layer l) {
          if (l is ImageFilterLayer) found = true;
          if (l is ContainerLayer) {
            Layer? c = l.firstChild;
            while (c != null) {
              walk(c);
              c = c.nextSibling;
            }
          }
        }

        walk(root);
        if (found) filtered++;
      }
      return (filtered, covered);
    }

    testWidgets('reduced tier: the app is never scaled, so no offscreen filter layer', (tester) async {
      KTvPerf.debugTightOverride = true;
      final (filtered, covered) = await play(tester);
      expect(covered, greaterThan(20), reason: 'the mark still opens');
      expect(filtered, 0);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('full tier: the app still settles from 1.1 through a filter layer', (tester) async {
      KTvPerf.debugTightOverride = false;
      final (filtered, _) = await play(tester);
      expect(filtered, greaterThan(20));
    });
  });
}
