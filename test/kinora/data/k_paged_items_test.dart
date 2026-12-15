import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/data/k_paged_items.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/utils/media_server_http_client.dart';

typedef _Call = ({int start, int size});

class _Server {
  _Server({this.total = 150});

  final int total;
  final List<_Call> calls = [];
  Completer<void>? gate;
  bool fail = false;

  Future<LibraryPage<int>> page(int start, int size, AbortController? abort) async {
    calls.add((start: start, size: size));
    if (gate != null) await gate!.future;
    if (fail) throw Exception('boom');
    final end = (start + size).clamp(0, total);
    return LibraryPage(items: [for (var i = start; i < end; i++) i], totalCount: total, offset: start);
  }
}

void main() {
  group('sequential paging', () {
    test('first page then next page, contiguous', () async {
      final server = _Server();
      final paged = KPagedItems<int>(fetch: server.page);
      await paged.loadNext(60);
      await paged.loadNext(60);
      await paged.loadNext(60);
      expect(server.calls, [(start: 0, size: 60), (start: 60, size: 60), (start: 120, size: 60)]);
      expect(paged.loadedItems.length, 150);
      expect(paged.hasMore, isFalse);
      await paged.loadNext(60);
      expect(server.calls.length, 3, reason: 'nothing left to ask for');
    });

    test('one request while one is in flight', () async {
      final server = _Server()..gate = Completer<void>();
      final paged = KPagedItems<int>(fetch: server.page);
      final a = paged.loadNext(60);
      final b = paged.loadNext(60);
      final c = paged.loadNext(60);
      expect(paged.isLoading, isTrue);
      server.gate!.complete();
      await Future.wait([a, b, c]);
      expect(server.calls.length, 1);
    });

    test('a failure asks nothing more until retry; retry asks exactly once', () async {
      final server = _Server()..fail = true;
      final paged = KPagedItems<int>(fetch: server.page);
      await paged.loadNext(60);
      expect(paged.failed, isTrue);
      expect(paged.hasLoaded, isFalse, reason: 'a failed first page is not loaded');
      for (var i = 0; i < 10; i++) {
        await paged.loadNext(60);
      }
      expect(server.calls.length, 1, reason: 'no retry loop');

      server.fail = false;
      await paged.retry(60);
      expect(server.calls, [(start: 0, size: 60), (start: 0, size: 60)]);
      expect(paged.failed, isFalse);
      expect(paged.loadedItems.length, 60);
    });

    test('a failed later page keeps the loaded items and retries that page only', () async {
      final server = _Server();
      final paged = KPagedItems<int>(fetch: server.page);
      await paged.loadNext(60);
      server.fail = true;
      await paged.loadNext(60);
      expect(paged.failed, isTrue);
      expect(paged.hasLoaded, isTrue);
      expect(paged.loadedItems.length, 60);
      server.fail = false;
      await paged.retry(60);
      expect(server.calls.last, (start: 60, size: 60));
      expect(paged.loadedItems.length, 120);
    });

    test('retry without a failure does nothing', () async {
      final server = _Server();
      final paged = KPagedItems<int>(fetch: server.page);
      await paged.retry(60);
      expect(server.calls, isEmpty);
    });

    test('an empty first page is loaded, empty, and has nothing more', () async {
      final paged = KPagedItems<int>(fetch: (s, z, a) async => const LibraryPage(items: [], totalCount: 7));
      await paged.loadNext(60);
      expect(paged.hasLoaded, isTrue);
      expect(paged.loadedItems, isEmpty);
      expect(paged.hasMore, isFalse);
    });

    test('a result that lands after reset is dropped', () async {
      final server = _Server()..gate = Completer<void>();
      final paged = KPagedItems<int>(fetch: server.page);
      final pending = paged.loadNext(60);
      paged.reset();
      server.gate!.complete();
      await pending;
      expect(paged.loadedItems, isEmpty);
      expect(paged.hasLoaded, isFalse);
      expect(paged.isLoading, isFalse);
    });

    test('a failure that lands after reset does not mark the new load failed', () async {
      final server = _Server()
        ..gate = Completer<void>()
        ..fail = true;
      final paged = KPagedItems<int>(fetch: server.page);
      final pending = paged.loadNext(60);
      paged.reset();
      server.gate!.complete();
      await pending;
      expect(paged.failed, isFalse);
    });

    test('notifies on start, success and failure', () async {
      final server = _Server();
      final paged = KPagedItems<int>(fetch: server.page);
      var notified = 0;
      paged.addListener(() => notified++);
      await paged.loadNext(60);
      expect(notified, 2, reason: 'loading started, page applied');
      server.fail = true;
      await paged.loadNext(60);
      expect(notified, 4);
    });

    test('a result after dispose is dropped without throwing', () async {
      final server = _Server()..gate = Completer<void>();
      final paged = KPagedItems<int>(fetch: server.page);
      final pending = paged.loadNext(60);
      paged.dispose();
      server.gate!.complete();
      await pending;
      expect(paged.loadedItems, isEmpty);
    });

    test('a short page with a sentinel total keeps paging', () async {
      final paged = KPagedItems<int>(
        fetch: (start, size, abort) async {
          final all = 130;
          final end = (start + size).clamp(0, all);
          final items = [for (var i = start; i < end; i++) i];
          return LibraryPage(items: items, totalCount: items.length >= size ? end + 1 : end, offset: start);
        },
      );
      await paged.loadNext(60);
      await paged.loadNext(60);
      await paged.loadNext(60);
      expect(paged.loadedItems.length, 130);
      expect(paged.hasMore, isFalse);
    });
  });

  group('random access', () {
    test('loadInitialPageWithStatus then ensureIndexLoaded dedupes per page', () async {
      final server = _Server();
      final paged = KPagedItems<int>(fetch: server.page);
      await paged.loadInitialPageWithStatus(20);
      server.gate = Completer<void>();
      paged.ensureIndexLoaded(30, pageSize: 20);
      paged.ensureIndexLoaded(31, pageSize: 20);
      paged.ensureIndexLoaded(39, pageSize: 20);
      expect(server.calls.length, 2, reason: 'the initial page and a single page for the skeletons');
      server.gate!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(paged.loadedItems.containsKey(39), isTrue);
    });

    test('a stale initial page is not applied after reset', () async {
      final server = _Server()..gate = Completer<void>();
      final paged = KPagedItems<int>(fetch: server.page);
      final pending = paged.loadInitialPageWithStatus(20);
      paged.reset();
      server.gate!.complete();
      expect((await pending).applied, isFalse);
      expect(paged.loadedItems, isEmpty);
    });

    test('autoRetry false never schedules a retry of a failed range', () async {
      final server = _Server();
      final paged = KPagedItems<int>(fetch: server.page);
      await paged.loadInitialPageWithStatus(20);
      server.fail = true;
      paged.ensureIndexLoaded(40, pageSize: 20);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(server.calls.length, 2);
      expect(paged.failed, isTrue);
    });

    test('autoRetry true retries a failed range on a backoff', () async {
      final server = _Server();
      final paged = KPagedItems<int>(fetch: server.page, autoRetry: true);
      await paged.loadInitialPageWithStatus(20);
      server.fail = true;
      paged.ensureIndexLoaded(40, pageSize: 20);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(server.calls.length, 2);
      server.fail = false;
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(server.calls.length, 3);
      expect(paged.loadedItems.containsKey(40), isTrue);
      paged.dispose();
    });

    test('removeLoadedItemAndShift shifts and lowers the total', () async {
      final server = _Server(total: 5);
      final paged = KPagedItems<int>(fetch: server.page);
      await paged.loadInitialPageWithStatus(5);
      paged.removeLoadedItemAndShift(1);
      expect([for (var i = 0; i < 4; i++) paged.loadedItems[i]], [0, 2, 3, 4]);
      expect(paged.totalSize, 4);
    });
  });
}
