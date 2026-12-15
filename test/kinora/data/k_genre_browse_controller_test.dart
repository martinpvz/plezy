import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/data/k_genre_browse_controller.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';

import '../../test_helpers/media_items.dart';

/// A genre of [total] titles whose answers the test can hold and fail.
class _Genre {
  _Genre(this.total);

  final int total;
  final List<String> log = [];
  Completer<void>? gate;
  bool fail = false;

  Future<LibraryPage<MediaItem>> load(int start, int size) async {
    log.add('$start:$size');
    if (gate != null) await gate!.future;
    if (fail) throw Exception('boom');
    final end = (start + size).clamp(0, total);
    return LibraryPage(
      items: [for (var i = start; i < end; i++) testMediaItem(id: 'g$i')],
      totalCount: total,
      offset: start,
    );
  }
}

void main() {
  test('opening asks for the first page once, however many views open on it', () async {
    final g = _Genre(150);
    final c = KGenreBrowseController(loadPage: g.load);
    addTearDown(c.dispose);
    c.ensureLoaded();
    c.ensureLoaded();
    await pumpEventQueue();
    c.ensureLoaded();
    expect(g.log, ['0:60']);
    expect(c.items, hasLength(60));
    expect(c.hasLoaded, isTrue);
  });

  test('loadMore appends contiguous pages without gaps or repeats, and stops at the end', () async {
    final g = _Genre(130);
    final c = KGenreBrowseController(loadPage: g.load);
    addTearDown(c.dispose);
    c.ensureLoaded();
    await pumpEventQueue();
    for (var i = 0; i < 5; i++) {
      c.loadMore();
      await pumpEventQueue();
    }
    expect(g.log, ['0:60', '60:60', '120:60']);
    expect([for (final item in c.items) item.id], [for (var i = 0; i < 130; i++) 'g$i']);
    expect(c.hasMore, isFalse);
  });

  test('loadMore while a request is in flight asks nothing', () async {
    final g = _Genre(150)..gate = Completer<void>();
    final c = KGenreBrowseController(loadPage: g.load);
    addTearDown(c.dispose);
    c.ensureLoaded();
    c.loadMore();
    c.loadMore();
    expect(g.log, ['0:60']);
    expect(c.isLoading, isTrue);
    g.gate!.complete();
    await pumpEventQueue();
    expect(c.isLoading, isFalse);
  });

  test('a failure is not asked again by loadMore or ensureLoaded; retry asks exactly once', () async {
    final g = _Genre(150)..fail = true;
    final c = KGenreBrowseController(loadPage: g.load);
    addTearDown(c.dispose);
    c.ensureLoaded();
    await pumpEventQueue();
    expect(c.failed, isTrue);
    expect(c.hasLoaded, isFalse);
    for (var i = 0; i < 5; i++) {
      c.loadMore();
      c.ensureLoaded();
      await pumpEventQueue();
    }
    expect(g.log, ['0:60'], reason: 'no auto-retry loop');
    g.fail = false;
    c.retry();
    c.retry();
    await pumpEventQueue();
    expect(g.log, ['0:60', '0:60'], reason: 'one request for the retry');
    expect(c.failed, isFalse);
    expect(c.items, hasLength(60));
  });

  test('a failed later page keeps what loaded and retries from where it stopped', () async {
    final g = _Genre(150);
    final c = KGenreBrowseController(loadPage: g.load);
    addTearDown(c.dispose);
    c.ensureLoaded();
    await pumpEventQueue();
    g.fail = true;
    c.loadMore();
    await pumpEventQueue();
    expect(c.failed, isTrue);
    expect(c.items, hasLength(60));
    g.fail = false;
    c.retry();
    await pumpEventQueue();
    expect(g.log, ['0:60', '60:60', '60:60']);
    expect(c.items, hasLength(120));
  });

  test('an empty genre has loaded and has nothing more', () async {
    final g = _Genre(0);
    final c = KGenreBrowseController(loadPage: g.load);
    addTearDown(c.dispose);
    c.ensureLoaded();
    await pumpEventQueue();
    expect(c.hasLoaded, isTrue);
    expect(c.items, isEmpty);
    expect(c.hasMore, isFalse);
  });

  test('disposed with a request in flight: the late answer is dropped, nothing throws', () async {
    final g = _Genre(150)..gate = Completer<void>();
    final c = KGenreBrowseController(loadPage: g.load);
    c.ensureLoaded();
    c.dispose();
    g.gate!.complete();
    await pumpEventQueue();
  });
}
