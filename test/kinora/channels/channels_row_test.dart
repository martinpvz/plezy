import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/channels/channel_logos.dart';
import 'package:plezy/kinora/channels/channel_screen.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/kinora/channels/channel_widgets.dart';
import 'package:plezy/kinora/kinora.dart';
import 'package:plezy/kinora/staged.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/media_image_helper.dart';
import 'package:plezy/widgets/hub_section.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/optimized_media_image.dart';
import 'package:plezy/widgets/row_proximity.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/frame_audit.dart';
import '../../test_helpers/multi_server_fixtures.dart';
import '../../test_helpers/prefs.dart';
import 'channel_fakes.dart';

/// Where the screenshot test writes its PNGs (unset: it renders but writes
/// nothing).
const String _shotsDir = String.fromEnvironment('KINORA_CHANNEL_SHOTS');

/// A Home row that counts how often it is built.
class _CountingRow extends StatelessWidget {
  const _CountingRow(this.label, this.builds);
  final String label;
  final Map<String, int> builds;

  @override
  Widget build(BuildContext context) {
    builds[label] = (builds[label] ?? 0) + 1;
    return SizedBox(height: 120, child: Text(label));
  }
}

class _Libraries extends LibrariesProvider {
  _Libraries(this._list);
  List<MediaLibrary> _list;

  @override
  List<MediaLibrary> get libraries => _list;

  @override
  bool get isLoading => false;

  void replace(List<MediaLibrary> next) {
    _list = next;
    notifyListeners();
  }

  void ping() => notifyListeners();
}

/// The app's assets, held back until [open] completes.
class _GatedBundle extends AssetBundle {
  final Completer<void> open = Completer<void>();

  @override
  Future<ByteData> load(String key) async {
    await open.future;
    return rootBundle.load(key);
  }

  @override
  Future<T> loadStructuredData<T>(String key, Future<T> Function(String value) parser) async =>
      parser(await loadString(key));
}

