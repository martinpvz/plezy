import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/browse/tv_browse_kit.dart';
import 'package:plezy/kinora/tv/home/tv_home.dart';
import 'package:plezy/kinora/tv/home/tv_rows.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_perf.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/services/device_performance.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/media_image_helper.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

MediaItem _item(String id) => testMediaItem(id: id, title: id, serverId: 's1', year: 2024);

List<MediaHub> _hubs(int count) => [
  for (var i = 0; i < count; i++)
    MediaHub(
      id: 'h$i',
      title: 'Hub $i',
      type: 'movie',
      items: [for (var j = 0; j < 4; j++) _item('H${i}_$j')],
      size: 4,
    ),
];

/// Hosts a [KinoraTvHome] under a parent that can rebuild with the same data,
/// the way the Discover screen does on every provider notification.
class _Host extends StatefulWidget {
  const _Host({super.key, required this.onDeck, required this.hubs, required this.onClient, this.showHero = true});

  final List<MediaItem> onDeck;
  final List<MediaHub> hubs;
  final VoidCallback onClient;
  final bool showHero;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: KTvCanvas(
        child: KinoraTvHome(
          onDeck: widget.onDeck,
          hubs: widget.hubs,
          showHero: widget.showHero,
          clientFor: (_) {
            widget.onClient();
            return null;
          },
          onOpen: (_) {},
          onPlay: (_) {},
          onFocusTopBar: () {},
        ),
      ),
    );
  }
}

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    KTvPerf.debugTightOverride = null;
    TvDetectionService.debugReset();
    DevicePerformance.debugReset();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('push and pop', () {
    testWidgets('a parent rebuild with the same data builds no row, card or hero page again', (tester) async {
      tvScreen(tester);
      var builds = 0;
      final onDeck = [_item('A'), _item('B')];
      final hubs = _hubs(3);
      final hostKey = GlobalKey<_HostState>();
      await tester.pumpWidget(
        MaterialApp(
          home: _Host(key: hostKey, onDeck: onDeck, hubs: hubs, onClient: () => builds++),
        ),
      );
      await tester.pump();
      expect(builds, greaterThan(0));
      final before = builds;

      // A detail page goes over the Home and comes back: the route flips the
      // Home's ticker mode and the focus returns; the Discover screen
      // rebuilds it as the provider notifies.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('detail')))));
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      hostKey.currentState!.rebuild();
      await tester.pump();
      hostKey.currentState!.rebuild();
      await tester.pump();

      expect(builds - before, lessThanOrEqualTo(2), reason: 'rows and the hero are not rebuilt on a pop');
    });

    testWidgets('new data rebuilds only what it changes', (tester) async {
      tvScreen(tester);
      var builds = 0;
      final onDeck = [_item('A')];
      final hubs = _hubs(3);
      await tester.pumpWidget(
        MaterialApp(
          home: _Host(onDeck: onDeck, hubs: hubs, onClient: () => builds++),
        ),
      );
      await tester.pump();
      final before = builds;
      await tester.pumpWidget(
        MaterialApp(
          home: _Host(onDeck: onDeck, hubs: [...hubs.take(2), _hubs(3).last], onClient: () => builds++),
        ),
      );
      await tester.pump();
      expect(builds, greaterThan(before), reason: 'a replaced hub is drawn again');
    });
  });

  group('staged rows', () {
    int rows(WidgetTester tester) => find.byType(KTvCardRow, skipOffstage: false).evaluate().length;

    testWidgets('reduced tier: the first frame builds at most the first rows, then one more per frame', (tester) async {
      tvScreen(tester);
      KTvPerf.debugTightOverride = true;
      await tester.pumpWidget(
        MaterialApp(
          home: _Host(onDeck: const [], hubs: _hubs(10), onClient: () {}, showHero: false),
        ),
      );
      final first = rows(tester);
      expect(first, lessThanOrEqualTo(KTvPerf.initialRows));
      var last = first;
      for (var i = 0; i < 12; i++) {
        await tester.pump();
        final now = rows(tester);
        expect(now - last, lessThanOrEqualTo(KTvPerf.rowsPerFrame));
        last = now;
      }
      expect(last, greaterThan(first), reason: 'the rest of what the cache reaches does arrive');
      expect(last, lessThan(10), reason: 'rows far below stay unbuilt');
    });

    testWidgets('full tier builds what the cache reaches at once', (tester) async {
      tvScreen(tester);
      KTvPerf.debugTightOverride = false;
      await tester.pumpWidget(
        MaterialApp(
          home: _Host(onDeck: const [], hubs: _hubs(10), onClient: () {}, showHero: false),
        ),
      );
      expect(rows(tester), greaterThan(KTvPerf.initialRows));
    });

    testWidgets('a grid builds its rows over frames and reaches a cell that is not built yet', (tester) async {
      tvScreen(tester);
      KTvPerf.debugTightOverride = true;
      final gridKey = GlobalKey<KTvFocusGridState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KTvCanvas(
              child: KTvFocusGrid(
                key: gridKey,
                itemCount: 120,
                columns: 6,
                cellHeight: 100,
                onTopBoundary: () {},
                itemBuilder: (context, index, node) => Focus(
                  focusNode: node,
                  child: SizedBox(key: ValueKey('c$index')),
                ),
              ),
            ),
          ),
        ),
      );
      int cells() => find
          .byWidgetPredicate(
            (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('c'),
            skipOffstage: false,
          )
          .evaluate()
          .length;
      expect(cells(), lessThanOrEqualTo(12));
      await tester.pump();
      expect(cells(), lessThanOrEqualTo(18));
      expect(gridKey.currentState!.focusInitial(), isTrue);
    });
  });

  group('cache extents and image cache on the reduced tier', () {
    testWidgets('the Home keeps about a row ahead instead of 1500 px', (tester) async {
      tvScreen(tester);
      KTvPerf.debugTightOverride = true;
      await tester.pumpWidget(
        MaterialApp(
          home: _Host(onDeck: [_item('A')], hubs: _hubs(3), onClient: () {}),
        ),
      );
      final scroll = tester.widget<CustomScrollView>(
        find.descendant(of: find.byType(KinoraTvHome), matching: find.byType(CustomScrollView)).first,
      );
      expect(scroll.scrollCacheExtent!.style, CacheExtentStyle.pixel);
      expect(scroll.scrollCacheExtent!.value, inInclusiveRange(400, 600));

      KTvPerf.debugTightOverride = false;
      await tester.pumpWidget(
        MaterialApp(
          home: _Host(onDeck: [_item('A')], hubs: _hubs(3), onClient: () {}),
        ),
      );
      final full = tester.widget<CustomScrollView>(
        find.descendant(of: find.byType(KinoraTvHome), matching: find.byType(CustomScrollView)).first,
      );
      expect(full.scrollCacheExtent!.value, 1500);
    });

    testWidgets('the TV image cache is 60-80 MB on the reduced tier', (tester) async {
      PlatformDetector.debugSetIsDesktopOSOverride(false);
      addTearDown(() => PlatformDetector.debugSetIsDesktopOSOverride(null));
      DevicePerformance.debugReset(autoReduced: true);
      final cache = PaintingBinding.instance.imageCache;
      final bytes = cache.maximumSizeBytes;
      final size = cache.maximumSize;
      addTearDown(() {
        cache.maximumSizeBytes = bytes;
        cache.maximumSize = size;
      });
      DevicePerformance.applyImageCacheBudget();
      expect(cache.maximumSizeBytes, inInclusiveRange(60 << 20, 80 << 20));
      expect(cache.maximumSize, DevicePerformance.tvReducedImageCacheEntries);
    });
  });

  group('decode sizes on the reduced tier', () {
    test('a 1080p TV decodes cards at about their own size, never a 2x floor', () {
      DevicePerformance.debugReset(autoReduced: true);
      // The canvas reports the real density: 1.0 at 1080p.
      const dpr = MediaImageHelper.tvReducedMinDpr;
      (int, int) decode(double w, double h, ImageType type) => MediaImageHelper.getMemCacheDimensions(
        displayWidth: (w * dpr).round(),
        displayHeight: (h * dpr).round(),
        imageType: type,
      );

      final (pw, ph) = decode(KTv.rowPosterW, KTv.rowPosterH, ImageType.poster);
      expect(pw, lessThanOrEqualTo(KTv.rowPosterW * 1.25 + 40));
      expect(ph, lessThanOrEqualTo(KTv.rowPosterH * 1.25 + 60));

      final (ww, wh) = decode(KTv.rowWideW, KTv.rowWideH, ImageType.art);
      expect(ww, lessThanOrEqualTo(KTv.rowWideW * 1.25 + 40));
      expect(wh, lessThanOrEqualTo(KTv.rowWideH * 1.25 + 60));

      // Hero and followed backdrops stay under the screen.
      final (hw, hh) = decode(KTv.designWidth, KTv.heroHeight, ImageType.art);
      expect(hw, lessThanOrEqualTo(1920));
      expect(hh, lessThanOrEqualTo(1080));

      // Cast and profile circles are small.
      final (aw, ah) = decode(128, 128, ImageType.avatar);
      expect(aw, lessThanOrEqualTo(240));
      expect(ah, lessThanOrEqualTo(240));
    });

    testWidgets('the artwork density floor drops from 2x to 1.25x on a reduced Kinora TV only', (tester) async {
      double? seen;
      Future<void> read() async {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1),
            child: Builder(
              builder: (context) {
                seen = MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.art);
                return const SizedBox();
              },
            ),
          ),
        );
      }

      DevicePerformance.debugReset(autoReduced: true);
      await read();
      expect(seen, MediaImageHelper.tvReducedMinDpr);
      DevicePerformance.debugReset(autoReduced: false);
      await read();
      expect(seen, greaterThanOrEqualTo(2));
      DevicePerformance.debugReset(autoReduced: true);
      debugKinoraTvLookOverride = false; // Plezy's own TV UI keeps #2020's floor
      await read();
      expect(seen, 2);
    });
  });
}
