import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_kind.dart';
import '../utils/global_key_utils.dart';
import 'download_models.dart';

/// What a row of the Downloads page stands for.
enum DownloadGroupKind { movie, series, album }

/// One row of the Downloads page: a movie, a series (all its downloaded and
/// queued episodes) or an album, with the download keys of its leaves.
class DownloadGroup {
  const DownloadGroup({
    required this.kind,
    required this.key,
    required this.title,
    required this.leafKeys,
    this.item,
    this.leaves = const [],
  });

  final DownloadGroupKind kind;

  /// Global key of the movie, show or album.
  final String key;
  final String title;

  /// Download keys of the movie / episodes / tracks, in display order.
  final List<String> leafKeys;

  /// The movie itself, or the stored show / album row when there is one.
  final MediaItem? item;

  /// Metadata of each leaf, same order as [leafKeys].
  final List<MediaItem> leaves;
}

/// The state a group shows: the most urgent state of its leaves.
enum DownloadGroupState { downloading, queued, paused, failed, completed }

/// Counts, bytes and progress of a [DownloadGroup], computed from its leaves.
/// Value equality makes it a good `select` result: a row only rebuilds when
/// something it shows moved.
class DownloadSummary {
  const DownloadSummary({
    required this.state,
    required this.itemsDone,
    required this.itemsTotal,
    required this.bytesOnDisk,
    required this.bytesTotal,
    required this.fraction,
    required this.failedCount,
    this.timeLeft,
  });

  static const empty = DownloadSummary(
    state: DownloadGroupState.completed,
    itemsDone: 0,
    itemsTotal: 0,
    bytesOnDisk: 0,
    bytesTotal: 0,
    fraction: 0,
    failedCount: 0,
  );

  final DownloadGroupState state;

  /// Completed leaves / leaves that are not cancelled.
  final int itemsDone;
  final int itemsTotal;

  /// Bytes already stored: finished leaves in full, running ones as far as
  /// they got.
  final int bytesOnDisk;

  /// Size of the whole group once finished, as far as it is known: leaves of
  /// unknown size count as the average of the known ones; 0 when none is known.
  final int bytesTotal;

  /// 0..1 over the whole group, rounded to half a percent.
  final double fraction;
  final int failedCount;

  /// Raw time left from the smoothed speed (seconds, rounded to 5); null until
  /// the speed is steady. Run it through a `TimeLeftStabilizer` to show it.
  final Duration? timeLeft;

  bool get isActive => state == DownloadGroupState.downloading || state == DownloadGroupState.queued;

  @override
  bool operator ==(Object other) =>
      other is DownloadSummary &&
      other.state == state &&
      other.itemsDone == itemsDone &&
      other.itemsTotal == itemsTotal &&
      other.bytesOnDisk == bytesOnDisk &&
      other.bytesTotal == bytesTotal &&
      other.fraction == fraction &&
      other.failedCount == failedCount &&
      other.timeLeft == timeLeft;

  @override
  int get hashCode =>
      Object.hash(state, itemsDone, itemsTotal, bytesOnDisk, bytesTotal, fraction, failedCount, timeLeft);
}

/// Groups owned downloads into page rows: movies one each, episodes under their
/// show, tracks under their album. Downloads without metadata (still being
/// hydrated) are left out until it arrives, as the old tree did. Cancelled
/// leaves are skipped.
List<DownloadGroup> groupDownloads({
  required Map<String, DownloadProgress> downloads,
  required Map<String, MediaItem> metadata,
}) {
  final movies = <DownloadGroup>[];
  final seriesLeaves = <String, List<MapEntry<String, MediaItem>>>{};
  final albumLeaves = <String, List<MapEntry<String, MediaItem>>>{};

  for (final entry in downloads.entries) {
    if (entry.value.status == DownloadStatus.cancelled) continue;
    final meta = metadata[entry.key];
    if (meta == null) continue;
    if (meta.isEpisode) {
      final showKey = _containerKey(meta, meta.grandparentId) ?? 'unknown:${meta.id}';
      seriesLeaves.putIfAbsent(showKey, () => []).add(MapEntry(entry.key, meta));
    } else if (meta.kind == MediaKind.track) {
      final albumKey = _containerKey(meta, meta.parentId) ?? 'unknown:${meta.id}';
      albumLeaves.putIfAbsent(albumKey, () => []).add(MapEntry(entry.key, meta));
    } else {
      movies.add(
        DownloadGroup(
          kind: DownloadGroupKind.movie,
          key: entry.key,
          title: meta.displayTitle,
          leafKeys: [entry.key],
          item: meta,
          leaves: [meta],
        ),
      );
    }
  }

  int order(MapEntry<String, MediaItem> a, MapEntry<String, MediaItem> b) {
    final season = (a.value.parentIndex ?? 0).compareTo(b.value.parentIndex ?? 0);
    return season != 0 ? season : (a.value.index ?? 0).compareTo(b.value.index ?? 0);
  }

  DownloadGroup container(
    DownloadGroupKind kind,
    String key,
    List<MapEntry<String, MediaItem>> leaves,
    String Function(MediaItem leaf) titleOf,
  ) {
    leaves.sort(order);
    return DownloadGroup(
      kind: kind,
      key: key,
      title: metadata[key]?.displayTitle ?? titleOf(leaves.first.value),
      leafKeys: [for (final e in leaves) e.key],
      item: metadata[key],
      leaves: [for (final e in leaves) e.value],
    );
  }

  return [
    ...movies,
    for (final e in seriesLeaves.entries)
      container(DownloadGroupKind.series, e.key, e.value, (leaf) => leaf.grandparentTitle ?? leaf.displayTitle),
    for (final e in albumLeaves.entries)
      container(DownloadGroupKind.album, e.key, e.value, (leaf) => leaf.parentTitle ?? leaf.displayTitle),
  ];
}

