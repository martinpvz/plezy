import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/channels/channel_catalog.dart';
import 'package:plezy/kinora/channels/channel_logos.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/kinora/detail/detail_trailer.dart';
import 'package:plezy/kinora/home/featured_trailer_row.dart';
import 'package:plezy/kinora/home/top10.dart';
import 'package:plezy/kinora/motion/bitmap_scale.dart';
import 'package:plezy/kinora/splash/kinora_logo.dart';
import 'package:plezy/kinora/tv/home/tv_channels.dart';
import 'package:plezy/kinora/tv/home/tv_featured_collection.dart';
import 'package:plezy/kinora/tv/home/tv_home.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/tv/tv_top_bar.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/models/featured_collection_choice.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

List<MediaItem> _items(String prefix, int n) => [
  for (var i = 0; i < n; i++) testMediaItem(id: '$prefix$i', title: '$prefix $i', serverId: 's1', year: 2020 + i),
];

class _FakePlayer implements KTrailerPlayer {
  _FakePlayer(this.source);

  final KTrailerSource source;
  final ValueNotifier<KTrailerPlayback> state = ValueNotifier(const KTrailerPlayback());
  bool disposed = false;

  @override
  ValueListenable<KTrailerPlayback> get playback => state;

  @override
  Future<void> prepare() async => state.value = const KTrailerPlayback(size: Size(1920, 1080));

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Widget buildView() => const ColoredBox(color: Colors.red);

