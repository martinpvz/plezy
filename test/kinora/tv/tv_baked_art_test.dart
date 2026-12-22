import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/detail/tv_detail.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_widgets.dart';
import 'package:plezy/kinora/tv/home/tv_hero.dart';
import 'package:plezy/kinora/tv/tv_baked_art.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_page_route.dart';
import 'package:plezy/kinora/tv/tv_perf.dart';
import 'package:plezy/kinora/tv/tv_player_release.dart';
import 'package:plezy/navigation/settings_shortcut.dart' show buildSettingsRoute;
import 'package:plezy/screens/video_player/player_intro.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

/// An artwork already decoded (cached), keyed by [name].
class _Art extends ImageProvider<_Art> {
  _Art(this.name, this.image);

  final String name;
  final ui.Image image;

  @override
  Future<_Art> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_Art>(this);

  @override
  ImageStreamCompleter loadImage(_Art key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone())));

  @override
  bool operator ==(Object other) => other is _Art && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// Counts how often it is built into the tree.
class _Probe extends StatefulWidget {
  const _Probe(this.log, this.name);

  final List<String> log;
  final String name;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.log.add(widget.name);
  }

  @override
  Widget build(BuildContext context) => Text(widget.name);
}

class _NoTransition extends PageTransitionsBuilder {
  const _NoTransition();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// The test app's own routes must not add layers of their own.
final ThemeData _theme = ThemeData(
  brightness: Brightness.dark,
  pageTransitionsTheme: PageTransitionsTheme(
    builders: {for (final platform in TargetPlatform.values) platform: const _NoTransition()},
  ),
);

/// An artwork that loads when the test says so.
class _Gated extends ImageProvider<_Gated> {
  final Completer<ImageInfo> gate = Completer<ImageInfo>();

  @override
  Future<_Gated> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_Gated>(this);

