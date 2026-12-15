import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/library_query.dart';
import '../../media/media_item.dart';
import '../search/explore_genres.dart';
import 'k_paged_items.dart';

/// The titles of one genre tile, paged: one controller behind the phone's
/// genre grid and the TV's, so both ask the server the same questions.
///
/// A [ChangeNotifier] over a [KPagedItems] (sequential mode): one request in
/// flight, no ask after a failure until [retry] (a view that calls [loadMore]
/// on every frame cannot loop), pages contiguous from offset 0. It draws
/// nothing; the views listen and render [items].
class KGenreBrowseController extends ChangeNotifier {
  KGenreBrowseController({
    required Future<LibraryPage<MediaItem>> Function(int start, int size) loadPage,
    this.pageSize = 60,
  }) : paged = KPagedItems<MediaItem>(fetch: (start, size, _) => loadPage(start, size)) {
    paged.addListener(_onPaged);
  }

  /// The genre's titles, merged over every library that has it
  /// ([KGenrePager]).
  KGenreBrowseController.forGenre(KExploreGenre entry, {int pageSize = 60})
    : this(loadPage: KGenrePager(entry).loadPage, pageSize: pageSize);

  /// Titles asked for per page.
  final int pageSize;

  /// The paging engine; exposed for tests.
  final KPagedItems<MediaItem> paged;

  List<MediaItem>? _items;

  /// The titles loaded so far, in order and without gaps.
  List<MediaItem> get items =>
      _items ??= List.unmodifiable([for (var i = 0; i < paged.loadedItems.length; i++) paged.loadedItems[i]!]);

  /// A request is in flight.
  bool get isLoading => paged.isLoading;

  /// A request failed and nothing asked again yet ([retry] does).
  bool get failed => paged.failed;

  /// A first page was applied (an empty genre counts).
  bool get hasLoaded => paged.hasLoaded;

  /// More titles may be asked for after what is loaded.
  bool get hasMore => paged.hasMore;

  void _onPaged() {
    _items = null;
    notifyListeners();
  }

  /// Opening a view: asks for the first page when nothing has and nothing is
  /// loading it. Safe to call from every view that opens on this controller.
  void ensureLoaded() {
    if (paged.hasLoaded || paged.isLoading || paged.failed) return;
    unawaited(paged.loadNext(pageSize));
  }

  /// The grid scrolled near its end: asks for the next page (no-op while a
  /// request is in flight, after a failure, or when everything is loaded).
  void loadMore() => unawaited(paged.loadNext(pageSize));

  /// Asks again for what failed: exactly one request.
  void retry() => unawaited(paged.retry(pageSize));

  @override
  void dispose() {
    paged.removeListener(_onPaged);
    paged.dispose();
    super.dispose();
  }
}
