import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/player/tv_player_strip.dart';
import 'package:plezy/kinora/tv/tv_button.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/media/play_queue.dart';
import 'package:plezy/models/plex/play_queue_response.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/formatters.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/watch_together_fakes.dart';
import 'tv_old_look_harness.dart' show expectReadable;

class _Player extends FakeSyncPlayer {
  _Player() : super(duration: const Duration(minutes: 50), position: const Duration(minutes: 21));

  final positions = StreamController<Duration>.broadcast(); // ignore: close_sinks

  @override
  PlayerStreams get streams {
    final s = super.streams;
    return PlayerStreams(
      playing: s.playing,
      completed: s.completed,
      buffering: s.buffering,
      position: positions.stream,
      duration: s.duration,
      seekable: s.seekable,
      buffer: s.buffer,
      volume: s.volume,
      rate: s.rate,
      tracks: s.tracks,
      track: s.track,
      log: s.log,
      error: s.error,
      audioDevice: s.audioDevice,
      audioDevices: s.audioDevices,
      bufferRanges: s.bufferRanges,
      playbackRestart: s.playbackRestart,
      fileStarted: s.fileStarted,
      backendSwitched: s.backendSwitched,
    );
  }
}

List<MediaItem> _episodes(int n) => [
  for (var i = 1; i <= n; i++)
    testMediaItem(
      id: 'e$i',
      kind: MediaKind.episode,
      title: 'Episode $i',
      parentIndex: 1,
      index: i,
      durationMs: const Duration(minutes: 50).inMilliseconds,
    ),
];

/// Chapters every ten minutes, without images.
List<MediaChapter> _chapters([int n = 5]) => [
  for (var i = 0; i < n; i++)
    MediaChapter(
      id: i,
      index: i,
      startTimeOffset: i * 600000,
      endTimeOffset: (i + 1) * 600000,
      title: 'Scene ${i + 1}',
    ),
];

PlaybackStateProvider _queue(List<MediaItem> items, int? current) =>
    PlaybackStateProvider()..setPlaybackFromLocalQueue(LocalPlayQueue(items: items, currentIndex: current));