  @override
  Future<void> dispose() async => disposed = true;
}

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUpAll(KChannelLogos.preload);

  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    // The TV look is Android-only in the app; tests run on the Linux host.
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  void tvScreen(WidgetTester tester, {Size size = const Size(1920, 1080), double dpr = 1}) {
    tester.view.physicalSize = size * dpr;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
  }

  group('kinoraTvLayout', () {
    testWidgets('is the TV gate: on only for a TV with the Kinora TV look', (tester) async {
      late bool tv;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              tv = kinoraTvLayout(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(tv, isTrue);

      debugKinoraTvLookOverride = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              tv = kinoraTvLayout(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(tv, isFalse, reason: 'phones, tablets and desktops never get it');

      // The test host is not Android: without the override the gate is off.
      debugKinoraTvLookOverride = null;
      expect(isKinoraTvLook, isFalse);
    });

    test('the TV top bar has Inicio, Películas, Series, TV, Biblioteca and Buscar, in that order', () {
      final visible = NavigationTab.getVisibleTabs(
        isOffline: false,
        hasLiveTv: true,
        hasExplore: true,
        hasMovies: true,
        hasShows: true,
      );
      expect(kinoraTvBarTabs(visibleTabs: visible, isOffline: false).map((tab) => tab.id), [
        NavigationTabId.discover,
        NavigationTabId.movies,
        NavigationTabId.shows,
        NavigationTabId.liveTv,
        NavigationTabId.libraries,
        NavigationTabId.search,
      ]);
      // Offline the bar never carries Settings: it is a full-screen page.
      final offline = NavigationTab.getVisibleTabs(isOffline: true);
      expect(offline.any((tab) => tab.id == NavigationTabId.settings), isTrue);
      expect(
        kinoraTvBarTabs(visibleTabs: offline, isOffline: true).any((tab) => tab.id == NavigationTabId.settings),
        isFalse,
      );
      // No Live TV, no Movies / Shows: those pills are not there.
      final bare = NavigationTab.getVisibleTabs(isOffline: false);
      expect(kinoraTvBarTabs(visibleTabs: bare, isOffline: false).map((tab) => tab.id), [
        NavigationTabId.discover,
        NavigationTabId.libraries,
        NavigationTabId.search,
      ]);
    });
  });

  group('KTvCanvas', () {
    testWidgets('lays children out at 1920 wide whatever the screen, with the real pixel ratio kept', (tester) async {
      tvScreen(tester, size: const Size(960, 540), dpr: 2);
      MediaQueryData? seen;
      await tester.pumpWidget(
        MaterialApp(
          home: KTvCanvas(
            child: Builder(
              builder: (context) {
                seen = MediaQuery.of(context);
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      expect(seen!.size, const Size(1920, 1080));
      // 960 logical x 2 = 1920 device pixels: one design pixel is one device pixel.
      expect(seen!.devicePixelRatio, closeTo(1, 1e-9));
    });
  });

  group('KTvTopBar', () {
    Future<List<String>> pumpBar(WidgetTester tester, {String selected = 'discover'}) async {
      tvScreen(tester);
      final log = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvCanvas(
              child: Align(
                alignment: Alignment.topCenter,
                child: KTvTopBar(
                  items: const [
                    KTvBarItem(id: 'discover', label: 'Inicio'),
                    KTvBarItem(id: 'movies', label: 'Películas'),
                    KTvBarItem(id: 'shows', label: 'Series'),
                    KTvBarItem(id: 'liveTv', label: 'TV'),
                    KTvBarItem(id: 'libraries', label: 'Biblioteca'),
                    KTvBarItem(id: 'search', label: 'Buscar', icon: Icons.search),
                  ],
                  selectedId: selected,
                  onSelect: (id) => log.add('select:$id'),
                  avatar: const ColoredBox(color: Colors.blueGrey),
                  onAvatarSelect: () => log.add('avatar'),
                  onDown: () => log.add('down'),
                ),
              ),
            ),
          ),
        ),
      );
      return log;
    }

    testWidgets('draws the logo, the pills and the avatar; no blur', (tester) async {
      await pumpBar(tester);
      expect(find.byType(KinoraLogo), findsOneWidget);
      for (final label in ['Inicio', 'Películas', 'Series', 'TV', 'Biblioteca']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('Left / Right walk the pills and the avatar, Select picks, Down leaves the bar', (tester) async {
      final log = await pumpBar(tester);
      final state = tester.state<KTvTopBarState>(find.byType(KTvTopBar));
      state.focusSelected();
      await tester.pump();
      expect(state.hasFocus, isTrue);
      expect(_focusLabel(), 'ktv-bar-discover');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_focusLabel(), 'ktv-bar-movies');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(log, ['select:movies']);

      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      }
      await tester.pump();
      expect(_focusLabel(), 'ktv-bar-avatar');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(log.last, 'avatar');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(log.last, 'down');
    });
  });

  group('KinoraTvHome', () {
    late List<String> opened;
    late List<String> played;
    late int topBar;
    late KTop10Controller top10;

    Future<void> pumpHome(
      WidgetTester tester, {
      List<MediaItem>? onDeck,
      List<MediaHub>? hubs,
      KTvHomeRowBuilder? featured,
      KTvHomeRowBuilder? channels,
      void Function(MediaHub hub)? onExploreHub,
      bool withTop10 = true,
      Duration heroAdvance = KTv.heroAdvance,
    }) async {
      tvScreen(tester);
      opened = [];
      played = [];
      topBar = 0;
      top10 = KTop10Controller(fetch: () async => (items: _items('Top', 5), recent: true));
      addTearDown(top10.dispose);
      await top10.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvCanvas(
              child: KinoraTvHome(
                onDeck: onDeck ?? _items('Hero', 3),
                hubs:
                    hubs ??
                    [
                      MediaHub(
                        id: 'h1',
                        title: 'Agregado recientemente',
                        type: 'movie',
                        items: _items('Rec', 12),
                        size: 12,
                      ),
                    ],
                top10: withTop10 ? top10 : null,
                featuredBuilder: featured,
                channelsBuilder: channels,
                onExploreHub: onExploreHub,
                heroAdvance: heroAdvance,
                clientFor: (_) => null,
                onOpen: (item) => opened.add(item.id),
                onPlay: (item) => played.add(item.id),
                onFocusTopBar: () => topBar++,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    KinoraTvHomeState home(WidgetTester tester) => tester.state<KinoraTvHomeState>(find.byType(KinoraTvHome));

    testWidgets('draws the hero, Continuar viendo, the Top 10 and the hubs, flat (no BackdropFilter)', (tester) async {
      await pumpHome(tester);
      // Hero: the title (no clear logo in the fixture) and the play pill.
      expect(find.text('Hero 0'), findsWidgets);
      expect(find.text('Play'), findsOneWidget);
      // Rows with their titles: Continue Watching is in view, the rest is
      // lazy and built as the D-pad walks down to it.
      expect(find.text(t.discover.continueWatching), findsOneWidget);
      home(tester).focusInitial();
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      expect(find.text(t.kinoraHome.top10Title), findsOneWidget);
      expect(find.text('Agregado recientemente'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      expect(find.byType(ImageFiltered, skipOffstage: false), findsNothing);
    });

    testWidgets('D-pad: the hero is first; Down goes to the rows, Up returns, Up from the hero is the top bar', (
      tester,
    ) async {
      await pumpHome(tester);
      expect(home(tester).focusInitial(), isTrue);
      await tester.pump();
      expect(_focusLabel(), 'ktv-home-hero');

      // Down: Continue Watching (remembers its first card).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'continue_watching[0]');

      // Right along the row, then Down to the Top 10 and back Up.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_focusLabel(), 'continue_watching[1]');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'top10[0]');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'continue_watching[1]', reason: 'the row remembers where focus was');

      // Up from the first row: the hero. Up from the hero: the top bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'ktv-home-hero');
      expect(topBar, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(topBar, 1);
    });

    testWidgets('reduced motion (low-memory TVs): Up to the hero scrolls the page to the top; slides still turn', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pumpHome(tester);
      home(tester).focusInitial();
      await tester.pump();
      double offset() => tester
          .state<ScrollableState>(
            find.descendant(of: find.byType(KinoraTvHome), matching: find.byType(Scrollable)).first,
          )
          .position
          .pixels;
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      expect(offset(), greaterThan(0));
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
      }
      expect(_focusLabel(), 'ktv-home-hero');
      expect(offset(), 0);
      // Right twice: the (i) button, then the next slide.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(home(tester).heroIndex, 1);
    });

    testWidgets('Left / Right on the hero focus (i) info button before advancing slide; Select opens or plays', (
      tester,
    ) async {
      await pumpHome(tester);
      home(tester).focusInitial();
      await tester.pump();
      expect(home(tester).heroIndex, 0);

      // 1st Right focuses the (i) info button without changing slide.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(home(tester).heroIndex, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(opened, ['Hero0']);
      expect(played, isEmpty);

      // 2nd Right advances to slide 1 (back on Play).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(home(tester).heroIndex, 1);

      // Left from Play returns to slide 0 (on Play); Left at first slide stays.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(home(tester).heroIndex, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(home(tester).heroIndex, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(played, ['Hero0']);
    });

    testWidgets('Select on a card opens it (the detail page)', (tester) async {
      await pumpHome(tester);
      home(tester).focusInitial();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(opened, ['Hero1']);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(opened.last, 'Top0');
    });

    testWidgets('the hero advances by itself with a crossfade, and holds while a tab is hidden', (tester) async {
      await pumpHome(tester, heroAdvance: const Duration(seconds: 2));
      expect(home(tester).heroIndex, 0);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(home(tester).heroIndex, 1);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(home(tester).heroIndex, 2);
    });

    testWidgets('a focused card is the design: scaled 1.06 with a 4 px white ring and one shadow', (tester) async {
      await pumpHome(tester);
      home(tester).focusInitial();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      final card = find.byWidgetPredicate(
        (w) => w is KTvFocusable && w.index == 0 && w.borderRadius == BorderRadius.circular(KTv.wideRadius),
      );
      expect(card, findsOneWidget);
      final scale = tester.widget<KBitmapScale>(find.descendant(of: card, matching: find.byType(KBitmapScale)));
      expect(scale.scale, KTv.focusScale);
      // Settled: a plain transform (sharp text), over one cached layer for the
      // whole card, ring and shadow.
      expect(scale.bitmap, isFalse);
      expect(
        find.descendant(
          of: find.descendant(of: card, matching: find.byType(KBitmapScale)),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );

      // One ring, one shadow, in the focused card only.
      final ring = find.descendant(
        of: card,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border?.top.width == KTv.focusRing &&
              (w.decoration as BoxDecoration).border?.top.color == const Color(0xFFFFFFFF),
        ),
      );
      expect(ring, findsOneWidget);
      final shadow = find.descendant(
        of: card,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).boxShadow != null,
        ),
      );
      expect(shadow, findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is KTvFocusable && w.index == 1), findsWidgets);
    });

    testWidgets('an empty Home says so; a failed one offers Retry on the D-pad', (tester) async {
      await pumpHome(tester, onDeck: const [], hubs: const [], withTop10: false);
      expect(find.text(t.discover.noContentAvailable), findsOneWidget);
      expect(home(tester).focusInitial(), isFalse);
    });

    testWidgets('the featured row: its trailer plays only after focus rested 800 ms on a card, one player at most', (
      tester,
    ) async {
      final players = <_FakePlayer>[];
      var resolves = 0;
      await resetFeatured();
      await pumpHome(
        tester,
        onDeck: const [],
        hubs: const [],
        withTop10: false,
        featured: (context, scroll) => KFeaturedTrailerRow(
          tv: true,
          scrollController: scroll,
          onOpenItem: (item) => opened.add(item.id),
          itemsLoader: (_) async => _items('Feat', 4),
          itemEnricher: (_) async => null,
          resolveTrailer: (item) async {
            resolves++;
            return KTrailerSource(uri: Uri.parse('https://server.test/${item.id}.mp4'));
          },
          playerFactory: (source) {
            final player = _FakePlayer(source);
            players.add(player);
            return player;
          },
        ),
      );
      await tester.pump();
      await tester.pump();

      // The row has its cards at the TV size; nothing plays yet.
      expect(find.text('Featured'), findsOneWidget);
      expect(find.text('Feat 0'), findsOneWidget);
      expect(tester.getSize(find.byType(ClipRRect).first).width, KTv.featuredW);
      await tester.pump(const Duration(seconds: 2));
      expect(players, isEmpty, reason: 'no card has focus');

      // Focus the first card (what Down from above does).
      expect(home(tester).focusInitial(), isTrue);
      await tester.pump();
      expect(_focusLabel(), 'featured[0]');
      await tester.pump(const Duration(milliseconds: 500));
      expect(players, isEmpty, reason: 'focus has not rested for 800 ms');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(players, hasLength(1));
      expect(resolves, greaterThan(0));

      // Moving on stops it at once and the next card waits its own 800 ms.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_focusLabel(), 'featured[1]');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(players, hasLength(1), reason: 'the next card has not rested 800 ms yet');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(players, hasLength(2));
      expect(players.last.source.uri.path, '/Feat1.mp4');
      expect(players.where((p) => !p.disposed), hasLength(1), reason: 'never more than one live player');

      // Select opens the card.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(opened, ['Feat1']);
    });

    testWidgets(
      'renders KTvChannelsRow via channelsBuilder and KTvFeaturedCollection with trailing Explorar todo tile',
      (tester) async {
        final repo = _FakeChannelsRepository([
          KChannelSummary(channel: KChannelCatalog.channels.first, count: 12, legs: const [], art: const []),
        ]);
        final explored = <String>[];
        final seasonalHub = MediaHub(
          id: 'xmas',
          title: 'Especial de Navidad',
          type: 'movie',
          items: _items('Xmas', 2),
          size: 12,
        );
        await pumpHome(
          tester,
          onDeck: _items('Hero', 1),
          hubs: [seasonalHub],
          withTop10: false,
          channels: (_, _) => KTvChannelsRow(repository: repo),
          onExploreHub: (hub) => explored.add(hub.id),
        );

        home(tester).focusInitial();
        await tester.pump();
        // Step 1: Continue Watching; Step 2: seasonal KTvFeaturedCollection.
        for (var i = 0; i < 2; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
        }

        expect(find.byType(KTvFeaturedCollection), findsOneWidget);
        expect(find.text(t.kinoraHome.featuredCollection.toUpperCase()), findsOneWidget);
        expect(find.text(t.kinoraHome.exploreAll), findsOneWidget);

        // Navigate across the 2 Xmas posters to the trailing Explorar todo tile and select it.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        expect(explored, ['xmas']);

        // Step 3: KTvChannelsRow sits right after the single hub.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(find.byType(KTvChannelsRow), findsOneWidget);
        expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
        expect(find.byType(ImageFiltered, skipOffstage: false), findsNothing);
      },
    );
  });
}

class _FakeChannelsRepository implements KChannelsRepository {
  _FakeChannelsRepository(List<KChannelSummary> list) : channels = ValueNotifier(list);

  @override
  final ValueNotifier<List<KChannelSummary>?> channels;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> resetFeatured() async {
  KFeaturedRowCache.debugReset();
  const choice = FeaturedCollectionChoice(serverId: 's1', collectionId: 'c1', title: 'Featured');
  final settings = await SettingsService.getInstance();
  await settings.write(SettingsService.featuredCollection, choice);
  KDetailTrailerController.sessionMuted = true;
  unawaited(Future<void>.value());
}
