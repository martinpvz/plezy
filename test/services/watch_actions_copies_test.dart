import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/watch_actions.dart';
import 'package:plezy/utils/watch_state_notifier.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';

class _Client implements MediaServerClient {
  _Client(String id) : serverId = ServerId(id);

  @override
  final ServerId serverId;

  /// When set, the requests never answer.
  bool hangs = false;

  final watched = <String>[];
  final unwatched = <String>[];
  final removed = <String>[];

  @override
  Future<void> markWatched(MediaItem item) async {
    watched.add(item.id);
    if (hangs) await Completer<void>().future;
  }

  @override
  Future<void> markUnwatched(MediaItem item) async => unwatched.add(item.id);

  @override
  Future<void> removeFromContinueWatching(MediaItem item) async {
    removed.add(item.id);
    if (hangs) await Completer<void>().future;
  }

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Client a;
  late _Client b;
  late MediaItem onA;
  late MediaItem onB;

  setUp(() {
    a = _Client('a');
    b = _Client('b');
    onA = testMediaItem(id: 'movie-a', kind: MediaKind.movie, serverId: 'a', title: 'Dune');
    onB = testMediaItem(id: 'movie-b', kind: MediaKind.movie, serverId: 'b', title: 'Dune');
  });

  Future<BuildContext> pump(WidgetTester tester) async {
    final servers = testMultiServer(clients: [a, b]);
    late BuildContext context;
    await tester.pumpWidget(
      ChangeNotifierProvider<MultiServerProvider>.value(
        value: servers.provider,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    return context;
  }

  testWidgets('marking a Continue Watching title watched marks every merged copy', (tester) async {
    final context = await pump(tester);

    final outcome = await WatchActions.setWatched(context, onA, watched: true, offline: false, copies: [onB]);

    expect(outcome, WatchMarkOutcome.marked);
    expect(a.watched, ['movie-a']);
    expect(b.watched, ['movie-b']);
  });

  testWidgets('unmarking and removing follow the same rule', (tester) async {
    final context = await pump(tester);

    await WatchActions.setWatched(context, onA, watched: false, offline: false, copies: [onB]);
    await WatchActions.removeFromContinueWatching(context, onA, copies: [onB]);

    expect(a.unwatched, ['movie-a']);
    expect(b.unwatched, ['movie-b']);
    expect(a.removed, ['movie-a']);
    expect(b.removed, ['movie-b']);
  });

  testWidgets('a copy whose server is not connected does not fail the mark', (tester) async {
    final context = await pump(tester);
    final onC = testMediaItem(id: 'movie-c', kind: MediaKind.movie, serverId: 'c', title: 'Dune');

    final outcome = await WatchActions.setWatched(context, onA, watched: true, offline: false, copies: [onC]);

    expect(outcome, WatchMarkOutcome.marked);
    expect(a.watched, ['movie-a']);
  });

  testWidgets('without copies only the item is marked', (tester) async {
    final context = await pump(tester);

    await WatchActions.setWatched(context, onA, watched: true, offline: false);

    expect(a.watched, ['movie-a']);
    expect(b.watched, isEmpty);
  });

  testWidgets('a copy that never answers delays the tap by 3 seconds at most', (tester) async {
    final context = await pump(tester);
    b.hangs = true;
    final events = <String>[];
    final sub = WatchStateNotifier().stream.listen((event) => events.add(event.globalKey));
    addTearDown(sub.cancel);

    var done = false;
    unawaited(
      WatchActions.setWatched(context, onA, watched: true, offline: false, copies: [onB]).then((_) => done = true),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(done, isFalse, reason: 'still waiting for the slow copy');
    expect(events, contains('b:movie-b'), reason: 'its local state followed at once');
    await tester.pump(const Duration(seconds: 2));
    expect(done, isTrue);
    expect(a.watched, ['movie-a']);

    done = false;
    unawaited(WatchActions.removeFromContinueWatching(context, onA, copies: [onB]).then((_) => done = true));
    await tester.pump(const Duration(seconds: 4));
    expect(done, isTrue);
  });
}
