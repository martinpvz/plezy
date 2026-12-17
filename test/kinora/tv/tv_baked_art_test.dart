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

    testWidgets('the legacy fade + scale route is still what other TV pages get', (tester) async {
      final route = KTvPageRoute<void>(builder: (_) => const SizedBox());
      expect(route.selfRevealing, isFalse);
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
