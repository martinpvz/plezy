import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/kinora/search/explore_genres.dart';
import 'package:plezy/kinora/search/genre_browse_screen.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_genre.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

class _Client implements MediaServerClient {
  final starts = <int>[];

  @override
  ServerId get serverId => ServerId('s1');

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    starts.add(query.offset);
    return LibraryPage(
      items: [for (var i = 0; i < 5; i++) testMediaItem(id: 'g$i', title: 'G $i', serverId: 's1')],
      totalCount: 5,
      offset: query.offset,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

  testWidgets('TV: opening a genre requests the first page once', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = _Client();
    final entry = KExploreGenre.single(
      library: const MediaLibrary(
        id: '1',
        backend: MediaBackend.plex,
        title: 'Cine',
        kind: MediaKind.movie,
        serverId: 's1',
      ),
      genre: const LibraryGenre(title: 'Action', filterValue: '5'),
      client: client,
    );
    await tester.pumpWidget(MaterialApp(home: KGenreBrowseScreen(entry: entry)));
    await tester.pumpAndSettle();
    expect(find.text('G 0'), findsOneWidget);
    expect(client.starts, [0], reason: 'one request for the first 60-item page');
  });
}
