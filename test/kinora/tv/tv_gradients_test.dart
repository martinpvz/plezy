import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/home/card_overlays.dart';
import 'package:plezy/kinora/splash/kinora_launch_reveal.dart';
import 'package:plezy/kinora/tv/browse/tv_media_grid_page.dart';
import 'package:plezy/kinora/tv/onboarding/tv_profile_picker.dart';
import 'package:plezy/kinora/tv/tv_baked_art.dart';
import 'package:plezy/kinora/tv/tv_baked_gradient.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/rasterized_gradient.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

class _Profiles extends ChangeNotifier implements ActiveProfileProvider {
  _Profiles(this.profiles);

  @override
  final List<Profile> profiles;

  @override
  String? get activeId => profiles.first.id;

  @override
  Map<String, Connection> get connectionsById => const {};

  @override
  String? avatarUrlFor(String profileId) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Art extends ImageProvider<_Art> {
  _Art(this.image);

  final ui.Image image;

  @override
  Future<_Art> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_Art>(this);

  @override
  ImageStreamCompleter loadImage(_Art key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone())));
}

/// Live, big (over [minArea] px²) gradient boxes in the tree.
List<RenderDecoratedBox> _liveGradients(WidgetTester tester, {double minArea = 0}) => [
  for (final e in find.byType(DecoratedBox, skipOffstage: false).evaluate())
    if (e.renderObject case final RenderDecoratedBox box)
      if (box.decoration is BoxDecoration &&
          (box.decoration as BoxDecoration).gradient != null &&
          box.hasSize &&
          box.size.width * box.size.height > minArea)
        box,
];

final _key = GlobalKey();

/// [child] drawn at [size], read back as RGBA.
Future<Uint8List> _capture(WidgetTester tester, Widget child, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _key,
          child: SizedBox.fromSize(size: size, child: child),
        ),
      ),
    ),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pump();
  return (await tester.runAsync(() async {
    final boundary = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    return bytes;
  }))!;
}

/// (mean, max) absolute error per channel, 0-255.
(double, int) _diff(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var sum = 0, max = 0;
  for (var i = 0; i < a.length; i += 4) {
    for (var c = 0; c < 3; c++) {
      final d = (a[i + c] - b[i + c]).abs();
      sum += d;
      if (d > max) max = d;
    }
  }
  return (sum / (a.length / 4 * 3), max);
}

