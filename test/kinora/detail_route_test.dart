import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_hero_image.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/page_transitions.dart';
import 'package:plezy/kinora/hero_source.dart';

/// Card artwork that is already decoded, like a card's image on a real
/// device (widget tests cannot decode a PNG without `runAsync`).
class _DecodedImage extends ImageProvider<_DecodedImage> {
  _DecodedImage(this.image);
  final ui.Image image;

  @override
  Future<_DecodedImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_DecodedImage>(this);

  @override
  ImageStreamCompleter loadImage(_DecodedImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone())));
}

late _DecodedImage _pixel;

/// Card artwork that is decoded only when the test says so (an image the
/// cache dropped, or one the card was still loading when it was touched).
class _LateImage extends ImageProvider<_LateImage> {
  final Completer<ImageInfo> decoded = Completer<ImageInfo>();

  @override
  Future<_LateImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_LateImage>(this);

  @override
  ImageStreamCompleter loadImage(_LateImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(decoded.future);
}

bool _hidden(WidgetTester tester, Key card) => tester
    .widget<KPaintHidden>(
      find
          .ancestor(of: find.byKey(card, skipOffstage: false), matching: find.byType(KPaintHidden, skipOffstage: false))
          .first,
    )
    .hidden;

const _cardRect = Rect.fromLTWH(40, 300, 100, 150);
const _screen = Size(400, 800);

class _Harness {
  Future<bool?>? result;
  KDetailRoute<bool>? route;
}

Future<_Harness> _pumpHome(
  WidgetTester tester, {
  Widget Function(BuildContext)? page,
  bool artworkOnOpen = true,
  ThemeData? theme,
}) async {
  _pixel = _DecodedImage((await tester.runAsync(() => createTestImage(width: 2, height: 3)))!);
  addTearDown(() {
    imageCache.clear();
    imageCache.clearLiveImages();
  });
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = _Harness();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fromRect(
                rect: _cardRect,
                child: KHeroSource(
                  id: 'item-1',
                  image: _pixel,
                  child: GestureDetector(
                    onTap: () {
                      final route = KDetailRoute<bool>.fromPendingCard(
                        builder: page ?? (context) => const _DetailPage(),
                        artworkOnOpen: artworkOnOpen,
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
  );
  return h;
}

class _DetailPage extends StatelessWidget {
  const _DetailPage({this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('detail'),
      backgroundColor: Colors.blueGrey,
      body: Column(
        children: [
          const SizedBox(height: 60),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('pop true')),
          ?child,
        ],
      ),
    );
  }
}

Rect _pageRect(WidgetTester tester) => tester.getRect(find.byKey(const ValueKey('detail')));

double _cardOpacity(WidgetTester tester) {
  final hidden = tester.widget<KPaintHidden>(
    find
        .ancestor(
          of: find.byKey(const ValueKey('card'), skipOffstage: false),
          matching: find.byType(KPaintHidden, skipOffstage: false),
        )
        .first,
  );
  return hidden.hidden ? 0 : 1;
}

/// A slow, deliberate drag: [steps] moves of [step], one frame apart.
Future<void> _slowDrag(WidgetTester tester, Offset start, Offset step, {int steps = 12}) async {
  final gesture = await tester.startGesture(start);
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(step);
    await tester.pump(const Duration(milliseconds: 50));
  }
  // Hold still so the release carries no fling velocity.
  await tester.pump(const Duration(milliseconds: 200));
  await gesture.up();
}

void main() {
  testWidgets('opens out of the touched card and settles full screen', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();

    expect(h.route!.hero, isNotNull, reason: 'the touched KHeroSource is the pending snapshot');
    expect(h.route!.hero!.rect, _cardRect);

    await tester.pump(const Duration(milliseconds: 60));
    // Mid-flight: the frame is between the card and the screen, the card's
    // artwork flies in it and the source card is hidden.
    final mid = _pageRect(tester);
    expect(mid.width, greaterThan(_cardRect.width));
    expect(mid.width, lessThan(_screen.width));
    expect(find.byType(RawImage), findsOneWidget);
    expect(_cardOpacity(tester), 0);

    await tester.pumpAndSettle();
    expect(_pageRect(tester), Offset.zero & _screen);
    expect(find.byType(RawImage), findsNothing, reason: 'artwork is gone once the page is fully in');
    expect(_cardOpacity(tester), 1, reason: 'card shows again once covered');
  });

  testWidgets('without a pending card the page slides in from the trailing edge', (tester) async {
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const SizedBox()));
    KHeroRegistry.takePending(); // nothing stale from other tests
    final route = KDetailRoute<bool>.fromPendingCard(builder: (_) => const _DetailPage());
    unawaited(nav.currentState!.push(route));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(route.hero, isNull);
    final mid = _pageRect(tester);
    expect(mid.left, greaterThan(0));
    expect(mid.width, _screen.width, reason: 'slides, does not scale');
    await tester.pumpAndSettle();
    expect(_pageRect(tester), Offset.zero & _screen);
  });

