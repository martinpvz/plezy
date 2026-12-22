import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/data/k_genre_browse_controller.dart';
import 'package:plezy/kinora/tv/browse/tv_genre_browse.dart';
import 'package:plezy/kinora/tv/browse/tv_library_page.dart';
import 'package:plezy/kinora/tv/browse/tv_media_grid_page.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

String? _focus() => FocusManager.instance.primaryFocus?.debugLabel;

LibraryPage<MediaItem> _page(int start, int total, {int size = 24}) => LibraryPage(
  items: [
    for (var i = start; i < (start + size).clamp(0, total); i++) testMediaItem(id: 'g$i', title: 'G$i', serverId: 's1'),
  ],
  totalCount: total,
  offset: start,
);

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await initializeDateFormatting('en');
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });
  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k, {int times = 1}) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }
  }

  void tv(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpLibrary(WidgetTester tester, KTvLibrarySource source, KTvLibraryView view) async {
    tv(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvCanvas(
            child: KTvLibraryPage(
              title: 'Películas',
              initialView: view,
              libraries: const [KTvLibraryOption(key: 's1:1', title: 'Cine')],
              sourceFor: (_) => source,
              onOpen: (_) {},
              onFocusTopBar: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.state<KTvLibraryPageState>(find.byType(KTvLibraryPage)).focusInitial();
    await tester.pump();
  }

  for (final view in [KTvLibraryView.explore, KTvLibraryView.collections]) {
    testWidgets('$view: a failed later page shows Reintentar and Select brings the rest', (tester) async {
      var fail = true;
      final starts = <int>[];
      Future<LibraryPage<MediaItem>> load(int start) async {
        starts.add(start);
        if (start > 0 && fail) throw Exception('timeout');
        return _page(start, 100);
      }

      final source = KTvLibrarySource(
        clientFor: (_) => null,
        loadHubs: () async => [],
        loadPage: (start, size, sort) => load(start),
        loadCollections: (start, size) => load(start),
      );
      await pumpLibrary(tester, source, view);
      await key(tester, LogicalKeyboardKey.arrowDown, times: 12);
      expect(find.text(t.common.retry), findsOneWidget);
      expect(find.text(t.errors.unableToLoad(context: 'Cine')), findsOneWidget);
      expect(starts.where((s) => s == 24), hasLength(1), reason: 'asked once, no loop');

      // Down from the last row reaches Reintentar; Up goes back to the grid.
      await key(tester, LogicalKeyboardKey.arrowDown, times: 12);
      expect(_focus(), 'ktv-lib-footer-retry');
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focus(), startsWith('ktv-grid'));
      await key(tester, LogicalKeyboardKey.arrowDown, times: 3);
      expect(_focus(), 'ktv-lib-footer-retry');

      fail = false;
      await key(tester, LogicalKeyboardKey.select);
      expect(starts.where((s) => s == 24), hasLength(2), reason: 'Select asks for the page that failed');
      expect(find.text(t.common.retry), findsNothing);
      expect(_focus(), startsWith('ktv-grid'), reason: 'focus is not left on the vanished button');
    });
  }

  testWidgets('a failed first page of Explore says it could not load, not "no items match"', (tester) async {
    final source = KTvLibrarySource(
      clientFor: (_) => null,
      loadHubs: () async => [],
      loadPage: (start, size, sort) async => throw Exception('timeout'),
      loadCollections: (start, size) async => throw Exception('timeout'),
    );
    await pumpLibrary(tester, source, KTvLibraryView.explore);
    expect(find.text(t.libraries.noItemsMatchFilters), findsNothing);
    expect(find.text(t.errors.unableToLoad(context: 'Cine')), findsOneWidget);
    expect(find.text(t.common.retry), findsOneWidget);
  });

  testWidgets('a failed first page of Recomendado says it could not load, not "no recommendations"', (tester) async {
    final source = KTvLibrarySource(
      clientFor: (_) => null,
      loadHubs: () async => throw Exception('timeout'),
      loadPage: (start, size, sort) async => _page(start, 0),
      loadCollections: (start, size) async => _page(start, 0),
    );
    await pumpLibrary(tester, source, KTvLibraryView.recommended);
    expect(find.text(t.libraries.noRecommendations), findsNothing);
    expect(find.text(t.errors.unableToLoad(context: 'Cine')), findsOneWidget);
    expect(find.text(t.common.retry), findsOneWidget);
  });

  testWidgets('genre grid: a failed later page shows Reintentar and Select brings the rest', (tester) async {
    tv(tester);
    var fail = true;
    final starts = <int>[];
    final controller = KGenreBrowseController(
      loadPage: (start, size) async {
        starts.add(start);
        if (start > 0 && fail) throw Exception('timeout');
        return _page(start, 100, size: 24);
      },
      pageSize: 24,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvCanvas(
            child: KTvGenreBrowse(
              title: 'Drama',
              subtitle: 'Cine',
              controller: controller,
              clientFor: (_) => null,
              onOpen: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown, times: 12);
    expect(find.text(t.common.retry), findsOneWidget);
    expect(starts.where((s) => s == 24), hasLength(1));
    await key(tester, LogicalKeyboardKey.arrowDown, times: 6);
    expect(_focus(), 'ktv-genre-footer-retry');
    fail = false;
    await key(tester, LogicalKeyboardKey.select);
    expect(starts.where((s) => s == 24), hasLength(2));
    expect(find.text(t.common.retry), findsNothing);
    expect(_focus(), startsWith('ktv-grid'));
  });

  testWidgets('media grid page (hub, playlist): a failed later page shows Reintentar under the grid', (tester) async {
    tv(tester);
    var failed = true;
    var retries = 0;
    final items = [for (var i = 0; i < 30; i++) testMediaItem(id: 'h$i', title: 'H$i', serverId: 's1')];
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: KTvCanvas(
              child: KTvMediaGridPage(
                title: 'Hub',
                itemCount: items.length,
                itemAt: (i) => items[i],
                clientFor: (_) => null,
                onOpenIndex: (_, _) {},
                onBack: () {},
                loadMoreFailed: failed,
                onRetryMore: () => setState(() {
                  retries++;
                  failed = false;
                }),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Down through the grid to the footer.
    for (var i = 0; i < 20 && _focus() != 'ktv-gridpage-footer-retry'; i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(_focus(), 'ktv-gridpage-footer-retry');
    expect(find.text(t.errors.unableToLoad(context: 'Hub')), findsOneWidget);
    await key(tester, LogicalKeyboardKey.select);
    expect(retries, 1);
    expect(find.text(t.common.retry), findsNothing);
    expect(_focus(), startsWith('ktv-grid'));
  });
}
