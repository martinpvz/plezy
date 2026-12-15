import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../exceptions/media_server_exceptions.dart';
import '../../media/library_query.dart';
import '../../utils/media_server_http_client.dart';

/// Fetches one page of a paginated listing.
typedef KPageFetcher<T> = Future<LibraryPage<T>> Function(int start, int size, AbortController? abort);

/// The one paging engine behind every library grid, phone and TV.
///
/// Sparse state ([loadedItems] by position, [totalSize]) plus everything that
/// keeps fetching honest: in-flight dedupe, abort and generation invalidation
/// (a result that arrives after a [reset] or [cancel] is dropped, never
/// merged), a failure state ([error]) and an explicit [retry].
///
/// Two ways to drive it:
///  * sequential (the TV grids): [loadNext] appends the next page, never
///    asks again after a failure until [retry], and is a no-op while a
///    request is in flight;
///  * random access (the phone grids): [ensureRangeLoaded] /
///    [prefetchAhead] / [ensureIndexLoaded] fetch whatever the viewport
///    shows; with [autoRetry] a failed range is retried on a backoff.
///
/// It is a plain [ChangeNotifier]: views listen and rebuild. The phone's
/// `PaginatedItemLoader` mixin hosts one and forwards `setState`.
class KPagedItems<T> extends ChangeNotifier {
  KPagedItems({
    required this.fetch,
    this.autoRetry = false,
    this.onPageLoaded,
    this.onPaginationStateChanged,
    this.canApply,
  });

  final KPageFetcher<T> fetch;

  /// Whether a failed range fetch is retried on a backoff (500 ms doubling,
  /// capped at 8 s). The phone grids do (their skeletons have no retry
  /// button); the TV grids never do (a failed page shows Retry instead).
  final bool autoRetry;

  /// Fired after each successful page merge, with the page's start offset.
  final void Function(int start, List<T> items)? onPageLoaded;

  /// Fired when a lazy page starts or finishes loading, or fails.
  final VoidCallback? onPaginationStateChanged;

  /// Whether results may still be applied (a host that went away says no).
  final bool Function()? canApply;

  /// Sparse map of loaded items, keyed by position.
  final Map<int, T> loadedItems = {};

  /// Total items on the server. 0 until the first page completes.
  int totalSize = 0;

  final Set<int> _loadingRanges = {};
  AbortController? _cancelToken = AbortController();
  Object? _error;
  bool _disposed = false;

  /// Monotonic generation, bumped on reset / cancel so stale fetches are
  /// discarded instead of mutating state from a prior load.
  int _requestId = 0;

  int _retryCount = 0;
  Timer? _retryTimer;
  bool _visibleRangeLoading = false;
  DateTime? _lastEagerPrefetch;
  VoidCallback? _scheduledRetry;

  /// Size of the page whose response set [totalSize] to a [fallbackPageTotal]
  /// sentinel, or null when the total looks authoritative.
  int? _openEndedPageSize;

  // Sequential-mode state.
  bool _busy = false;
  bool _loaded = false;

  /// The last failure, null once a request started again.
  Object? get error => _error;
  Object? get paginationError => _error;

  /// A request failed and nothing has asked again yet ([retry] does).
  bool get failed => _error != null;

  /// Whether a request is in flight (sequential or ranged).
  bool get isLoading => _busy || _loadingRanges.isNotEmpty;
  bool get isPaginationLoading => _loadingRanges.isNotEmpty;

  /// Sequential mode: a first page has been applied (even an empty one).
  bool get hasLoaded => _loaded;

  /// Sequential mode: more may be fetched after what is loaded.
  bool get hasMore => !_loaded || loadedItems.length < totalSize;

  /// The generation a result must still carry to be applied; bumped by every
  /// [reset] and [cancel].
  int get generation => _requestId;

  bool get _applies => !_disposed && (canApply?.call() ?? true);

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // ------------------------------------------------------------ lifecycle ---

  /// Clears every item and the failure state and aborts in-flight fetches;
  /// their results are dropped. Does not notify: callers reset inside their
  /// own state change, [resetAndNotify] is the standalone form.
  void reset() {
    _requestId++;
    _cancelToken?.abort();
    _cancelToken = AbortController();
    _retryTimer?.cancel();
    _retryCount = 0;
    _visibleRangeLoading = false;
    _lastEagerPrefetch = null;
    _scheduledRetry = null;
    _error = null;
    _openEndedPageSize = null;
    _busy = false;
    _loaded = false;
    loadedItems.clear();
    _loadingRanges.clear();
    totalSize = 0;
  }

  void resetAndNotify() {
    reset();
    _changed();
  }

