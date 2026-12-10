import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/hero_source.dart';
import 'package:plezy/kinora/home/home_header.dart';
import 'package:plezy/services/device_performance.dart';

import '../test_helpers/layer_audit.dart';

// What the frames of a card <-> detail flight ask of the GPU, frame by frame.
//
// Measured on a 1440x3120 phone (Impeller/Vulkan), the frame a detail page
// landed in and the frame Home came back live in each allocated ~320 MB of
// render targets and took 57-74 ms to raster:
// * the offscreen target every frame with a backdrop filter is drawn into
//   (screen-sized, 4x MSAA colour + depth/stencil), freed during the flight
//   because its frames had no backdrop filter;
// * a second one, larger than the screen by the glass blur's radius on every
//   side: the engine ran the glass filter (blur + saturation) over the whole
//   backdrop, because every surface of the group handed it the same filter.
//
// Neither can be seen from a widget test, but what causes them can: whether
// a frame has a backdrop filter at all, how large the clip around each one
// is, and whether two surfaces of a group share a filter.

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
const _cardRect = Rect.fromLTWH(40, 300, 100, 150);
const _frame120 = Duration(microseconds: 8333);

// The largest glass surface of the harness: the tab bar's capsule.
const _barSize = Size(280, 62);

/// A page with the media detail page's chrome: two glass circles in a fixed
/// top bar that stay flat while the route flies in and turn into real glass
/// in the frame after it has completed.
class _DetailPage extends StatefulWidget {
  const _DetailPage();

  @override
  State<_DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<_DetailPage> {
  bool _completed = false;
  Animation<double>? _animation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_animation != null || _completed) return;
    final route = ModalRoute.of(context);
    final animation = route?.animation;
    // Offstage (the frame of the push) the animation reads as complete.
    if (animation == null || (animation.isCompleted && !route!.offstage)) {
      _completed = true;
      return;
    }
    _animation = animation..addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (!status.isCompleted) return;
    _animation?.removeStatusListener(_onStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _completed = true);
    });
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('detail'),
      backgroundColor: Colors.blueGrey,
      body: Stack(
        children: [
          Positioned(
            left: 18,
            right: 18,
            top: 6,
            child: GlassHold(
              held: !_completed,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GlassCircle(size: 42, child: SizedBox()),
                  GlassCircle(size: 42, child: SizedBox()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Harness {
  KDetailRoute<bool>? route;
}

/// Home with its floating glass: the avatar ring, the tab bar's capsule and
/// its Search circle, under the app's backdrop group.
Future<_Harness> _pumpHome(WidgetTester tester, {bool disableAnimations = false}) async {
  final pixel = _DecodedImage((await tester.runAsync(() => createTestImage(width: 2, height: 3)))!);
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
        child: BackdropGroup(child: child!),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fromRect(
                rect: _cardRect,
                child: KHeroSource(
                  id: 'item-1',
                  image: pixel,
                  child: GestureDetector(
                    onTap: () {
                      // The media detail page's route.
                      final route = KDetailRoute<bool>.fromPendingCard(
                        artworkOnOpen: false,
                        bitmapScaleOnOpen: false,
                        builder: (context) => const _DetailPage(),
                      );
                      h.route = route;
                      Navigator.of(context).push(route);
                    },
                    child: const ColoredBox(key: ValueKey('card'), color: Colors.red),
                  ),
                ),
              ),
              const Positioned(right: 16, top: 6, child: KGlassAvatarRing(child: SizedBox())),
              Positioned(
                left: 20,
                bottom: 20,
                child: GlassSurface.nav(child: SizedBox.fromSize(size: _barSize)),
              ),
              const Positioned(right: 20, bottom: 20, child: GlassCircle(size: 62, nav: true, child: SizedBox())),
            ],
          ),
        ),
      ),
    ),
  );
  return h;
}

bool _isKeepAlive(OffscreenPass pass) => pass.isBackdrop && pass.bounds == const Rect.fromLTWH(0, 0, 2, 2);

