part of '../media_detail_screen.dart';

/// Keeps the seasons' watched counts (the ring / check beside each season's
/// name) current without reloading the page: marking an episode or a season,
/// or coming back from the player, moves them in place.
extension _MediaDetailSeasonProgress on _MediaDetailScreenState {
  /// Re-reads the season rows' counts and patches them into [_seasons]: the
  /// rows, their order, the selection and the episode lists stay as they are.
  /// A failure keeps the counts on screen.
  Future<void> _refreshSeasonProgress() async {
    if (!_canUseDetail || !_metadata.isShow || _showEpisodesDirectly || _seasons.isEmpty) return;
    final MediaServerClient? client = widget.isOffline ? null : _getMediaClientForMetadata(context);
    if (!widget.isOffline && client == null) return;

    WatchStateStore? store;
    try {
      store = context.read<WatchStateStore>();
    } on ProviderNotFoundException {
      store = null;
    }
    final watermark = store?.observationWatermark;
    final epoch = store?.observationEpoch;

    final List<MediaItem> fresh;
    try {
      fresh = client != null
          ? await client.fetchChildren(_metadata.id)
          : context.read<DownloadProvider>().downloadedSeasonsForShow(_metadata.globalKey, showFallback: _metadata);
    } catch (e) {
      appLogger.d('Season progress refresh failed', error: e);
      return;
    }
    if (!_canUseDetail) return;

    final observed = <({MediaItem item, String? clientScope})>[];
    setStateIfMounted(() {
      for (final season in fresh) {
        final i = _seasons.indexWhere((s) => s.id == season.id);
        if (i < 0) continue;
        final updated = _seasons[i].copyWith(
          leafCount: season.leafCount ?? _seasons[i].leafCount,
          viewedLeafCount: season.viewedLeafCount,
        );
        _seasons[i] = updated;
        observed.add((item: updated, clientScope: client?.cacheServerId));
      }
    });
    // The read is authoritative for these seasons: an older local mark on one
    // (a season marked, then an episode unmarked) stops overriding it.
    if (store != null && watermark != null && epoch != null && client != null) {
      store.recordObservations(observed, watermark: watermark, epoch: epoch);
    }
  }
}
