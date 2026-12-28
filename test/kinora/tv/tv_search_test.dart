import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/search/tv_search.dart';
import 'package:plezy/kinora/tv/search/tv_search_recent.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/search_hit.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

int _daysAgo(int days) => DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch ~/ 1000;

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

  Widget host(Widget child) => MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.black,
      body: KTvCanvas(child: child),
    ),
  );

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  final catalog = [
    testMediaItem(id: 'm1', title: 'Marea Alta', serverId: 's1', year: 2024, addedAt: _daysAgo(3)),
    testMediaItem(id: 'm2', title: 'Horizonte Rojo', serverId: 's1', year: 2025),
    testMediaItem(id: 'm3', title: 'Mar de Fondo', serverId: 's1', year: 2021, addedAt: _daysAgo(60)),
    testMediaItem(
      id: 's1',
      title: 'Marea Viva',
      serverId: 's1',
      year: 2020,
      kind: MediaKind.show,
      addedAt: _daysAgo(1),
    ),
  ];

  late TextEditingController controller;
  late int topBar;
  late List<String> opened;
  late List<String> recents;
  late List<String> genresOpened;

  Future<void> pumpSearch(
    WidgetTester tester, {
    List<MediaItem> recentItems = const [],
    List<String> recentSearches = const ['marea alta', 'fjord'],
    bool genres = true,
    int extraGenres = 0,
  }) async {
    tvScreen(tester);
    controller = TextEditingController();
    addTearDown(controller.dispose);
    topBar = 0;
    opened = [];
    recents = [];
    genresOpened = [];
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final q = value.text.trim().toLowerCase();
            final hits = [
              if (q.isNotEmpty)
                for (final item in catalog)
                  if (item.displayTitle.toLowerCase().contains(q)) MediaSearchHit(item),
            ];
            return KinoraTvSearch(
              controller: controller,
              state: q.isEmpty
                  ? KTvSearchState.empty
                  : hits.isEmpty
                  ? KTvSearchState.none
                  : KTvSearchState.results,
              hits: hits,
              recents: recentSearches,
              recentItems: recentItems,
              genres: [
                if (genres) ...[
                  KTvSearchGenre(
                    title: 'Drama',
                    colors: (Colors.purple, Colors.blue),
                    onSelect: () => genresOpened.add('Drama'),
                  ),
                  KTvSearchGenre(title: 'Comedia', colors: (Colors.orange, Colors.red), onSelect: () {}),
                  for (var i = 0; i < extraGenres; i++)
                    KTvSearchGenre(title: 'Género $i', colors: (Colors.orange, Colors.red), onSelect: () {}),
                ],
              ],
              clientForServer: (_) => null,
              onOpenItem: (item) => opened.add(item.id),
              onOpenPerson: (_) {},
              onRunRecent: recents.add,
              onFocusTopBar: () => topBar++,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.state<KinoraTvSearchState>(find.byType(KinoraTvSearch)).focusInitial();
    await tester.pump();
  }

  group('KinoraTvSearch keyboard', () {
    testWidgets('Space and Delete are two wide keys on top, then a-z with ñ and the digits', (tester) async {
      await pumpSearch(tester);
      for (final key in ['a', 'z', 'ñ', '1', '9', '0']) {
        expect(find.text(key), findsOneWidget, reason: key);
      }
      expect(find.bySemanticsLabel(t.tvSearch.space), findsOneWidget);
      expect(find.bySemanticsLabel(t.common.delete), findsOneWidget);
      // Rows: [space, delete], then six to a row.
      final space = tester.getRect(find.bySemanticsLabel(t.tvSearch.space));
      final a = tester.getRect(find.text('a'));
      expect(space.bottom, lessThan(a.top), reason: 'space is above the letters');
      expect(space.width, greaterThan(200), reason: 'a wide key');
      // The first visit lands on the first letter.
      expect(_focusLabel(), 'ktv-key-1-0');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-key-0-0');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-key-0-1', reason: 'delete');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(topBar, 1);
    });

    testWidgets('keys type, space and delete edit the query', (tester) async {
      await pumpSearch(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-key-3-0', reason: 'm is the 13th letter: third letter row');
      await press(tester, LogicalKeyboardKey.select);
      expect(controller.text, 'm');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.select);
      expect(controller.text, 'ma');
      await press(tester, LogicalKeyboardKey.arrowUp); // the Space / Delete row
      await press(tester, LogicalKeyboardKey.select);
      expect(controller.text, 'ma ');
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(controller.text, 'ma');
    });

    testWidgets('a hardware keyboard types and Backspace deletes', (tester) async {
      await pumpSearch(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB, character: 'b');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      await tester.pump();
      expect(controller.text, 'b');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(controller.text, '');
    });
  });

  group('KinoraTvSearch panel', () {
    testWidgets('empty query with no recent titles: the empty state, genres on the left', (tester) async {
      await pumpSearch(tester);
      expect(find.text(t.common.search), findsOneWidget);
      expect(find.text(t.search.searchYourMedia), findsOneWidget);
      expect(find.text('Drama'), findsOneWidget);
      expect(find.text('Comedia'), findsOneWidget);
      expect(find.text('marea alta'), findsOneWidget, reason: 'the latest searches lead the list');
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    });

    testWidgets('no genres: the recent searches fill the list and run on Select', (tester) async {
      await pumpSearch(tester, genres: false);
      expect(find.text('marea alta'), findsOneWidget);
      // Down to the bottom row, then into the list.
      for (var i = 0; i < 6; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), 'ktv-key-7-0');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-search-list[0]');
      await press(tester, LogicalKeyboardKey.select);
      expect(recents, ['marea alta']);
    });

    testWidgets('the genre list opens its genre and Up returns to the keys', (tester) async {
      await pumpSearch(tester, recentSearches: const []);
      for (var i = 0; i < 7; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), 'ktv-search-list[0]');
      await press(tester, LogicalKeyboardKey.select);
      expect(genresOpened, ['Drama']);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-search-list[1]');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-key-7-0');
    });

    testWidgets('a long genre list scrolls to keep the focused entry on screen, fading while there is more', (
      tester,
    ) async {
      await pumpSearch(tester, recentSearches: const [], extraGenres: 14);
      for (var i = 0; i < 7; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), 'ktv-search-list[0]');
      for (var i = 0; i < 15; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), 'ktv-search-list[15]');
      expect(tester.getRect(find.text('Género 13')).bottom, lessThanOrEqualTo(1080));
      expect(tester.getRect(find.text('Género 13')).top, greaterThan(0));
      // At the end of the list there is no more to fade towards.
      expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first).opacity, 0);
      for (var i = 0; i < 8; i++) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      // Scrolled back up: more below, the fade is on.
      expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first).opacity, 1);
    });

    testWidgets('empty query with recently added titles shows them under "Agregado recientemente"', (tester) async {
      await pumpSearch(tester, recentItems: catalog);
      expect(find.text(t.tvSearch.recentlyAddedTitle), findsOneWidget);
      expect(find.text('Marea Alta'), findsOneWidget);
      expect(find.text(t.search.searchYourMedia), findsNothing);
    });

    testWidgets('the results heading carries the query and the grid is 5 columns', (tester) async {
      await pumpSearch(tester);
      controller.text = 'mar';
      await tester.pumpAndSettle();
      expect(find.text(t.tvSearch.resultsFor(query: 'mar')), findsOneWidget);
      expect(find.text('Marea Alta'), findsOneWidget);
      expect(find.text('Mar de Fondo'), findsOneWidget);
      expect(find.text('Marea Viva'), findsOneWidget);
      expect(find.text('Horizonte Rojo'), findsNothing);
      controller.text = 'mare';
      await tester.pumpAndSettle();
      expect(find.text(t.tvSearch.resultsFor(query: 'mare')), findsOneWidget);
      // Three titles: all in the first row of five.
      final tops = {
        for (final title in ['Marea Alta', 'Marea Viva']) tester.getTopLeft(find.text(title)).dy,
      };
      expect(tops, hasLength(1));
    });

    testWidgets('label chips only on titles added in the last two weeks', (tester) async {
      await pumpSearch(tester);
      controller.text = 'mar';
      await tester.pumpAndSettle();
      // Marea Alta (3 days, a movie) and Marea Viva (1 day, a show): both feminine.
      expect(find.text(t.tvSearch.addedFeminine), findsNWidgets(2));
      controller.text = 'horizonte';
      await tester.pumpAndSettle();
      expect(find.text(t.tvSearch.addedFeminine), findsNothing, reason: 'no addedAt, no chip');
      controller.text = 'fondo';
      await tester.pumpAndSettle();
      expect(find.text(t.tvSearch.addedFeminine), findsNothing, reason: 'added 60 days ago');
    });

    test('kTvSearchChip: window, gender and missing data', () {
      final now = DateTime.now();
      MediaItem item(int? added, MediaKind kind) => testMediaItem(id: 'x', kind: kind, addedAt: added);
      expect(kTvSearchChip(item(null, MediaKind.movie), now: now), isNull);
      expect(kTvSearchChip(item(_daysAgo(13), MediaKind.movie), now: now), t.tvSearch.addedFeminine);
      expect(kTvSearchChip(item(_daysAgo(15), MediaKind.movie), now: now), isNull);
      expect(kTvSearchChip(item(_daysAgo(2), MediaKind.episode), now: now), t.tvSearch.addedMasculine);
      // Milliseconds are read as such.
      expect(
        kTvSearchChip(item(DateTime.now().millisecondsSinceEpoch - 1000, MediaKind.movie), now: now),
        t.tvSearch.addedFeminine,
      );
    });

    testWidgets('D-pad: Right from the end of a row enters the results, Left from column 0 comes back', (tester) async {
      await pumpSearch(tester);
      controller.text = 'mar';
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(_focusLabel(), 'ktv-key-1-5');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-grid[0]');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-grid[1]');
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, hasLength(1));
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusLabel(), 'ktv-key-1-5');
    });

    testWidgets('no match shows "Sin coincidencias"', (tester) async {
      await pumpSearch(tester);
      controller.text = 'zzz';
      await tester.pumpAndSettle();
      expect(find.text(t.messages.noResultsFound), findsOneWidget);
      expect(find.text(t.search.tryDifferentTerm), findsOneWidget);
    });
  });

  group('kTvRecentlyAdded', () {
    MediaHub hub(String identifier, List<MediaItem> items) =>
        MediaHub(id: identifier, identifier: identifier, title: identifier, type: 'mixed', items: items);

    test('takes only recently added hubs, newest first, one entry per title', () {
      final a = testMediaItem(id: 'a', serverId: 's', addedAt: _daysAgo(5));
      final b = testMediaItem(id: 'b', serverId: 's', addedAt: _daysAgo(1));
      final c = testMediaItem(id: 'c', serverId: 's', addedAt: _daysAgo(9));
      final out = kTvRecentlyAdded([
        hub('home.continue', [c]),
        hub('movie.recentlyadded', [a, b]),
        hub('s.recent', [a]),
      ]);
      expect([for (final i in out) i.id], ['b', 'a']);
    });

    test('no such hub: nothing', () {
      expect(kTvRecentlyAdded([hub('home.continue', [])]), isEmpty);
    });
  });
}