/// Every backdrop filter of the frame is clipped to a glass surface (or is the
/// 2x2 keep-alive): none can cost the engine a screen-sized layer. And no two
/// of a group are the same filter, or the engine would run that filter once
/// over the whole backdrop instead.
void _expectBounded(WidgetTester tester, String when) {
  final passes = backdropPasses(tester);
  for (final pass in passes) {
    final bounds = pass.bounds;
    expect(bounds, isNotNull, reason: '$when: a backdrop filter with no clip covers the screen');
    expect((Offset.zero & _screen).contains(bounds!.topLeft), isTrue, reason: '$when: $pass');
    expect((Offset.zero & _screen).inflate(0.01).contains(bounds.bottomRight), isTrue, reason: '$when: $pass');
    expect(bounds.width, lessThanOrEqualTo(_barSize.width), reason: '$when: $pass');
    expect(bounds.height, lessThanOrEqualTo(_barSize.height), reason: '$when: $pass');
  }
  final layers = [for (final pass in passes) pass.layer as BackdropFilterLayer];
  for (var i = 0; i < layers.length; i++) {
    for (var j = i + 1; j < layers.length; j++) {
      if (layers[i].backdropKey == null || layers[i].backdropKey != layers[j].backdropKey) continue;
      expect(layers[i].filter, isNot(layers[j].filter), reason: '$when: two surfaces of a group share a filter');
    }
  }
}