  /// Aborts in-flight requests and cancels timers; results that still arrive
  /// are dropped. Safe to call more than once.
  void cancel() {
    _requestId++;
    _cancelToken?.abort();
    _cancelToken = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _loadingRanges.clear();
    _busy = false;
    _error = null;
    _scheduledRetry = null;
  }

  @override
  void dispose() {
    cancel();
    _disposed = true;
    super.dispose();
  }

  // ----------------------------------------------------------- sequential ---

  /// Appends the next [pageSize] items (the first page when nothing is
  /// loaded). One request at a time; after a failure it asks nothing until
  /// [retry], so a view that calls it on every frame cannot loop.
  Future<void> loadNext(int pageSize) async {
    if (_busy || _error != null || !hasMore) return;
    final generation = _requestId;
    _busy = true;
    _changed();
    try {
      final start = loadedItems.length;
      final page = await fetch(start, pageSize, _cancelToken);
      if (generation != _requestId || !_applies) return;
      for (var i = 0; i < page.items.length; i++) {
        loadedItems[start + i] = page.items[i];
      }
      // An empty page means nothing exists from here on, whatever the count.
      totalSize = page.items.isEmpty ? loadedItems.length : page.totalCount;
      _loaded = true;
      _busy = false;
      onPageLoaded?.call(start, page.items);
      _changed();
    } catch (e) {
      if (generation != _requestId || !_applies) return;
      if (e is MediaServerHttpException && e.type == MediaServerHttpErrorType.cancelled) {
        _busy = false;
        _changed();
        return;
      }
      _busy = false;
      _error = e;
      // A failed first page is not "loaded": retry must be able to ask again.
      _loaded = loadedItems.isNotEmpty;
      _changed();
    }
  }

  /// Clears the failure and asks again: exactly one request, for the page
  /// that failed. No-op when nothing failed.
  Future<void> retry(int pageSize) {
    if (_error == null) return Future.value();
    _error = null;
    return loadNext(pageSize);
  }

  // --------------------------------------------------------- random access ---

  /// Record whether [page], fetched from [start] with [requestedSize], carries
  /// a [fallbackPageTotal] sentinel rather than the server's own count.
  void _trackOpenEndedTotal(int start, int requestedSize, LibraryPage<T> page) {
    final count = page.items.length;
    final sentinel = requestedSize > 0 && count >= requestedSize && page.totalCount == start + count + 1;
    _openEndedPageSize = sentinel ? requestedSize : null;
  }

  /// Fetch the first page. Mutates [loadedItems] and [totalSize] on success;
  /// throws on failure. Does not notify (the caller publishes its own state).
  Future<({LibraryPage<T> page, bool applied})> loadInitialPageWithStatus(int pageSize) async {
    final generation = _requestId;
    late final LibraryPage<T> result;
    try {
      result = await fetch(0, pageSize, _cancelToken);
    } catch (_) {
      if (generation != _requestId || !_applies) {
        return (page: LibraryPage<T>(items: const [], totalCount: 0), applied: false);
      }
      rethrow;
    }
    if (generation != _requestId || !_applies) return (page: result, applied: false);

    for (var i = 0; i < result.items.length; i++) {
      loadedItems[i] = result.items[i];
    }
    totalSize = result.totalCount;
    _loaded = true;
    _trackOpenEndedTotal(0, pageSize, result);
    onPageLoaded?.call(0, result.items);
    return (page: result, applied: true);
  }

