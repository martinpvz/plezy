import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/hero_source.dart';

// Frame-by-frame checks of the card -> detail flight: what the user would
// see as a jerk (geometry that jumps) or feel as lag (work or state that
// outlives the motion).

class _DecodedImage extends ImageProvider<_DecodedImage> {
  _DecodedImage(this.image);
  final ui.Image image;

  @override
  Future<_DecodedImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_DecodedImage>(this);

  @override
  ImageStreamCompleter loadImage(_DecodedImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone())));
}

const _screen = Size(400, 800);
const _cardTop = 300.0;
const _cardRect = Rect.fromLTWH(40, _cardTop, 100, 150);
const _frame120 = Duration(microseconds: 8333);

/// Counts how often the page below is really painted (as opposed to drawn
/// from its texture, or not at all while covered).
class _PaintCounter extends CustomPainter {
  _PaintCounter(this.onPaint);
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_PaintCounter oldDelegate) => false;
}

class _Harness {
  KDetailRoute<bool>? route;
  Future<bool?>? result;
  int homePaints = 0;
  final ScrollController scroll = ScrollController();
}

/// Home: a scrolling page with one card; the detail page is the media detail
/// page's kind of route (its own artwork from the first frame).
Future<_Harness> _pumpHome(WidgetTester tester, {GlobalKey<NavigatorState>? navigatorKey}) async {
  final pixel = _DecodedImage((await tester.runAsync(() => createTestImage(width: 2, height: 3)))!);
  addTearDown(() {
    imageCache.clear();
    imageCache.clearLiveImages();
  });
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = _Harness();
  addTearDown(h.scroll.dispose);
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigatorKey,
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: CustomPaint(
            painter: _PaintCounter(() => h.homePaints++),
            child: SingleChildScrollView(
              controller: h.scroll,
              child: SizedBox(
                height: 3000,
                child: Stack(
                  children: [
                    Positioned.fromRect(
                      rect: _cardRect,
                      child: KHeroSource(
                        id: 'item-1',
                        image: pixel,
                        child: GestureDetector(
                          onTap: () {
                            final route = KDetailRoute<bool>.fromPendingCard(
                              artworkOnOpen: false,
                              bitmapScaleOnOpen: false,
                              builder: (context) =>
                                  const Scaffold(key: ValueKey('detail'), backgroundColor: Colors.blueGrey),
                            );
                            h.route = route;
                            h.result = Navigator.of(context).push(route);
                          },
                          child: const ColoredBox(key: ValueKey('card'), color: Colors.red),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return h;
}

/// The flying frame on screen: the page's clip, in global coordinates.
Rect _frame(WidgetTester tester) {
  final clip = tester.renderObject<RenderClipRRect>(
    find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(ClipRRect)).first,
  );
  final rrect = clip.clipper!.getClip(clip.size);
  return MatrixUtils.transformRect(clip.getTransformTo(null), rrect.outerRect);
}

Rect _cardNow(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(find.byKey(const ValueKey('card'), skipOffstage: false));
  return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
}

bool _cardHidden(WidgetTester tester) => tester
    .widget<KPaintHidden>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('card'), skipOffstage: false),
            matching: find.byType(KPaintHidden, skipOffstage: false),
          )
          .first,
    )
    .hidden;

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('card')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opening: a slow first frame does not eat the start of the flight', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    // The frame that builds the page. On a device it is the longest one of
    // the whole transition (the page is built, the page below is captured):
    // here it "takes" 50 ms, six frames of a 120 Hz panel.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final first = _frame(tester);
    // The spring's value 50 ms in is 0.17: the frame would already be 50 px
    // wider than the card, without the user having seen it leave the card.
    // One frame of the (60 Hz) test display is 8 px.
    expect(
      first.width - _cardRect.width,
      lessThan(10),
      reason: 'the first frame after the page is built still starts at the card',
    );
    // ...and from there every step is a normal one.
    var prev = first;
    var steps = 0;
    while (!h.route!.animation!.isCompleted && steps < 200) {
      await tester.pump(_frame120);
      final now = _frame(tester);
      // The spring at its fastest covers some 30 px in a 120 Hz frame.
      expect(now.height - prev.height, lessThan(45), reason: 'no jump at step $steps');
      expect(now.height, greaterThanOrEqualTo(prev.height - 0.01));
      prev = now;
      steps++;
    }
    expect(prev, Offset.zero & _screen);
  });

  testWidgets('opening: the frame is full size and still from the landing mark on', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    final c = h.route!.animation!;
    var landedFrames = 0;
    for (var i = 0; i < 200 && !c.isCompleted; i++) {
      await tester.pump(_frame120);
      if (c.value < KDetailRoute.landedAt) continue;
      landedFrames++;
      expect(_frame(tester), Offset.zero & _screen, reason: 'route value ${c.value}');
      final clip = tester.widget<ClipRRect>(
        find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(ClipRRect)).first,
      );
      expect(clip.clipBehavior, Clip.none, reason: 'no clip over the page once it has landed');
      final transform = tester.widget<Transform>(
        find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(Transform)).first,
      );
      expect(transform.transform, Matrix4.identity(), reason: 'what is built from here on is not scaled');
    }
    // The spring's tail (what the page uses to stage its content) is there.
    expect(landedFrames, greaterThan(10));
  });

  testWidgets('leaving: the page below is live again as soon as the page has arrived in its card', (tester) async {
    final h = await _pumpHome(tester);
    await _open(tester);
    Finder snapshot() => find.ancestor(
      of: find.byKey(const ValueKey('card'), skipOffstage: false),
      matching: find.byType(SnapshotWidget, skipOffstage: false),
    );
    bool under() => tester.widget<SnapshotWidget>(snapshot()).controller.allowSnapshotting;

    h.route!.navigator!.pop();
    await tester.pump();
    final c = h.route!.animation!;
    var sawFlight = false;
    var arrivedFrames = 0;
    for (var i = 0; i < 200 && find.byKey(const ValueKey('detail')).evaluate().isNotEmpty; i++) {
      await tester.pump(_frame120);
      if (find.byKey(const ValueKey('detail')).evaluate().isEmpty) break;
      if (c.value > 0.02) {
        sawFlight = true;
        expect(under(), isTrue, reason: 'in flight the page below is scaled: a texture');
      } else if (c.value <= 0) {
        arrivedFrames++;
        // The spring rings for another third of a second around the card,
        // by about a pixel. The page below is at its real size by now: no
        // reason to keep showing its half-resolution picture.
        expect(under(), isFalse, reason: 'arrived (route value ${c.value}): the page below is the real one');
        expect(_cardHidden(tester), isTrue, reason: 'the artwork still stands in for the card');
      }
    }
    expect(sawFlight, isTrue);
    expect(arrivedFrames, greaterThan(10), reason: 'the landing still rings out when nobody touches the screen');
  });

  testWidgets('leaving: a finger on the page below once the page has arrived ends the exit at once', (tester) async {
    final h = await _pumpHome(tester);
    await _open(tester);
    h.route!.navigator!.pop();
    await tester.pump();
    final c = h.route!.animation!;
    for (var i = 0; i < 200 && c.value > 0; i++) {
      await tester.pump(_frame120);
    }
    expect(find.byKey(const ValueKey('detail')), findsOneWidget, reason: 'the landing is still ringing');

    // The user sees the card back in its row and flicks the page.
    final gesture = await tester.startGesture(const Offset(300, 600));
    await tester.pump(_frame120);
    expect(find.byKey(const ValueKey('detail')), findsNothing, reason: 'the route is gone with the touch');
    expect(_cardHidden(tester), isFalse);
    expect(find.byType(SnapshotWidget, skipOffstage: false), findsNothing);

    // The flick scrolls a page that is entirely live: the card moves with it
    // and nothing is left behind where it was.
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(_frame120);
    }
    expect(h.scroll.offset, greaterThan(150));
    expect(_cardNow(tester).top, closeTo(_cardTop - h.scroll.offset, 0.5));
    expect(find.byType(RawImage), findsNothing, reason: 'no flying artwork left on screen');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(KHeroRegistry.debugHiddenIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving: a page below that is being touched gets the card back the moment the page arrives', (
    tester,
  ) async {
    final h = await _pumpHome(tester);
    await _open(tester);
    h.route!.navigator!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Mid-flight: a finger lands on the page below and stays.
    final gesture = await tester.startGesture(const Offset(300, 600));
    final c = h.route!.animation!;
    var frames = 0;
    while (find.byKey(const ValueKey('detail')).evaluate().isNotEmpty && frames < 200) {
      await tester.pump(_frame120);
      frames++;
    }
    expect(c.value, 0, reason: 'ended on the card, without the ring-out');
    // 100 ms + what was left of the approach: well short of the ring-out.
    expect(frames, lessThan(40));
    expect(_cardHidden(tester), isFalse);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving after another page was on top: the page below is not captured in the exit\'s first frame', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    final h = await _pumpHome(tester, navigatorKey: nav);
    await _open(tester);

    // The player (or any page) opens over the detail page and closes again.
    unawaited(
      nav.currentState!.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => const ColoredBox(color: Colors.green))),
    );
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(h.route!.isCurrent, isTrue);

    final before = h.homePaints;
    h.route!.navigator!.pop();
    await tester.pump();
    await tester.pump(_frame120);
    expect(
      h.homePaints,
      before,
      reason:
          'the exit starts from a texture that already exists: capturing the page below here '
          'puts a full-screen offscreen render in the same frame as this page\'s own capture',
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
