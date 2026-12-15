import 'dart:async';

import 'package:plezy/kinora/channels/channel_availability.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/utils/media_server_http_client.dart' show AbortController;

import '../../test_helpers/media_items.dart';

/// A title of [FakeChannelServer]: the item plus the studio and network
/// filter values it answers to.
class FakeTitle {
  FakeTitle(this.item, {this.studios = const [], this.networks = const []});
  final MediaItem item;
  final List<String> studios;
  final List<String> networks;
}

/// A server that only knows how to answer filtered, sorted, paged library
/// queries (what the channel code asks for), and records every one.
class FakeChannelServer implements MediaServerClient {
  FakeChannelServer({this.serverIdValue = 'srv'});

  final String serverIdValue;
  final Map<String, List<FakeTitle>> libraries = {};
  final List<(String libraryId, LibraryQuery query)> queries = [];

  /// Throws on the next queries while positive.
  int failures = 0;

  int _nextId = 0;

  /// Adds [count] titles of [studio] (or [network]) to [libraryId].
  void add(
    String libraryId,
    MediaKind kind, {
    String? studio,
    String? network,
    int count = 1,
    String? title,
    int? viewOffsetMs,
    int? viewedLeafCount,
    bool watched = false,
  }) {
    for (var i = 0; i < count; i++) {
      final n = _nextId++;
      final name = '${title ?? studio ?? network} $n';
      libraries
          .putIfAbsent(libraryId, () => [])
          .add(
            FakeTitle(
              testMediaItem(
                id: 'item-$n',
                kind: kind,
                title: name,
                studio: studio,
                year: 1990 + n % 30,
                addedAt: 1000 + n,
                lastViewedAt: viewOffsetMs != null || viewedLeafCount != null || watched ? 5000 + n : null,
                durationMs: 6000000,
                viewOffsetMs: viewOffsetMs,
                leafCount: kind == MediaKind.show ? 10 : null,
                viewedLeafCount: viewedLeafCount,
                thumbPath: '/library/metadata/$n/thumb/1',
                artPath: '/library/metadata/$n/art/1',
                serverId: serverIdValue,
                libraryId: libraryId,
              ),
              studios: [?studio],
              networks: [?network],
            ),
          );
    }
  }

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerId get serverId => ServerId(serverIdValue);

  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) =>
      path == null ? '' : 'https://server.invalid$path?w=$width&h=$height';

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    queries.add((libraryId, query));
    if (failures > 0) {
      failures--;
      throw StateError('server unavailable');
    }
    bool matches(FakeTitle title) {
      for (final filter in query.filters) {
        final own = filter.field == kChannelNetworkField ? title.networks : title.studios;
        final hit = own.any(filter.values.contains);
        if (filter.op.isNegated ? hit : !hit) return false;
      }
      return true;
    }

    int key(MediaItem item) => switch (query.sort?.field) {
      'lastViewedAt' => item.lastViewedAt ?? 0,
      'originallyAvailableAt' => item.year ?? 0,
      _ => item.addedAt ?? 0,
    };
    final all = [
      for (final title in libraries[libraryId] ?? const <FakeTitle>[])
        if (matches(title)) title.item,
    ]..sort((a, b) => key(b).compareTo(key(a)));
    final page = all.skip(query.offset).take(query.limit).toList();
    return LibraryPage<MediaItem>(items: page, totalCount: all.length, offset: query.offset);
  }

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaLibrary fakeLibrary(String id, MediaKind kind, {String serverId = 'srv', int? updatedAt}) => MediaLibrary(
  id: id,
  backend: MediaBackend.plex,
  title: kind == MediaKind.movie ? 'Movies' : 'Shows',
  kind: kind,
  serverId: serverId,
  updatedAt: updatedAt,
);

/// Lists, as a library's studio values, the distinct studios and networks of
/// the titles [server] holds for it. Counts its calls.
class FakeStudioLister {
  FakeStudioLister(this.server);
  final FakeChannelServer server;
  int calls = 0;
  bool fail = false;

  /// While set, answers wait for it.
  Completer<void>? gate;

  Future<List<KStudioValue>> call(MediaServerClient client, MediaLibrary library) async {
    calls++;
    final held = gate;
    if (held != null) await held.future;
    if (fail) throw StateError('studios unavailable');
    final titles = server.libraries[library.id] ?? const <FakeTitle>[];
    return [
      for (final studio in {for (final title in titles) ...title.studios})
        KStudioValue(field: kChannelStudioField, value: studio, title: studio),
      for (final network in {for (final title in titles) ...title.networks})
        KStudioValue(field: kChannelNetworkField, value: network, title: network),
    ];
  }
}

class MemoryChannelsStore implements KChannelsStore {
  String? value;
  int writes = 0;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String next) async {
    writes++;
    value = next;
  }
}

class MemoryAvailabilityStore implements KAvailabilityStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String next) async => value = next;
}
