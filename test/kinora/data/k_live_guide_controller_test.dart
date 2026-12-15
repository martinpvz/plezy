import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/data/k_live_guide_controller.dart';
import 'package:plezy/kinora/livetv/live_schedule.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/providers/multi_server_provider.dart';

import '../../test_helpers/live_tv_harness.dart';
import '../../test_helpers/multi_server_fixtures.dart';

LiveTvChannel channel(String key, {String? lineup}) =>
    LiveTvChannel(key: key, identifier: key, serverId: 'srv', liveDvrKey: 'dvr', lineup: lineup);

LiveTvProgram program(String channelKey, String title, int fromMin, int toMin, {String type = 'movie'}) =>
    LiveTvProgram(
      key: '$channelKey-$title',
      title: title,
      type: type,
      beginsAt: liveAt(20, 0) + fromMin * 60,
      endsAt: liveAt(20, 0) + toMin * 60,
      channelIdentifier: channelKey,
      serverId: 'srv',
    );

void main() {
  late FakeLiveTvServer server;
  late MultiServerProvider provider;
  late DateTime clockNow;
  final a = channel('a'), b = channel('b'), c = channel('c');

  setUp(() {
    clockNow = DateTime(2026, 3, 10, 20, 14, 30);
    server = FakeLiveTvServer(channelKeys: ['a', 'b', 'c'])
      ..programs = [
        program('a', 'A1', 0, 60),
        program('a', 'A2', 60, 120, type: 'episode'),
        program('b', 'B1', -30, 90),
        program('c', 'C1', 0, 60),
      ];
    final servers = testMultiServer(clients: [server]);
    provider = servers.provider;
    provider.debugSetLiveTvServersForTesting([LiveTvServerInfo(serverId: 'srv', dvrKey: 'dvr', lineup: 'x')]);
  });

  KLiveGuideController make({bool disposeAtEnd = true}) {
    final controller = KLiveGuideController(multiServer: provider, clock: () => clockNow);
    if (disposeAtEnd) addTearDown(controller.dispose);
    return controller;
  }

  group('liveTvAiringAt', () {
    final programs = [program('a', 'One', 0, 60), program('a', 'Two', 60, 120)];

    test('a programme airs from its start up to, not including, its end', () {
      expect(liveTvAiringAt(programs, liveAt(20, 0) - 1), isNull);
      expect(liveTvAiringAt(programs, liveAt(20, 0))?.title, 'One');
      expect(liveTvAiringAt(programs, liveAt(21, 0) - 1)?.title, 'One');
      expect(liveTvAiringAt(programs, liveAt(21, 0))?.title, 'Two');
      expect(liveTvAiringAt(programs, liveAt(22, 0)), isNull);
    });

    test('programmes without a start or an end are skipped, never airing', () {
      final untimed = [
        LiveTvProgram(title: 'none'),
        LiveTvProgram(title: 'start', beginsAt: liveAt(19, 0)),
        LiveTvProgram(title: 'end', endsAt: liveAt(23, 0)),
        program('a', 'timed', 0, 60),
      ];
      expect(liveTvAiringAt(untimed, liveAt(20, 30))?.title, 'timed');
      expect(liveTvAiringAt(untimed.take(3).toList(), liveAt(20, 30)), isNull);
      expect(liveTvAiringAt(const [], liveAt(20, 30)), isNull);
    });

    test('liveTvNextAfter is the first programme beginning later', () {
      expect(liveTvNextAfter(programs, liveAt(20, 30))?.title, 'Two');
      expect(liveTvNextAfter(programs, liveAt(21, 0)), isNull);
    });
  });

  group('the clock', () {
    test('now is the injected clock, moved by tick', () {
      final controller = make();
      expect(controller.nowEpoch, epochOf(clockNow));
      clockNow = DateTime(2026, 3, 10, 21, 0, 5);
      expect(controller.nowEpoch, epochOf(DateTime(2026, 3, 10, 20, 14, 30)), reason: 'it does not move by itself');
      controller.tick();
      expect(controller.nowEpoch, epochOf(clockNow));
    });

    test('tick tells the views only when a channel\'s airing programme changed', () {
      fakeAsync((async) {
        final controller = make();
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        var notified = 0;
        controller.addListener(() => notified++);
        controller.tick();
        expect(notified, 0, reason: 'same programmes airing');
        clockNow = DateTime(2026, 3, 10, 21, 1);
        controller.tick();
        expect(notified, 1, reason: 'A1 ended, A2 began, C1 ended');
        expect(controller.airingOn(a)?.title, 'A2');
        expect(controller.airingOn(c), isNull);
      });
    });

    test('data that arrives late updates the airing programme without a tick', () {
      fakeAsync((async) {
        server.scheduleGate = Completer<void>();
        final controller = make();
        var notified = 0;
        controller.addListener(() => notified++);
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        expect(controller.airingOn(a), isNull);
        server.scheduleGate!.complete();
        async.flushMicrotasks();
        expect(controller.airingOn(a)?.title, 'A1');
        expect(notified, greaterThan(0));
      });
    });

    test('airingNow lists the channels with something airing, in order', () {
      fakeAsync((async) {
        final controller = make();
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        expect(
          [
            for (final x in controller.airingNow([c, b, a])) '${x.channel.key}:${x.program.title}',
          ],
          ['c:C1', 'b:B1', 'a:A1'],
        );
      });
    });
  });

  group('the one timer', () {
    test('runs only while someone listens, once however many do, and stops with the last', () {
      fakeAsync((async) {
        final controller = make();
        expect(controller.ticking, isFalse);
        void one() {}
        void two() {}
        controller.addListener(one);
        controller.addListener(two);
        expect(controller.ticking, isTrue);
        controller.removeListener(one);
        expect(controller.ticking, isTrue);
        controller.removeListener(two);
        expect(controller.ticking, isFalse);
        expect(async.periodicTimerCount, 0);
      });
    });

    test('exactly one periodic timer exists with several listeners', () {
      fakeAsync((async) {
        final controller = make();
        controller
          ..addListener(() {})
          ..addListener(() {})
          ..addListener(() {});
        expect(async.periodicTimerCount, 1);
      });
    });

    test('ticks every interval, and stops while the page is not active', () {
      fakeAsync((async) {
        final controller = make();
        final seen = <int>[];
        controller.now.addListener(() => seen.add(controller.nowEpoch));
        controller.addListener(() {});
        clockNow = clockNow.add(const Duration(seconds: 30));
        async.elapse(const Duration(seconds: 30));
        clockNow = clockNow.add(const Duration(seconds: 30));
        async.elapse(const Duration(seconds: 30));
        expect(seen.length, 2);
        controller.setActive(false);
        expect(controller.ticking, isFalse);
        async.elapse(const Duration(minutes: 5));
        expect(seen.length, 2);
        clockNow = clockNow.add(const Duration(minutes: 5));
        controller.resume(refreshGrabs: false);
        expect(controller.ticking, isTrue);
        expect(seen.length, 3, reason: 'resume catches the clock up at once');
        expect(seen.last, epochOf(clockNow));
      });
    });

    test('dispose cancels it', () {
      fakeAsync((async) {
        final controller = make(disposeAtEnd: false);
        controller.addListener(() {});
        controller.dispose();
        expect(async.periodicTimerCount, 0);
      });
    });
  });

  group('loading', () {
    test('asks the window once for the first channels, and only re-indexes for a new list', () {
      fakeAsync((async) {
        final controller = make();
        final channels = [a, b, c];
        controller.setChannels(channels);
        controller.setChannels(channels);
        async.flushMicrotasks();
        expect(server.windows, [
          [liveAt(20, 0), liveAt(2, 0, dayOffset: 1)],
        ]);
        controller.setChannels([a, b]);
        async.flushMicrotasks();
        expect(server.windows.length, 1);
        expect(controller.airingOn(b)?.title, 'B1');
      });
    });

    test('a window that drifts past the clock is asked once, however many ticks see it', () {
      fakeAsync((async) {
        server.scheduleGate = Completer<void>();
        final controller = make();
        controller.addListener(() {});
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        server.scheduleGate!.complete();
        async.flushMicrotasks();
        server.scheduleGate = Completer<void>();
        clockNow = DateTime(2026, 3, 10, 21, 40);
        async.elapse(const Duration(seconds: 30));
        async.elapse(const Duration(seconds: 30));
        async.elapse(const Duration(seconds: 30));
        expect(server.windows.length, 2, reason: 'one drift, one new window, while it is still being asked');
        expect(server.windows.last, [liveAt(21, 30), liveAt(3, 30, dayOffset: 1)]);
      });
    });

    test('a failure asks nothing again by itself, and retry asks once', () {
      fakeAsync((async) {
        server.failSchedule = true;
        final controller = make();
        controller.addListener(() {});
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        expect(controller.failed, isTrue);
        async.elapse(const Duration(minutes: 10));
        expect(server.windows.length, 1);

        server
          ..failSchedule = false
          ..scheduleGate = Completer<void>();
        unawaited(controller.retry());
        unawaited(controller.retry());
        unawaited(controller.retry());
        async.flushMicrotasks();
        expect(server.windows.length, 2);
        server.scheduleGate!.complete();
        async.flushMicrotasks();
        expect(controller.failed, isFalse);
        expect(controller.airingOn(a)?.title, 'A1');
        expect(server.windows.length, 2);
      });
    });

    test('a failed refresh keeps the programmes already loaded', () {
      fakeAsync((async) {
        final controller = make();
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        expect(controller.airingOn(a)?.title, 'A1');
        server.failSchedule = true;
        unawaited(controller.retry());
        async.flushMicrotasks();
        expect(controller.failed, isTrue);
        expect(controller.airingOn(a)?.title, 'A1', reason: 'a good guide is not blanked by a failed refresh');
      });
    });
  });

  group('the profile', () {
    test('adopting the first profile changes nothing; the same one again neither', () {
      fakeAsync((async) {
        final controller = make();
        controller.adoptProfile('adult');
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        controller.adoptProfile('adult');
        expect(controller.airingOn(a)?.title, 'A1');
      });
    });

    test('a switch drops everything loaded and the answer on its way', () {
      fakeAsync((async) {
        final controller = make();
        controller.adoptProfile('adult');
        server.scheduleGate = Completer<void>();
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        final inFlight = server.scheduleGate!;
        server.scheduleGate = null;
        controller.adoptProfile('kid');
        inFlight.complete();
        async.flushMicrotasks();
        expect(controller.airingOn(a), isNull, reason: 'the adult\'s answer is not the kid\'s');
        expect(controller.schedule.loadedOnce, isFalse);

        server.programs = [program('a', 'Kid show', 0, 60)];
        controller.setChannels([a]);
        async.flushMicrotasks();
        expect(controller.airingOn(a)?.title, 'Kid show');
      });
    });

    test('a switch forgets the chip', () {
      final controller = make();
      controller.adoptProfile('adult');
      controller.select(KLiveCategory.movies);
      controller.adoptProfile('kid');
      expect(controller.category, KLiveCategory.all);
    });
  });

  group('the chips', () {
    test('movies and series cut the channels by what airs now; favourites is the screen\'s filter', () {
      fakeAsync((async) {
        final controller = make();
        controller.setChannels([a, b, c]);
        async.flushMicrotasks();
        clockNow = DateTime(2026, 3, 10, 21, 5);
        controller.tick();
        final all = [a, b, c];
        // 21:05: a airs A2 (episode), b airs B1 (movie), c nothing.
        expect(controller.anyAiringMovie(all), isTrue);
        expect(controller.anyAiringSeries(all), isTrue);
        controller.select(KLiveCategory.movies);
        expect([for (final x in controller.visibleChannels(all, favoritesOnly: false)) x.key], ['b']);
        controller.select(KLiveCategory.series);
        expect([for (final x in controller.visibleChannels(all, favoritesOnly: false)) x.key], ['a']);
        expect(controller.effectiveCategory(favoritesOnly: true), KLiveCategory.favorites);
        expect(controller.visibleChannels(all, favoritesOnly: true), all, reason: 'favourites were already applied');
        controller.showAll();
        expect(controller.visibleChannels(all, favoritesOnly: false), all);
      });
    });

    test('a chip change tells the views, the same chip again does not', () {
      final controller = make();
      var notified = 0;
      controller.addListener(() => notified++);
      controller.select(KLiveCategory.movies);
      controller.select(KLiveCategory.movies);
      expect(notified, 1);
    });
  });

  test('a disposed controller ignores late answers', () {
    fakeAsync((async) {
      server.scheduleGate = Completer<void>();
      final controller = make(disposeAtEnd: false);
      controller.setChannels([a, b, c]);
      async.flushMicrotasks();
      controller.dispose();
      server.scheduleGate!.complete();
      async.flushMicrotasks();
      expect(() => controller.tick(), returnsNormally);
    });
  });
}
