import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/livetv/live_widgets.dart' show KLiveHero;
import 'package:plezy/providers/multi_server_provider.dart' show LiveTvServerInfo;
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';

import '../test_helpers/live_tv_harness.dart';

/// The phone, the tablet and the TV show Live TV from one screen and one
/// controller: driven against the same fake server and the same injected
/// clock, they ask the same questions, show the same programmes, and treat
/// failure, late data, an unknown time and a profile switch the same way.

const _views = [LiveView.phone, LiveView.tablet, LiveView.tv];
const _keys = ['c1', 'c2', 'c3', 'c4', 'c5', 'c6'];

/// Runs [body] once per layout (fresh server each time) and returns what each
/// saw.
Future<Map<LiveView, T>> both<T>(
  WidgetTester tester,
  Future<T> Function(LiveView view) body, {
  List<LiveView> views = _views,
}) async {
  final seen = <LiveView, T>{};
  for (final view in views) {
    seen[view] = await body(view);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }
  return seen;
}

void agree<T>(Map<LiveView, T> seen, [Object? expected]) {
  // Compared as text: records holding lists are not equal by `==`.
  final first = '${seen.values.first}';
  for (final entry in seen.entries) {
    expect('${entry.value}', first, reason: '${entry.key.name} saw something else than ${seen.keys.first.name}');
  }
  if (expected != null) expect(first, '$expected');
}

FakeLiveTvServer _server({String tag = '', List<LiveTvProgram>? programs}) {
  const keys = ['c1', 'c2', 'c3', 'c4', 'c5', 'c6'];
  return FakeLiveTvServer(channelKeys: keys)..programs = programs ?? liveGuideData(keys, unique: true, tag: tag);
}

/// The title the page features for the first channel: the phone's hero, the
/// TV's preview. Titles are unique per programme, so the TV preview is the
/// title drawn twice (its guide cell and the preview).
String? featured(LiveTvRun run) {
  final tester = run.tester;
  if (!run.isTv) {
    final heroes = tester.widgetList<KLiveHero>(find.byType(KLiveHero));
    return heroes.isEmpty ? null : heroes.first.program.title;
  }
  for (final program in run.server.programs.where((p) => p.channelIdentifier == 'c1')) {
    if (find.text(program.title).evaluate().length >= 2) return program.title;
  }
  return null;
}

/// Whether any programme of [titles] is drawn anywhere on the page.
bool showsAny(WidgetTester tester, Iterable<String> titles) =>
    titles.any((title) => find.text(title, skipOffstage: false).evaluate().isNotEmpty);