const _base = ColoredBox(color: Color(0xFFB4B0A8));

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    KinoraLaunchReveal.debugReset();
    KTvBakedGradient.debugClear();
    KTvBake.debugBakes = 0;
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    kTvGridDebugArtProvider = null;
    TvDetectionService.debugReset();
  });

  group('profile picker radial', () {
    testWidgets('the baked glow matches the live radial (mean < 0.5, max <= 2 of 255)', (tester) async {
      const size = Size(1920, 1080);
      final live = await _capture(
        tester,
        const DecoratedBox(decoration: BoxDecoration(gradient: kTvProfilePickerGlow)),
        size,
      );
      final baked = await _capture(tester, const KTvBakedGradient(gradient: kTvProfilePickerGlow), size);
      expect(KTvBakedGradient.debugBakes, 1);
      final (mean, max) = _diff(live, baked);
      expect(mean, lessThan(0.5));
      expect(max, lessThanOrEqualTo(2));
    });

    testWidgets('the picker holds no live gradient, and bakes once however often it repaints', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final owner = Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026));
      Future<void> mount() async {
        await tester.pumpWidget(
          MaterialApp(
            home: KTvProfilePicker(
              provider: _Profiles([owner]),
              loading: false,
              switchingId: null,
              canGoBack: false,
              onBack: () {},
              onSelect: (_) {},
              onAdd: () {},
              actionsFor: (_) => const [],
              emptyState: const SizedBox(),
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pump(const Duration(milliseconds: 100));
      }

      await mount();
      expect(find.byType(KTvBakedGradient), findsOneWidget);
      expect(_liveGradients(tester, minArea: 100000), isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await mount();
      expect(KTvBakedGradient.debugBakes, 1);
    });
  });

  group('header of Ver todo / collection', () {
    Widget page() => MaterialApp(
      home: KTvMediaGridPage(
        title: 'Colección',
        subtitle: '4 elementos',
        backdropPath: '/art',
        itemCount: 4,
        itemAt: (i) => testMediaItem(id: 'c$i', title: 'Col $i', serverId: 's1'),
        clientFor: (_) => null,
        onOpenIndex: (_, _) {},
        onBack: () {},
      ),
    );

    testWidgets('artwork and scrim are one bake and one draw: no live gradient over 0.5 MP', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final art = (await tester.runAsync(() => createTestImage(width: 64, height: 36)))!;
      addTearDown(art.dispose);
      kTvGridDebugArtProvider = (_) => _Art(art);
      await tester.pumpWidget(page());
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      expect(KTvBake.debugBakes, 1);
      expect(find.byType(KTvBakedArt), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);
      expect(_liveGradients(tester, minArea: 500000), isEmpty);
      // And it stays one bake while only focus moves.
      await tester.pump(const Duration(seconds: 1));
      expect(KTvBake.debugBakes, 1);
    });

    testWidgets('the bake matches the live image + gradient (mean < 0.5, max <= 2 of 255)', (tester) async {
      const size = Size(1920, 520);
      final art = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 1280, 347),
          Paint()
            ..shader = ui.Gradient.linear(Offset.zero, const Offset(1280, 347), const [
              Color(0xFF3060A0),
              Color(0xFFE0C080),
            ]),
        );
        canvas.drawCircle(const Offset(800, 150), 90, Paint()..color = const Color(0xFFC03030));
        return recorder.endRecording().toImage(1280, 347);
      }))!;
      addTearDown(art.dispose);
      const scrim = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x99000000), Color(0x73000000), Color(0xFF000000)],
        stops: [0, 0.55, 1],
      );
      final live = await _capture(
        tester,
        Stack(
          fit: StackFit.expand,
          children: [
            RawImage(image: art, fit: BoxFit.cover),
            const DecoratedBox(decoration: BoxDecoration(gradient: scrim)),
          ],
        ),
        size,
      );
      final baked = (await tester.runAsync(
        () => KTvBake.render(source: art, logical: size, ratio: 1, scrims: const [KTvScrim(scrim)]),
      ))!;
      addTearDown(baked.dispose);
      final bakedBytes = await _capture(tester, RawImage(image: baked, fit: BoxFit.fill), size);
      final (mean, max) = _diff(live, bakedBytes);
      expect(mean, lessThan(0.5));
      expect(max, lessThanOrEqualTo(2));
    });
  });

  group('strips for the straight gradients', () {
    const featured = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x18000000), Color(0x00000000), Color(0x40000000)],
      stops: [0.0, 0.45, 1.0],
    );
    const card = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x00000000), Color(0x00000000), Color(0x66000000), Color(0xB3000000)],
      stops: [0, 0.42, 0.72, 1],
    );

    for (final (name, gradient, size) in [
      ('featured collection', featured, const Size(1872, 560)),
      ('continue card', card, const Size(420, 236)),
    ]) {
      testWidgets('$name: the strip matches the live gradient (mean < 0.5, max <= 2 of 255)', (tester) async {
        await tester.runAsync(() => RasterizedGradient.prebake(gradient));
        final live = await _capture(
          tester,
          Stack(
            fit: StackFit.expand,
            children: [
              _base,
              DecoratedBox(decoration: BoxDecoration(gradient: gradient)),
            ],
          ),
          size,
        );
        final strip = await _capture(
          tester,
          Stack(
            fit: StackFit.expand,
            children: [
              _base,
              RasterizedGradient(gradient: gradient),
            ],
          ),
          size,
        );
        final (mean, max) = _diff(live, strip);
        expect(mean, lessThan(0.5));
        expect(max, lessThanOrEqualTo(2));
      });
    }
  });

  group('Continue Watching cards', () {
    final item = testMediaItem(
      id: 'm',
      kind: MediaKind.movie,
      title: 'Fjord',
      durationMs: 90 * 60000,
      viewOffsetMs: 600000,
    );
    Widget card() => MaterialApp(
      home: SizedBox(width: 420, height: 236, child: KContinueCardOverlay(item: item, scale: 1.4)),
    );

    testWidgets('on a TV the scrim is a strip, not a live gradient', (tester) async {
      await tester.pumpWidget(card());
      expect(find.byType(RasterizedGradient), findsOneWidget);
      expect(_liveGradients(tester), isEmpty);
    });

    testWidgets('on a phone it stays the plain gradient', (tester) async {
      debugKinoraTvLookOverride = null;
      TvDetectionService.debugReset();
      await tester.pumpWidget(card());
      expect(find.byType(RasterizedGradient), findsNothing);
      expect(_liveGradients(tester), hasLength(1));
    });
  });
}
