import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/browse/tv_library_page.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/loader.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/mixins/refreshable.dart';
import 'package:plezy/mixins/tab_visibility_aware.dart';
import 'package:plezy/screens/libraries/libraries_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/utils/watch_state_notifier.dart';

import '../../test_helpers/libraries_screen_harness.dart';
import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

const _movies = MediaLibrary(
  id: 'movies',
  backend: MediaBackend.plex,
  title: 'Cine',
  kind: MediaKind.movie,
  serverId: 'server',
);

class _Client implements MediaServerClient {
  int hubCalls = 0;
  String title = 'Before';

  @override
  ServerId get serverId => ServerId('server');

  @override
  Future<List<MediaHub>> fetchLibraryHubs(
    String libraryId, {
    required String libraryName,
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    MediaKind? libraryKind,
    HubFetchDiagnostics? diagnostics,
  }) async {
    hubCalls++;
    return [
      MediaHub(
        id: 'recent',
        title: 'Recent',
        type: 'movie',
        items: [testMediaItem(id: 'm$title', title: title, serverId: 'server')],
        size: 1,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

String? _focus() => FocusManager.instance.primaryFocus?.debugLabel;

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

  testWidgets('TV Movies tab refetches on the stale-resume refresh', (tester) async {
    // The harness opens the settings in the test's own zone.
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    final client = _Client();
    final harness = await LibrariesScreenHarness.create(clients: [client], libraryOrder: const [_movies]);
    await harness.pump(tester, size: const Size(1920, 1080));
    await tester.pumpAndSettle();
    expect(client.hubCalls, 1);
    expect(find.text('Before'), findsWidgets);

    // The film was watched / a new one arrived; MainScreen sweeps the tabs.
    client.title = 'After';
    final Object state = tester.state(find.byType(LibrariesScreen));
    (state as Refreshable).refresh();
    (state as TabVisibilityAware).onTabShown();
    await tester.pumpAndSettle();
    expect(client.hubCalls, 2, reason: 'refresh() must reach the TV page');
    expect(find.text('After'), findsWidgets);
  });

  testWidgets('TV Explore: refresh swaps items in place, no loader, nothing when not stale', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var label = 'Old';
    var pageCalls = 0;
    Completer<void>? gate;
    final source = KTvLibrarySource(
      clientFor: (_) => null,
      loadHubs: () async => [],
      loadPage: (start, size, sort) async {
        pageCalls++;
        await gate?.future;
        return LibraryPage(
          items: [for (var i = start; i < 30; i++) testMediaItem(id: 'g$i', title: '$label $i', serverId: 's1')],
          totalCount: 30,
          offset: start,
        );
      },
      loadCollections: (start, size) async => const LibraryPage<MediaItem>(items: [], totalCount: 0),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvCanvas(
            child: KTvLibraryPage(
              title: 'Películas',
              initialView: KTvLibraryView.explore,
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
    final state = tester.state<KTvLibraryPageState>(find.byType(KTvLibraryPage));
    state.focusInitial();
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    final focused = _focus();
    expect(focused, startsWith('ktv-grid'));
    expect(pageCalls, 1);

    // Nothing is stale: no request.
    state.refreshIfStale();
    await tester.pumpAndSettle();
    expect(pageCalls, 1);

    // A watched mark makes it stale; the old items stay while the new load waits.
    WatchStateNotifier().notifyWatched(
      item: testMediaItem(id: 'g1', title: 'x', serverId: 's1'),
      isNowWatched: true,
    );
    await tester.pump();
    gate = Completer<void>();
    label = 'New';
    state.refreshIfStale();
    await tester.pump();
    expect(pageCalls, 2);
    expect(find.text('Old 0'), findsOneWidget);
    expect(find.byType(KLoader), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('New 0'), findsOneWidget);
    expect(find.text('Old 0'), findsNothing);
    expect(_focus(), focused, reason: 'the swap keeps the focused cell');

    // And it is fresh again.
    state.refreshIfStale();
    await tester.pumpAndSettle();
    expect(pageCalls, 2);
  });
}