void main() {
  late _Player player;
  final picked = <String>[];
  final seeked = <Duration>[];
  var closes = 0;
  var activity = 0;
  final strip = GlobalKey<KTvPlayerStripState>();

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    player = _Player();
    picked.clear();
    seeked.clear();
    closes = 0;
    activity = 0;
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  Future<void> pump(
    WidgetTester tester,
    PlaybackStateProvider playback, {
    List<MediaChapter>? chapters,
    bool showEpisodes = true,
    bool canControl = true,
    KTvStripTab initialTab = KTvStripTab.episodes,
    Future<void> Function(Duration)? onSeekRequested,
    bool focus = true,
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<PlaybackStateProvider>.value(
        value: playback,
        child: MaterialApp(
          home: KTvCanvas(
            child: Scaffold(
              backgroundColor: Colors.black,
              body: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: KTvPlayerStrip(
                      key: strip,
                      player: player,
                      chapters: chapters ?? _chapters(),
                      showEpisodes: showEpisodes,
                      canControl: canControl,
                      initialTab: initialTab,
                      onEpisodeSelected: (item) => picked.add(item.id),
                      onSeekRequested: onSeekRequested,
                      onSeekCompleted: seeked.add,
                      onClose: () => closes++,
                      onActivity: () => activity++,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (focus) {
      strip.currentState!.requestInitialFocus();
      await tester.pumpAndSettle();
    }
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pumpAndSettle();
  }

  Future<void> left(WidgetTester t) => key(t, LogicalKeyboardKey.arrowLeft);
  Future<void> right(WidgetTester t) => key(t, LogicalKeyboardKey.arrowRight);
  Future<void> up(WidgetTester t) => key(t, LogicalKeyboardKey.arrowUp);
  Future<void> down(WidgetTester t) => key(t, LogicalKeyboardKey.arrowDown);
  Future<void> ok(WidgetTester t) => key(t, LogicalKeyboardKey.select);

  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  /// The card of [title] on the 1920 canvas.
  Rect card(WidgetTester tester, String title) {
    final finder = find.ancestor(of: find.text(title), matching: find.byType(Column)).first;
    final rect = tester.getRect(finder);
    return Rect.fromLTRB(rect.left * 2, rect.top * 2, rect.right * 2, rect.bottom * 2);
  }

  testWidgets('opens on the episode playing, one card in from the margin', (tester) async {
    await pump(tester, _queue(_episodes(10), 4));
    expect(focused(), 'stripEpisodes[4]');
    expect(card(tester, 'Episode 4').left, closeTo(KTv.padH, 0.5));
    expect(card(tester, 'Episode 5').left, closeTo(KTv.padH + 450, 0.5));
    expect(find.text('S1 E5 · Watching now'), findsOneWidget);
    expect(find.text('S1 E6 · 50 min'), findsOneWidget);
    expect(find.text(t.kinoraPlayer.episodes), findsOneWidget);
    expect(find.text(t.kinoraPlayer.scenes), findsOneWidget);
    expect(tester.getSize(find.byType(KTvPlayerStrip)).height, KTvPlayerStrip.height);
    expect(find.byType(BackdropFilter), findsNothing);
    expectReadable(tester);
  });

  testWidgets('opens on episode 180 of 200 without building the way there', (tester) async {
    await pump(tester, _queue(_episodes(200), 179));
    expect(focused(), 'stripEpisodes[179]');
    expect(find.text('Episode 180'), findsOneWidget);
    expect(find.byType(KTvFocusable).evaluate().length, lessThan(12));
    expect(find.text('Episode 1'), findsNothing);
  });

  testWidgets('arrows move along the row and stop at its ends', (tester) async {
    await pump(tester, _queue(_episodes(8), 0));
    await left(tester);
    expect(focused(), 'stripEpisodes[0]');
    for (var i = 0; i < 10; i++) {
      await right(tester);
    }
    expect(focused(), 'stripEpisodes[7]');
    expect(card(tester, 'Episode 8').right, closeTo(1920 - KTv.padH, 0.5));
    await down(tester);
    expect(focused(), 'stripEpisodes[7]');
    expect(activity, 12);
    expect(closes, 0);
  });

  testWidgets('a held key runs along a long queue', (tester) async {
    await pump(tester, _queue(_episodes(200), 0));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 30; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused(), 'stripEpisodes[31]');
    KTvKeyRepeat.reset();
  });

  testWidgets('Up goes to the chips, moving across them switches, Down goes back, Up closes', (tester) async {
    await pump(tester, _queue(_episodes(10), 4));
    await right(tester);
    await right(tester);
    await up(tester);
    expect(focused(), 'stripChip.episodes');
    await left(tester);
    expect(focused(), 'stripChip.episodes');
    await right(tester);
    expect(focused(), 'stripChip.scenes');
    expect(find.text('Scene 3'), findsOneWidget);
    expect(find.text('Episode 7'), findsNothing);
    await down(tester);
    expect(focused(), 'stripScenes[2]');
    expect(find.text('Watching now'), findsOneWidget);
    await right(tester);
    await up(tester);
    expect(focused(), 'stripChip.scenes');
    await left(tester);
    await down(tester);
    expect(focused(), 'stripEpisodes[6]');
    await up(tester);
    await right(tester);
    await down(tester);
    expect(focused(), 'stripScenes[3]');
    await up(tester);
    await up(tester);
    expect(closes, 1);
  });

  testWidgets('requestInitialFocus forgets where the row was left', (tester) async {
    await pump(tester, _queue(_episodes(10), 4));
    for (var i = 0; i < 4; i++) {
      await right(tester);
    }
    strip.currentState!.requestInitialFocus();
    await tester.pumpAndSettle();
    expect(focused(), 'stripEpisodes[4]');
    expect(card(tester, 'Episode 4').left, closeTo(KTv.padH, 0.5));
  });

  testWidgets('OK plays another episode and only closes on the one playing', (tester) async {
    await pump(tester, _queue(_episodes(10), 4));
    await ok(tester);
    expect(picked, isEmpty);
    expect(closes, 1);
    await right(tester);
    await ok(tester);
    expect(picked, ['e6']);
    expect(closes, 1);
    expect(activity, 3);
  });

  testWidgets('OK on a scene seeks there, clamped, and reports it', (tester) async {
    final requested = <Duration>[];
    await pump(
      tester,
      _queue(_episodes(3), 0),
      chapters: _chapters(7),
      initialTab: KTvStripTab.scenes,
      onSeekRequested: (p) async => requested.add(p),
    );
    expect(focused(), 'stripScenes[2]');
    await right(tester);
    await ok(tester);
    expect(requested, [const Duration(minutes: 30)]);
    expect(seeked, [const Duration(minutes: 30)]);
    // Past the end of a 50 minute file.
    for (var i = 0; i < 3; i++) {
      await right(tester);
    }
    await ok(tester);
    expect(requested.last, const Duration(minutes: 50));
    expect(picked, isEmpty);
  });

  testWidgets('without a seek handler the player seeks; without control nothing does', (tester) async {
    await pump(tester, _queue(const [], null), canControl: false);
    await ok(tester);
    expect(player.commandLog, isEmpty);
    expect(seeked, isEmpty);
    await pump(tester, _queue(const [], null));
    await right(tester);
    await ok(tester);
    expect(player.commandLog, ['seek:1800000']);
    expect(seeked, [const Duration(minutes: 30)]);
  });

  testWidgets('a queue of films is called Queue, and alone it has no chips', (tester) async {
    final films = [for (var i = 1; i <= 3; i++) testMediaItem(id: 'm$i', title: 'Film $i', durationMs: 6900000)];
    await pump(tester, _queue(films, 1), chapters: const []);
    expect(find.text(t.videoControls.queue), findsOneWidget);
    expect(find.text(t.kinoraPlayer.episodes), findsNothing);
    expect(find.byType(KTvButton), findsNothing);
    expect(find.text(formatDurationTextual(6900000)), findsNWidgets(2));
    expect(find.text('Watching now'), findsOneWidget);
    expect(focused(), 'stripEpisodes[1]');
    await up(tester);
    expect(closes, 1);
  });

  testWidgets('scenes without images show their time', (tester) async {
    await pump(tester, _queue(_episodes(3), 0), showEpisodes: false);
    expect(find.byType(KTvButton), findsNothing);
    expect(find.text(t.kinoraPlayer.scenes), findsOneWidget);
    // Large in the card, and on the line under it where that one is not the scene playing.
    expect(find.text('10:00'), findsNWidgets(2));
    expect(find.text('20:00'), findsOneWidget);
    await up(tester);
    expect(closes, 1);
  });

  testWidgets('one item, a current item missing from the queue, and nothing at all', (tester) async {
    await pump(tester, _queue(_episodes(1), 0), chapters: const []);
    expect(focused(), 'stripEpisodes[0]');
    await right(tester);
    expect(focused(), 'stripEpisodes[0]');

    await pump(tester, _queue(_episodes(4), null), chapters: const []);
    expect(focused(), 'stripEpisodes[0]');
    expect(find.text(t.videoControls.queue), findsOneWidget);

    await pump(tester, _queue(const [], null), chapters: const [], focus: false);
    await tester.pumpAndSettle();
    expect(find.byType(KTvFocusable), findsNothing);
    expect(tester.getSize(find.byType(KTvPlayerStrip)).height, 0);
  });

  testWidgets('focus stays in the strip as its content comes and goes', (tester) async {
    final playback = _queue(_episodes(6), 2);
    await pump(tester, playback);
    await up(tester);
    await right(tester);
    await down(tester);
    expect(focused(), 'stripScenes[2]');

    // The chapters go: the row left is the queue's.
    await pump(tester, playback, chapters: const [], focus: false);
    await tester.pumpAndSettle();
    expect(focused(), 'stripEpisodes[2]');
    expect(find.byType(KTvButton), findsNothing);

    // The queue shrinks under the focused card.
    await right(tester);
    await right(tester);
    playback.setPlaybackFromLocalQueue(LocalPlayQueue(items: _episodes(2), currentIndex: 0));
    await tester.pumpAndSettle();
    expect(focused(), 'stripEpisodes[1]');
    expect(closes, 0);

    // Nothing left: the owner gets the D-pad back.
    playback.setPlaybackFromLocalQueue(const LocalPlayQueue(items: []));
    await tester.pumpAndSettle();
    expect(closes, 1);
  });

  testWidgets('chips that go away under the D-pad leave it on the row', (tester) async {
    final playback = _queue(_episodes(6), 2);
    await pump(tester, playback);
    await up(tester);
    expect(focused(), 'stripChip.episodes');
    await pump(tester, playback, chapters: const [], focus: false);
    await tester.pumpAndSettle();
    expect(focused(), 'stripEpisodes[2]');
    expect(closes, 0);
  });

  testWidgets('a queue window that moves keeps focus on the same episode', (tester) async {
    final all = _episodes(12);
    PlayQueueResponse window(int from) => PlayQueueResponse(
      playQueueID: 1,
      playQueueSelectedItemID: 105,
      playQueueShuffled: false,
      playQueueTotalCount: all.length,
      items: [for (var i = from; i < all.length; i++) (all[i] as PlexMediaItem).copyWith(playQueueItemId: 100 + i)],
    );
    final playback = PlaybackStateProvider();
    await playback.setPlaybackFromPlayQueue(window(4), null);
    await pump(tester, playback, chapters: const []);
    await right(tester);
    await right(tester);
    expect(focused(), 'stripEpisodes[3]');

    // Four earlier entries arrive: "Episode 8" moves from the fourth card to the eighth.
    await playback.setPlaybackFromPlayQueue(window(0), null);
    await tester.pumpAndSettle();
    expect(focused(), 'stripEpisodes[7]');
    await ok(tester);
    expect(picked, ['e8']);
  });

  testWidgets('asked to focus before there is content, it does once there is', (tester) async {
    final playback = _queue(const [], null);
    await pump(tester, playback, chapters: const []);
    playback.setPlaybackFromLocalQueue(LocalPlayQueue(items: _episodes(5), currentIndex: 3));
    await tester.pumpAndSettle();
    expect(focused(), 'stripEpisodes[3]');
  });

  testWidgets('a position tick rebuilds the bar alone', (tester) async {
    await pump(tester, _queue(_episodes(6), 2));
    FractionallySizedBox bar() => tester.widget(find.byType(FractionallySizedBox));
    expect(bar().widthFactor, closeTo(21 / 50, 0.001));

    final rebuilt = <String>[];
    debugOnRebuildDirtyWidget = (element, _) => rebuilt.add('${element.widget.runtimeType}');
    player.positions.add(const Duration(minutes: 25));
    await tester.pump();
    await tester.pump();
    debugOnRebuildDirtyWidget = null;

    expect(bar().widthFactor, closeTo(0.5, 0.001));
    expect(rebuilt.where((w) => w.startsWith('_') && w != '_Bar'), isEmpty, reason: '$rebuilt');
    expect(rebuilt, isNot(contains('KTvFocusable')));
    expect(rebuilt, isNot(contains('ListView')));
  });

  testWidgets('the scene playing follows the position', (tester) async {
    await pump(tester, _queue(const [], null));
    expect(card(tester, 'Scene 3').left, closeTo(KTv.padH + 450, 0.5));
    player.positions.add(const Duration(minutes: 31));
    await tester.pumpAndSettle();
    final column = find.ancestor(of: find.text('Scene 4'), matching: find.byType(Column)).first;
    expect(find.descendant(of: column, matching: find.text('Watching now')), findsOneWidget);
    expect(focused(), 'stripScenes[2]');
  });
}
