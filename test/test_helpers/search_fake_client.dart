import 'dart:async';

import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_genre.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_person.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/utils/media_server_http_client.dart';

import 'media_items.dart';

/// A server for the search screens: answers title searches, people searches,
/// library genres and a genre's paged titles, and records every request, so
/// the phone and the TV view can be driven against the very same data and
/// their request sequences compared.
class FakeSearchClient implements MediaServerClient {
  FakeSearchClient({String serverId = 'srv', this.name = 'Fake'}) : serverId = ServerId(serverId);

  @override
  final ServerId serverId;
  final String name;

  /// Titles a search answers (filtered by library hiding like a server's
  /// `excludedLibraryIds`, not by the query: tests choose what a query finds
  /// through [searchResult]).
  List<MediaItem> Function(String query) searchResult = (_) => const [];

  /// People a search answers.
  List<MediaPerson> people = const [];

  /// Genres per library id.
  final Map<String, List<LibraryGenre>> genres = {};

  /// Titles per `libraryId/genreFilterValue`.
  final Map<String, int> genreTitleCount = {};

  /// Every title search, in order: the query.
  final List<String> queries = [];

  /// The `excludedLibraryIds` of each title search.
  final List<Set<String>> excluded = [];

  /// Every `fetchLibraryGenres` call: the library id.
  final List<String> genreLibraries = [];

  /// Every genre page request: `libraryId/filterValue@offsetxlimit`.
  final List<String> genrePages = [];

  /// Holds title searches (that start with [gateQuery], or all when null)
  /// until completed.
  Completer<void>? searchGate;
  String? gateQuery;

  /// Holds genre listings until completed.
  Completer<void>? genresGate;

  /// Title searches throw while set (a server that is down).
  bool searchDown = false;

  /// Library ids whose genre listing throws.
  final Set<String> genresDown = {};

  /// Genre page requests throw from this offset on (null: never).
  int? genrePagesFailFrom;

  @override
  Object get authenticationSessionId => this;

  @override
  String? get serverName => name;

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;

  /// A movie (or [kind]) of this server in [libraryId].
  MediaItem item(String id, String title, {String libraryId = '1', MediaKind kind = MediaKind.movie, String? thumb}) =>
      testMediaItem(
        id: id,
        kind: kind,
        title: title,
        serverId: serverId.value,
        serverName: name,
        libraryId: libraryId,
        thumbPath: thumb ?? '/p/$id',
      );

  @override
  Future<List<MediaItem>> searchItems(
    String query, {
    int limit = 100,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async {
    queries.add(query);
    excluded.add(excludedLibraryIds);
    abort?.throwIfAborted();
    final gate = searchGate;
    if (gate != null && (gateQuery == null || query.startsWith(gateQuery!))) await gate.future;
    abort?.throwIfAborted();
    if (searchDown) throw Exception('server down');
    return searchResult(query);
  }

  @override
  Future<List<MediaPerson>> searchPeople(
    String query, {
    int limit = defaultPeopleSearchLimit,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async {
    abort?.throwIfAborted();
    return people;
  }

  @override
  Future<List<LibraryGenre>> fetchLibraryGenres(String libraryId, {required MediaKind libraryKind}) async {
    genreLibraries.add(libraryId);
    final gate = genresGate;
    if (gate != null) await gate.future;
    if (genresDown.contains(libraryId)) throw Exception('genres down');
    return genres[libraryId] ?? const [];
  }

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    final value = query.filters.single.values.single;
    genrePages.add('$libraryId/$value@${query.offset}x${query.limit}');
    if (genrePagesFailFrom != null && query.offset >= genrePagesFailFrom!) throw Exception('page down');
    final total = genreTitleCount['$libraryId/$value'] ?? 0;
    final from = query.offset.clamp(0, total);
    final to = (query.offset + query.limit).clamp(0, total);
    return LibraryPage(
      items: [
        for (var i = from; i < to; i++)
          item('$serverId-$libraryId-$value-$i', '$name $libraryId $value $i', libraryId: libraryId, thumb: '/p/$i'),
      ],
      totalCount: total,
      offset: query.offset,
    );
  }

  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) => 'http://fake.invalid${path ?? ''}';

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