void main() {
  late FakeChannelServer server;
  late FakeStudioLister lister;
  late KChannelsRepository repository;
  final libraries = [fakeLibrary('1', MediaKind.movie), fakeLibrary('2', MediaKind.show)];

  MediaServerClient? clientFor(String? id) => id == 'srv' ? server : null;

  // As on a device: the logos are held before the first channel is known.
  setUpAll(KChannelLogos.preload);

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    server = FakeChannelServer();
    lister = FakeStudioLister(server);
    repository = KChannelsRepository(studioLister: lister.call, store: MemoryChannelsStore());
  });

  void usePhone(WidgetTester tester) {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  void stockLibrary() {
    server
      ..add('1', MediaKind.movie, studio: 'Netflix', count: 4)
      ..add('1', MediaKind.movie, studio: 'Pixar', count: 30)
      ..add('1', MediaKind.movie, studio: 'Warner Bros. Pictures', count: 6)
      ..add('1', MediaKind.movie, studio: 'A24', count: 2)
      ..add('1', MediaKind.movie, studio: 'Netflix', title: 'Half watched', viewOffsetMs: 1200000)
      ..add('2', MediaKind.show, network: 'Netflix', count: 5)
      ..add('2', MediaKind.show, network: 'Apple TV+', count: 3);
  }

  Widget home(Map<String, int> builds, {Widget? row}) => MaterialApp(
    theme: monoTheme(MonoPalette.dark),
    home: Scaffold(
      backgroundColor: KColors.bg,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _CountingRow('Continue Watching', builds)),
          row ??
              SliverToBoxAdapter(
                child: KChannelsRow(repository: repository, clientFor: clientFor),
              ),
          SliverToBoxAdapter(child: _CountingRow('Recently Added Movies', builds)),
          SliverToBoxAdapter(child: _CountingRow('Recently Added TV', builds)),
        ],
      ),
    ),
  );

  Future<void> load(WidgetTester tester) async {
    await tester.runAsync(() => repository.load(libraries: libraries, clientFor: clientFor));
    await tester.pump();
  }

  test('tile width: phones keep 150 max, tablets scale the ceiling by cardScale', () {
    expect(KChannelsRow.tileWidthFor(412), isNot(greaterThan(150)));
    expect(KChannelsRow.tileWidthFor(1180), 150);
    expect(KChannelsRow.tileWidthFor(1180, tablet: true), 187);
    expect(KChannelsRow.tileWidthFor(412, tablet: true), KChannelsRow.tileWidthFor(412));
  });

  testWidgets('the row takes no space while no channel has three titles', (tester) async {
    usePhone(tester);
    server
      ..add('1', MediaKind.movie, studio: 'Netflix', count: 2)
      ..add('1', MediaKind.movie, studio: 'Studio Ghibli', count: 40);
    await tester.pumpWidget(home({}));
    // Unknown yet: nothing, not even a placeholder.
    expect(tester.getTopLeft(find.text('Recently Added Movies')).dy, 120);

    await load(tester);
    expect(repository.channels.value, isEmpty);
    expect(tester.getTopLeft(find.text('Recently Added Movies')).dy, 120);
    expect(find.byType(KChannelTile), findsNothing);
    expect(find.text('Channels'), findsNothing);
  });

  testWidgets('channels arrive as brand tiles, in poster-card proportions', (tester) async {
    usePhone(tester);
    stockLibrary();
    await tester.pumpWidget(home({}));
    await load(tester);

    expect(find.text('Channels'), findsOneWidget);
    expect(find.text('Your server, sorted by where it comes from'), findsOneWidget);
    // Largest first; A24 (two titles) is left out. Three fit, a fourth peeks.
    expect(repository.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix', 'max', 'appletv']);
    final tiles = tester.widgetList<KChannelTile>(find.byType(KChannelTile)).toList();
    expect(tiles.map((t) => t.summary.channel.id), ['disneyplus', 'netflix', 'max', 'appletv']);

    final size = tester.getSize(find.byType(KChannelTile).first);
    expect(size.height / size.width, closeTo(1.5, 0.02));
    expect(size.width, KChannelsRow.tileWidthFor(412));
    expect(tester.getTopLeft(find.byType(KChannelTile).first).dx, KSpace.screenH);

    // Artwork of one of the user's titles over the top two thirds, fetched at
    // the size it is shown at.
    final disney = find.byType(KChannelTile).first;
    final art = tester.widget<OptimizedMediaImage>(
      find.descendant(of: disney, matching: find.byType(OptimizedMediaImage)),
    );
    expect(art.imageType, ImageType.art);
    expect(art.width, size.width);
    expect(art.height, closeTo(size.height * 2 / 3, 1));
    expect(art.client, same(server));

    // The band below is the brand colour with the logo in white: a bitmap
    // logo held decoded (never at its 1200 px source width) and painted in
    // the tile's own frame, not resolved through the image cache.
    final band = tester.widget<ColoredBox>(find.descendant(of: disney, matching: find.byType(ColoredBox)).first);
    expect(band.color, const Color(0xFF0E1B4D));
    KChannelLogoPainter painterOf(Finder tile) =>
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.descendant(of: tile, matching: find.byType(KChannelLogo)),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as KChannelLogoPainter;
    final logo = painterOf(disney);
    expect(logo.color, const Color(0xFFFFFFFF));
    expect(logo.bitmap, isNotNull);
    expect(logo.bitmap!.width, lessThanOrEqualTo(480));
    expect(
      find.descendant(
        of: find.descendant(of: disney, matching: find.byType(KChannelLogo)),
        matching: find.byType(Image),
      ),
      findsNothing,
    );
    expect(
      tester.getRect(find.descendant(of: disney, matching: find.byType(KChannelLogo))).center.dy,
      greaterThan(tester.getRect(disney).top + size.height * 2 / 3),
    );
    // A vector logo is a tinted picture, held the same way.
    final netflix = painterOf(find.byType(KChannelTile).at(1));
    expect(netflix.vector, isNotNull);
    expect(netflix.color, const Color(0xFFE50914));
    expect(find.descendant(of: find.byType(KChannelTile).at(1), matching: find.byType(SvgPicture)), findsNothing);
  });

  testWidgets('tiles are labelled for screen readers and take D-pad focus', (tester) async {
    usePhone(tester);
    stockLibrary();
    final handle = tester.ensureSemantics();
    final opened = <String>[];
    await tester.pumpWidget(
      home(
        {},
        row: SliverToBoxAdapter(
          child: KChannelsRow(
            repository: repository,
            clientFor: clientFor,
            onOpen: (_, summary) => opened.add(summary.channel.id),
          ),
        ),
      ),
    );
    await load(tester);

    expect(find.bySemanticsLabel('Disney+, 30 titles'), findsOneWidget);
    expect(find.bySemanticsLabel('Netflix, 10 titles'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Disney+, 30 titles')),
      isSemantics(label: 'Disney+, 30 titles', isButton: true, hasTapAction: true),
    );
    final node = Focus.of(tester.element(find.byType(Pressable).first));
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(opened, ['disneyplus']);
    handle.dispose();
  });

  testWidgets('channels arriving, and changing, rebuild no other Home row', (tester) async {
    usePhone(tester);
    stockLibrary();
    final builds = <String, int>{};
    await tester.pumpWidget(home(builds));
    expect(builds, {'Continue Watching': 1, 'Recently Added Movies': 1, 'Recently Added TV': 1});

    await load(tester);
    expect(find.byType(KChannelTile), findsWidgets);
    expect(builds.values, everyElement(1), reason: 'the row appeared on its own');

    server.add('1', MediaKind.movie, studio: 'A24', count: 9);
    await tester.runAsync(() => repository.load(libraries: libraries, clientFor: clientFor, force: true));
    await tester.pump();
    expect(repository.channels.value!.map((c) => c.channel.id), contains('a24'));
    expect(builds.values, everyElement(1), reason: 'the list changed on its own');

    // And the other way round: Home rebuilding does not rebuild the tiles.
    final tile = tester.element(find.byType(KChannelTile).first);
    final before = tile.widget;
    await tester.pumpWidget(home(builds));
    expect(builds.values, everyElement(2));
    expect(identical(tester.element(find.byType(KChannelTile).first), tile), isTrue);
    expect(tile.widget.runtimeType, before.runtimeType);
  });

  testWidgets('far down Home, the row builds its tiles only once it nears the viewport', (tester) async {
    usePhone(tester);
    stockLibrary();
    await load(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: Scaffold(
          backgroundColor: KColors.bg,
          body: CustomScrollView(
            controller: controller,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 6000)),
              SliverProximityRow(
                child: KChannelsRow(repository: repository, clientFor: clientFor),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(KChannelsRow, skipOffstage: false), findsOneWidget);
    expect(find.byType(KChannelTile, skipOffstage: false), findsNothing);
    final height = tester.getSize(find.byType(KChannelsRow, skipOffstage: false)).height;

    controller.jumpTo(6000 - 900);
    await tester.pump();
    await tester.pump();
    expect(find.byType(KChannelTile), findsWidgets);
    expect(tester.getSize(find.byType(KChannelsRow)).height, height, reason: 'the row kept its height');

    // Built once, it stays built when scrolled away again.
    controller.jumpTo(0);
    await tester.pump();
    await tester.pump();
    expect(find.byType(KChannelTile, skipOffstage: false), findsWidgets);
  });

  testWidgets('on Home the sliver waits for the first frames, then follows the libraries only', (tester) async {
    usePhone(tester);
    stockLibrary();
    final servers = testMultiServer(clients: [server]);
    final libs = _Libraries(libraries);
    addTearDown(libs.dispose);
    final hidden = HiddenLibrariesProvider();
    addTearDown(hidden.dispose);
    final builds = <String, int>{};

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MultiServerProvider>.value(value: servers.provider),
          ChangeNotifierProvider<LibrariesProvider>.value(value: libs),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hidden),
        ],
        child: home(builds, row: KChannelsHomeSliver(repository: repository)),
      ),
    );
    // Home's first frame: no request has gone out.
    expect(lister.calls, 0);
    expect(server.queries, isEmpty);

    await tester.pump(KChannelsHomeSliver.startDelay);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.byType(KChannelTile), findsWidgets);
    expect(tester.getTopLeft(find.byType(KChannelsRow)).dy, 120);
    final requests = server.queries.length;

    // A provider notification that changes no library asks nothing.
    libs.ping();
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(server.queries, hasLength(requests));
    expect(lister.calls, 2);

    // Losing a library does: the row follows.
    libs.replace([libraries.last]);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(repository.channels.value!.map((c) => c.channel.id), ['netflix', 'appletv']);
    expect(builds.values, everyElement(1));
  });

  /// How many pixels of [tile]'s logo box are painted in the logo's colour
  /// (white, for the channels used here), in the frame just pumped. Null
  /// when that frame did not paint the tile at all (its route was covered).
  Future<int?> logoPixels(WidgetTester tester, Finder tile) async {
    final boundaryFinder = find.descendant(of: tile, matching: find.byType(RepaintBoundary)).first;
    final boundary = tester.renderObject<RenderRepaintBoundary>(boundaryFinder);
    if (boundary.debugNeedsPaint) return null;
    final logo = tester
        .getRect(find.descendant(of: tile, matching: find.byType(KChannelLogo)))
        .shift(-tester.getTopLeft(boundaryFinder));
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = (await image.toByteData())!;
      var painted = 0;
      for (var y = logo.top.ceil(); y < logo.bottom.floor(); y++) {
        for (var x = logo.left.ceil(); x < logo.right.floor(); x++) {
          final offset = (y * image.width + x) * 4;
          if (data.getUint8(offset) > 200 && data.getUint8(offset + 1) > 200 && data.getUint8(offset + 2) > 200) {
            painted++;
          }
        }
      }
      image.dispose();
      return painted;
    }))!;
  }

  /// Every tile on screen draws its logo from memory: nothing left to resolve.
  void expectLogosHeld(WidgetTester tester) {
    final tiles = find.byType(KChannelTile);
    expect(tiles, findsWidgets);
    for (final element in tiles.evaluate()) {
      final logo = find.descendant(of: find.byWidget(element.widget), matching: find.byType(KChannelLogo));
      final paint = tester.widget<CustomPaint>(find.descendant(of: logo, matching: find.byType(CustomPaint)));
      final painter = paint.painter! as KChannelLogoPainter;
      expect(painter.bitmap ?? painter.vector, isNotNull);
      expect(find.descendant(of: logo, matching: find.byType(Image)), findsNothing);
      expect(find.descendant(of: logo, matching: find.byType(SvgPicture)), findsNothing);
    }
  }

  testWidgets('coming back from a channel, every frame has the logos, whatever the image cache dropped', (
    tester,
  ) async {
    usePhone(tester);
    stockLibrary();
    await tester.pumpWidget(home({}));
    await load(tester);
    final disney = find.byKey(const ValueKey('disneyplus'));
    final max = find.byKey(const ValueKey('max'));
    final before = await logoPixels(tester, disney);
    expect(before, greaterThan(50), reason: 'the Disney+ logo is painted in white');
    expect(await logoPixels(tester, max), greaterThan(50));

    await tester.tap(find.byType(KChannelTile).at(1));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(KChannelScreen), findsOneWidget);

    // The page's wall and shelves pushed everything else out of the cache.
    imageCache
      ..clear()
      ..clearLiveImages();

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    // Every frame of the return, from the first that shows Home again.
    var shown = 0;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(frame == 0 ? Duration.zero : const Duration(milliseconds: 16));
      expectLogosHeld(tester);
      final pixels = await logoPixels(tester, disney);
      if (pixels == null) {
        expect(shown, 0, reason: 'frame $frame: Home is not painted only before it reappears');
        expect(frame, lessThan(2));
        continue;
      }
      shown++;
      expect(pixels, before, reason: 'frame $frame');
      expect(await logoPixels(tester, max), greaterThan(50), reason: 'frame $frame');
    }
    expect(shown, greaterThan(25));
    expect(find.byType(KChannelScreen), findsNothing);
    expect(await logoPixels(tester, disney), before);
  });

  testWidgets('a refreshed list keeps the tiles of the channels that stay, even when they move', (tester) async {
    usePhone(tester);
    stockLibrary();
    await tester.pumpWidget(home({}));
    await load(tester);
    expect(repository.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix', 'max', 'appletv']);
    Element tile(String id) => tester.element(find.byKey(ValueKey(id)));
    final mounted = {
      for (final id in ['disneyplus', 'netflix', 'max']) id: tile(id),
    };

    // Same channels, new counts and artwork.
    server.add('1', MediaKind.movie, studio: 'Pixar', count: 2);
    await tester.runAsync(() => repository.load(libraries: libraries, clientFor: clientFor, force: true));
    await tester.pump();
    for (final MapEntry(key: id, value: element) in mounted.entries) {
      expect(identical(tile(id), element), isTrue, reason: '$id was not remounted');
    }
    expectLogosHeld(tester);

    // Netflix overtakes Disney+: the tiles swap places, none is rebuilt from scratch.
    server.add('1', MediaKind.movie, studio: 'Netflix', count: 40);
    await tester.runAsync(() => repository.load(libraries: libraries, clientFor: clientFor, force: true));
    await tester.pump();
    expect(repository.channels.value!.map((c) => c.channel.id).take(2), ['netflix', 'disneyplus']);
    for (final MapEntry(key: id, value: element) in mounted.entries) {
      expect(identical(tile(id), element), isTrue, reason: '$id kept its tile');
    }
    expectLogosHeld(tester);
    expect(await logoPixels(tester, find.byKey(const ValueKey('disneyplus'))), greaterThan(50));
  });

  testWidgets('the row waits for the logos: no tile is ever shown without one', (tester) async {
    usePhone(tester);
    stockLibrary();
    KChannelLogos.resetForTesting();
    // A cold start whose logo assets take a while to come off disk.
    final assets = _GatedBundle();
    late Future<void> loading;
    await tester.runAsync(() async {
      loading = KChannelLogos.preload(bundle: assets);
    });
    await tester.pumpWidget(home({}));
    await load(tester);
    // Channels are known, the logos are not decoded yet.
    expect(repository.channels.value, isNotEmpty);
    expect(KChannelLogos.ready.value, isFalse);
    expect(find.byType(KChannelTile), findsNothing);

    await tester.runAsync(() {
      assets.open.complete();
      return loading;
    });
    await tester.pump();
    expectLogosHeld(tester);
    expect(await logoPixels(tester, find.byKey(const ValueKey('disneyplus'))), greaterThan(50));
  });

  testWidgets('a tile opens the channel page with its shelves', (tester) async {
    usePhone(tester);
    stockLibrary();
    await tester.pumpWidget(home({}));
    await load(tester);

    await tester.tap(find.byType(KChannelTile).at(1));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(find.byType(KChannelScreen), findsOneWidget);
    final header = find.byType(KChannelHeader);
    expect(
      tester.widget<KChannelLogo>(find.descendant(of: header, matching: find.byType(KChannelLogo))).channel.id,
      'netflix',
    );
    expect(find.descendant(of: header, matching: find.text('10 titles')), findsOneWidget);
    // The wall is the channel's own posters.
    expect(find.descendant(of: header, matching: find.byType(OptimizedMediaImage)), findsWidgets);

    expect(find.text('Recently Added'), findsOneWidget);
    expect(find.text('Continue Watching'), findsOneWidget);
    // Shelves below the fold are not built, nor asked for, until scrolled to.
    expect(find.text('Movies'), findsNothing);
    final hubs = tester.widgetList<HubSection>(find.byType(HubSection, skipOffstage: false)).toList();
    expect(hubs.first.hub.items, hasLength(10));
    expect(hubs[1].hub.items.single.title, startsWith('Half watched'));
    expect(find.byType(MediaCard), findsWidgets);

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -600));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('Movies'), findsOneWidget);
    expect(find.text('TV Shows'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 600));
    await tester.pump();

    // Back, through the glass circle.
    await tester.tap(find.byType(GlassCircle));
    await tester.pumpAndSettle();
    expect(find.byType(KChannelScreen), findsNothing);
    expect(find.byType(KChannelTile), findsWidgets);
  });

  testWidgets('a channel without movies or progress shows only the shelves it has', (tester) async {
    usePhone(tester);
    stockLibrary();
    await tester.runAsync(() => repository.load(libraries: libraries, clientFor: clientFor));
    final apple = repository.channels.value!.firstWhere((c) => c.channel.id == 'appletv');
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: KChannelScreen(summary: apple, repository: repository, clientFor: clientFor),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump();

    expect(find.text('Recently Added'), findsOneWidget);
    expect(find.text('TV Shows'), findsOneWidget);
    expect(find.text('Movies'), findsNothing);
    expect(find.text('Continue Watching'), findsNothing);
  });

  testWidgets('the channel page spreads its poster wall over the frames after its first', (tester) async {
    // The first frame of a pushed page is built and laid out before the page
    // can start to move. The wall's 25 posters in it (an image widget, a
    // provider and a cache lookup each) were most of a 13 ms frame on a
    // phone, measured.
    usePhone(tester);
    stockLibrary();
    await tester.runAsync(() => repository.load(libraries: libraries, clientFor: clientFor));
    final netflix = repository.channels.value!.firstWhere((c) => c.channel.id == 'netflix');
    final wall = find.descendant(
      of: find.byType(KChannelHeader),
      matching: find.byType(OptimizedMediaImage, skipOffstage: false),
      skipOffstage: false,
    );

    final first = await auditFrames(
      () => tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: KChannelScreen(summary: netflix, repository: repository, clientFor: clientFor),
        ),
      ),
    );
    expect(wall, findsNothing, reason: 'the first frame has the wall as placeholders');
    expect(first.built(OptimizedMediaImage), 0, reason: '$first');
    final tiles = find.byType(KStaged, skipOffstage: false).evaluate().length;
    expect(tiles, greaterThanOrEqualTo(20));

    // Then a column of it a frame.
    var frames = 0;
    var built = 0;
    while (built < tiles && frames < 20) {
      await tester.pump(const Duration(milliseconds: 8));
      frames++;
      final now = wall.evaluate().length;
      expect(now - built, inInclusiveRange(1, (tiles / 5).ceil()), reason: 'frame $frames');
      built = now;
    }
    expect(wall, findsNWidgets(tiles));
    expect(frames, inInclusiveRange(5, 6));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('renders the row and a channel page', (tester) async {
    usePhone(tester);
    await tester.runAsync(() => LocaleSettings.setLocale(AppLocale.es));
    await tester.runAsync(_loadFonts);
    server
      ..add('1', MediaKind.movie, studio: 'Netflix', count: 14)
      ..add('1', MediaKind.movie, studio: 'Pixar', count: 30)
      ..add('1', MediaKind.movie, studio: 'Warner Bros. Pictures', count: 22)
      ..add('1', MediaKind.movie, studio: 'Universal Pictures', count: 12)
      ..add('1', MediaKind.movie, studio: 'Amazon MGM Studios', count: 9)
      ..add('1', MediaKind.movie, studio: 'Paramount Pictures', count: 8)
      ..add('1', MediaKind.movie, studio: 'Columbia Pictures', count: 7)
      ..add('1', MediaKind.movie, studio: 'A24', count: 6)
      ..add('1', MediaKind.movie, studio: 'Lionsgate', count: 5)
      ..add('1', MediaKind.movie, studio: 'MUBI', count: 3)
      ..add('1', MediaKind.movie, studio: 'Netflix', title: 'A medias', viewOffsetMs: 1200000)
      ..add('2', MediaKind.show, network: 'Netflix', count: 11)
      ..add('2', MediaKind.show, network: 'Apple TV+', count: 10)
      ..add('2', MediaKind.show, network: 'Crunchyroll', count: 4)
      ..add('2', MediaKind.show, network: 'ViX', count: 4);
    await tester.runAsync(() => repository.load(libraries: libraries, clientFor: clientFor));

    final shot = GlobalKey();
    final servers = testMultiServer(clients: [server]);
    Widget framed(Widget child) => ChangeNotifierProvider<MultiServerProvider>.value(
      value: servers.provider,
      child: RepaintBoundary(
        key: shot,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: monoTheme(MonoPalette.dark), home: child),
      ),
    );

    Future<void> render(Widget page, String name, {Future<void> Function()? arrange}) async {
      // First pass finds which artwork the page asks for; the second paints
      // it from stand-in images (there is no server in a test).
      for (var pass = 0; pass < 2; pass++) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(framed(page));
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
          await tester.pump(const Duration(milliseconds: 120));
          if (pass == 0) await _standInArtwork(tester);
        }
        await arrange?.call();
        if (pass == 0) await _standInArtwork(tester);
      }
      await tester.pump(const Duration(seconds: 1));
      if (_shotsDir.isEmpty) return;
      final boundary = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      Directory(_shotsDir).createSync(recursive: true);
      File('$_shotsDir/$name.png').writeAsBytesSync(bytes!);
    }

    await render(
      Scaffold(
        backgroundColor: KColors.bg,
        body: CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 72)),
            SliverToBoxAdapter(
              child: KChannelsRow(repository: repository, clientFor: clientFor),
            ),
          ],
        ),
      ),
      'channels_row',
    );
    expect(find.text('Canales'), findsOneWidget);
    expect(find.text('Tu servidor, ordenado por servicio de origen'), findsOneWidget);

    await render(
      Scaffold(
        backgroundColor: KColors.bg,
        body: CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 72)),
            SliverToBoxAdapter(
              child: KChannelsRow(repository: repository, clientFor: clientFor),
            ),
          ],
        ),
      ),
      'channels_row_scrolled',
      arrange: () async {
        await tester.drag(find.byType(KChannelTile).first, const Offset(-700, 0));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );

    final netflix = repository.channels.value!.firstWhere((c) => c.channel.id == 'netflix');
    await render(
      KChannelScreen(summary: netflix, repository: repository, clientFor: clientFor),
      'channel_page_netflix',
    );
    expect(find.text('Recién agregado'), findsOneWidget);
    expect(find.text('Continuar viendo'), findsOneWidget);

    final max = repository.channels.value!.firstWhere((c) => c.channel.id == 'max');
    await render(KChannelScreen(summary: max, repository: repository, clientFor: clientFor), 'channel_page_max');
    expect(tester.takeException(), isNull);
  });
}

