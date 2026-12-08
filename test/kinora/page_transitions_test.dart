import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/backdrop_keep.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/page_transitions.dart';
import 'package:plezy/services/device_performance.dart';

import '../test_helpers/layer_audit.dart';

// What the frames of a plain push/pop (the iOS slide) ask of the GPU.
//
// Measured on a 1440x3120 phone (Impeller/Vulkan): the first frame of a push
// took 57 ms and the first frame of the pop 19 ms, each allocating two
// ~72 MB render targets. That was the page underneath being captured into a
// texture: the engine renders a snapshot into a screen-sized 4x MSAA target
// (colour + depth/stencil) that never comes from its render-target cache.
//
// A widget test cannot see an allocation, but it can see what asks for one:
// a snapshot being taken, a layer that needs an offscreen pass, a frame with
// no backdrop filter at all (the engine then frees the target that frames
// with glass are drawn into), or two backdrop reads in one frame.

const _screen = Size(400, 800);
const _frame120 = Duration(microseconds: 8333);
const _barSize = Size(280, 62);
const _keepRect = Rect.fromLTWH(199, 0, 2, 2);

class _Counter extends CustomPainter {
  _Counter(this.onPaint);
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_Counter oldDelegate) => false;
}

class _Probe extends StatefulWidget {
  const _Probe({required this.onInit});
  final VoidCallback onInit;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 20);
}

class _Harness {
  int homePaints = 0;
  int homeTaps = 0;
  int probeInits = 0;
  KDetailRoute<void>? detail;
}

