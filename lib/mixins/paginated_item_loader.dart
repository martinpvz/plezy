import 'dart:async';

import 'package:flutter/widgets.dart';

import '../kinora/data/k_paged_items.dart';
import '../media/library_query.dart';
import '../utils/media_server_http_client.dart';

/// Sparse-loading state + fetch orchestration for paginated item grids/lists.
///
/// A thin State adapter over [KPagedItems], the one paging engine the phone
/// and TV views share (the engine owns dedupe, retry, abort and generation
/// logic; this mixin only wires it to `setState`).
///
/// State lives in [loadedItems] (index → item) and [totalSize]. Subclasses
/// provide [fetchPage] to hit an endpoint; the mixin handles dedupe, retry
/// with backoff, abort propagation, and request-generation invalidation so
/// reloads don't collide with in-flight fetches.
///
/// Typical lifecycle:
/// 1. Subclass's `loadItems` calls [resetPaginationState] inside `setState`,
///    then awaits [loadInitialPage].
/// 2. On scroll, subclass calls [ensureRangeLoaded] with the visible index
///    range. Eager prefetch ahead of the viewport via [prefetchAhead].
/// 3. On dispose, subclass calls [disposePagination].
mixin PaginatedItemLoader<T, W extends StatefulWidget> on State<W> {
  late final KPagedItems<T> _engine = _createEngine();

  KPagedItems<T> _createEngine() {
    final engine = KPagedItems<T>(
      fetch: (start, size, abort) => fetchPage(start, size, abort),
      autoRetry: true,
      onPageLoaded: (start, items) => onPageLoaded(start, items),
      onPaginationStateChanged: () => onPaginationStateChanged(),
      canApply: () => mounted,
    );
    engine.addListener(() {
      if (mounted) setState(() {});
    });
    return engine;
  }

  /// Sparse map of loaded items, keyed by position.
  Map<int, T> get loadedItems => _engine.loadedItems;

  /// Total items on the server. 0 until the first page completes.
  int get totalSize => _engine.totalSize;
  set totalSize(int value) => _engine.totalSize = value;

  Object? get paginationError => _engine.paginationError;
  bool get isPaginationLoading => _engine.isPaginationLoading;

  /// Fetch a page of items. Subclass implements this — typically delegating
  /// to a paginated client method that returns a [LibraryPage].
  Future<LibraryPage<T>> fetchPage(int start, int size, AbortController? abort);

  /// Hook fired after each successful page merge. Default: no-op.
  /// Override for image prefetch, syncing a base-class `items` list, etc.
  void onPageLoaded(int _, List<T> _) {}

  /// Hook fired when a lazy page starts or finishes loading, or fails.
  /// Override when the surrounding UI exposes loading or retry state.
  void onPaginationStateChanged() {}

  /// Synchronously clear pagination state and bump the generation counter.
  /// Call from inside the subclass's `setState` before awaiting
  /// [loadInitialPage]. Aborts any in-flight fetches from the previous load.
  void resetPaginationState() => _engine.reset();

  /// Fetch the first page. Await from outside `setState`. Mutates
  /// [loadedItems] and [totalSize] on success; throws on failure.
  Future<LibraryPage<T>> loadInitialPage(int pageSize) async {
    final result = await loadInitialPageWithStatus(pageSize);
    return result.page;
  }

  /// Like [loadInitialPage], but reports whether the fetched page was still
  /// current and actually merged into [loadedItems].
  Future<({LibraryPage<T> page, bool applied})> loadInitialPageWithStatus(int pageSize) =>
      _engine.loadInitialPageWithStatus(pageSize);

  /// Fetch any unloaded items inside [firstIndex, firstIndex + visibleCount)
  /// with [buffer] extra indices on each side. Serialized — only one
  /// range-fetch runs at a time — and re-checks after each success so a
  /// single call can backfill multiple gaps.
  Future<void> ensureRangeLoaded(int firstIndex, int visibleCount, {int buffer = 100}) =>
      _engine.ensureRangeLoaded(firstIndex, visibleCount, buffer: buffer);

  /// Throttled eager prefetch: if anything immediately outside the viewport
  /// is unloaded, fetch a page. Runs at most once per 100ms.
  void prefetchAhead(int firstIndex, int visibleCount, {int pageSize = 200}) =>
      _engine.prefetchAhead(firstIndex, visibleCount, pageSize: pageSize);

  /// Evict entries far from [centerIndex] once [loadedItems] exceeds
  /// [threshold], keeping [maxKeep] entries centered on [centerIndex].
  void evictDistantItems(int centerIndex, {int maxKeep = 500, int threshold = 600}) =>
      _engine.evictDistantItems(centerIndex, maxKeep: maxKeep, threshold: threshold);

  /// Remove the item at [index] and shift higher indices down by one.
  /// Mirrors the "one item deleted on the server" invariant: decrements
  /// [totalSize] even if [index] wasn't in the sparse map (evicted).
  void removeLoadedItemAndShift(int index) => _engine.removeLoadedItemAndShift(index);

  /// Refetch the loaded span in place — the sparse-grid equivalent of Plex
  /// Web's `repopulateRange`. The old items stay rendered while the fetch
  /// runs; on success the span is replaced wholesale and [totalSize] adopts
  /// the server's new count, so server-side additions materialize at their
  /// sorted positions and removals disappear with no clearing and no
  /// skeleton flash. On failure the old content stays untouched
  /// (best-effort background refresh; the staleness paths recover).
  ///
  /// [anchorId] (resolved through [idOf]) reports where a caller-chosen item
  /// moved, so the caller can compensate the scroll offset and keep it
  /// visually stationary. A null result means nothing was applied.
  ///
  /// [maxSpan] bounds the refetched request: a sparse map holding disjoint
  /// clusters (initial pages plus an alpha-jump target) would otherwise span
  /// nearly the whole library in one call. When the span exceeds it, entries
  /// outside a [maxSpan]-wide window centered on [windowCenter] are dropped
  /// first — they degrade to ordinary unloaded slots the scroll path
  /// refetches on demand. Callers that cache per-index state (focus nodes)
  /// evict theirs to the same window.
  Future<({int? anchorOldIndex, int? anchorNewIndex})?> repopulateLoadedRange({
    required String Function(T item) idOf,
    String? anchorId,
    int? maxSpan,
    int? windowCenter,
  }) => _engine.repopulateLoadedRange(idOf: idOf, anchorId: anchorId, maxSpan: maxSpan, windowCenter: windowCenter);

  /// Discard the "fetch in flight" markers. In-flight network requests keep
  /// running but are no longer considered for dedupe — the next
  /// [ensureRangeLoaded] / [prefetchAhead] will re-scan the visible range.
  /// Used by scroll-idle handlers after a fast scroll where earlier eager
  /// prefetches are aimed at a now-irrelevant region.
  void clearPendingRanges() => _engine.clearPendingRanges();

  /// Ensure the page containing [index] is fetched (or already fetched).
  /// For callers that don't track viewport geometry — trigger this when a
  /// skeleton for [index] is built, and the containing page will backfill.
  /// Dedupes so multiple skeletons in the same page share one fetch.
  void ensureIndexLoaded(int index, {int pageSize = 200}) => _engine.ensureIndexLoaded(index, pageSize: pageSize);

  /// Aborts in-flight requests and cancels timers. Call from `dispose()`.
  void disposePagination() => _engine.cancel();
}
