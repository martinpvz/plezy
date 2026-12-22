import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/livetv/live_schedule.dart';
import 'package:plezy/kinora/tv/browse/tv_library_page.dart';
import 'package:plezy/kinora/tv/live/tv_live.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/kinora/data/k_library_browse_controller.dart';
import 'package:plezy/kinora/tv/browse/tv_sort_panel.dart';
import 'package:plezy/kinora/tv/tv_list.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_sort.dart';
import 'package:plezy/media/media_item.dart';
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

    // The sort hooks a test turns on: the server's list, what is saved.
    List<MediaSort>? sortList;
    KLibrarySort? stored;
    late List<KLibrarySort> savedLog;
    setUp(() {
      sortList = null;
      stored = null;
    });

    KTvLibrarySource source() => KTvLibrarySource(
      clientFor: (_) => null,
      loadSortOptions: sortList == null ? null : () async => sortList!,
      loadSavedSort: () async => stored,
      saveSort: (sort) async => savedLog.add(sort),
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
      savedLog = [];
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
      expect(find.text(t.libraries.sortLabels.dateAdded), findsNothing);
      page(tester).focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(pages, isNotEmpty);
      expect(pages.first.$3, KTvSort.added);
      // Películas Explorar now shows the Sort chip and titles under posters.
      expect(find.text(t.libraries.sortLabels.dateAdded), findsOneWidget);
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

    const serverSorts = [
      MediaSort(key: 'titleSort', title: 'Título', defaultDirection: 'asc'),
      MediaSort(key: 'addedAt', title: 'Fecha de adición', defaultDirection: 'desc'),
      MediaSort(key: 'originallyAvailableAt', title: 'Fecha de estreno', defaultDirection: 'desc'),
      MediaSort(key: 'rating', title: 'Valoración', defaultDirection: 'desc'),
    ];

    Future<void> openSortMenu(WidgetTester tester) async {
      page(tester).focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
    }

    testWidgets('the sort chip opens the server\'s orders and a direction; the pick reloads and is saved', (
      tester,
    ) async {
      sortList = serverSorts;
      await pumpPage(tester, view: KTvLibraryView.explore);
      expect(pages.map((p) => p.$3), [KTvSort.added]);
      expect(find.textContaining('Fecha de'), findsOneWidget, reason: 'the chip names the order');
      await openSortMenu(tester);
      for (final name in [
        'Título',
        'Fecha de estreno',
        'Valoración',
        t.libraries.sortAscending,
        t.libraries.sortDescending,
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      // The current order and direction are checked, and the focus starts on the order.
      expect(find.byKey(const ValueKey('ktv-sort-addedAt')), findsOneWidget);
      expect(_checkedRows(tester), unorderedEquals(['ktv-sort-addedAt', 'ktv-sort-desc']));

      await press(tester, LogicalKeyboardKey.arrowUp); // Título
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.libraries.sortBy), findsNothing, reason: 'the panel closes');
      expect(pages.last, (0, 60, const KLibrarySort('titleSort')), reason: 'from the top, in its own direction');
      expect(savedLog, [const KLibrarySort('titleSort')]);
      expect(find.text('Título'), findsOneWidget, reason: 'the chip follows');
      expect(find.text('Grid 0'), findsOneWidget);

      // The direction of the same order.
      await openSortMenu(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), isNotNull);
      await press(tester, LogicalKeyboardKey.select);
      expect(savedLog.last, const KLibrarySort('titleSort', descending: true));
      expect(pages.last.$3, const KLibrarySort('titleSort', descending: true));
    });

    testWidgets('opens in the saved order for the library', (tester) async {
      sortList = serverSorts;
      stored = const KLibrarySort('rating', descending: true);
      await pumpPage(tester, view: KTvLibraryView.explore);
      expect(pages.map((p) => p.$3), [
        const KLibrarySort('rating', descending: true),
      ], reason: 'no request in the default first');
      expect(find.text('Valoración'), findsOneWidget);
    });

    testWidgets('with no list from the server the menu offers today\'s two orders', (tester) async {
      sortList = null;
      await pumpPage(tester, view: KTvLibraryView.explore);
      await openSortMenu(tester);
      expect(find.text(t.libraries.sortLabels.dateAdded), findsWidgets);
      expect(find.text(t.libraries.sortLabels.title), findsOneWidget);
      expect(find.text(t.libraries.sortAscending), findsOneWidget);
    });

    testWidgets('a long order name is cut to the chip\'s space', (tester) async {
      sortList = [
        const MediaSort(
          key: 'addedAt',
          title: 'Fecha de emisión del episodio más reciente de la serie',
          defaultDirection: 'desc',
        ),
      ];
      await pumpPage(tester, view: KTvLibraryView.explore);
      final shown = fitKTvChipLabel('Fecha de emisión del episodio más reciente de la serie');
      expect(shown, endsWith('…'));
      expect(shown.length, lessThan(30));
      expect(find.text(shown), findsOneWidget, reason: 'the chip shows the cut name');
      expect(tester.takeException(), isNull);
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
      expect(find.text(t.libraries.sortLabels.dateAdded), findsOneWidget, reason: 'the sort chip');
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

/// Keys of the rows of the open sort panel that show the check mark.
List<String> _checkedRows(WidgetTester tester) => [
  for (final row in tester.widgetList<KTvListRow>(find.byType(KTvListRow)))
    if (row.selected) (row.key! as ValueKey<String>).value,
];