/// The app's text and icon fonts, so the screenshots show words, not boxes.
Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) return;
    final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }

  await load('Inter', 'assets/fonts/InterVariable.ttf');
  final config = File('.dart_tool/package_config.json');
  if (!config.existsSync()) return;
  final match = RegExp(
    r'"rootUri":\s*"file://([^"]*material_symbols_icons[^"]*)"',
  ).firstMatch(config.readAsStringSync());
  if (match == null) return;
  await load(
    'packages/material_symbols_icons/MaterialSymbolsRounded',
    '${match.group(1)}/lib/fonts/MaterialSymbolsRounded.ttf',
  );
}

/// Puts a generated picture in the image cache under every server artwork key
/// the current page resolved, and decodes the bundled logos.
Future<void> _standInArtwork(WidgetTester tester) async {
  final images = tester.widgetList<Image>(find.byType(Image, skipOffstage: false)).toList();
  for (final image in images) {
    final provider = image.image;
    if (provider is! ResizeImage) continue;
    if (provider.imageProvider is! CachedNetworkImageProvider) {
      // A bundled logo: let its real decode finish.
      final element = tester.element(find.byWidget(image, skipOffstage: false));
      await tester.runAsync(() => precacheImage(provider, element));
      continue;
    }
    final url = (provider.imageProvider as CachedNetworkImageProvider).url;
    final key = await provider.obtainKey(ImageConfiguration.empty);
    imageCache.evict(key);
    final wide = url.contains('/art/');
    final picture = await tester.runAsync(() => _poster(url.hashCode, wide ? 320 : 200, wide ? 180 : 300));
    imageCache.putIfAbsent(key, () => OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: picture!))));
  }
  addTearDown(() {
    imageCache.clear();
    imageCache.clearLiveImages();
  });
}

Future<ui.Image> _poster(int seed, int width, int height) {
  final hue = (seed % 360).toDouble();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [
        HSLColor.fromAHSL(1, hue, 0.55, 0.52).toColor(),
        HSLColor.fromAHSL(1, (hue + 50) % 360, 0.6, 0.18).toColor(),
      ]),
  );
  canvas.drawCircle(
    Offset(width * 0.68, height * 0.34),
    width * 0.3,
    Paint()..color = HSLColor.fromAHSL(0.55, (hue + 25) % 360, 0.7, 0.72).toColor(),
  );
  canvas.drawRect(
    Rect.fromLTWH(width * 0.1, height * 0.78, width * 0.55, height * 0.05),
    Paint()..color = const Color(0xCCFFFFFF),
  );
  return recorder.endRecording().toImage(width, height);
}
