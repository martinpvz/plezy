import 'dart:async';

import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_filter_result.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/media_sort.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/utils/media_server_http_client.dart';

import 'media_items.dart';

/// One request a view made to [FakeLibraryClient].
typedef FakeLibraryRequest = ({String kind, int start, int size});

/// A server with one library of [browseCount] movies and [collectionCount]
/// collections that records every page request, so the phone and TV views can
/// be driven against the very same data and their request sequences compared.
class FakeLibraryClient implements MediaServerClient {
  FakeLibraryClient({
    String serverId = 'srv',
    this.browseCount = 150,
    this.collectionCount = 90,
    this.itemPrefix = 'Movie',
  }) : serverId = ServerId(serverId);

  @override
  final ServerId serverId;

  final int browseCount;
  final int collectionCount;

  /// Titles items as `$itemPrefix N`; change it to stand for another
  /// profile's data. [prefixByLibrary] overrides it per library id.
  String itemPrefix;
  final Map<String, String> prefixByLibrary = {};

  /// The library ids every page request was for.
  final List<String> libraryIds = [];

  /// Every page request in order: `browse` or `collections`, offset and size.
  final List<FakeLibraryRequest> requests = [];

  /// Holds every page response until completed, when set.
  Completer<void>? gate;

  /// Pages starting at or after this offset throw (null: none fail).
  int? failFromStart;

  /// Every page request throws while set (a server that is down).
  bool failAll = false;

  List<FakeLibraryRequest> of(String kind) => [
    for (final r in requests)
      if (r.kind == kind) r,
  ];

  @override
  Object get authenticationSessionId => this;

  @override
  String get serverName => 'Fake';

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;

  MediaItem item(String prefix, int i, {MediaKind kind = MediaKind.movie}) => testMediaItem(
    id: '$prefix$i',
    kind: kind,
    title: '$prefix $i',
    serverId: serverId.value,
    thumbPath: '/p/$i',
    leafCount: kind == MediaKind.collection ? 10 : null,
  );

  Future<LibraryPage<MediaItem>> _page(
    String kind,
    String libraryId,
    String? prefix,
    int total,
    int start,
    int size,
  ) async {
    requests.add((kind: kind, start: start, size: size));
    libraryIds.add(libraryId);
    // The answer is decided when asked, like a server's: a later change of
    // [itemPrefix] does not rewrite a response already on its way.
    final p = prefix ?? prefixByLibrary[libraryId] ?? itemPrefix;
    final end = (start + size).clamp(0, total);
    final page = LibraryPage(
      items: [for (var i = start.clamp(0, total); i < end; i++) item(p, i)],
      totalCount: total,
      offset: start,
    );
    final g = gate;
    if (g != null) await g.future;
    if (failAll || (failFromStart != null && start >= failFromStart!)) throw Exception('boom $kind $start');
    return page;
  }

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) => _page('browse', libraryId, null, browseCount, query.offset, query.limit);

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionsPage(
    String libraryId, {
    int? start,
    int? size,
    AbortController? abort,
  }) => _page('collections', libraryId, 'Collection', collectionCount, start ?? 0, size ?? 50);

  @override
  Future<List<MediaHub>> fetchLibraryHubs(
    String libraryId, {
    required String libraryName,
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    MediaKind? libraryKind,
    HubFetchDiagnostics? diagnostics,
  }) async => [
    MediaHub(
      id: 'recent',
      title: 'Recently added',
      type: 'movie',
      items: [for (var i = 0; i < 8; i++) item('Hub', i)],
      size: 8,
    ),
  ];

  @override
  Future<List<MediaSort>> fetchSortOptions(String libraryId, {String? libraryType}) async => const [];

  @override
  Future<LibraryFilterResult> fetchLibraryFiltersWithValues(String libraryId, {MediaKind? libraryKind}) async =>
      LibraryFilterResult.empty;

  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) => 'http://fake.invalid${path ?? ''}';

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
