import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/top10.dart';
import 'package:plezy/kinora/tv/browse/tv_library_page.dart';
import 'package:plezy/kinora/tv/home/tv_home.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/tv/tv_top_bar.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

/// The vertical D-pad route of the TV pages, driven with real arrow keys
/// through the top bar and the page, wired the way `MainScreen` wires them:
/// the page's "top" goes to the bar, the bar's Down goes to the page's own
/// first target (never to wherever focus left from).

List<MediaItem> _items(String prefix, int n) => [
  for (var i = 0; i < n; i++) testMediaItem(id: '$prefix$i', title: '$prefix $i', serverId: 's1', year: 2020 + i),
];

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

const _barItems = [
  KTvBarItem(id: 'discover', label: 'Inicio'),
  KTvBarItem(id: 'movies', label: 'Películas'),
  KTvBarItem(id: 'shows', label: 'Series'),
];

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  group('Home: bar <-> hero <-> rows', () {
    final barKey = GlobalKey<KTvTopBarState>();
    final homeKey = GlobalKey<KinoraTvHomeState>();

    Future<void> pumpHome(WidgetTester tester, {required String selected, int extraHubs = 0}) async {
      tvScreen(tester);
      final top10 = KTop10Controller(fetch: () async => (items: _items('Top', 5), recent: true));
      addTearDown(top10.dispose);
      await top10.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvCanvas(
              child: Stack(
                children: [
                  KinoraTvHome(
                    key: homeKey,
                    onDeck: _items('Hero', 3),
                    hubs: [
                      MediaHub(id: 'h1', title: 'Agregado', type: 'movie', items: _items('Rec', 12), size: 12),
                      MediaHub(id: 'h2', title: 'Más', type: 'movie', items: _items('More', 12), size: 12),
                      for (var i = 0; i < extraHubs; i++)
                        MediaHub(id: 'x$i', title: 'Extra $i', type: 'movie', items: _items('X$i-', 8), size: 8),
                    ],
                    top10: top10,
                    clientFor: (_) => null,
                    onOpen: (_) {},
                    onPlay: (_) {},
                    onFocusTopBar: () => barKey.currentState!.focusSelected(),
                  ),
                  Align(
                    alignment: Alignment.topCenter,
                    child: KTvTopBar(
                      key: barKey,
                      items: _barItems,
                      selectedId: selected,
                      onSelect: (_) {},
                      avatar: const ColoredBox(color: Colors.blueGrey),
                      onAvatarSelect: () {},
                      // MainScreen: _focusContent(restorePreviousFocus: false)
                      // -> the tab's focusActiveTabIfReady -> the hero.
                      onDown: () => homeKey.currentState!.focusInitial(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    /// The Home's vertical scroll offset (0: the hero shows from its top).
    double pageScroll(WidgetTester tester) => tester
        .state<ScrollableState>(find.descendant(of: find.byType(KinoraTvHome), matching: find.byType(Scrollable)).first)
        .position
        .pixels;

    testWidgets('top bar -> hero -> row 1 -> row 3 -> back up to the hero -> top bar', (tester) async {
      await pumpHome(tester, selected: 'discover');
      barKey.currentState!.focusSelected();
      await tester.pump();
      expect(_focusLabel(), 'ktv-bar-discover');

      // Bar, Down: the hero (its Play), not a card.
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-home-hero');

      // Hero, Down: the first row; then two rows further.
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'continue_watching[0]');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'top10[0]');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), startsWith('hub:'));
      expect(pageScroll(tester), greaterThan(KTv.heroHeight / 2), reason: 'the rows scrolled up');

      // Back up, one row at a time, to the hero ...
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'top10[0]');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'continue_watching[0]');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-home-hero');
      // ... which is scrolled fully back into view.
      expect(pageScroll(tester), 0);

      // ... and one more Up: the bar, on the open tab's pill.
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-bar-discover');
      expect(barKey.currentState!.hasFocus, isTrue);
    });

    testWidgets('Down from the bar goes to the hero even when focus left from a deep row', (tester) async {
      await pumpHome(tester, selected: 'discover');
      homeKey.currentState!.focusInitial();
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), startsWith('hub:'));
      expect(pageScroll(tester), greaterThan(0));

      // The shell's Back: focus to the bar.
      barKey.currentState!.focusSelected();
      await tester.pump();
      expect(_focusLabel(), 'ktv-bar-discover');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-home-hero', reason: 'not the row card focus left from');
      // The page is scrolled back so the hero shows from its very top.
      expect(pageScroll(tester), 0);
    });

    testWidgets('Down from the bar reaches the hero even after it left the lazy list', (tester) async {
      await pumpHome(tester, selected: 'discover', extraHubs: 10);
      homeKey.currentState!.focusInitial();
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      // Deep enough that the hero is out of the lazy list's 1500 px cache.
      expect(pageScroll(tester), greaterThan(3000));

      barKey.currentState!.focusSelected();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-home-hero');
      expect(pageScroll(tester), 0);
    });

    testWidgets('Up from the hero stays on the bar pill; Left / Right walk the pills; Down returns to the hero', (
      tester,
    ) async {
      await pumpHome(tester, selected: 'discover');
      homeKey.currentState!.focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-bar-discover');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-bar-discover', reason: 'nothing above the bar');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-bar-movies');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-home-hero');
    });
  });

  group('Películas / Series: bar <-> chips <-> rows and grid', () {
    final barKey = GlobalKey<KTvTopBarState>();
    final pageKey = GlobalKey<KTvLibraryPageState>();

    KTvLibrarySource source({int extraHubs = 0}) => KTvLibrarySource(
      clientFor: (_) => null,
      loadHubs: () async => [
        MediaHub(
          id: 'home.continue',
          title: 'Continue',
          type: 'movie',
          items: _items('Cw', 4),
          size: 4,
          identifier: 'home.continue',
        ),
        MediaHub(id: 'recent', title: 'Agregado', type: 'movie', items: _items('Rec', 12), size: 12),
        MediaHub(id: 'more', title: 'Más', type: 'movie', items: _items('More', 12), size: 12),
        for (var i = 0; i < extraHubs; i++)
          MediaHub(id: 'x$i', title: 'Extra $i', type: 'movie', items: _items('X$i-', 8), size: 8),
      ],
      loadPage: (start, size, sort) async {
        final all = _items('Grid', 30);
        final end = (start + size).clamp(0, all.length);
        return LibraryPage(items: all.sublist(start.clamp(0, all.length), end), totalCount: all.length, offset: start);
      },
      loadCollections: (start, size) async => const LibraryPage(items: [], totalCount: 0),
    );

    Future<void> pumpPage(
      WidgetTester tester, {
      KTvLibraryView view = KTvLibraryView.recommended,
      int extraHubs = 0,
    }) async {
      tvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvCanvas(
              child: Stack(
                children: [
                  KTvLibraryPage(
                    key: pageKey,
                    title: 'Películas',
                    initialView: view,
                    libraries: const [KTvLibraryOption(key: 's1:1', title: 'Cine')],
                    sourceFor: (_) => source(extraHubs: extraHubs),
                    onOpen: (_) {},
                    onFocusTopBar: () => barKey.currentState!.focusSelected(),
                  ),
                  Align(
                    alignment: Alignment.topCenter,
                    child: KTvTopBar(
                      key: barKey,
                      items: _barItems,
                      selectedId: 'movies',
                      onSelect: (_) {},
                      avatar: const ColoredBox(color: Colors.blueGrey),
                      onAvatarSelect: () {},
                      onDown: () => pageKey.currentState!.focusInitial(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Recomendado: bar -> chips -> row 1 -> row 3 -> back up to the chips -> bar', (tester) async {
      await pumpPage(tester);
      barKey.currentState!.focusSelected();
      await tester.pump();
      expect(_focusLabel(), 'ktv-bar-movies');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-lib-chip-0');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'lib-home.continue[0]');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'lib-recent[0]');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'lib-more[0]');

      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'lib-home.continue[0]');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-lib-chip-0');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-bar-movies');
    });

    testWidgets('Recomendado: a focused row sits just under the chips, not 150 px further down', (tester) async {
      await pumpPage(tester);
      pageKey.currentState!.focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'lib-recent[0]');

      final list = find.descendant(of: find.byType(KTvLibraryPage), matching: find.byType(Scrollable)).first;
      final listTop = tester.getTopLeft(list).dy;
      final card = FocusManager.instance.primaryFocus!.context!;
      final cardTop = tester.getTopLeft(find.byElementPredicate((e) => identical(e, card))).dy;
      // The row title sits above the card; the card is close to the list top.
      expect(cardTop - listTop, lessThan(KTv.rowScrollTop), reason: 'list top $listTop, card top $cardTop');
      expect(cardTop, greaterThanOrEqualTo(listTop));
    });

    testWidgets('Recomendado: Down from the chips after a deep scroll is the first hub again', (tester) async {
      await pumpPage(tester, extraHubs: 8);
      pageKey.currentState!.focusInitial();
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), startsWith('lib-x'));

      // Back to the chips the way the shell does it (Up all the way is
      // already covered above), then Down.
      pageKey.currentState!.focusInitial();
      await tester.pump();
      expect(_focusLabel(), startsWith('ktv-lib-chip'));
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'lib-home.continue[0]');
    });

    testWidgets('Explorar: a deep grid row goes back up to the chips and the bar; Down from the bar is the chips', (
      tester,
    ) async {
      await pumpPage(tester, view: KTvLibraryView.explore);
      pageKey.currentState!.focusInitial();
      await tester.pump();
      expect(_focusLabel(), 'ktv-lib-chip-1');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[0]');
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), 'ktv-grid[${3 * KTv.gridColumns}]');
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(_focusLabel(), 'ktv-grid[0]');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-lib-chip-1');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-bar-movies');

      // Back down: the chips, even though focus last rested on a grid cell.
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-lib-chip-1');
    });

    testWidgets('Explorar: focusing the first row does not scroll the grid away, and its ring is on screen', (
      tester,
    ) async {
      await pumpPage(tester, view: KTvLibraryView.explore);
      pageKey.currentState!.focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-grid[1]');
      final scrollables = find
          .byType(Scrollable)
          .evaluate()
          .map((e) => (e as StatefulElement).state as ScrollableState);
      for (final scrollable in scrollables) {
        expect(scrollable.position.pixels, 0, reason: 'the first row is already in view');
      }
      final rect = FocusManager.instance.primaryFocus!.rect;
      expect(rect.top, greaterThan(KTv.barReserve), reason: 'the first poster row sits under the chips, in view');
    });
  });
}
