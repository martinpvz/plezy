import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';

bool _isRecentlyAddedHub(MediaHub hub) {
  final id = (hub.identifier ?? '').toLowerCase();
  return id.contains('recentlyadded') || id.endsWith('.recent');
}

int _addedMs(MediaItem item) {
  final added = item.addedAt ?? 0;
  return added < 100000000000 ? added * 1000 : added;
}

/// What the servers added lately, from the "recently added" hubs the Home
/// already loaded (no extra request): newest first, one entry per title, at
/// most [limit]. Empty when no such hub is loaded.
List<MediaItem> kTvRecentlyAdded(List<MediaHub> hubs, {int limit = 15}) {
  final seen = <String>{};
  final items = <MediaItem>[];
  for (final hub in hubs) {
    if (!_isRecentlyAddedHub(hub)) continue;
    for (final item in hub.items) {
      if (item.kind == MediaKind.unknown || item.kind == MediaKind.folder) continue;
      if (seen.add(item.globalKey)) items.add(item);
    }
  }
  // A stable sort: hubs without dates keep their order.
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final byDate = _addedMs(b.$2).compareTo(_addedMs(a.$2));
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed.take(limit)) e.$2];
}
