import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/livetv/live_schedule.dart';
import 'package:plezy/kinora/tv/browse/tv_library_page.dart';
import 'package:plezy/kinora/tv/live/tv_live.dart';
import 'package:plezy/kinora/tv/search/tv_search.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/search_hit.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

List<MediaItem> _items(String prefix, int n) => [
  for (var i = 0; i < n; i++) testMediaItem(id: '$prefix$i', title: '$prefix $i', serverId: 's1', year: 2020 + i),
];

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await initializeDateFormatting('en');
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

  // ---------------------------------------------------------------- library ---

  group('KTvLibraryPage', () {
    late int topBar;
    late List<String> opened;
    late List<(int, int, KTvSort)> pages;

    KTvLibrarySource source() => KTvLibrarySource(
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
        MediaHub(id: 'recent', title: 'Agregado recientemente', type: 'movie', items: _items('Rec', 12), size: 12),
      ],
      loadPage: (start, size, sort) async {
        pages.add((start, size, sort));
        final all = _items('Grid', 30);
        final end = (start + size).clamp(0, all.length);
        return LibraryPage(items: all.sublist(start.clamp(0, all.length), end), totalCount: all.length, offset: start);
      },
      loadCollections: (start, size) async => LibraryPage(
        items: [
          for (var i = 0; i < 6; i++) testMediaItem(id: 'col$i', title: 'Col $i', serverId: 's1', leafCount: 10 + i),
        ],
        totalCount: 6,
      ),
    );

    Future<void> pumpPage(
      WidgetTester tester, {
      String title = 'Películas',
      bool compact = false,
      KTvLibraryView view = KTvLibraryView.recommended,
      List<KTvLibraryOption>? libraries,
    }) async {
      tvScreen(tester);
      topBar = 0;
      opened = [];
      pages = [];
      await tester.pumpWidget(
        host(
          KTvLibraryPage(
            title: title,
            compact: compact,
            initialView: view,
            libraries: libraries ?? const [KTvLibraryOption(key: 's1:1', title: 'Cine')],
            sourceFor: (_) => source(),
            onOpen: (item) => opened.add(item.id),
            onFocusTopBar: () => topBar++,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    KTvLibraryPageState page(WidgetTester tester) => tester.state<KTvLibraryPageState>(find.byType(KTvLibraryPage));

    testWidgets('draws the big title, the three chips and the hub rows, flat', (tester) async {
      await pumpPage(tester);
      expect(find.text('Películas'), findsOneWidget);
      expect(find.text(t.libraries.tabs.recommended), findsOneWidget);
      expect(find.text(t.libraries.tabs.browse), findsOneWidget);
      expect(find.text(t.libraries.tabs.collections), findsOneWidget);
      expect(find.text(t.discover.continueWatching), findsOneWidget);
      expect(find.text('Agregado recientemente'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    });

    testWidgets('D-pad: chips -> content with Down, Up returns, Up from the chips is the top bar', (tester) async {
      await pumpPage(tester);
      expect(page(tester).focusInitial(), isTrue);
      await tester.pump();
      expect(_focusLabel(), 'ktv-lib-chip-0');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'lib-home.continue[0]');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'lib-home.continue[1]');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'lib-recent[0]', reason: 'a row remembers where it was left');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'lib-home.continue[1]');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-lib-chip-0');
      expect(topBar, 0);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(topBar, 1);

      // Select on a card opens it.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, ['Cw1']);
    });

    testWidgets('Explorar is a poster grid: arrows walk it, Up from the first row returns to the chips', (
      tester,
    ) async {
      await pumpPage(tester);
      // Recommended tab has no Sort chip.
      expect(find.text(t.discover.recentlyAdded), findsNothing);
      page(tester).focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(pages, isNotEmpty);
      expect(pages.first.$3, KTvSort.added);
      // Películas Explorar now shows the Sort chip and titles under posters.
      expect(find.text(t.discover.recentlyAdded), findsOneWidget);
      expect(find.text('Grid 0'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[0]');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-grid[1]');
      // Six columns: Down is six cells on.
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[7]');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusLabel(), 'ktv-grid[6]', reason: 'the left edge traps Left');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-lib-chip-1');
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    });

    testWidgets('Colecciones shows the collection cards with their size', (tester) async {
      await pumpPage(tester);
      page(tester).focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Col 0'), findsOneWidget);
      expect(find.text(t.playlists.itemCount(count: 10)), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[0]');
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, ['col0']);
    });

    testWidgets('Biblioteca: compact header, 6 columns, a sort chip and the library switch', (tester) async {
      await pumpPage(
        tester,
        title: 'Lib',
        compact: true,
        view: KTvLibraryView.explore,
        libraries: const [
          KTvLibraryOption(key: 'a', title: 'Cine'),
          KTvLibraryOption(key: 'b', title: 'Series'),
        ],
      );
      expect(find.text('Lib'), findsOneWidget);
      expect(find.text(t.discover.recentlyAdded), findsOneWidget, reason: 'the sort chip');
      expect(find.text('Cine'), findsOneWidget, reason: 'the library chip');
      // The grid shows titles under the posters.
      expect(find.text('Grid 0'), findsOneWidget);

      page(tester).focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[0]');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[6]', reason: 'six columns');
    });
  });

  // ----------------------------------------------------------------- search ---

  group('KinoraTvSearch', () {
    final catalog = [
      testMediaItem(id: 'm1', title: 'Marea Alta', serverId: 's1', year: 2024),
      testMediaItem(id: 'm2', title: 'Horizonte Rojo', serverId: 's1', year: 2025),
      testMediaItem(id: 'm3', title: 'Mar de Fondo', serverId: 's1', year: 2021),
    ];

    late TextEditingController controller;
    late int topBar;
    late List<String> opened;
    late List<String> recents;

    Future<void> pumpSearch(WidgetTester tester) async {
      tvScreen(tester);
      controller = TextEditingController();
      addTearDown(controller.dispose);
      topBar = 0;
      opened = [];
      recents = [];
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
                recents: const ['marea alta', 'fjord'],
                genres: [
                  KTvSearchGenre(title: 'Drama', colors: (Colors.purple, Colors.blue), onSelect: () {}),
                  KTvSearchGenre(title: 'Comedia', colors: (Colors.orange, Colors.red), onSelect: () {}),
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

    testWidgets('empty query: keyboard on the left, recent searches and genre tiles on the right', (tester) async {
      await pumpSearch(tester);
      expect(find.text(t.search.hint), findsOneWidget);
      for (final key in ['A', 'Z', 'Ñ', '0', '9']) {
        expect(find.text(key), findsOneWidget);
      }
      expect(find.text(t.search.recentSearches), findsOneWidget);
      expect(find.text('marea alta'), findsOneWidget);
      expect(find.text(t.search.exploreServer), findsOneWidget);
      expect(find.text('Drama'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      expect(_focusLabel(), 'ktv-key-0-0');
    });

    testWidgets('the keys type, space and delete edit, and the results filter live', (tester) async {
      await pumpSearch(tester);
      // M is the 13th letter: row 2, column 0.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-key-2-0');
      expect(find.text('M'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.select);
      expect(controller.text, 'm');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.select); // A
      expect(controller.text, 'ma');
      // Results by kind appear; the recents are gone.
      expect(find.text('Marea Alta'), findsWidgets);
      expect(find.text('Mar de Fondo'), findsWidgets);
      expect(find.text('Horizonte Rojo'), findsNothing);
      expect(find.text(t.search.recentSearches), findsNothing);

      // Down to the bottom row: 0, space and delete.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-key-6-0', reason: 'the bottom row: 0, space, delete');
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select); // space
      expect(controller.text, 'ma ');
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select); // delete
      expect(controller.text, 'ma');
      // The end of the row leads into the results.
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'search-kind:movie[0]');
    });

    testWidgets('no match shows "Sin coincidencias"; clearing returns to the recents', (tester) async {
      await pumpSearch(tester);
      controller.text = 'zzz';
      await tester.pumpAndSettle();
      expect(find.text(t.messages.noResultsFound), findsOneWidget);
      expect(find.text(t.search.tryDifferentTerm), findsOneWidget);
      controller.clear();
      await tester.pumpAndSettle();
      expect(find.text(t.search.recentSearches), findsOneWidget);
    });

    testWidgets('D-pad: Up from the keys is the top bar; Right goes into the results and Left comes back', (
      tester,
    ) async {
      await pumpSearch(tester);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(topBar, 1);
      controller.text = 'mar';
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(_focusLabel(), 'ktv-key-0-5');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'search-kind:movie[0]');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'search-kind:movie[1]');
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, hasLength(1));
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusLabel(), 'ktv-key-0-5');
    });

    testWidgets('a recent search runs on Select; a hardware keyboard types and Backspace deletes', (tester) async {
      await pumpSearch(tester);
      for (var i = 0; i < 5; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'search-recents[0]');
      await press(tester, LogicalKeyboardKey.select);
      expect(recents, ['marea alta']);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB, character: 'b');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      await tester.pump();
      expect(controller.text, 'b');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(controller.text, '');
    });
  });

  // ------------------------------------------------------------------ live ---

  group('KinoraTvLive', () {
    late _FakeSchedule schedule;
    late ValueNotifier<int> now;
    late int topBar;
    late List<String> watched;
    late List<String> programs;
    late List<String> categories;

    LiveTvChannel channel(String key, String name, String number) =>
        LiveTvChannel(key: key, identifier: key, title: name, number: number);

    LiveTvProgram program(String channelKey, String title, int fromMin, int toMin, {String? type}) => LiveTvProgram(
      key: '$channelKey-$title',
      title: title,
      type: type ?? 'movie',
      beginsAt: schedule.startEpoch + fromMin * 60,
      endsAt: schedule.startEpoch + toMin * 60,
      channelIdentifier: channelKey,
    );

    Future<void> pumpLive(WidgetTester tester) async {
      tvScreen(tester);
      schedule = _FakeSchedule();
      now = ValueNotifier(schedule.startEpoch + 42 * 60);
      addTearDown(now.dispose);
      topBar = 0;
      watched = [];
      programs = [];
      categories = [];
      final channels = [
        channel('c1', 'Cine Hoy', '4'),
        channel('c2', 'Serie+', '7'),
        channel('c3', 'Doc Planeta', '11'),
      ];
      schedule.data = {
        'c1': [
          program('c1', 'Horizonte Rojo', 0, 90),
          program('c1', 'La Última Estación', 90, 180),
          program('c1', 'Noticias', 180, 240),
        ],
        'c2': [program('c2', 'Las Mareas', 0, 60), program('c2', 'Ruido Blanco', 60, 150)],
        'c3': [program('c3', 'Fjord', 0, 120), program('c3', 'Ciclos', 120, 300)],
      };
      await tester.pumpWidget(
        host(
          KinoraTvLive(
            schedule: schedule,
            channels: channels,
            now: now,
            categories: [
              for (final label in ['Todos', 'Favoritos'])
                KTvLiveCategory(label: label, selected: label == 'Todos', onSelect: () => categories.add(label)),
            ],
            clientFor: (_) => null,
            isRecording: (_) => false,
            onWatch: (c) => watched.add(c.key),
            onProgram: (c, p) => programs.add('${c.key}/${p.title}'),
            onRecord: (c, p) {},
            onFocusTopBar: () => topBar++,
            onSearchGuide: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    KinoraTvLiveState live(WidgetTester tester) => tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive));

    testWidgets('draws the preview, the chips and the guide with its channels and programs, flat', (tester) async {
      await pumpLive(tester);
      // The preview follows the first channel's current program.
      expect(find.text('Horizonte Rojo'), findsWidgets);
      expect(find.text(t.liveTv.live), findsOneWidget);
      expect(find.text(t.liveTv.watchLive), findsOneWidget);
      expect(find.text('Todos'), findsOneWidget);
      expect(find.text(t.liveTv.searchGuide), findsOneWidget);
      expect(find.text('Cine Hoy'), findsWidgets);
      expect(find.text('Las Mareas'), findsOneWidget);
      expect(find.text('Fjord'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    });

    testWidgets('D-pad: the button -> the chips -> the guide, and back up to the top bar', (tester) async {
      await pumpLive(tester);
      expect(live(tester).focusInitial(), isTrue);
      await tester.pump();
      expect(_focusLabel(), 'ktv-live-watch');

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-live-record');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-live-chip-0');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-live-cell-0-0');

      // Along a channel, then down to the program under the focused one.
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-live-cell-0-1');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-live-cell-1-1');
      // The preview follows the focus.
      expect(find.text('Ruido Blanco'), findsWidgets);

      // Select on a later program opens its details; on a live one tunes.
      await press(tester, LogicalKeyboardKey.select);
      expect(programs, ['c2/Ruido Blanco']);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.select);
      expect(watched, ['c2']);

      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-live-chip-0');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-live-watch');
      expect(topBar, 0);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(topBar, 1);
    });
  });
}

class _FakeSchedule extends KLiveSchedule {
  Map<String, List<LiveTvProgram>> data = {};

  @override
  List<LiveTvProgram> programsFor(LiveTvChannel channel) => data[channel.key] ?? const [];
}