void main() {
  group('requests', () {
    testWidgets('every layout asks the channels once, the window of the hour once, the DVR once', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await LiveTvRun.start(tester, _server(), view);
        return (run.server.channelCalls, run.server.windows, run.server.dvrCalls > 0);
      });
      agree(seen, (
        1,
        [
          [liveAt(20, 0), liveAt(2, 0, dayOffset: 1)],
        ],
        true,
      ));
    });

    testWidgets('they show the programme airing now on the first channel', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await LiveTvRun.start(tester, _server(), view);
        return featured(run);
      });
      agree(seen);
    });
  });

  group('the clock', () {
    testWidgets('crossing a programme boundary moves the page to the next programme, and asks the next window', (
      tester,
    ) async {
      final seen = await both(tester, (view) async {
        final run = await LiveTvRun.start(tester, _server(), view);
        final before = featured(run);
        await run.advanceTo(DateTime(2026, 3, 10, 21, 31));
        return (before, featured(run), run.server.windows);
      });
      agree(seen, (
        'c1 P2',
        'c1 P3',
        [
          [liveAt(20, 0), liveAt(2, 0, dayOffset: 1)],
          [liveAt(21, 30), liveAt(3, 30, dayOffset: 1)],
        ],
      ));
    });

    testWidgets('a tick inside a programme changes nothing and asks nothing', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await LiveTvRun.start(tester, _server(), view);
        await run.advanceTo(DateTime(2026, 3, 10, 20, 40));
        await run.advanceTo(DateTime(2026, 3, 10, 21, 10));
        return (featured(run), run.server.windows.length, run.server.channelCalls);
      });
      agree(seen, ('c1 P2', 1, 1));
    });
  });

  group('late data', () {
    testWidgets('programmes that arrive after the first frame show without waiting for a tick', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server()..scheduleGate = Completer<void>();
        final run = await LiveTvRun.start(tester, server, view);
        final early = featured(run);
        server.scheduleGate!.complete();
        await run.settle();
        return (early, featured(run));
      });
      agree(seen, (null, 'c1 P2'));
    });
  });

  group('programmes without times', () {
    testWidgets('are safe: no exception, and they never count as airing', (tester) async {
      final seen = await both(tester, (view) async {
        final timed = liveGuideData(['c1', 'c5', 'c6'], unique: true);
        final server = _server(
          programs: [
            ...timed,
            LiveTvProgram(key: 'a', title: 'none', type: 'movie', channelIdentifier: 'c2', serverId: 'srv'),
            LiveTvProgram(
              key: 'b',
              title: 'only start',
              type: 'movie',
              beginsAt: liveAt(20, 0),
              channelIdentifier: 'c3',
              serverId: 'srv',
            ),
            LiveTvProgram(
              key: 'c',
              title: 'only end',
              type: 'movie',
              endsAt: liveAt(21, 0),
              channelIdentifier: 'c4',
              serverId: 'srv',
            ),
          ],
        );
        final run = await LiveTvRun.start(tester, server, view);
        await run.advanceTo(DateTime(2026, 3, 10, 20, 50));
        final fault = tester.takeException();
        return (fault == null, featured(run));
      });
      expect(seen[LiveView.phone]!.$1, isTrue);
      expect(seen[LiveView.tv]!.$1, isTrue);
      expect(seen[LiveView.phone]!.$2, 'c1 P2');
      expect(seen[LiveView.tv]!.$2, 'c1 P2');
    });
  });

  group('failure', () {
    testWidgets('shows Retry, asks nothing again by itself, and Retry asks once', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server()..failChannels = true;
        final run = await LiveTvRun.start(tester, server, view);
        final shown = find.text(t.common.retry).evaluate().length;
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(seconds: 31));
        }
        final idle = server.channelCalls;
        server
          ..failChannels = false
          ..channelGate = Completer<void>();
        await tester.tap(find.text(t.common.retry));
        await run.settle();
        final asked = server.channelCalls;
        // Whatever else the user does while it is being asked, nothing more is asked.
        expect(find.text(t.common.retry), findsNothing);
        server.channelGate!.complete();
        await run.settle();
        return (shown, idle, asked, server.channelCalls, featured(run));
      });
      agree(seen, (1, 1, 2, 2, 'c1 P2'));
    });
  });

  group('a failed guide', () {
    testWidgets('keeps the channels, says the guide failed with Retry, and Retry fills it', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server()..failSchedule = true;
        final run = await LiveTvRun.start(tester, server, view);
        final error = find.text(t.errors.unableToLoad(context: t.liveTv.title)).evaluate().isNotEmpty;
        final retry = find.text(t.common.retry).evaluate().length;
        // The page is still the guide (phone: its scroll view, TV: the channel rows), not an error screen.
        final channels = run.isTv
            ? find.textContaining('Canal').evaluate().isNotEmpty
            : find.byType(CustomScrollView).evaluate().isNotEmpty;
        final calls = server.windows.length;
        server.failSchedule = false;
        await tester.tap(find.text(t.common.retry));
        await run.settle();
        return (
          error,
          retry,
          channels,
          calls,
          server.windows.length,
          find.text(t.common.retry).evaluate().length,
          featured(run),
        );
      });
      agree(seen, (true, 1, true, 1, 2, 0, 'c1 P2'));
    });

    testWidgets('a failed refresh keeps the guide that is on screen', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server();
        final run = await LiveTvRun.start(tester, server, view);
        final before = featured(run);
        server.failSchedule = true;
        await run.guide.retry();
        await run.settle();
        return (before, featured(run), find.text(t.common.retry).evaluate().length);
      });
      agree(seen, ('c1 P2', 'c1 P2', 0));
    });
  });

  group('profile switch', () {
    testWidgets('never shows the previous profile\'s channels or programmes', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server(tag: 'A ');
        final run = await LiveTvRun.start(tester, server, view);
        final before = featured(run);
        final aTitles = [for (final p in server.programs) p.title];
        server
          ..channelPrefix = 'Kid'
          ..programs = liveGuideData(['c1', 'c2', 'c3', 'c4', 'c5', 'c6'], unique: true, tag: 'B ')
          ..channelGate = Completer<void>()
          ..scheduleGate = Completer<void>();
        run.profile.switchTo('kid');
        await run.settle();
        final during = (showsAny(tester, aTitles), find.textContaining('Canal').evaluate().length);
        server.channelGate!.complete();
        server.scheduleGate!.complete();
        await run.settle();
        return (
          before,
          during,
          featured(run),
          showsAny(tester, aTitles),
          find.textContaining('Kid').evaluate().isNotEmpty,
        );
      });
      agree(seen, ('A c1 P2', (false, 0), 'B c1 P2', false, true));
    });

    testWidgets('a late answer of the previous profile is dropped', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server(tag: 'A ');
        final gateA = Completer<void>();
        server.scheduleGate = gateA;
        final run = await LiveTvRun.start(tester, server, view);
        final aTitles = [for (final p in server.programs) p.title];
        final gateB = Completer<void>();
        server
          ..channelPrefix = 'Kid'
          ..programs = liveGuideData(['c1', 'c2', 'c3', 'c4', 'c5', 'c6'], unique: true, tag: 'B ')
          ..scheduleGate = gateB;
        run.profile.switchTo('kid');
        await run.settle();
        gateB.complete();
        await run.settle();
        final first = featured(run);
        gateA.complete();
        await run.settle();
        return (first, featured(run), showsAny(tester, aTitles));
      });
      agree(seen, ('B c1 P2', 'B c1 P2', false));
    });
  });

  group('server selection', () {
    testWidgets('a Live TV server that connects after the page opened shows without leaving it', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server();
        final run = await LiveTvRun.start(tester, server, view, serverListed: false);
        final early = (find.text(t.liveTv.noDvr).evaluate().isNotEmpty, server.channelCalls);
        run.setLiveTvServers([LiveTvServerInfo(serverId: 'srv', dvrKey: 'dvr', lineup: 'lineup')]);
        await run.settle();
        return (early, server.channelCalls, featured(run));
      });
      agree(seen, ((true, 0), 1, 'c1 P2'));
    });
  });

  group('server selection while loading', () {
    testWidgets('a server set that changes during a load is loaded too', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server()..channelGate = Completer<void>();
        final run = await LiveTvRun.start(tester, server, view);
        final first = server.channelCalls;
        run.setLiveTvServers([LiveTvServerInfo(serverId: 'srv', dvrKey: 'dvr', lineup: 'lineup2')]);
        await run.settle();
        server.channelGate!.complete();
        await run.settle();
        return (first, server.channelCalls, featured(run));
      });
      agree(seen, (1, 2, 'c1 P2'));
    });
  });

  group('the airing programme', () {
    /// Every channel's airing programme, as the page's controller resolves it.
    Map<String, String?> airing(LiveTvRun run) => {
      for (final key in _keys)
        key: run.guide.airingOn(LiveTvChannel(key: key, identifier: key, serverId: 'srv', liveDvrKey: 'dvr'))?.title,
    };

    testWidgets('is the same on every channel for the same injected time, before and after a boundary', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await LiveTvRun.start(tester, _server(), view);
        final at2014 = airing(run);
        await run.advanceTo(DateTime(2026, 3, 10, 21, 31));
        final at2131 = airing(run);
        await run.advanceTo(DateTime(2026, 3, 10, 23, 45));
        return (at2014, at2131, airing(run));
      });
      agree(seen);
      expect(seen[LiveView.phone]!.$1['c1'], 'c1 P2');
      expect(seen[LiveView.phone]!.$2['c1'], 'c1 P3');
    });

    testWidgets('a programme without times never airs, on any layout', (tester) async {
      final seen = await both(tester, (view) async {
        final server = _server(
          programs: [
            ...liveGuideData(['c1'], unique: true),
            LiveTvProgram(key: 'a', title: 'none', type: 'movie', channelIdentifier: 'c2', serverId: 'srv'),
            LiveTvProgram(
              key: 'b',
              title: 'start',
              type: 'movie',
              beginsAt: liveAt(20, 0),
              channelIdentifier: 'c3',
              serverId: 'srv',
            ),
            LiveTvProgram(
              key: 'c',
              title: 'end',
              type: 'movie',
              endsAt: liveAt(21, 0),
              channelIdentifier: 'c4',
              serverId: 'srv',
            ),
          ],
        );
        final run = await LiveTvRun.start(tester, server, view);
        await run.advanceTo(DateTime(2026, 3, 10, 20, 50));
        return (tester.takeException() == null, airing(run));
      });
      agree(seen, (true, {'c1': 'c1 P2', 'c2': null, 'c3': null, 'c4': null, 'c5': null, 'c6': null}));
    });
  });

  group('one clock', () {
    testWidgets('one timer while the page is shown, none once it is gone or hidden', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await LiveTvRun.start(tester, _server(), view);
        final shown = run.guide.ticking;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        final backgrounded = run.guide.ticking;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        return (shown, backgrounded, run.guide.ticking);
      });
      agree(seen, (true, false, true));
    });
  });
}
