import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/browse/tv_library_page.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

List<MediaItem> _items(String prefix, int n, {int from = 0}) => [
  for (var i = from; i < from + n; i++) testMediaItem(id: '$prefix$i', title: '$prefix $i', serverId: 's1'),
];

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

  Future<void> pump(WidgetTester tester, KTvLibrarySource source, KTvLibraryView view) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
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
  }

  testWidgets('a profile switch reloads even when the library keeps its key', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var loads = 0;
    final source = KTvLibrarySource(
      clientFor: (_) => null,
      loadHubs: () async {
        loads++;
        return [];
      },
      loadPage: (start, size, sort) async => const LibraryPage(items: [], totalCount: 0),
      loadCollections: (start, size) async => const LibraryPage(items: [], totalCount: 0),
    );
    final profile = _ActiveProfile();
    await tester.pumpWidget(
      ChangeNotifierProvider<ActiveProfileProvider>.value(
        value: profile,
        child: MaterialApp(
          home: Scaffold(
            body: KTvCanvas(
              child: KTvLibraryPage(
                title: 'Películas',
                libraries: const [KTvLibraryOption(key: 's1:1', title: 'Cine')],
                sourceFor: (_) => source,
                onOpen: (_) {},
                onFocusTopBar: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(loads, 1);
    profile.switchTo('kid');
    await tester.pumpAndSettle();
    expect(loads, 2);
  });

  group('KTvLibraryPage paging failures', () {
    testWidgets('a failing next page is not requested again on every frame', (tester) async {
      var calls = 0;
      final source = KTvLibrarySource(
        clientFor: (_) => null,
        loadHubs: () async => [],
        loadPage: (start, size, sort) async {
          calls++;
          if (start > 0) throw Exception('boom');
          return LibraryPage(items: _items('Grid', 12), totalCount: 200, offset: 0);
        },
        loadCollections: (start, size) async => const LibraryPage(items: [], totalCount: 0),
      );
      await pump(tester, source, KTvLibraryView.explore);
      expect(calls, 2, reason: 'first page + one attempt at the second');
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(calls, 2, reason: 'no retry loop after the failure');
    });

    for (final view in [KTvLibraryView.explore, KTvLibraryView.collections]) {
      testWidgets('Retry after a failed first load of $view issues a new request', (tester) async {
        var calls = 0;
        var fail = true;
        Future<LibraryPage<MediaItem>> load() async {
          calls++;
          if (fail) throw Exception('boom');
          return LibraryPage(items: _items('Grid', 6), totalCount: 6, offset: 0);
        }

        final source = KTvLibrarySource(
          clientFor: (_) => null,
          loadHubs: () async => [],
          loadPage: (start, size, sort) => load(),
          loadCollections: (start, size) => load(),
        );
        await pump(tester, source, view);
        expect(calls, 1);
        expect(find.text(t.common.retry), findsOneWidget);

        fail = false;
        await tester.tap(find.text(t.common.retry));
        await tester.pumpAndSettle();
        expect(calls, 2, reason: 'Retry must issue a request');
        expect(find.text(t.common.retry), findsNothing);
        expect(find.text('Grid 0'), findsOneWidget);
      });
    }
  });
}

class _ActiveProfile extends ChangeNotifier implements ActiveProfileProvider {
  String? id = 'adult';

  @override
  String? get activeId => id;

  void switchTo(String next) {
    id = next;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
