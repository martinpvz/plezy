// the featured collection's server connects a moment after Home.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/featured_trailer_row.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/models/featured_collection_choice.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/data_aggregation_service.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

class _Client implements MediaServerClient {
  int calls = 0;

  @override
  ServerId get serverId => ServerId('s2');

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionPage(
    String collectionId, {
    int? start,
    int? size,
    String? libraryId,
    String? libraryTitle,
    Object? abort,
  }) async {
    calls++;
    return LibraryPage(
      items: [testMediaItem(id: 'm', title: 'Movie', serverId: 's2')],
      totalCount: 1,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    final settings = await SettingsService.getInstance();
    await settings.write(
      SettingsService.featuredCollection,
      const FeaturedCollectionChoice(serverId: 's2', collectionId: 'c1', title: 'Tendencias'),
    );
    KFeaturedRowCache.debugReset();
  });

  testWidgets('the row appears once its server connects and Home merges it', (tester) async {
    final manager = MultiServerManager();
    final servers = MultiServerProvider(manager, DataAggregationService(manager));
    addTearDown(servers.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final home = ValueNotifier<int>(0);
    addTearDown(home.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<MultiServerProvider?>.value(
        value: servers,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: KFeaturedTrailerRow(
                scrollController: scroll,
                onOpenItem: (_) {},
                refreshListenable: home,
                refreshToken: () => home.value,
                itemEnricher: (_) async => null,
                resolveTrailer: (_) async => null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final client = _Client();
    manager.debugRegisterClientForTesting(client); // 2 s later: server 2 is up...
    home.value++; // ...and DiscoverProvider merges its hubs
    await tester.pump();
    await tester.pump();
    expect(client.calls, 1, reason: 'nobody asked the server for the collection');
    expect(find.text('Tendencias'), findsOneWidget);
  });
}