/// Home with its tab bar's glass, under the app's backdrop group, and two
/// pages to push: one with a glass back circle (the channel page), one with
/// no glass at all (a settings page).
Future<_Harness> _pump(WidgetTester tester, {bool disableAnimations = false}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = _Harness();

  Widget page(BuildContext context, {required bool glass}) => Scaffold(
    key: const ValueKey('page'),
    backgroundColor: Colors.blueGrey,
    body: Stack(
      children: [
        Center(
          child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('back')),
        ),
        Positioned(
          left: 100,
          top: 100,
          child: TextButton(
            onPressed: () {
              final route = KDetailRoute<void>(builder: (context) => const Scaffold(key: ValueKey('detail')));
              h.detail = route;
              Navigator.of(context).push(route);
            },
            child: const Text('detail'),
          ),
        ),
        if (glass)
          Positioned(
            left: 16,
            top: 40,
            child: GlassCircle(child: _Probe(onInit: () => h.probeInits++)),
          ),
      ],
    ),
  );

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {for (final platform in TargetPlatform.values) platform: const KinoraPageTransitionsBuilder()},
        ),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
        child: BackdropGroup(child: child!),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          key: const ValueKey('home'),
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _Counter(() => h.homePaints++))),
              Positioned(
                left: 20,
                top: 200,
                child: TextButton(onPressed: () => h.homeTaps++, child: const Text('row')),
              ),
              for (final glass in [true, false])
                Positioned(
                  left: 20,
                  top: glass ? 300 : 400,
                  // No ink: a splash under the finger would repaint Home.
                  child: GestureDetector(
                    onTap: () => Navigator.of(
                      context,
                    ).push(MaterialPageRoute<void>(builder: (context) => page(context, glass: glass))),
                    child: Text(glass ? 'open channel' : 'open settings', style: const TextStyle(color: Colors.white)),
                  ),
                ),
              Positioned(
                left: 20,
                bottom: 20,
                child: GlassSurface.nav(child: SizedBox.fromSize(size: _barSize)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return h;
}

bool _isKeep(OffscreenPass pass) => pass.isBackdrop && pass.bounds!.size == const Size(2, 2);

bool _snapshotting(WidgetTester tester) => tester
    .widgetList<SnapshotWidget>(find.byType(SnapshotWidget, skipOffstage: false))
    .any((widget) => widget.controller.allowSnapshotting);

/// What every frame around and during a slide must look like to the engine:
/// nothing captured into a texture, no layer drawn offscreen but glass, at
/// least one backdrop filter (so the target frames with glass are drawn into
/// stays in use), each clipped to a glass surface, all of one backdrop group
/// (one read of the frame) and no two the same filter (or the engine runs it
/// once, over the whole screen).
List<OffscreenPass> _expectCheapFrame(WidgetTester tester, String when) {
  expect(_snapshotting(tester), isFalse, reason: '$when: a page is captured into a texture');
  final all = offscreenPasses(tester);
  final backdrops = backdropPasses(tester);
  expect(all.length, backdrops.length, reason: '$when: $all');
  expect(backdrops, isNotEmpty, reason: '$when: a frame with no backdrop filter lets the target go');
  final layers = [for (final pass in backdrops) pass.layer as BackdropFilterLayer];
  for (final pass in backdrops) {
    final bounds = pass.bounds;
    expect(bounds, isNotNull, reason: '$when: a backdrop filter with no clip covers the screen');
    expect(bounds!.width, lessThanOrEqualTo(_barSize.width), reason: '$when: $pass');
    expect(bounds.height, lessThanOrEqualTo(_barSize.height), reason: '$when: $pass');
  }
  for (var i = 0; i < layers.length; i++) {
    expect(layers[i].backdropKey, isNotNull, reason: '$when: a backdrop read of its own');
    expect(layers[i].backdropKey, layers.first.backdropKey, reason: '$when: two backdrop groups, two reads');
    for (var j = i + 1; j < layers.length; j++) {
      expect(layers[i].filter, isNot(layers[j].filter), reason: '$when: two surfaces of a group share a filter');
    }
  }
  return backdrops;
}

// The frame of the push has the page offstage (the app's hero controller).
Animation<double> _pageAnimation(WidgetTester tester) =>
    ModalRoute.of(tester.element(find.byKey(const ValueKey('page'), skipOffstage: false)))!.animation!;

void main() {
  setUp(() => DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto));
  tearDown(DevicePerformance.debugReset);

  testWidgets('push and pop of a page with glass: no texture, no new offscreen layer, one backdrop read per frame', (
    tester,
  ) async {
    final h = await _pump(tester);
    // Home at rest: its tab bar, and the 2x2 filter of its own route.
    var backdrops = _expectCheapFrame(tester, 'Home at rest');
    expect(backdrops, hasLength(2));
    expect(backdrops.where(_isKeep).single.bounds, _keepRect);
    final homePaints = h.homePaints;

    await tester.tap(find.text('open channel'));
    await tester.pump();
    final animation = _pageAnimation(tester);
    var slideFrames = 0;
    var restFrames = 0;
    for (var i = 0; i < 200 && restFrames < 5; i++) {
      final when = 'push frame $i, route value ${animation.value}';
      backdrops = _expectCheapFrame(tester, when);
      final glass = backdrops.where((pass) => !_isKeep(pass)).toList();
      expect(glass, hasLength(1), reason: '$when: $backdrops');
      if (animation.isCompleted) {
        restFrames++;
        // Home is no longer in the frame: the page's own circle, and its
        // route's 2x2 filter in the same group.
        expect(glass.single.bounds!.size, const Size(44, 44), reason: when);
        expect(backdrops, hasLength(2), reason: when);
        expect(find.byKey(const ValueKey('home')), findsNothing, reason: when);
      } else {
        slideFrames++;
        // What the frame before the push had: Home's tab bar (which moves
        // with Home), and Home's 2x2 filter. The page on its way in reads
        // nothing.
        expect(glass.single.bounds!.size, _barSize, reason: when);
        expect(backdrops, hasLength(2), reason: when);
        if (i > 0) {
          expect(tester.getTopLeft(find.byKey(const ValueKey('page'))).dx, greaterThan(0), reason: 'iOS slide');
        }
      }
      await tester.pump(_frame120);
    }
    expect(slideFrames, greaterThan(30));
    expect(restFrames, 5);
    expect(h.homePaints, homePaints, reason: 'the page underneath moves as retained layers');
    expect(h.probeInits, 1, reason: 'what is inside a glass control is not built again when its blur comes on');

    await tester.tap(find.text('back'));
    await tester.pump();
    slideFrames = 0;
    var homeFrames = 0;
    for (var i = 0; i < 200 && homeFrames < 5; i++) {
      final gone = find.byKey(const ValueKey('page')).evaluate().isEmpty;
      final when = 'pop frame $i, route value ${gone ? 'gone' : animation.value}';
      backdrops = _expectCheapFrame(tester, when);
      // From the very first frame of the way back: Home's glass, and only
      // Home's.
      expect(backdrops, hasLength(2), reason: '$when: $backdrops');
      expect(backdrops.where((pass) => !_isKeep(pass)).single.bounds!.size, _barSize, reason: when);
      gone ? homeFrames++ : slideFrames++;
      await tester.pump(_frame120);
    }
    expect(slideFrames, greaterThan(30));
    expect(homeFrames, 5);
    expect(h.homePaints, homePaints, reason: 'nor is it painted again on the way back: its layers were kept');
    expect(h.probeInits, 1);
  });

  testWidgets('a page with no glass keeps the backdrop target in use while it is up, and through the way back', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('open settings'));
    await tester.pump();
    final animation = _pageAnimation(tester);
    for (var i = 0; i < 200 && !animation.isCompleted; i++) {
      final backdrops = _expectCheapFrame(tester, 'push frame $i');
      expect(backdrops.where((pass) => !_isKeep(pass)).single.bounds!.size, _barSize);
      await tester.pump(_frame120);
    }
    expect(animation.isCompleted, isTrue);
    for (var i = 0; i < 10; i++) {
      // Home (and its tab bar) is out of the frame; the page has no glass.
      final backdrops = _expectCheapFrame(tester, 'rest frame $i');
      expect(backdrops, hasLength(1));
      expect(backdrops.single.bounds, _keepRect);
      await tester.pump(_frame120);
    }

    await tester.tap(find.text('back'));
    await tester.pump();
    for (var i = 0; i < 200 && find.byKey(const ValueKey('page')).evaluate().isNotEmpty; i++) {
      final backdrops = _expectCheapFrame(tester, 'pop frame $i');
      expect(backdrops.where((pass) => !_isKeep(pass)).single.bounds!.size, _barSize);
      await tester.pump(_frame120);
    }
    expect(find.byKey(const ValueKey('page')), findsNothing);
    expect(_expectCheapFrame(tester, 'Home again'), hasLength(2));
  });

  testWidgets('the page underneath is live for the whole way back: a tap on it lands', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('open channel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('page')), findsOneWidget, reason: 'still leaving');

    await tester.tapAt(tester.getCenter(find.text('row')));
    expect(h.homeTaps, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a back swipe under the finger holds the page\'s glass back; letting go gives it back', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('open channel'));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(const Offset(4, 400));
    await gesture.moveBy(const Offset(40, 0));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    var backdrops = _expectCheapFrame(tester, 'mid swipe');
    expect(backdrops.where((pass) => !_isKeep(pass)).single.bounds!.size, _barSize);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('page')), findsOneWidget, reason: 'a short swipe springs back');
    backdrops = _expectCheapFrame(tester, 'back at rest');
    expect(backdrops.where((pass) => !_isKeep(pass)).single.bounds!.size, const Size(44, 44));
  });

  testWidgets('under a detail page the 2x2 filter is off: it would be captured into that page\'s texture', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.tap(find.text('open settings'));
    await tester.pumpAndSettle();
    bool pageKeeps() => tester
        .widget<KBackdropKeep>(
          find.descendant(
            of: find.ancestor(
              of: find.byKey(const ValueKey('page'), skipOffstage: false),
              matching: find.byType(KSlidePage, skipOffstage: false),
            ),
            matching: find.byType(KBackdropKeep, skipOffstage: false),
          ),
        )
        .on
        .value;
    expect(pageKeeps(), isTrue);

    await tester.tap(find.text('detail'));
    await tester.pump();
    for (var i = 0; i < 400 && !h.detail!.animation!.isCompleted; i++) {
      expect(pageKeeps(), isFalse, reason: 'detail flight, frame $i');
      // The detail route's own filter keeps the target; it is the only one.
      final backdrops = backdropPasses(tester);
      expect(backdrops, hasLength(1), reason: 'detail flight, frame $i: $backdrops');
      await tester.pump(_frame120);
    }
    await tester.pumpAndSettle();
    expect(pageKeeps(), isFalse);

    h.detail!.navigator!.pop();
    await tester.pumpAndSettle();
    expect(pageKeeps(), isTrue);
    expect(_expectCheapFrame(tester, 'the page again').single.bounds, _keepRect);
  });

  testWidgets('reduced motion: no glass anywhere, so nothing is held and nothing kept', (tester) async {
    await _pump(tester, disableAnimations: true);
    expect(offscreenPasses(tester), isEmpty);
    await tester.tap(find.text('open channel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(offscreenPasses(tester), isEmpty);
    expect(_snapshotting(tester), isFalse);
    await tester.pumpAndSettle();
    expect(offscreenPasses(tester), isEmpty);
  });

  testWidgets('kinoraPageRoute: the theme\'s transition where the theme has one, the stock iOS slide elsewhere', (
    tester,
  ) async {
    late BuildContext themed;
    late BuildContext plain;
    await tester.pumpWidget(
      Column(
        children: [
          Theme(
            data: ThemeData(
              platform: TargetPlatform.android,
              pageTransitionsTheme: const PageTransitionsTheme(
                builders: {TargetPlatform.android: KinoraPageTransitionsBuilder()},
              ),
            ),
            child: Builder(
              builder: (context) {
                themed = context;
                return const SizedBox();
              },
            ),
          ),
          Theme(
            data: ThemeData(platform: TargetPlatform.android),
            child: Builder(
              builder: (context) {
                plain = context;
                return const SizedBox();
              },
            ),
          ),
        ],
      ),
    );
    expect(kinoraPageRoute<void>(themed, (_) => const SizedBox()), isA<MaterialPageRoute<void>>());
    expect(kinoraPageRoute<void>(plain, (_) => const SizedBox()), isA<CupertinoPageRoute<void>>());
  });
}