  @override
  ImageStreamCompleter loadImage(_Gated key, ImageDecoderCallback decode) => OneFrameImageStreamCompleter(gate.future);
}

/// Layers that composite a full-screen offscreen pass.
bool _isOffscreen(Layer layer) =>
    layer is OpacityLayer ||
    layer is BackdropFilterLayer ||
    layer is ShaderMaskLayer ||
    layer is ColorFilterLayer ||
    layer is ImageFilterLayer;

List<Layer> _offscreenLayers(WidgetTester tester) {
  final root = tester.binding.renderViews.first.debugLayer;
  if (root is! ContainerLayer) return const [];
  return [
    for (final layer in root.depthFirstIterateChildren())
      if (_isOffscreen(layer)) layer,
    if (_isOffscreen(root)) root,
  ];
}

/// The bake runs on the real clock: let its timer fire, wait for the raster
/// thread, then show the result.
Future<void> _bake(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
  await tester.pump();
}

Future<void> _mount(WidgetTester tester, Widget child, {Size size = const Size(1920, 1080)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TranslationProvider(
      child: InputModeTracker(
        child: MaterialApp(
          theme: _theme,
          home: Scaffold(body: child),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

Widget _detail({required String art, bool revealContent = true, List<Object?>? calls, String id = 'm'}) =>
    KinoraTvDetail(
      item: testMediaItem(id: id, title: 'Fjord', serverId: 's1'),
      client: null,
      backdropPath: art,
      playLabel: 'Reproducir',
      onPlay: () {},
      synopsis: 'Una sinopsis.',
      revealContent: revealContent,
      autoPlayReady: calls != null,
      onAutoPlay: calls == null
          ? null
          : (intro) async {
              calls.add(intro);
              intro?.dispose();
            },
    );

/// A 1280 x 720 "photo" with edges, diagonals, a bright frame hugging its border and a circle, so a squashed,
/// shifted or edge-lined bake shows in the pixels.
Future<ui.Image> _photo() {
  const w = 1280.0, h = 720.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(w, h),
        const [Color(0xFF204060), Color(0xFFD0A060), Color(0xFF305030)],
        const [0, 0.5, 1],
      ),
  );
  final stripe = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..strokeWidth = 18
    ..style = PaintingStyle.stroke;
  for (var x = -h; x < w; x += 160) {
    canvas.drawLine(Offset(x, h), Offset(x + h, 0), stripe);
  }
  canvas.drawCircle(const Offset(w * 0.62, h * 0.4), 130, Paint()..color = const Color(0xFFB02020));
  canvas.drawRect(
    const Rect.fromLTWH(3, 3, w - 6, h - 6),
    Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6,
  );
  return recorder.endRecording().toImage(w.toInt(), h.toInt());
}

Future<Uint8List> _rgba(ui.Image image) async => (await image.toByteData())!.buffer.asUint8List();

/// [image] drawn into a [width] x [height] bitmap (the compositor's upscale).
Future<ui.Image> _scaledTo(ui.Image image, int width, int height) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  return recorder.endRecording().toImage(width, height);
}

void main() {
  late ui.Image image;
  late ui.Image other;

  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    KTvBake.debugBakes = 0;
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    kTvDetailDebugArtProvider = null;
    TvDetectionService.debugReset();
  });

  Future<void> images(WidgetTester tester) async {
    image = (await tester.runAsync(() => createTestImage(width: 64, height: 36)))!;
    other = (await tester.runAsync(() => createTestImage(width: 32, height: 18)))!;
    addTearDown(image.dispose);
    addTearDown(other.dispose);
    kTvDetailDebugArtProvider = (path) => _Art(path, path == 'b' ? other : image);
  }

  group('KTvBake', () {
    testWidgets('never bakes bigger than the screen or wider than 1920', (tester) async {
      late BuildContext ctx;
      Future<double> ratio(Size physical, double dpr, Size logical) async {
        tester.view.physicalSize = physical;
        tester.view.devicePixelRatio = dpr;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(size: physical / dpr, devicePixelRatio: dpr),
              child: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        return KTvBake.ratioFor(ctx, logical);
      }

      addTearDown(tester.view.reset);
      // 1080p: one pixel per canvas pixel.
      expect(await ratio(const Size(1920, 1080), 1, const Size(1920, 1080)), 1);
      // 4K: capped to a 1920 wide bitmap (the compositor scales it up).
      expect(await ratio(const Size(3840, 2160), 2, const Size(1920, 1080)), 1);
      // 720p screen: the canvas is drawn at 2/3, and so is the bake.
      expect(await ratio(const Size(1280, 720), 1, const Size(1920, 1080)), closeTo(1280 / 1920, 0.001));
    });

    testWidgets('the reduced tier caps the bake at 1280 wide; the full tier keeps 1920', (tester) async {
      late BuildContext ctx;
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => KTvPerf.debugTightOverride = null);
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      );
      KTvPerf.debugTightOverride = false;
      expect(KTvBake.ratioFor(ctx, const Size(1920, 1080)), 1);
      KTvPerf.debugTightOverride = true;
      expect(KTvBake.ratioFor(ctx, const Size(1920, 1080)), closeTo(1280 / 1920, 0.0001));
      // A tighter cap of its own still wins.
      expect(KTvBake.ratioFor(ctx, const Size(1920, 1080), capWidth: 960), 0.5);
    });

    testWidgets('title bake on the reduced tier is 1280 x 720 (3.7 MB, was 8.3 MB)', (tester) async {
      KTvPerf.debugTightOverride = true;
      addTearDown(() => KTvPerf.debugTightOverride = null);
      await images(tester);
      await _mount(tester, _detail(art: 'a'));
      await _bake(tester);
      final bitmap = tester.state<KTvBakedArtState>(find.byType(KTvBakedArt)).image!;
      expect((bitmap.width, bitmap.height), (1280, 720));
      expect(bitmap.width * bitmap.height * 4, 3686400);
    });

    testWidgets('hero bake: 1280 wide, same picture as the 1920 one (aspect, edges, scrim bleed)', (tester) async {
      const logical = Size(1920, 820);
      final photo = (await tester.runAsync(_photo))!;
      addTearDown(photo.dispose);
      final (wide, narrow, up) = (await tester.runAsync(() async {
        final wide = await KTvBake.render(source: photo, logical: logical, ratio: 1, scrims: KTvHero.scrims);
        final narrow = await KTvBake.render(
          source: photo,
          logical: logical,
          ratio: 1280 / 1920,
          scrims: KTvHero.scrims,
        );
        return (wide, narrow, await _scaledTo(narrow, 1920, 820));
      }))!;
      addTearDown(wide.dispose);
      addTearDown(narrow.dispose);
      addTearDown(up.dispose);
      expect((wide.width, wide.height), (1920, 820));
      expect((narrow.width, narrow.height), (1280, 547));
      expect(narrow.width * narrow.height * 4, lessThan(wide.width * wide.height * 4 * 0.45));

      final a = (await tester.runAsync(() => _rgba(wide)))!;
      final b = (await tester.runAsync(() => _rgba(up)))!;
      var sum = 0, edgeSum = 0, edgeN = 0, bottomMax = 0;
      for (var y = 0; y < 820; y++) {
        for (var x = 0; x < 1920; x++) {
          final i = (y * 1920 + x) * 4;
          var d = 0;
          for (var c = 0; c < 3; c++) {
            d += (a[i + c] - b[i + c]).abs();
          }
          sum += d;
          // The photo's frame hugs its border: any squash or shift moves it.
          if (x < 8 || x >= 1912 || y < 8 || y >= 812) {
            edgeSum += d;
            edgeN++;
          }
          if (y >= 816 && d > bottomMax) bottomMax = d;
        }
      }
      final mean = sum / (1920 * 820 * 3);
      expect(mean, lessThan(2.0), reason: 'mean abs error per channel of 255, 1280 bake upscaled vs 1920 bake');
      expect(edgeSum / (edgeN * 3), lessThan(8.0), reason: 'the border frame lands in the same place');
      expect(bottomMax, lessThan(24), reason: 'no light line along the scrim\'s bottom edge');
    });

    testWidgets('renders artwork and scrims into one bitmap of the requested size', (tester) async {
      await images(tester);
      final baked = await tester.runAsync(
        () => KTvBake.render(source: image, logical: const Size(1920, 1080), ratio: 0.5, scrims: kTvDetailScrims),
      );
      addTearDown(baked!.dispose);
      expect(baked.width, 960);
      expect(baked.height, 540);
    });
  });

  group('the detail backdrop', () {
    testWidgets('is baked once the artwork has loaded: one image, no live layers, and no offscreen pass', (
      tester,
    ) async {
      await images(tester);
      await _mount(tester, _detail(art: 'a'));
      await _bake(tester);
      expect(KTvBake.debugBakes, 1);
      final bitmap = tester.state<KTvBakedArtState>(find.byType(KTvBakedArt)).image!;
      expect(bitmap.width, 1920, reason: 'canvas pixels, the screen size');
      expect(bitmap.height, 1080);
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.byType(Image), findsNothing, reason: 'the live artwork is gone');

      // Steady state: not one full-screen opacity / filter / mask layer.
      await tester.pump(const Duration(seconds: 1));
      expect(_offscreenLayers(tester), isEmpty);

      // And it is not baked again while only focus moves.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 400));
      expect(KTvBake.debugBakes, 1);
    });

    testWidgets('shows the live artwork and scrims until the artwork has loaded, then swaps to the bitmap', (
      tester,
    ) async {
      await images(tester);
      final gate = _Gated();
      kTvDetailDebugArtProvider = (_) => gate;
      await _mount(tester, _detail(art: 'a'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.state<KTvBakedArtState>(find.byType(KTvBakedArt)).image, isNull);
      expect(find.byType(Image), findsOneWidget, reason: 'the live artwork');
      expect(KTvBake.debugBakes, 0);

      gate.gate.complete(ImageInfo(image: image.clone()));
      await tester.pump(const Duration(milliseconds: 10));
      await _bake(tester);
      expect(KTvBake.debugBakes, 1);
      expect(tester.state<KTvBakedArtState>(find.byType(KTvBakedArt)).image, isNotNull);
      expect(find.byType(Image), findsNothing, reason: 'the live artwork is gone');
    });

    testWidgets('is replaced when the item changes, and the old bitmap is disposed', (tester) async {
      await images(tester);
      await _mount(tester, _detail(art: 'a'));
      await _bake(tester);
      final state = tester.state<KTvBakedArtState>(find.byType(KTvBakedArt));
      final firstBaked = state.image!;

      await _mount(tester, _detail(art: 'b', id: 'n'));
      // The old bitmap went with the old item; the new one gets its own.
      expect(firstBaked.debugDisposed, isTrue);
      await _bake(tester);
      expect(KTvBake.debugBakes, 2);
      final second = tester.state<KTvBakedArtState>(find.byType(KTvBakedArt)).image!;
      expect(second, isNot(same(firstBaked)));
      expect(second.width, 1920);
    });

    testWidgets('a page with a trailer keeps the live layers', (tester) async {
      await images(tester);
      await _mount(
        tester,
        KinoraTvDetail(
          item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
          client: null,
          backdropPath: 'a',
          playLabel: 'Reproducir',
          onPlay: () {},
          heroTrailerBuilder: (_, _, _) => const SizedBox(key: ValueKey('trailer')),
        ),
      );
      await _bake(tester);
      expect(KTvBake.debugBakes, 0);
      expect(tester.state<KTvBakedArtState>(find.byType(KTvBakedArt)).image, isNull);
      expect(find.byKey(const ValueKey('trailer')), findsOneWidget);
    });

    testWidgets('the autoplay intro reuses the baked backdrop as its still', (tester) async {
      await images(tester);
      final calls = <Object?>[];
      PlayerIntro? seen;
      await _mount(tester, _detail(art: 'a', calls: calls));
      await _bake(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      if (calls.isEmpty) {
        await tester.pump(const Duration(seconds: 2));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump();
      }
      expect(calls, hasLength(1));
      seen = calls.single as PlayerIntro?;
      expect(seen, isNotNull, reason: 'the stills were captured');
      expect(KTvBake.debugBakes, 1, reason: 'the backdrop still is the baked bitmap, not a second render');
    });
  });

  group('the route transition', () {
    testWidgets(
      'a self-revealing route puts no opacity or scale layer around the page, and only fades its cheap parts',
      (tester) async {
        await images(tester);
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          TranslationProvider(
            child: InputModeTracker(
              child: MaterialApp(
                navigatorKey: navKey,
                theme: _theme,
                home: const Scaffold(body: Text('home')),
              ),
            ),
          ),
        );
        unawaited(
          navKey.currentState!.push<void>(
            KTvPageRoute<void>(
              selfRevealing: true,
              builder: (_) => Material(
                type: MaterialType.transparency,
                child: _detail(art: 'a', revealContent: false),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150)); // mid transition
        expect(find.byType(KTvFadeScale), findsNothing);
        expect(find.ancestor(of: find.byType(KinoraTvDetail), matching: find.byType(ScaleTransition)), findsNothing);
        expect(find.ancestor(of: find.byType(KinoraTvDetail), matching: find.byType(FadeTransition)), findsNothing);
        expect(find.byType(KTvRouteRevealScope), findsOneWidget);
        expect(_offscreenLayers(tester), isEmpty, reason: 'no full-page saveLayer while the page lands');
        // The text and buttons are not even built while the route lands.
        expect(find.text('Reproducir'), findsNothing);
        await tester.pumpAndSettle();
        expect(find.byType(KTvRouteRevealScope), findsOneWidget);
      },
    );

    testWidgets('the content fades in over its own small area once revealed', (tester) async {
      await images(tester);
      await _mount(tester, _detail(art: 'a', revealContent: false));
      expect(find.text('Reproducir'), findsNothing);
      await _mount(tester, _detail(art: 'a'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Reproducir'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_offscreenLayers(tester), isEmpty, reason: 'settled: no opacity layer left');
    });

    group('secondary pages (Ver todo, channel, collection, actor, playlist, Settings, Más info, Episodios)', () {
      final navKey = GlobalKey<NavigatorState>();
      final pageInits = <String>[];

      /// A themed app with the platform's own page transition, like the real one on Android.
      Future<void> app(WidgetTester tester, {ThemeData? theme}) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        pageInits.clear();
        await tester.pumpWidget(
          TranslationProvider(
            child: InputModeTracker(
              child: MaterialApp(
                navigatorKey: navKey,
                theme: theme ?? ThemeData(platform: TargetPlatform.android),
                home: const Scaffold(body: Text('home')),
              ),
            ),
          ),
        );
      }

      Widget page() => Scaffold(body: _Probe(pageInits, 'page'));

      /// Pumps 16 ms frames until the route is done; returns the most offscreen layers seen in any frame.
      Future<int> playFrames(WidgetTester tester, {int frames = 40}) async {
        var most = 0;
        for (var i = 0; i < frames; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          most = most > _offscreenLayers(tester).length ? most : _offscreenLayers(tester).length;
        }
        return most;
      }

      testWidgets('control: the stock Android transition does put layers over whole pages', (tester) async {
        await app(tester);
        unawaited(navKey.currentState!.push<void>(MaterialPageRoute<void>(builder: (_) => page())));
        await tester.pump();
        expect(await playFrames(tester), greaterThan(0));
      });

      testWidgets('the TV route: no opacity, scale or filter layer in any frame; the old page is not drawn', (
        tester,
      ) async {
        await app(tester);
        unawaited(navKey.currentState!.push<void>(KTvPageRoute<void>(builder: (_) => page())));
        await tester.pump();
        expect(_offscreenLayers(tester), isEmpty);
        expect(find.text('home'), findsNothing, reason: 'the page below stops painting at once');
        expect(await playFrames(tester), 0);
        expect(pageInits, ['page'], reason: 'one build of the page, never remounted when the cover goes');
      });

      testWidgets('the page appears under a flat black cover that fades out by paint alpha, then leaves', (
        tester,
      ) async {
        await app(tester);
        unawaited(navKey.currentState!.push<void>(KTvPageRoute<void>(builder: (_) => page())));
        await tester.pump();
        double coverAlpha() {
          final boxes = find.descendant(of: find.byType(KTvRouteCover), matching: find.byType(ColoredBox));
          final cover = tester.widgetList<ColoredBox>(boxes).where((b) => b.color.r == 0 && b.color.g == 0);
          return cover.isEmpty ? -1 : cover.last.color.a;
        }

        expect(coverAlpha(), 1, reason: 'the first frame is flat black');
        await tester.pump(const Duration(milliseconds: 90));
        final mid = coverAlpha();
        expect(mid, inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(KTvRouteCover), findsOneWidget);
        expect(
          find.descendant(of: find.byType(KTvRouteCover), matching: find.byType(IgnorePointer)),
          findsNothing,
          reason: 'cover gone',
        );
        expect(find.text('page'), findsOneWidget);
      });

      testWidgets('Back is instant and focus returns to what had it', (tester) async {
        final home = FocusNode(debugLabel: 'home-button');
        final other = FocusNode(debugLabel: 'page-button');
        addTearDown(home.dispose);
        addTearDown(other.dispose);
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            theme: ThemeData(platform: TargetPlatform.android),
            home: Scaffold(
              body: TextButton(focusNode: home, onPressed: () {}, child: const Text('home')),
            ),
          ),
        );
        home.requestFocus();
        await tester.pump();
        expect(home.hasPrimaryFocus, isTrue);

        unawaited(
          navKey.currentState!.push<void>(
            KTvPageRoute<void>(
              builder: (_) => Scaffold(
                body: TextButton(focusNode: other, autofocus: true, onPressed: () {}, child: const Text('page')),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(other.hasPrimaryFocus, isTrue);

        navKey.currentState!.pop();
        await tester.pump();
        await tester.pump();
        expect(find.text('page'), findsNothing, reason: 'gone in the frame after Back');
        expect(find.text('home'), findsOneWidget);
        expect(home.hasPrimaryFocus, isTrue, reason: 'focus restored');
        expect(tester.binding.transientCallbackCount, 0);
      });

      testWidgets('reduced motion: no cover at all', (tester) async {
        await app(tester);
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
          disableAnimations: true,
        );
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        unawaited(navKey.currentState!.push<void>(KTvPageRoute<void>(builder: (_) => page())));
        await tester.pump();
        await tester.pump();
        expect(
          tester.widgetList<ColoredBox>(
            find.descendant(of: find.byType(KTvRouteCover), matching: find.byType(ColoredBox)),
          ),
          isEmpty,
        );
      });

      testWidgets('every secondary TV page uses it: kinoraTvAwareRoute, Settings, Más info and Episodios', (
        tester,
      ) async {
        await app(tester);
        final ctx = navKey.currentContext!;
        expect(kinoraTvAwareRoute<void>(builder: (_) => const SizedBox()), isA<KTvPageRoute<void>>());
        expect(buildSettingsRoute(), isA<KTvPageRoute<void>>());
        final detail = kTvDetailRoute<void>(builder: (_) => const SizedBox());
        expect(detail, isA<KTvPageRoute<void>>());
        expect((detail as KTvPageRoute<void>).transitionDuration, Duration.zero);
        expect(detail.reverseTransitionDuration, Duration.zero);
        expect(ctx, isNotNull);

        debugKinoraTvLookOverride = false;
        expect(kinoraTvAwareRoute<void>(builder: (_) => const SizedBox()), isA<MaterialPageRoute<void>>());
        expect(buildSettingsRoute(), isA<MaterialPageRoute<void>>());
      });

      testWidgets('the title page keeps its own reveal, and the Plezy TV look its old fade', (tester) async {
        final reveal = KTvPageRoute<void>(selfRevealing: true, builder: (_) => const SizedBox());
        expect(reveal.transitionDuration, KTvPageRoute.forward);
        final legacy = KTvPageRoute<void>(legacyFade: true, builder: (_) => const SizedBox());
        expect(legacy.transitionDuration, KTvPageRoute.forward);
        expect(legacy.reverseTransitionDuration, KTvPageRoute.back);
      });
    });
  });

  group('while a film plays (reduced tier)', () {
    final navKey = GlobalKey<NavigatorState>();
    late KTvRouteStack stack;
    late BuildContext playerContext;
    final cache = PaintingBinding.instance.imageCache;

    setUp(() {
      KTvPlayerRelease.debugReset();
      stack = KTvRouteStack();
      cache.maximumSizeBytes = 64 << 20;
      cache.maximumSize = 300;
      cache.clear();
    });

    tearDown(() {
      stack.dispose();
      KTvPerf.debugTightOverride = null;
      KTvPlayerRelease.debugReset();
    });

    Widget art(String name) => KTvBakedArt(
      size: const Size(1920, 1080),
      art: Image(image: _Art(name, image), fit: BoxFit.cover),
    );

    /// Home, then (when [title]) a title page, then the player.
    Future<void> open(WidgetTester tester, {bool title = true}) async {
      await images(tester);
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          navigatorObservers: [stack],
          theme: _theme,
          home: Scaffold(body: art('home')),
        ),
      );
      await _bake(tester);
      if (title) {
        unawaited(
          navKey.currentState!.push<void>(MaterialPageRoute<void>(builder: (_) => Scaffold(body: art('title')))),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await _bake(tester);
      }
      unawaited(
        navKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (context) {
              playerContext = context;
              return const Scaffold(body: Text('player'));
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    List<KTvBakedArtState> bakes(WidgetTester tester) =>
        tester.stateList<KTvBakedArtState>(find.byType(KTvBakedArt, skipOffstage: false)).toList();

    Future<void> fillCache(WidgetTester tester) async {
      final stills = [
        for (var i = 0; i < 5; i++)
          cache.putIfAbsent(
            'still$i',
            () => OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image.clone()))),
          ),
      ];
      expect(stills, hasLength(5));
      expect(cache.currentSize, greaterThanOrEqualTo(5));
    }

    testWidgets(
      'first frame: the cache drops what nothing holds, and the page behind the title page lets go of its bake',
      (tester) async {
        KTvPerf.debugTightOverride = true;
        await open(tester);
        await fillCache(tester);
        final all = bakes(tester);
        expect(all, hasLength(2));
        expect(all.every((b) => b.image != null), isTrue);
        final home = all.first;
        final title = all.last;
        final titleBake = title.image;

        KTvPlayerRelease.enter(playerContext);

        expect(cache.maximumSizeBytes, 16 << 20);
        expect(cache.maximumSize, 100);
        expect(cache.currentSize, 0, reason: 'the entries nothing held are gone');
        expect(home.released, isTrue);
        expect(home.image, isNull);
        expect(title.released, isFalse, reason: 'the page directly under the player stays as it is');
        expect(title.image, same(titleBake));
      },
    );

    testWidgets(
      'Back from the player: limits at once, the page under it unchanged, the released bake again after a moment',
      (tester) async {
        KTvPerf.debugTightOverride = true;
        await open(tester);
        final before = bakes(tester);
        final home = before.first;
        final title = before.last;
        final titleBake = title.image;
        KTvPlayerRelease.enter(playerContext);
        expect(home.released, isTrue);
        final bakesBefore = KTvBake.debugBakes;

        navKey.currentState!.pop();
        KTvPlayerRelease.exit(); // the player screen's dispose
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('player'), findsNothing);
        expect(cache.maximumSizeBytes, 64 << 20, reason: 'restored when the player closes');
        expect(cache.maximumSize, 300);
        expect(find.byType(RawImage), findsOneWidget, reason: 'the title page is drawn at once, from its own bake');
        expect(title.image, same(titleBake));
        expect(KTvBake.debugBakes, bakesBefore, reason: 'nothing was baked again for it');
        expect(home.released, isTrue, reason: 'still waiting');

        await tester.pump(KTvPlayerRelease.restoreDelay);
        await _bake(tester);
        expect(home.released, isFalse);
        expect(home.image, isNotNull);
        expect(KTvBake.debugBakes, bakesBefore + 1);
      },
    );

    testWidgets('played from Home directly: Home is the page under the player and keeps its bake', (tester) async {
      KTvPerf.debugTightOverride = true;
      await open(tester, title: false);
      final home = bakes(tester).single;
      final bitmap = home.image;
      KTvPlayerRelease.enter(playerContext);
      expect(home.released, isFalse);
      expect(home.image, same(bitmap));
      expect(cache.maximumSizeBytes, 16 << 20, reason: 'the cache is still capped');
    });

    testWidgets('next episode: a second first frame before the restore does not bake twice', (tester) async {
      KTvPerf.debugTightOverride = true;
      await open(tester);
      final home = bakes(tester).first;
      KTvPlayerRelease.enter(playerContext);
      KTvPlayerRelease.exit();
      await tester.pump(const Duration(milliseconds: 200));
      KTvPlayerRelease.enter(playerContext);
      await tester.pump(KTvPlayerRelease.restoreDelay * 2);
      expect(home.released, isTrue, reason: 'the second player took over before the restore');
      expect(cache.maximumSizeBytes, 16 << 20);
      KTvPlayerRelease.exit();
      expect(cache.maximumSizeBytes, 64 << 20);
      await tester.pump(KTvPlayerRelease.restoreDelay);
      expect(home.released, isFalse);
    });

    testWidgets('not on the full tier', (tester) async {
      KTvPerf.debugTightOverride = false;
      await open(tester);
      KTvPlayerRelease.enter(playerContext);
      expect(cache.maximumSizeBytes, 64 << 20);
      expect(bakes(tester).every((b) => !b.released && b.image != null), isTrue);
    });
  });

  group('the Home hero', () {
    testWidgets('bakes each slide and crossfades with paint alpha: no offscreen layer in the steady state', (
      tester,
    ) async {
      await images(tester);
      final controller = PageController();
      addTearDown(controller.dispose);
      final index = ValueNotifier<int>(0);
      addTearDown(index.dispose);
      final progress = ValueNotifier<double>(0);
      addTearDown(progress.dispose);
      await _mount(
        tester,
        SizedBox(
          height: 820,
          child: KTvHero(
            itemCount: 3,
            height: 820,
            controller: controller,
            pageIndex: index,
            progress: progress,
            artworkBuilder: (context, i, active, size) => Image(image: _Art('s$i', image), fit: BoxFit.cover),
            pageBuilder: (context, i) => const SizedBox(),
            onPageChanged: (i) => index.value = i,
          ),
        ),
      );
      await _bake(tester);
      // The settled slide and its next neighbour, each one bitmap.
      expect(KTvBake.debugBakes, 2);
      int bakedSlides() =>
          tester.stateList<KTvBakedArtState>(find.byType(KTvBakedArt)).where((state) => state.image != null).length;
      expect(bakedSlides(), 2);
      expect(_offscreenLayers(tester), isEmpty);

      // Mid-swipe: the incoming slide fades over the opaque one by paint alpha, still no layer.
      controller.jumpTo(controller.position.viewportDimension * 0.5);
      await tester.pump();
      expect(_offscreenLayers(tester), isEmpty);
      final fading = tester
          .widgetList<RawImage>(find.byType(RawImage))
          .where((raw) => raw.opacity != null && raw.fit == BoxFit.fill);
      expect(fading, hasLength(1));
      expect(fading.single.opacity!.value, closeTo(0.5, 0.01));

      // Settled on slide 1: slide 0 stays as the outgoing neighbour, slide 2 is baked next.
      controller.jumpTo(controller.position.viewportDimension);
      index.value = 1;
      await tester.pump();
      await _bake(tester);
      expect(KTvBake.debugBakes, 3);
      expect(bakedSlides(), 3);
    });
  });
}
