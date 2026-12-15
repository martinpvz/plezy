import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/data/k_genre_browse_controller.dart';
import 'package:plezy/kinora/livetv/live_schedule.dart';
import 'package:plezy/kinora/tv/browse/tv_genre_browse.dart';
import 'package:plezy/kinora/tv/live/tv_live.dart';
import 'package:plezy/kinora/tv/search/tv_search.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_kind.dart';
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

KGenreBrowseController _genreController(Future<LibraryPage<MediaItem>> Function(int start, int size) loadPage) {
  final controller = KGenreBrowseController(loadPage: loadPage);
  addTearDown(controller.dispose);
  return controller;
}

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

  // ------------------------------------------------------------ genre browse ---

  group('KTvGenreBrowse', () {
    late List<String> opened;
    late List<int> requested;

    Future<void> pumpGenre(WidgetTester tester, {int total = 70}) async {
      tvScreen(tester);
      opened = [];
      requested = [];
      final all = _items('G', total);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvCanvas(
              child: KTvGenreBrowse(
                title: 'Drama',
                subtitle: 'Cine',
                controller: _genreController((start, size) async {
                  requested.add(start);
                  final end = (start + size).clamp(0, all.length);
                  return LibraryPage(items: all.sublist(start, end), totalCount: all.length, offset: start);
                }),
                clientFor: (_) => null,
                onOpen: (item) => opened.add(item.id),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('draws the title and a lazy poster grid, flat, with focus on the first poster', (tester) async {
      await pumpGenre(tester, total: 200);
      expect(find.text('Drama'), findsOneWidget);
      expect(find.text('Cine'), findsOneWidget);
      expect(_focusLabel(), 'ktv-grid[0]');
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      expect(requested.first, 0);
    });

    testWidgets('D-pad walks the grid, Select opens the title, the edges trap the keys', (tester) async {
      await pumpGenre(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-grid[1]');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[7]');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-grid[1]', reason: 'Up from the first row stays on the grid');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusLabel(), 'ktv-grid[0]');
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, ['G0']);
    });

    testWidgets('scrolling to the end asks for the next page', (tester) async {
      await pumpGenre(tester, total: 200);
      for (var i = 0; i < 12; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(requested, contains(60));
      final index = int.parse(RegExp(r'\[(\d+)\]').firstMatch(_focusLabel()!)!.group(1)!);
      expect(index, greaterThanOrEqualTo(60), reason: 'the next page is built, so the D-pad walks on');
    });

    testWidgets('Back returns to the previous page', (tester) async {
      tvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: KTvCanvas(
                      child: KTvGenreBrowse(
                        title: 'Drama',
                        subtitle: 'Cine',
                        controller: _genreController(
                          (start, size) async => LibraryPage(items: _items('G', 3), totalCount: 3, offset: start),
                        ),
                        clientFor: (_) => null,
                        onOpen: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Drama'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Drama'), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------ search meta ---

  group('KinoraTvSearch meta', () {
    testWidgets('results show "Película · 2025" and "Serie · 2024"', (tester) async {
      tvScreen(tester);
      final controller = TextEditingController(text: 'x');
      addTearDown(controller.dispose);
      final hits = [
        MediaSearchHit(testMediaItem(id: 'm1', title: 'Horizonte', serverId: 's1', year: 2025)),
        MediaSearchHit(testMediaItem(id: 's1', title: 'Marea', serverId: 's1', year: 2024, kind: MediaKind.show)),
      ];
      await tester.pumpWidget(
        host(
          KinoraTvSearch(
            controller: controller,
            state: KTvSearchState.results,
            hits: hits,
            recents: const [],
            genres: const [],
            clientForServer: (_) => null,
            onOpenItem: (_) {},
            onOpenPerson: (_) {},
            onRunRecent: (_) {},
            onFocusTopBar: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('${t.common.mediaKind.movie} · 2025'), findsOneWidget);
      expect(find.text('${t.common.mediaKind.show} · 2024'), findsOneWidget);
      expect(t.search.kindYear(kind: 'Película', year: 2025), 'Película · 2025');
    });
  });

  // ------------------------------------------------------------- live paint ---

  group('KinoraTvLive paint order', () {
    testWidgets('the focused programme cell is painted last in its row', (tester) async {
      tvScreen(tester);
      final schedule = _FakeSchedule();
      final now = ValueNotifier(schedule.startEpoch + 42 * 60);
      addTearDown(now.dispose);
      LiveTvProgram program(String title, int from, int to) => LiveTvProgram(
        key: title,
        title: title,
        type: 'movie',
        beginsAt: schedule.startEpoch + from * 60,
        endsAt: schedule.startEpoch + to * 60,
        channelIdentifier: 'c1',
      );
      schedule.data = {
        'c1': [program('Uno', 0, 90), program('Dos', 90, 180), program('Tres', 180, 240)],
      };
      await tester.pumpWidget(
        host(
          KinoraTvLive(
            schedule: schedule,
            channels: [LiveTvChannel(key: 'c1', identifier: 'c1', title: 'Cine Hoy', number: '4')],
            now: now,
            categories: [KTvLiveCategory(label: 'Todos', selected: true, onSelect: () {})],
            clientFor: (_) => null,
            isRecording: (_) => false,
            onWatch: (_) {},
            onProgram: (_, _) {},
            onRecord: (_, _) {},
            onFocusTopBar: () {},
            onSearchGuide: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      List<int> order() => [
        for (final p in tester.widgetList<Positioned>(find.byType(Positioned)))
          if (p.key is ValueKey<int>) (p.key! as ValueKey<int>).value,
      ];

      expect(order(), [0, 1, 2]);
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-live-cell-0-0');
      expect(order(), [1, 2, 0], reason: 'the focused cell is last, so no neighbour covers its ring');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusLabel(), 'ktv-live-cell-0-1');
      expect(order(), [0, 2, 1]);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    });
  });
}

class _FakeSchedule extends KLiveSchedule {
  Map<String, List<LiveTvProgram>> data = {};

  @override
  List<LiveTvProgram> programsFor(LiveTvChannel channel) => data[channel.key] ?? const [];
}