void main() {
  setUp(() => DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto));
  tearDown(DevicePerformance.debugReset);

  testWidgets('opening: from the tap to the page at rest, every frame has a backdrop filter and none is large', (
    tester,
  ) async {
    final h = await _pumpHome(tester);
    expect(backdropPasses(tester), hasLength(3), reason: 'Home: the avatar ring, the tab bar and its circle');
    _expectBounded(tester, 'Home at rest');

    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    final c = h.route!.animation!;
    var flightFrames = 0;
    var restFrames = 0;
    for (var i = 0; i < 300 && restFrames < 5; i++) {
      final when = 'frame $i, route value ${c.value}';
      final all = offscreenPasses(tester);
      final backdrops = backdropPasses(tester);
      // The engine keeps the screen-sized target that frames with a backdrop
      // filter are drawn into only for a few frames without one.
      expect(backdrops, isNotEmpty, reason: '$when: a frame with no backdrop filter lets that target go');
      _expectBounded(tester, when);
      // The page's glass is held during the flight: its filters are in the
      // tree, disabled, and cost the frame nothing.
      final live = tester
          .widgetList<BackdropFilter>(
            find.descendant(of: find.byType(_DetailPage), matching: find.byType(BackdropFilter)),
          )
          .any((f) => f.enabled);
      if (!live) {
        flightFrames++;
        // Both pages cost the frame nothing offscreen: the one below is a
        // texture, this one has flat glass. All that is left is the 2x2
        // filter that keeps the target.
        expect(all, hasLength(1), reason: '$when: $all');
        expect(_isKeepAlive(all.single), isTrue, reason: '$when: $all');
      } else {
        restFrames++;
        expect(c.isCompleted, isTrue, reason: 'real glass only once the page is at rest');
        expect(backdrops, hasLength(2), reason: '$when: the page\'s own glass, and no keep-alive next to it');
        expect(backdrops.any(_isKeepAlive), isFalse, reason: when);
        expect(h.route!.debugKeepsBackdropTarget, isFalse, reason: when);
        for (final pass in backdrops) {
          expect(pass.bounds!.size, const Size(42, 42), reason: when);
        }
      }
      await tester.pump(_frame120);
    }
    expect(flightFrames, greaterThan(30));
    expect(restFrames, 5);
  });

  testWidgets('leaving: from the pop to Home at rest, every frame has a backdrop filter and none is large', (
    tester,
  ) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();
    expect(backdropPasses(tester), hasLength(2));

    h.route!.navigator!.pop();
    await tester.pump();
    final c = h.route!.animation!;
    var flightFrames = 0;
    var arrivedFrames = 0;
    var bothFrames = 0;
    var homeFrames = 0;
    for (var i = 0; i < 400 && homeFrames < 5; i++) {
      final gone = find.byKey(const ValueKey('detail')).evaluate().isEmpty;
      final when = 'frame $i, route value ${gone ? 'gone' : c.value}';
      final all = offscreenPasses(tester);
      final backdrops = backdropPasses(tester);
      expect(backdrops, isNotEmpty, reason: '$when: a frame with no backdrop filter lets the target go');
      _expectBounded(tester, when);
      // Nothing else is ever drawn offscreen: this page leaves as a texture.
      expect(all.length, backdrops.length, reason: '$when: $all');
      final homeGlass = backdrops.where((pass) => !_isKeepAlive(pass)).length;
      if (gone) {
        homeFrames++;
        expect(homeGlass, 3, reason: when);
        expect(backdrops, hasLength(3), reason: when);
      } else if (homeGlass == 0) {
        flightFrames++;
        expect(backdrops, hasLength(1), reason: '$when: only the keep-alive');
        expect(c.value, greaterThan(0), reason: 'the page below is a texture until this one has arrived');
      } else {
        arrivedFrames++;
        expect(homeGlass, 3, reason: '$when: Home is live again, with its glass');
        if (backdrops.length > 3) bothFrames++;
      }
      await tester.pump(_frame120);
    }
    expect(flightFrames, greaterThan(10));
    // The flight ends in the frame it reaches the card: Home's glass comes
    // back in the same frame the route goes, with no ring-out in between.
    expect(arrivedFrames, 0, reason: 'no frames ringing out over a live Home');
    // Not even for one frame: the keep-alive next to Home's backdrop group is
    // a third screen-sized target in that frame (the group's pass drops its
    // second texture after the group has read it).
    expect(bothFrames, 0, reason: 'the keep-alive goes in the frame Home\'s own glass is back');
    expect(homeFrames, 5);
  });

  testWidgets('leaving, Home touched mid-flight: it goes live under a plain transform, with nothing drawn offscreen', (
    tester,
  ) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    h.route!.navigator!.pop();
    await tester.pump();
    final c = h.route!.animation!;
    for (var i = 0; i < 12; i++) {
      await tester.pump(_frame120);
    }
    expect(c.value, greaterThan(0.3), reason: 'still well inside the flight');
    expect(backdropPasses(tester).where((pass) => !_isKeepAlive(pass)), isEmpty, reason: 'Home is a texture');

    // The user is already scrolling Home: its texture goes, it is drawn live.
    final gesture = await tester.startGesture(const Offset(300, 700));
    var liveScaledFrames = 0;
    final scales = <double>[];
    var homeFrames = 0;
    for (var i = 0; i < 400 && homeFrames < 5; i++) {
      await tester.pump(_frame120);
      final gone = find.byKey(const ValueKey('detail')).evaluate().isEmpty;
      final when = 'frame $i after the touch, route value ${gone ? 'gone' : c.value}';
      final all = offscreenPasses(tester);
      final backdrops = backdropPasses(tester);
      // A filtered transform around Home (Transform.filterQuality) is an
      // image filter layer: an offscreen target larger than the screen with
      // Home's glass, and so a second one, inside it.
      expect(tester.layers.whereType<ImageFilterLayer>(), isEmpty, reason: when);
      expect(all.length, backdrops.length, reason: '$when: $all');
      _expectBounded(tester, when);
      expect(backdrops.where((pass) => !_isKeepAlive(pass)), hasLength(3), reason: '$when: Home is live');
      expect(backdrops.where(_isKeepAlive), isEmpty, reason: '$when: no keep-alive next to Home\'s glass');
      if (gone) {
        homeFrames++;
        continue;
      }
      final scale = h.route!.debugUnderScale;
      scales.add(scale);
      if (scale < 1) liveScaledFrames++;
    }
    await gesture.up();
    expect(homeFrames, 5);
    expect(liveScaledFrames, inInclusiveRange(4, 20), reason: 'the scale eases out over a few frames: $scales');
    for (var i = 1; i < scales.length; i++) {
      expect(scales[i], greaterThanOrEqualTo(scales[i - 1] - 1e-9), reason: 'it only grows back: $scales');
    }
    expect(scales.last, 1);
  });

  testWidgets('dragging the page: its frames keep the backdrop target too', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(const Offset(200, 400));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(6, 0));
      await tester.pump(_frame120);
    }
    expect(h.route!.debugKeepsBackdropTarget, isTrue);
    expect(backdropPasses(tester).where(_isKeepAlive), hasLength(1));
    _expectBounded(tester, 'dragging');
    // Let go before the dismiss distance: it springs back and has its glass.
    await gesture.up();
    for (var i = 0; i < 200; i++) {
      await tester.pump(_frame120);
      expect(backdropPasses(tester), isNotEmpty, reason: 'springing back, frame $i');
    }
    await tester.pumpAndSettle();
    expect(h.route!.debugKeepsBackdropTarget, isFalse);
    expect(backdropPasses(tester), hasLength(2));
    expect(backdropPasses(tester).any(_isKeepAlive), isFalse);
  });

  testWidgets('reduced motion: no glass anywhere, so nothing to keep', (tester) async {
    final h = await _pumpHome(tester, disableAnimations: true);
    expect(backdropPasses(tester), isEmpty);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    for (var i = 0; i < 60; i++) {
      expect(backdropPasses(tester), isEmpty, reason: 'frame $i');
      expect(h.route!.debugKeepsBackdropTarget, isFalse);
      await tester.pump(_frame120);
    }
  });
}