  /// Fetch any unloaded items inside [firstIndex, firstIndex + visibleCount)
  /// with [buffer] extra indices on each side. Serialized — only one
  /// range-fetch runs at a time — and re-checks after each success so a
  /// single call can backfill multiple gaps.
  Future<void> ensureRangeLoaded(int firstIndex, int visibleCount, {int buffer = 100}) async {
    if (_visibleRangeLoading || totalSize == 0) return;

    final rangeStart = (firstIndex - buffer).clamp(0, totalSize);
    final rangeEnd = (firstIndex + visibleCount + buffer).clamp(0, totalSize);

    int? fetchStart;
    int? fetchEnd;
    for (var i = rangeStart; i < rangeEnd; i++) {
      if (!loadedItems.containsKey(i) && !_loadingRanges.contains(i)) {
        fetchStart ??= i;
        fetchEnd = i + 1;
      }
    }
    if (fetchStart == null || fetchEnd == null) return;

    _retryTimer?.cancel();
    _scheduledRetry = () => ensureRangeLoaded(firstIndex, visibleCount, buffer: buffer);
    _visibleRangeLoading = true;
    try {
      final success = await _fetchRange(fetchStart, fetchEnd - fetchStart);
      if (success && _applies) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (_applies) ensureRangeLoaded(firstIndex, visibleCount, buffer: buffer);
        });
      }
    } finally {
      _visibleRangeLoading = false;
    }
  }

  /// Throttled eager prefetch: if anything immediately outside the viewport
  /// is unloaded, fetch a page. Runs at most once per 100ms.
  void prefetchAhead(int firstIndex, int visibleCount, {int pageSize = 200}) {
    if (totalSize == 0) return;

    final now = DateTime.now();
    if (_lastEagerPrefetch != null && now.difference(_lastEagerPrefetch!) < const Duration(milliseconds: 100)) {
      return;
    }

    final lookAheadStart = (firstIndex + visibleCount).clamp(0, totalSize);
    final lookAheadEnd = (lookAheadStart + visibleCount).clamp(0, totalSize);
    for (var i = lookAheadStart; i < lookAheadEnd; i++) {
      if (!loadedItems.containsKey(i) && !_loadingRanges.contains(i)) {
        _lastEagerPrefetch = now;
        _fetchRange(i, pageSize);
        return;
      }
    }

    final lookBehindStart = (firstIndex - visibleCount).clamp(0, totalSize);
    for (var i = firstIndex - 1; i >= lookBehindStart; i--) {
      if (!loadedItems.containsKey(i) && !_loadingRanges.contains(i)) {
        _lastEagerPrefetch = now;
        // Scanning upward finds the gap's last index: fetch the page that ends
        // there, not one starting there (that would refetch the viewport).
        final start = (i - pageSize + 1).clamp(0, i);
        _fetchRange(start, i - start + 1);
        return;
      }
    }
  }

  /// Evict entries far from [centerIndex] once [loadedItems] exceeds
  /// [threshold], keeping [maxKeep] entries centered on [centerIndex].
  void evictDistantItems(int centerIndex, {int maxKeep = 500, int threshold = 600}) {
    if (loadedItems.length <= threshold) return;
    final halfKeep = maxKeep ~/ 2;
    loadedItems.removeWhere((index, _) => index < centerIndex - halfKeep || index > centerIndex + halfKeep);
  }

  /// Remove the item at [index] and shift higher indices down by one.
  /// Mirrors the "one item deleted on the server" invariant: decrements
  /// [totalSize] even if [index] wasn't in the sparse map (evicted).
  void removeLoadedItemAndShift(int index) {
    _supersedeInFlight();
    loadedItems.remove(index);
    final shifted = <int, T>{};
    for (final entry in loadedItems.entries) {
      if (entry.key > index) {
        shifted[entry.key - 1] = entry.value;
      } else {
        shifted[entry.key] = entry.value;
      }
    }
    loadedItems
      ..clear()
      ..addAll(shifted);
    totalSize = (totalSize - 1).clamp(0, totalSize);
  }

  /// Invalidate every request in flight: their results are dropped, their
  /// markers cleared, any scheduled retry forgotten.
  void _supersedeInFlight() {
    _requestId++;
    _cancelToken?.abort();
    _cancelToken = AbortController();
    _retryTimer?.cancel();
    _retryTimer = null;
    _loadingRanges.clear();
    _scheduledRetry = null;
  }

  /// Refetch the loaded span in place: old items stay until the new page
  /// lands, then the span is replaced wholesale and [totalSize] adopts the
  /// server's new count. On failure the old content stays untouched. See
  /// `PaginatedItemLoader.repopulateLoadedRange`, which documents the
  /// anchor and [maxSpan] semantics.
  Future<({int? anchorOldIndex, int? anchorNewIndex})?> repopulateLoadedRange({
    required String Function(T item) idOf,
    String? anchorId,
    int? maxSpan,
    int? windowCenter,
  }) async {
    if (!_applies || loadedItems.isEmpty || totalSize == 0) return null;
    var indices = loadedItems.keys.toList()..sort();
    if (maxSpan != null && indices.last - indices.first + 1 > maxSpan) {
      final center = (windowCenter ?? indices.first).clamp(indices.first, indices.last);
      final lo = center - maxSpan ~/ 2;
      loadedItems.removeWhere((index, _) => index < lo || index >= lo + maxSpan);
      if (loadedItems.isEmpty) return null;
      indices = loadedItems.keys.toList()..sort();
    }
    final start = indices.first;
    final size = indices.last - start + 1;
    int? anchorOldIndex;
    if (anchorId != null) {
      for (final entry in loadedItems.entries) {
        if (idOf(entry.value) == anchorId) {
          anchorOldIndex = entry.key;
          break;
        }
      }
    }
    // Supersede in-flight fetches: their merges would interleave stale pages
    // into the repopulated span.
    _requestId++;
    _cancelToken?.abort();
    _cancelToken = AbortController();
    _retryTimer?.cancel();
    _loadingRanges.clear();
    _scheduledRetry = null;
    final generation = _requestId;
    final LibraryPage<T> page;
    try {
      page = await fetch(start, size, _cancelToken);
    } catch (_) {
      return null;
    }
    if (generation != _requestId || !_applies) return null;
    int? anchorNewIndex;
    if (anchorId != null) {
      for (var i = 0; i < page.items.length; i++) {
        if (idOf(page.items[i]) == anchorId) {
          anchorNewIndex = start + i;
          break;
        }
      }
    }
    loadedItems.removeWhere((index, _) => index >= start && index < start + size);
    for (var i = 0; i < page.items.length; i++) {
      loadedItems[start + i] = page.items[i];
    }
    totalSize = page.totalCount;
    loadedItems.removeWhere((index, _) => index >= totalSize);
    _changed();
    _trackOpenEndedTotal(start, size, page);
    onPageLoaded?.call(start, page.items);
    return (anchorOldIndex: anchorOldIndex, anchorNewIndex: anchorNewIndex);
  }

  /// Discard the "fetch in flight" markers. In-flight network requests keep
  /// running but are no longer considered for dedupe.
  void clearPendingRanges() {
    _loadingRanges.clear();
  }

  /// Ensure the page containing [index] is fetched (or already fetched).
  /// Dedupes so multiple skeletons in the same page share one fetch.
  void ensureIndexLoaded(int index, {int pageSize = 200}) {
    if (totalSize == 0 || index >= totalSize || index < 0) return;
    if (loadedItems.containsKey(index) || _loadingRanges.contains(index)) return;
    final pageStart = (index ~/ pageSize) * pageSize;
    // Start past the page's loaded prefix: a page that came back short of
    // [index] would come back short again, and the skeleton that asked would
    // ask again on every rebuild.
    var start = pageStart;
    while (start < index && loadedItems.containsKey(start)) {
      start++;
    }
    // Wire up the backoff retry: if this fetch fails, the retry timer in
    // _fetchRange needs something to call.
    _scheduledRetry = () => ensureIndexLoaded(index, pageSize: pageSize);
    _fetchRange(start, pageStart + pageSize - start);
  }

  Future<bool> _fetchRange(int start, int size) async {
    if (start >= totalSize) return false;
    final clampedSize = size.clamp(0, totalSize - start);
    if (clampedSize == 0) return false;

    final indices = List.generate(clampedSize, (i) => start + i);
    if (indices.every((i) => _loadingRanges.contains(i) || loadedItems.containsKey(i))) return true;
    _loadingRanges.addAll(indices);
    _error = null;
    onPaginationStateChanged?.call();

    // A sentinel total ends one past the last full page, so clamping to it
    // would ask for a one-item tail page. Past the known items, request a page
    // as big as the one that came back full; the server returns only what
    // exists.
    final openEndedPageSize = _openEndedPageSize;
    final requestSize = openEndedPageSize != null && start + clampedSize >= totalSize
        ? math.max(size, openEndedPageSize)
        : clampedSize;

    final generation = _requestId;

    try {
      final result = await fetch(start, requestSize, _cancelToken);
      if (generation != _requestId || !_applies) return false;

      // An empty page means nothing exists from [start] on, whatever count
      // came with it: trusting a count that runs ahead of what the server
      // serves would request this range forever.
      final total = result.items.isEmpty ? math.min(start, result.totalCount) : result.totalCount;
      for (var i = 0; i < result.items.length; i++) {
        loadedItems[start + i] = result.items[i];
      }
      if (total != totalSize) totalSize = total;
      if (result.items.isEmpty) loadedItems.removeWhere((index, _) => index >= totalSize);
      _changed();
      _trackOpenEndedTotal(start, requestSize, result);

      _retryCount = 0;
      onPageLoaded?.call(start, result.items);
      return true;
    } catch (e) {
      if (e is MediaServerHttpException && e.type == MediaServerHttpErrorType.cancelled) return false;
      _error = e;
      if (autoRetry) {
        _retryCount++;
        final delay = Duration(milliseconds: 500 * (1 << _retryCount.clamp(0, 4)));
        _retryTimer?.cancel();
        _retryTimer = Timer(delay, () {
          if (_applies && generation == _requestId) _scheduledRetry?.call();
        });
      }
      return false;
    } finally {
      _loadingRanges.removeAll(indices);
      onPaginationStateChanged?.call();
    }
  }
}
