import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/widgets.dart';

import '../../services/device_performance.dart';

/// Frame-budget policy of the Kinora TV pages, in one place.
///
/// On the reduced effects tier (Fire TV Stick 4K Max class: slow CPU, 1.7 GB of
/// RAM, a 32-bit app) a frame has 16.7 ms and a page that builds everything it
/// owns in one go costs 4-8 frames. So on that tier:
///  * pages build their rows a few at a time over several frames ([stagedRows])
///    instead of all of them when the data lands;
///  * a vertical scroller keeps about one row of cards ahead ([pageCacheExtent])
///    instead of a screen and a half;
///  * grids keep about one row ahead ([gridCacheExtent]).
/// The full tier keeps its previous behaviour.
abstract final class KTvPerf {
  /// Whether the frame-budget policy applies (the reduced effects tier).
  static bool get tight => debugTightOverride ?? DevicePerformance.isReduced;

  /// Test-only override of [tight].
  @visibleForTesting
  static bool? debugTightOverride;

  /// Rows built in the first frame of a page; the rest follow one per frame.
  static const int initialRows = 2;

  /// New rows added per frame while a page reveals.
  static const int rowsPerFrame = 1;

  /// How far a vertical page builds ahead of what is on screen.
  static ScrollCacheExtent pageCacheExtent() => ScrollCacheExtent.pixels(tight ? 480 : 1500);

  /// How far a grid builds ahead: a row on the reduced tier, two otherwise.
  static ScrollCacheExtent gridCacheExtent(double cellHeight) =>
      ScrollCacheExtent.pixels(tight ? cellHeight : cellHeight * 2);

  /// Grid cells (or rows) a page may build in its first frame.
  static const int initialGridCells = 12;

  /// Cells added per frame while a grid reveals.
  static const int gridCellsPerFrame = 6;

  /// The Top 10 ranking starts this long after the Home asks for it.
  static const Duration top10Delay = Duration(milliseconds: 2500);

  /// The TV image cache on the reduced tier (applied by
  /// `DevicePerformance.applyImageCacheBudget`): a screen of cards and a
  /// couple of backdrops, not every page visited since the app started.
  static const int imageCacheBytes = DevicePerformance.tvReducedImageCacheBytes;
  static const int imageCacheEntries = DevicePerformance.tvReducedImageCacheEntries;

  /// Drops [providers] from the image cache: the artwork of a page that left
  /// (or is covered by another) is not worth keeping next to the next page's.
  static void evict(Iterable<ImageProvider?> providers) {
    for (final provider in providers) {
      if (provider != null) unawaited(provider.evict());
    }
  }
}

/// How many of [total] items to build now, growing by [perFrame] each frame
/// from [initial] until all are shown: the staged reveal of rows and cells.
///
/// Mix into a [State]; call [revealCount] in `build` (it schedules the next
/// step itself) and [resetReveal] if the data is replaced wholesale.
mixin StagedReveal<T extends StatefulWidget> on State<T> {
  int _revealed = 0;
  bool _revealScheduled = false;

  /// Items to build right now out of [total].
  int revealCount(int total, {required int initial, required int perFrame, bool enabled = true}) {
    if (!enabled || total <= initial) {
      _revealed = total;
      return total;
    }
    if (_revealed < initial) _revealed = initial;
    if (_revealed > total) _revealed = total;
    if (_revealed < total && !_revealScheduled) {
      _revealScheduled = true;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          _revealScheduled = false;
          if (!mounted) return;
          setState(() => _revealed += perFrame);
        })
        ..scheduleFrame();
    }
    return _revealed;
  }

  /// Show at least [count] items from the next build on (a jump to an item
  /// that is not built yet). The caller rebuilds.
  void revealAtLeast(int count) {
    if (_revealed < count) _revealed = count;
  }

  /// Start the reveal over (the page got a different data set).
  void resetReveal() => _revealed = 0;
}