String? _containerKey(MediaItem leaf, String? containerId) =>
    leaf.serverId == null || containerId == null ? null : buildGlobalKey(ServerId(leaf.serverId!), containerId);

/// Summary of [group]. [speedOf] gives the smoothed bytes per second of a
/// running leaf (null until steady).
///
/// Time left = bytes still to fetch / summed speed of the running leaves. A
/// queued or just-started leaf whose size is not known yet counts as the
/// average of the sizes that are, so a series does not promise to finish early.
DownloadSummary summarizeGroup(
  DownloadGroup group,
  Map<String, DownloadProgress> downloads, {
  double? Function(String key)? speedOf,
}) {
  var done = 0;
  var total = 0;
  var failed = 0;
  var downloading = 0;
  var queued = 0;
  var paused = 0;
  var onDisk = 0;
  // Failed leaves have no size of their own in the total, so what they had
  // stored does not count as progress either.
  var failedBytes = 0;
  var knownSizeSum = 0;
  var knownSizeCount = 0;
  var bytesLeftKnown = 0;
  var unknownActive = 0;
  var speed = 0.0;
  var hasSpeed = false;

  for (final key in group.leafKeys) {
    final p = downloads[key];
    if (p == null) continue;
    total++;
    final size = p.totalBytes > p.downloadedBytes ? p.totalBytes : p.downloadedBytes;
    switch (p.status) {
      case DownloadStatus.completed:
        done++;
        onDisk += size;
        if (size > 0) {
          knownSizeSum += size;
          knownSizeCount++;
        }
      case DownloadStatus.failed:
        failed++;
        onDisk += p.downloadedBytes;
        failedBytes += p.downloadedBytes;
      case DownloadStatus.paused || DownloadStatus.partial:
        paused++;
        onDisk += p.downloadedBytes;
        if (p.totalBytes > 0) {
          knownSizeSum += p.totalBytes;
          knownSizeCount++;
        }
      case DownloadStatus.downloading || DownloadStatus.queued:
        if (p.status == DownloadStatus.downloading) {
          downloading++;
        } else {
          queued++;
        }
        onDisk += p.downloadedBytes;
        if (p.totalBytes > 0) {
          knownSizeSum += p.totalBytes;
          knownSizeCount++;
          bytesLeftKnown += p.totalBytes - p.downloadedBytes;
        } else {
          unknownActive++;
        }
        final s = p.status == DownloadStatus.downloading ? speedOf?.call(key) : null;
        if (s != null) {
          speed += s;
          hasSpeed = true;
        }
      case DownloadStatus.cancelled:
        total--;
    }
  }

  final state = downloading > 0
      ? DownloadGroupState.downloading
      : queued > 0
      ? DownloadGroupState.queued
      : paused > 0
      ? DownloadGroupState.paused
      : failed > 0
      ? DownloadGroupState.failed
      : DownloadGroupState.completed;

  // Fraction over the sizes we know; leaves of unknown size count as average.
  final averageSize = knownSizeCount > 0 ? knownSizeSum / knownSizeCount : 0.0;
  final estimatedTotal = knownSizeSum + averageSize * unknownActive;
  final double fraction;
  if (estimatedTotal > 0) {
    fraction = ((onDisk - failedBytes) / estimatedTotal).clamp(0.0, 1.0);
  } else {
    fraction = total == 0 ? 0 : done / total;
  }
  final rounded = (fraction * 200).round() / 200;

  Duration? timeLeft;
  if (hasSpeed && speed > 0 && (state == DownloadGroupState.downloading)) {
    final left = bytesLeftKnown + averageSize * unknownActive;
    if (left > 0) {
      final seconds = (left / speed / 5).ceil() * 5;
      timeLeft = Duration(seconds: seconds);
    }
  }

  return DownloadSummary(
    state: state,
    itemsDone: done,
    itemsTotal: total,
    bytesOnDisk: onDisk,
    bytesTotal: estimatedTotal.round(),
    fraction: rounded,
    failedCount: failed,
    timeLeft: timeLeft,
  );
}