  testWidgets('dragging right past the threshold shrinks back into the card and pops with the result', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();
    h.route!.dismissResult = true;

    final gesture = await tester.startGesture(const Offset(200, 400));
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(20, 2));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Following the finger: moved right and scaled down, card hidden.
    final dragged = _pageRect(tester);
    expect(dragged.left, greaterThan(40));
    expect(dragged.width, lessThan(_screen.width));
    expect(_cardOpacity(tester), 0);
    await gesture.up();

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('detail')), findsOneWidget, reason: 'still flying back');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('detail')), findsNothing);
    expect(await h.result, isTrue);
    expect(_cardOpacity(tester), 1);
  });

  testWidgets('the frame lands on the card rect while it flies back', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    unawaited(h.route!.navigator!.maybePop());
    await tester.pump();
    // Sample the flight: the clip frame converges on the card.
    Rect? last;
    for (var i = 0; i < 40 && find.byKey(const ValueKey('detail')).evaluate().isNotEmpty; i++) {
      final clip = tester.renderObject<RenderClipRRect>(
        find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(ClipRRect)).first,
      );
      final rrect = clip.clipper!.getClip(clip.size);
      last = MatrixUtils.transformRect(clip.getTransformTo(null), rrect.outerRect);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(last, isNotNull);
    expect(last!.center.dx, closeTo(_cardRect.center.dx, 6));
    expect(last.center.dy, closeTo(_cardRect.center.dy, 6));
    await tester.pumpAndSettle();
    expect(await h.result, isNull);
  });

  testWidgets('a short drag springs back to full screen', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    await _slowDrag(tester, const Offset(200, 400), const Offset(4, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_pageRect(tester), isNot(Offset.zero & _screen), reason: 'springs, does not snap');
    await tester.pumpAndSettle();

    expect(_pageRect(tester), Offset.zero & _screen);
    expect(h.route!.isCurrent, isTrue);
    expect(h.route!.isActive, isTrue);
  });

  testWidgets('pulling down at the top dismisses, pushing up does not', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    await _slowDrag(tester, const Offset(200, 400), const Offset(0, -15));
    await tester.pumpAndSettle();
    expect(h.route!.isCurrent, isTrue);

    await _slowDrag(tester, const Offset(200, 300), const Offset(0, 15));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail')), findsNothing);
  });

  testWidgets('horizontal rows inside the page keep scrolling; the edge still swipes back', (tester) async {
    final rowController = ScrollController(initialScrollOffset: 300);
    addTearDown(rowController.dispose);
    final h = await _pumpHome(
      tester,
      page: (_) => _DetailPage(
        child: SizedBox(
          height: 160,
          child: ListView.builder(
            key: const ValueKey('row'),
            controller: rowController,
            scrollDirection: Axis.horizontal,
            itemCount: 30,
            itemBuilder: (_, i) => const SizedBox(width: 120, child: Card()),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    final rowCenter = tester.getCenter(find.byKey(const ValueKey('row')));
    await _slowDrag(tester, rowCenter, const Offset(15, 0));
    await tester.pumpAndSettle();
    expect(h.route!.isCurrent, isTrue, reason: 'the row took the drag');
    expect(rowController.offset, lessThan(300));

    await _slowDrag(tester, Offset(4, rowCenter.dy), const Offset(15, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail')), findsNothing, reason: 'edge swipe beats the row');
  });

  testWidgets('Navigator.pop(result) runs the exit and returns the result', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('pop true'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_pageRect(tester).width, lessThan(_screen.width), reason: 'shrinking toward the card');
    expect(_cardOpacity(tester), 0);
    await tester.pumpAndSettle();
    expect(await h.result, isTrue);
    expect(_cardOpacity(tester), 1);
  });

  testWidgets('reduced motion fades instead of flying', (tester) async {
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: _screen, disableAnimations: true),
        child: MaterialApp(navigatorKey: nav, home: const SizedBox()),
      ),
    );
    final route = KDetailRoute<bool>(
      builder: (_) => const _DetailPage(),
      hero: const KHeroSnapshot(id: 'x', rect: _cardRect, borderRadius: BorderRadius.zero),
    );
    unawaited(nav.currentState!.push(route));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_pageRect(tester), Offset.zero & _screen, reason: 'no geometry, only opacity');
    await tester.pumpAndSettle();
  });

  /// The flying frame's clip, in screen coordinates.
  RRect flyingClip(WidgetTester tester) {
    final clip = tester.renderObject<RenderClipRRect>(
      find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(ClipRRect)).first,
    );
    final rrect = clip.clipper!.getClip(clip.size);
    final toScreen = clip.getTransformTo(null);
    final scale = toScreen.storage[0];
    return RRect.fromRectAndRadius(
      MatrixUtils.transformRect(toScreen, rrect.outerRect),
      Radius.circular(rrect.tlRadiusX * scale),
    );
  }

  testWidgets('leaving: the frame is rounded all the way and lands on the card with its radius', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();
    final cardRadius = h.route!.hero!.borderRadius.topLeft.x;
    expect(cardRadius, 10);

    await tester.tap(find.text('pop true'));
    await tester.pump();
    var frames = 0;
    RRect? last;
    while (true) {
      await tester.pump(const Duration(milliseconds: 8));
      if (find.byKey(const ValueKey('detail')).evaluate().isEmpty) break;
      frames++;
      expect(frames, lessThan(400));
      expect(_cardOpacity(tester), 0, reason: 'frame $frames: the real card stays hidden under the flying copy');
      final clip = flyingClip(tester);
      last = clip;
      if (frames < 4) continue; // the corners take the first few frames to round
      expect(
        clip.tlRadiusX,
        greaterThanOrEqualTo(cardRadius - 0.01),
        reason: 'frame $frames: never squarer than the card',
      );
      // Not a near-square page that only rounds as it lands: away from the
      // screen edges the corners keep the card's proportions however big the
      // frame still is.
      if (clip.width > _screen.width * 0.8) continue;
      expect(
        clip.tlRadiusX / clip.width,
        greaterThanOrEqualTo(0.9 * cardRadius / _cardRect.width),
        reason: 'frame $frames (${clip.width.toStringAsFixed(0)} wide)',
      );
    }
    // The last flying frame is the card: same place, same corners. In the
    // frame it is gone the real card is painted again.
    expect(last, isNotNull);
    // Within the last frame's step of the slot (the flight ends on the frame
    // it reaches the card).
    expect(last!.tlRadiusX, closeTo(cardRadius, 0.1));
    expect(last.outerRect.center.dx, closeTo(_cardRect.center.dx, 0.5));
    expect(last.outerRect.center.dy, closeTo(_cardRect.center.dy, 0.5));
    expect(last.width, closeTo(_cardRect.width, 0.5));
    expect(_cardOpacity(tester), 1);
  });

  testWidgets('entering: the corners stay rounded until the frame meets the screen edges', (tester) async {
    await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    var sawBigRoundFrame = false;
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      final clip = flyingClip(tester);
      if (clip.width < _screen.width * 0.8) {
        expect(clip.tlRadiusX, greaterThanOrEqualTo(10 - 0.01), reason: 'frame $i');
        if (clip.width > _screen.width * 0.5) sawBigRoundFrame = clip.tlRadiusX > 20;
      }
    }
    expect(sawBigRoundFrame, isTrue);
    await tester.pumpAndSettle();
    expect(flyingClip(tester).tlRadiusX, 0);
  });

  testWidgets('entering: the card artwork cross-fades into the page before the frame is full size', (tester) async {
    await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();

    double? art() {
      final images = tester.widgetList<RawImage>(find.byType(RawImage)).toList();
      return images.isEmpty ? null : images.single.opacity!.value;
    }

    await tester.pump(const Duration(milliseconds: 16));
    expect(art(), 1, reason: 'the frame leaves the card as the card');
    // On a clock, not on the spring: by now the frame has covered most of its
    // travel, and the artwork is still only part of the way out.
    await tester.pump(const Duration(milliseconds: 120));
    expect(_pageRect(tester).width, greaterThan(_screen.width * 0.6));
    expect(art(), inExclusiveRange(0.2, 0.9));
    final samples = <double>[];
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      samples.add(art() ?? 0);
    }
    for (var i = 1; i < samples.length; i++) {
      expect(samples[i - 1] - samples[i], inInclusiveRange(0, 0.12), reason: 'a fade, never a cut ($samples)');
    }
    await tester.pump(const Duration(milliseconds: 80));
    expect(art(), isNull, reason: 'gone 300 ms in');
    expect(_pageRect(tester).width, lessThan(_screen.width), reason: 'while the frame is still growing');
    await tester.pumpAndSettle();
  });

  testWidgets('the page below recedes through its own transitions, without being rebuilt', (tester) async {
    final h = await _pumpHome(
      tester,
      theme: ThemeData(
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {TargetPlatform.android: KinoraPageTransitionsBuilder()},
        ),
      ),
    );
    final cardElement = tester.element(find.byKey(const ValueKey('card')));
    double belowScale() => tester
        .widget<Transform>(
          find.ancestor(
            of: find.byKey(const ValueKey('card'), skipOffstage: false),
            matching: find.byWidgetPredicate(
              (w) => w is Transform && w.alignment == const Alignment(0, -0.2),
              skipOffstage: false,
            ),
          ),
        )
        .transform
        .entry(0, 0);

    expect(belowScale(), 1);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(belowScale(), lessThan(1));
    await tester.pumpAndSettle();
    expect(belowScale(), closeTo(0.94, 0.005));
    // Same element: the page below was not torn down and built again.
    expect(identical(tester.element(find.byKey(const ValueKey('card'), skipOffstage: false)), cardElement), isTrue);

    h.route!.navigator!.pop();
    await tester.pumpAndSettle();
    expect(belowScale(), 1);
    expect(identical(tester.element(find.byKey(const ValueKey('card'))), cardElement), isTrue);
  });

  testWidgets('what moves under a scale is a snapshot: the page below in flight, this page when leaving', (
    tester,
  ) async {
    final h = await _pumpHome(tester);
    bool under() => tester
        .widget<SnapshotWidget>(
          find.ancestor(
            of: find.byKey(const ValueKey('card'), skipOffstage: false),
            matching: find.byType(SnapshotWidget, skipOffstage: false),
          ),
        )
        .controller
        .allowSnapshotting;
    // The page's own snapshot is the nearest one above it (further up is the
    // one a detail page opened from it would draw it through).
    bool page() => tester
        .widgetList<SnapshotWidget>(
          find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(SnapshotWidget)),
        )
        .first
        .controller
        .allowSnapshotting;

    // The transform that scales the flying page.
    FilterQuality? flightFilter() => tester
        .widgetList<Transform>(
          find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(Transform)),
        )
        .first
        .filterQuality;

    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(under(), isTrue, reason: 'the page below is scaled as a texture');
    expect(page(), isFalse, reason: 'the incoming page stays live (its hero is still fading in)');
    expect(flightFilter(), FilterQuality.low, reason: 'live, so scaled as a bitmap: no glyph is rasterised per scale');
    await tester.pumpAndSettle();
    expect(page(), isFalse);
    expect(flightFilter(), isNull, reason: 'no filter layer at rest');

    // Dragged: both are textures; released early, both go live again.
    await _slowDrag(tester, const Offset(200, 400), const Offset(4, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(page(), isTrue);
    expect(under(), isTrue);
    await tester.pumpAndSettle();
    expect(page(), isFalse);
    expect(h.route!.isCurrent, isTrue);

    await tester.tap(find.text('pop true'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(page(), isTrue);
    expect(under(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(SnapshotWidget, skipOffstage: false), findsNothing, reason: 'the page below is live again');
    expect(_cardOpacity(tester), 1);
  });

  testWidgets('artworkOnOpen: false shows the page from the first frame; the way back still lands on the artwork', (
    tester,
  ) async {
    await _pumpHome(tester, artworkOnOpen: false);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(RawImage), findsNothing, reason: 'the card artwork never covers the page on the way in');
    }
    await tester.pumpAndSettle();
    expect(_pageRect(tester), Offset.zero & _screen);

    await tester.tap(find.text('pop true'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(RawImage), findsOneWidget, reason: 'leaving, the artwork covers the shrinking page');
    await tester.pumpAndSettle();
  });

  testWidgets('leaving paints the card artwork even when the image cache dropped it meanwhile', (tester) async {
    await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    // The detail page loaded its own artwork and the cache evicted the card's.
    imageCache.clear();
    imageCache.clearLiveImages();

    await tester.tap(find.text('pop true'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final art = tester.widget<RawImage>(find.byType(RawImage));
    expect(art.image, isNotNull, reason: 'the route kept the decoded artwork: no placeholder, no reload');
    expect(art.opacity!.value, greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('touching the page below while this one leaves shows it live at once', (tester) async {
    final h = await _pumpHome(tester);
    Finder snapshot() => find.ancestor(
      of: find.byKey(const ValueKey('card'), skipOffstage: false),
      matching: find.byType(SnapshotWidget, skipOffstage: false),
    );
    bool under() => tester.widget<SnapshotWidget>(snapshot()).controller.allowSnapshotting;

    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('pop true'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(under(), isTrue, reason: 'untouched, it is scaled as a texture');

    // A finger lands on the page below (to scroll it) before the exit spring
    // has finished: what it does must be visible, not hidden under a texture
    // that is swapped for the real thing when the spring ends.
    final gesture = await tester.startGesture(const Offset(300, 700));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byKey(const ValueKey('detail')), findsOneWidget, reason: 'the exit is still running');
    expect(under(), isFalse);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(await h.result, isTrue);
  });

  group('an item on screen in two rows', () {
    const first = Rect.fromLTWH(40, 100, 100, 150);
    const second = Rect.fromLTWH(220, 500, 100, 150);

    Future<_Harness> pumpTwo(WidgetTester tester) async {
      _pixel = _DecodedImage((await tester.runAsync(() => createTestImage(width: 2, height: 3)))!);
      addTearDown(() {
        imageCache.clear();
        imageCache.clearLiveImages();
      });
      tester.view.physicalSize = _screen;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = _Harness();
      Widget card(BuildContext context, Rect rect, String key) => Positioned.fromRect(
        rect: rect,
        child: KHeroSource(
          id: 'item-1',
          image: _pixel,
          child: GestureDetector(
            onTap: () {
              final route = KDetailRoute<bool>.fromPendingCard(
                builder: (context) => const _DetailPage(),
                heroIds: const ['item-1'],
              );
              h.route = route;
              h.result = Navigator.of(context).push(route);
            },
            child: ColoredBox(key: ValueKey(key), color: Colors.red),
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              backgroundColor: Colors.black,
              body: Stack(children: [card(context, first, 'first'), card(context, second, 'second')]),
            ),
          ),
        ),
      );
      return h;
    }

    testWidgets('only the touched card is hidden, and the page grows out of it', (tester) async {
      final h = await pumpTwo(tester);
      await tester.tap(find.byKey(const ValueKey('second')));
      await tester.pump();
      expect(h.route!.hero!.rect, second);
      await tester.pump(const Duration(milliseconds: 60));
      expect(_hidden(tester, const ValueKey('second')), isTrue);
      expect(_hidden(tester, const ValueKey('first')), isFalse, reason: 'the other row keeps its card');
      await tester.pumpAndSettle();
      expect(_hidden(tester, const ValueKey('second')), isFalse);
    });

    testWidgets('the way back lands on the touched card, not on the first one for that item', (tester) async {
      await pumpTwo(tester);
      await tester.tap(find.byKey(const ValueKey('second')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('pop true'));
      await tester.pump();
      expect(_hidden(tester, const ValueKey('second')), isTrue);
      expect(_hidden(tester, const ValueKey('first')), isFalse);
      Rect? last;
      for (var i = 0; i < 80 && find.byKey(const ValueKey('detail')).evaluate().isNotEmpty; i++) {
        last = _pageRect(tester);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(last, isNotNull);
      expect((last!.center - second.center).distance, lessThan(40), reason: 'landed on the second card');
      expect((last.center - first.center).distance, greaterThan(300));
      await tester.pumpAndSettle();
      expect(_hidden(tester, const ValueKey('second')), isFalse, reason: 'shown again as the page lands');
      expect(_hidden(tester, const ValueKey('first')), isFalse);
    });
  });

  group('a touched card is only used by a page for its item', () {
    Future<void> touchCard(WidgetTester tester) async {
      await _pumpHome(tester);
      final gesture = await tester.startGesture(_cardRect.center);
      await gesture.cancel(); // pointer cancel clears; press again without lifting
      await tester.startGesture(_cardRect.center);
    }

    testWidgets('another item\'s page slides in instead of growing out of that card', (tester) async {
      await touchCard(tester);
      final route = KDetailRoute<bool>.fromPendingCard(builder: (_) => const _DetailPage(), heroIds: const ['other']);
      expect(route.hero, isNull);
      expect(KHeroRegistry.takePending(), isNull, reason: 'the mismatched touch is dropped, not kept for later');
    });

    testWidgets('its own page gets it; a stale touch is not handed over', (tester) async {
      await touchCard(tester);
      final route = KDetailRoute<bool>.fromPendingCard(
        builder: (_) => const _DetailPage(),
        heroIds: const ['other', 'item-1'],
      );
      expect(route.hero?.id, 'item-1');

      await tester.startGesture(_cardRect.center);
      KHeroRegistry.debugSetPendingAge(KHeroRegistry.pendingLife + const Duration(milliseconds: 1));
      expect(KHeroRegistry.takePending(ids: const ['item-1']), isNull);
    });
  });

  testWidgets('card artwork decoded after the page is built reaches the hero stand-in', (tester) async {
    final decoded = (await tester.runAsync(() => createTestImage(width: 20, height: 30)))!;
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final late = _LateImage();
    late KDetailRoute<bool> route;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Stack(
              children: [
                Positioned.fromRect(
                  rect: _cardRect,
                  child: KHeroSource(
                    id: 'item-1',
                    image: late,
                    child: GestureDetector(
                      onTap: () {
                        route = KDetailRoute<bool>.fromPendingCard(
                          artworkOnOpen: false,
                          builder: (context) => Scaffold(
                            key: const ValueKey('detail'),
                            body: KDetailHeroPlaceholder(source: KDetailRoute.of(context)?.heroArt),
                          ),
                        );
                        Navigator.of(context).push(route);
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
    );
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(route.heroArt.value, isNull);
    expect(find.byType(RawImage), findsNothing, reason: 'nothing decoded yet: the surface colour');

    late.decoded.complete(ImageInfo(image: decoded));
    await tester.pump();
    await tester.pump();
    expect(route.heroArt.value, isNotNull);
    final standIn = tester.widget<RawImage>(find.byType(RawImage));
    expect(standIn.image, isNotNull, reason: 'the stand-in appears without waiting for anything else');
    expect(standIn.image!.width, 40);
    await tester.pumpAndSettle();
    expect(tester.widget<RawImage>(find.byType(RawImage)).opacity!.value, 1);
  });

  testWidgets('mid-open fast exit preserves positive frame geometry and aspect on overshoot', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    Navigator.of(tester.element(find.byKey(const ValueKey('detail')))).pop(true);
    await tester.pump();

    var frames = 0;
    while (find.byKey(const ValueKey('detail')).evaluate().isNotEmpty) {
      final clip = flyingClip(tester);
      expect(clip.width, greaterThanOrEqualTo(_cardRect.width * 0.94));
      expect(clip.height, greaterThanOrEqualTo(_cardRect.height * 0.94));
      final aspect = clip.width / clip.height;
      expect(aspect, inInclusiveRange(0.45, 0.72), reason: 'frame $frames aspect distorted ($clip)');
      await tester.pump(const Duration(milliseconds: 8));
      frames++;
      expect(frames, lessThan(400));
    }
    await tester.pumpAndSettle();
    expect(await h.result, isTrue);
    expect(_cardOpacity(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fast exit followed by scrolling the underlying list off-screen unhides the card and finishes cleanly', (
    tester,
  ) async {
    _pixel = _DecodedImage((await tester.runAsync(() => createTestImage(width: 2, height: 3)))!);
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final h = _Harness();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: ListView(
            controller: scroll,
            scrollCacheExtent: const ScrollCacheExtent.pixels(1000),
            children: [
              const SizedBox(height: 120),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 40),
                  child: SizedBox(
                    width: 100,
                    height: 150,
                    child: KHeroSource(
                      id: 'item-1',
                      image: _pixel,
                      child: Builder(
                        builder: (context) => GestureDetector(
                          onTap: () {
                            final route = KDetailRoute<bool>.fromPendingCard(builder: (_) => const _DetailPage());
                            h.route = route;
                            h.result = Navigator.of(context).push(route);
                          },
                          child: const ColoredBox(key: ValueKey('card'), color: Colors.red),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 1600),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));

    Navigator.of(tester.element(find.byKey(const ValueKey('detail')))).pop(true);
    await tester.pump();

    // Immediately grab the underlying list and scroll the source card off-screen.
    final gesture = await tester.startGesture(const Offset(300, 700));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();

    expect(scroll.offset, greaterThan(300));
    expect(_hidden(tester, const ValueKey('card')), isFalse, reason: 'card unhides once scrolled away during exit');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail')), findsNothing);
    expect(await h.result, isTrue);
    expect(_hidden(tester, const ValueKey('card')), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bitmapScaleOnOpen: false skips the full-screen open filter layer', (tester) async {
    _pixel = _DecodedImage((await tester.runAsync(() => createTestImage(width: 2, height: 3)))!);
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: [
                Positioned.fromRect(
                  rect: _cardRect,
                  child: KHeroSource(
                    id: 'item-1',
                    image: _pixel,
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          KDetailRoute<bool>.fromPendingCard(
                            builder: (_) => const _DetailPage(),
                            artworkOnOpen: false,
                            bitmapScaleOnOpen: false,
                          ),
                        );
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
    );

    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    final flightFilter = tester
        .widgetList<Transform>(
          find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(Transform)),
        )
        .first
        .filterQuality;
    expect(flightFilter, isNull, reason: 'textless opening flight skips the full-screen ImageFilterLayer');
    await tester.pumpAndSettle();
  });

  testWidgets('high-DPR snapshots cap capture DPR at 1.5 while preserving the page MediaQuery', (tester) async {
    double? detailDpr;
    _pixel = _DecodedImage((await tester.runAsync(() => createTestImage(width: 2, height: 3)))!);
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: [
                Positioned.fromRect(
                  rect: _cardRect,
                  child: KHeroSource(
                    id: 'item-1',
                    image: _pixel,
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          KDetailRoute<bool>.fromPendingCard(
                            builder: (ctx) {
                              detailDpr = MediaQuery.devicePixelRatioOf(ctx);
                              return const _DetailPage();
                            },
                          ),
                        );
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
    );

    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    final pageSnapshotElement = find
        .ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(SnapshotWidget))
        .evaluate()
        .first;
    expect(
      MediaQuery.devicePixelRatioOf(pageSnapshotElement),
      1.5,
      reason: 'transient flight snapshot is capped to 1.5x to cut toImageSync raster cost by 4x on 3x phones',
    );
    expect(detailDpr, 3.0, reason: 'the detail page itself still sees the full device pixel ratio');
    await tester.pumpAndSettle();
  });
}
