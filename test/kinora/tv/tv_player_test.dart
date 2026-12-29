import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/player/tv_live_osd.dart';
import 'package:plezy/kinora/tv/player/tv_play_next.dart';
import 'package:plezy/kinora/tv/player/tv_player_title.dart';
import 'package:plezy/kinora/tv/player/tv_scrubber.dart';
import 'package:plezy/kinora/tv/player/tv_track_panel.dart';
import 'package:plezy/kinora/tv/tv_list.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/kinora/tv/player/tv_video_controls.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/services/scrub_preview_source.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/widgets/timeline_slider.dart' show ScrubFrameView;

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/watch_together_fakes.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _TrackPlayer extends FakeSyncPlayer {
  _TrackPlayer() : super(duration: const Duration(minutes: 49), position: const Duration(minutes: 20));

  final picked = <String>[];

  @override
  PlayerState get state => super.state.copyWith(
    tracks: const Tracks(
      audio: [
        AudioTrack(id: '1', language: 'spa', title: 'Español', codec: 'eac3', channels: 8),
        AudioTrack(id: '2', language: 'eng', title: 'Inglés', codec: 'ac3', channels: 6),
      ],
      subtitle: [
        SubtitleTrack(id: '1', language: 'spa', title: 'Español'),
        SubtitleTrack(id: '2', language: 'eng'),
      ],
    ),
    track: const TrackSelection(
      audio: AudioTrack(id: '1'),
      subtitle: SubtitleTrack(id: '1'),
    ),
  );

  @override
  Future<void> selectAudioTrack(AudioTrack track) async => picked.add('audio:${track.id}');

  @override
  Future<void> selectSubtitleTrack(SubtitleTrack track) async => picked.add('sub:${track.id}');
}

/// Position stream under test control, counting how often it is listened to.
class _PositionPlayer extends FakeSyncPlayer {
  _PositionPlayer() : super(duration: const Duration(hours: 3), position: const Duration(minutes: 1));

  final controller = StreamController<Duration>.broadcast(); // ignore: close_sinks
  var listens = 0;

  @override
  PlayerStreams get streams {
    final s = super.streams;
    return PlayerStreams(
      playing: s.playing,
      completed: s.completed,
      buffering: s.buffering,
      position: Stream<Duration>.multi((c) {
        listens++;
        final sub = controller.stream.listen(c.add);
        c.onCancel = sub.cancel;
      }),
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

void main() {
  late _TrackPlayer player;
  late Player defaultPlayer;
  late PlayerChromeController chrome;
  final seeks = <Duration>[];
  var playPauses = 0;
  var backs = 0;
  var nexts = 0;
  var contentStrip = <bool>[];

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    player = _TrackPlayer();
    defaultPlayer = player;
    chrome = PlayerChromeController();
    seeks.clear();
    contentStrip = [];
    playPauses = 0;
    backs = 0;
    nexts = 0;
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    chrome.dispose();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  final chapters = [
    MediaChapter(id: 1, index: 0, startTimeOffset: 0, endTimeOffset: 600000, title: 'Prólogo'),
    MediaChapter(id: 2, index: 1, startTimeOffset: 600000, endTimeOffset: 2940000, title: 'El faro'),
  ];

  Future<void> pumpOsd(
    WidgetTester tester, {
    MediaItem? item,
    Player? player,
    List<MediaChapter> chapters = const [],
    bool episodes = false,
    bool next = true,
    bool picture = false,
  }) async {
    tvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: KTvVideoControls(
            player: player ?? defaultPlayer,
            metadata:
                item ??
                testMediaItem(
                  id: 'e5',
                  kind: MediaKind.episode,
                  title: 'Aguas quietas',
                  grandparentTitle: 'Marea Alta',
                  parentIndex: 1,
                  index: 5,
                ),
            onPlayPause: () => playPauses++,
            onNext: next ? () => nexts++ : null,
            chapters: chapters,
            seekTimeSmall: 10,
            onSeekEnd: seeks.add,
            getReplayIcon: (_) => Icons.replay_10,
            getForwardIcon: (_) => Icons.forward_10,
            onBack: () => backs++,
            onContentStripVisibilityChanged: (visible) {
              contentStrip.add(visible);
              chrome.setContentStripVisible(visible);
            },
            chromeController: chrome,
            showQueueTab: episodes,
            onQueueItemSelected: episodes ? (_) {} : null,
            thumbnailDataBuilder: picture ? (_) => BytesScrubFrame(_pixel) : null,
            trackControlsState: const TrackControlsState(canControl: true),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pump();
  }

  String? focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

  group('TV OSD', () {
    testWidgets('renders title, episode line, scrubber times and the control buttons', (tester) async {
      await pumpOsd(tester);
      expect(find.text('Marea Alta'), findsOneWidget);
      expect(find.text('S1 E5 · Aguas quietas'), findsOneWidget);
      expect(find.text('20:00'), findsOneWidget);
      expect(find.text('-29:00'), findsOneWidget);
      for (final label in [
        t.common.back,
        t.videoControls.seekBackwardButton(seconds: 10),
        t.videoControls.seekForwardButton(seconds: 10),
        t.videoControls.subtitlesLabel,
        t.videoControls.audioLabel,
        t.videoControls.settingsButton,
        t.videoControls.nextButton,
        t.videoControls.playButton,
      ]) {
        expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
      }
    });

    testWidgets('has no BackdropFilter anywhere (flat fills over the video)', (tester) async {
      await pumpOsd(tester);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is ImageFiltered && w.imageFilter.runtimeType == ui.ImageFilter),
        findsNothing,
      );
    });

    testWidgets('D-pad: Up goes to the bar, Left / Right seek, the seek commits after the burst', (tester) async {
      await pumpOsd(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      expect(focusLabel(), 'KTvOsd.playPause');

      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'KTvOsd.bar');

      await key(tester, LogicalKeyboardKey.arrowRight);
      // The key release commits the accumulated target with one seek.
      expect(seeks, [const Duration(minutes: 20, seconds: 10)]);
      expect(find.text('20:10'), findsWidgets, reason: 'the bar follows the pending target');

      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(seeks.last, const Duration(minutes: 20));

      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusLabel(), 'KTvOsd.playPause');
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('Select on play/pause and the buttons calls the screen', (tester) async {
      await pumpOsd(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.select);
      expect(playPauses, 1);
      await key(tester, LogicalKeyboardKey.arrowLeft); // -10
      await key(tester, LogicalKeyboardKey.arrowLeft); // next
      expect(focusLabel(), 'KTvOsd.next');
      await key(tester, LogicalKeyboardKey.select);
      expect(nexts, 1);
    });

    testWidgets('the audio and subtitles panel opens, picks a track and closes with Back', (tester) async {
      await pumpOsd(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowRight); // +10
      await key(tester, LogicalKeyboardKey.arrowRight); // subtitles
      await key(tester, LogicalKeyboardKey.arrowRight); // audio
      await key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));

      expect(contentStrip, [true], reason: 'the chrome is held while the panel is open');
      expect(find.text(t.videoControls.audioLabel), findsOneWidget);
      expect(find.text(t.videoControls.subtitlesLabel), findsOneWidget);
      expect(find.byType(KTvPanelScaffold), findsOneWidget, reason: 'built on the shared TV panel');
      expect(find.byType(KTvListGroup), findsNWidgets(2));
      expect(find.byType(KTvListRow), findsNWidgets(5));
      expect(find.byType(BackdropFilter), findsNothing);

      // The active audio row has the focus; Down walks the rows, Select picks.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(player.picked, ['audio:2']);

      // Back is the screen's (it asks the host to dismiss the panel).
      state.dismissContentStrip();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(contentStrip.last, isFalse);
      expect(find.text(t.videoControls.subtitlesLabel), findsNothing);
      expect(focusLabel(), 'KTvOsd.audio');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the subtitles button opens the panel on the subtitle in use', (tester) async {
      await pumpOsd(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowRight); // +10
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'KTvOsd.subtitles');
      await key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(player.picked, ['sub:2']);

      state.dismissContentStrip();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(focusLabel(), 'KTvOsd.subtitles');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('only the back button is over the bar: everything else is one row, left to right', (tester) async {
      await pumpOsd(tester, episodes: true);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await key(tester, LogicalKeyboardKey.arrowLeft);
      }
      Rect focused() => FocusManager.instance.primaryFocus!.rect;
      final walked = <String?>[];
      var x = -1.0;
      final bar = tester.getRect(find.byType(KTvScrubber));
      while (walked.isEmpty || walked.last != focusLabel()) {
        walked.add(focusLabel());
        expect(focused().center.dx, greaterThan(x), reason: focusLabel());
        expect(focused().top, greaterThan(bar.bottom), reason: focusLabel());
        x = focused().center.dx;
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(walked, [
        for (final name in [
          'episodes', 'next', 'rewind', 'playPause', 'forward', 'subtitles', 'audio', 'speed', 'settings', //
        ])
          'KTvOsd.$name',
      ]);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'KTvOsd.bar');
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'KTvOsd.back');
      expect(focused().bottom, lessThan(bar.top));
    });

    testWidgets('while seeking: the picture of the target with its time and scene, in the place of the title', (
      tester,
    ) async {
      await pumpOsd(tester, chapters: chapters, picture: true);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      double titleOpacity() => tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: find.byType(KTvPlayerTitle), matching: find.byType(AnimatedOpacity)).first,
          )
          .opacity;
      expect(titleOpacity(), 1);
      expect(find.text('El faro'), findsNothing);

      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.byType(ScrubFrameView), findsOneWidget);
      expect(find.text('El faro'), findsOneWidget);
      expect(find.text('20:10'), findsNWidgets(2), reason: 'beside the bar and in the picture');
      expect(titleOpacity(), 0);

      // Off the bar the title is back, whatever the seek takes.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.byType(ScrubFrameView), findsNothing);
      expect(titleOpacity(), 1);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('while seeking without pictures on the server: the time alone', (tester) async {
      await pumpOsd(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.byType(ScrubFrameView), findsNothing);
      expect(find.text('20:10'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('a position that changes nothing on screen does not draw a frame', (tester) async {
      final p = _PositionPlayer();
      addTearDown(p.controller.close);
      await pumpOsd(tester, player: p);
      await tester.pump(const Duration(seconds: 1));
      p.controller.add(const Duration(minutes: 5));
      await tester.pump();
      await tester.pump();
      expect(find.text('5:00'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
      for (var ms = 100; ms < 1000; ms += 100) {
        p.controller.add(Duration(minutes: 5, milliseconds: ms));
      }
      await tester.idle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      p.controller.add(const Duration(minutes: 5, seconds: 1));
      await tester.idle();
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(find.text('5:01'), findsOneWidget);
    });

    testWidgets('the film shows its year, and no episode buttons', (tester) async {
      await pumpOsd(
        tester,
        item: testMediaItem(id: 'm1', title: 'Oasis', year: 2024),
        next: false,
      );
      expect(find.text('Oasis'), findsOneWidget);
      expect(find.text('2024'), findsOneWidget);
      expect(find.text(t.kinoraPlayer.episodes), findsNothing);
      expect(find.text(t.kinoraPlayer.next), findsNothing);
    });

    testWidgets('Left closes the panel', (tester) async {
      await pumpOsd(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text(t.videoControls.subtitlesLabel), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Back button Select leaves the player', (tester) async {
      await pumpOsd(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'KTvOsd.back');
      await key(tester, LogicalKeyboardKey.select);
      expect(backs, 1);
    });
  });

  group('Live TV OSD', () {
    var ups = 0;
    var downs = 0;
    late int now;

    var jumps = 0;
    var backSeeks = 0;
    var fwdSeeks = 0;

    Future<void> pumpLive(
      WidgetTester tester, {
      bool withChannels = true,
      bool timeShift = false,
      bool atEdge = true,
    }) async {
      jumps = 0;
      backSeeks = 0;
      fwdSeeks = 0;
      tvScreen(tester);
      ups = 0;
      downs = 0;
      now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvVideoControls(
              player: player,
              metadata: testMediaItem(id: 'ch1', kind: MediaKind.clip, title: 'La 1'),
              onPlayPause: () => playPauses++,
              chapters: const [],
              seekTimeSmall: 10,
              onSeekEnd: seeks.add,
              onSeekBackward: () => backSeeks++,
              onSeekForward: () => fwdSeeks++,
              getReplayIcon: (_) => Icons.replay_10,
              getForwardIcon: (_) => Icons.forward_10,
              onBack: () => backs++,
              onContentStripVisibilityChanged: (visible) {
                contentStrip.add(visible);
                chrome.setContentStripVisible(visible);
              },
              chromeController: chrome,
              trackControlsState: const TrackControlsState(canControl: true, isLive: true),
              live: KTvLiveInfo(
                channelName: 'La 1',
                channelNumber: '1',
                loadProgram: () async => LiveTvProgram(title: 'Telediario', beginsAt: now - 900, endsAt: now + 2700),
                onChannelUp: withChannels ? () => ups++ : null,
                onChannelDown: withChannels ? () => downs++ : null,
                canTimeShift: timeShift,
                isAtLiveEdge: atEdge,
                epochForPosition: timeShift ? (p) => now - 120 + p.inSeconds : null,
                onJumpToLive: timeShift && !atEdge ? () => jumps++ : null,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('shows channel, programme, EN VIVO and its progress; no scrubber', (tester) async {
      await pumpLive(tester);
      expect(find.textContaining('La 1'), findsWidgets);
      expect(find.textContaining('Telediario'), findsOneWidget);
      expect(find.text(t.liveTv.live), findsOneWidget);
      expect(find.byKey(const ValueKey('ktv-live-progress')), findsOneWidget);
      expect(find.text(t.kinoraPlayer.channelHint), findsOneWidget);
      expect(find.bySemanticsLabel(t.kinoraPlayer.channelUp), findsWidgets);
      expect(find.bySemanticsLabel(t.kinoraPlayer.channelDown), findsWidgets);
      expect(find.bySemanticsLabel(t.videoControls.seekForwardButton(seconds: 10)), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('D-pad reaches the channel buttons; Select zaps', (tester) async {
      await pumpLive(tester);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'KTvOsd.channelUp');
      await key(tester, LogicalKeyboardKey.select);
      expect(ups, 1);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'KTvOsd.channelDown');
      await key(tester, LogicalKeyboardKey.select);
      expect(downs, 1);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusLabel(), 'KTvOsd.back', reason: 'live has no scrubber to land on');
    });

    testWidgets('time-shift buttons only appear when the stream supports it', (tester) async {
      await pumpLive(tester);
      expect(find.bySemanticsLabel(t.videoControls.seekBackwardButton(seconds: 10)), findsNothing);
      expect(find.bySemanticsLabel(t.liveTv.goToLive), findsNothing);
    });

    testWidgets('time-shift: +/-10 s, no jump-to-live at the live edge', (tester) async {
      await pumpLive(tester, timeShift: true);
      expect(find.bySemanticsLabel(t.videoControls.seekBackwardButton(seconds: 10)), findsWidgets);
      expect(find.bySemanticsLabel(t.videoControls.seekForwardButton(seconds: 10)), findsWidgets);
      expect(find.bySemanticsLabel(t.liveTv.goToLive), findsNothing);
      expect(find.text(t.liveTv.live), findsOneWidget);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'KTvOsd.rewind');
      await key(tester, LogicalKeyboardKey.select);
      expect(backSeeks, 1);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'KTvOsd.forward');
      await key(tester, LogicalKeyboardKey.select);
      expect(fwdSeeks, 1);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('behind live: En vivo capsule jumps to live', (tester) async {
      await pumpLive(tester, timeShift: true, atEdge: false);
      expect(find.byKey(const ValueKey('ktv-live-behind')), findsOneWidget);
      expect(find.text(t.liveTv.live), findsOneWidget, reason: 'the capsule only; the badge gives way to the offset');
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowLeft); // rewind
      await key(tester, LogicalKeyboardKey.arrowLeft); // go live
      expect(focusLabel(), 'KTvOsd.goLive');
      await key(tester, LogicalKeyboardKey.select);
      expect(jumps, 1);
    });

    testWidgets('opens the audio and subtitles panel', (tester) async {
      await pumpLive(tester, withChannels: false);
      final state = tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls));
      state.requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      expect(find.text(t.kinoraPlayer.channelHint), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('behind-live counter follows the clock between ticks and keeps one position subscription', (
      tester,
    ) async {
      final p = _PositionPlayer();
      addTearDown(p.controller.close);
      tvScreen(tester);
      final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      Future<void> pumpStrip() => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KTvLiveProgress(
              program: LiveTvProgram(title: 'x', beginsAt: stamp - 900, endsAt: stamp + 2700),
              player: p,
              // Fixed behind-live offset of 120 s at wall-clock `now`.
              epochForPosition: (pos) => DateTime.now().millisecondsSinceEpoch ~/ 1000 - 120,
              isAtLiveEdge: false,
            ),
          ),
        ),
      );
      await pumpStrip();
      await tester.pump();
      final subs = p.listens;
      expect(subs, 1);
      await pumpStrip(); // a parent rebuild must not resubscribe
      await tester.pump();
      expect(p.listens, subs);
      p.controller.add(const Duration(minutes: 2));
      await tester.pump();
      final text = tester.widget<Text>(
        find.descendant(of: find.byKey(const ValueKey('ktv-live-behind')), matching: find.byType(Text)),
      );
      expect(text.data, startsWith('-2:0'));
    });

    testWidgets('go-live focus moves to play/pause when the live edge is reached', (tester) async {
      tvScreen(tester);
      final edge = ValueNotifier(false);
      addTearDown(edge.dispose);
      final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: edge,
              builder: (context, atEdge, _) => KTvVideoControls(
                player: player,
                metadata: testMediaItem(id: 'ch1', kind: MediaKind.clip, title: 'La 1'),
                onPlayPause: () {},
                chapters: const [],
                seekTimeSmall: 10,
                onSeekEnd: seeks.add,
                getReplayIcon: (_) => Icons.replay_10,
                getForwardIcon: (_) => Icons.forward_10,
                onBack: () {},
                onContentStripVisibilityChanged: chrome.setContentStripVisible,
                chromeController: chrome,
                trackControlsState: const TrackControlsState(canControl: true, isLive: true),
                live: KTvLiveInfo(
                  channelName: 'La 1',
                  loadProgram: () async => LiveTvProgram(title: 'T', beginsAt: stamp - 900, endsAt: stamp + 2700),
                  canTimeShift: true,
                  isAtLiveEdge: atEdge,
                  epochForPosition: (p) => stamp - 120 + p.inSeconds,
                  onJumpToLive: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls)).requestPlayPauseFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'KTvOsd.goLive');
      edge.value = true;
      await tester.pump();
      await tester.pump();
      expect(focusLabel(), 'KTvOsd.playPause');
    });

    testWidgets('track panel with no tracks still takes focus and Left closes it', (tester) async {
      tvScreen(tester);
      var closed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: KTvTrackPanel(
                player: FakeSyncPlayer(),
                state: const TrackControlsState(canControl: true),
                onClose: () => closed++,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(t.videoControls.noTracksAvailable), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, isNotNull);
      expect(find.byKey(const ValueKey('ktv-track-empty')), findsOneWidget);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(closed, 1);
    });

    test('pickAiringProgram takes the programme airing on the channel', () {
      final at = DateTime.fromMillisecondsSinceEpoch(1000 * 1000, isUtc: true);
      final channel = LiveTvChannel(key: 'c1');
      final past = LiveTvProgram(title: 'Old', beginsAt: 100, endsAt: 900, channelIdentifier: 'c1');
      final other = LiveTvProgram(title: 'Other', beginsAt: 900, endsAt: 1900, channelIdentifier: 'c2');
      final airing = LiveTvProgram(title: 'Now', beginsAt: 900, endsAt: 1900, channelIdentifier: 'c1');
      expect(pickAiringProgram([past, other, airing], channel, at)?.title, 'Now');
      expect(pickAiringProgram([past, other], channel, at), isNull);
      expect(liveProgramFraction(airing, at), closeTo(100 / 1000, 0.001));
    });
  });

  group('End-of-episode card', () {
    late ValueNotifier<int> countdown;
    late FocusNode play;
    late FocusNode cancel;
    var played = 0;
    var cancelled = 0;

    Future<void> pumpCard(WidgetTester tester) async {
      tvScreen(tester);
      countdown = ValueNotifier(10);
      play = FocusNode(debugLabel: 'play');
      cancel = FocusNode(debugLabel: 'cancel');
      played = 0;
      cancelled = 0;
      addTearDown(countdown.dispose);
      addTearDown(play.dispose);
      addTearDown(cancel.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomRight,
              child: KTvPlayNextCard(
                episode: testMediaItem(
                  id: 'e6',
                  kind: MediaKind.episode,
                  title: 'El muelle viejo',
                  summary: 'Noa encuentra un cuaderno.',
                  grandparentTitle: 'Marea Alta',
                  parentIndex: 1,
                  index: 6,
                  durationMs: 55 * 60 * 1000,
                ),
                countdown: countdown,
                thumbnail: null,
                playFocusNode: play,
                cancelFocusNode: cancel,
                onPlayNext: () => played++,
                onCancel: () => cancelled++,
              ),
            ),
          ),
        ),
      );
      play.requestFocus();
      await tester.pump();
    }

    testWidgets('shows the next episode, counts down and Play next triggers it', (tester) async {
      await pumpCard(tester);
      expect(find.text('NEXT EPISODE'), findsOneWidget);
      expect(find.text('El muelle viejo'), findsOneWidget);
      expect(find.text('Noa encuentra un cuaderno.'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);

      countdown.value = 9;
      await tester.pump();
      expect(find.text('9'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(played, 1);
      expect(cancelled, 0);
    });

    testWidgets('Right reaches View credits, which cancels the auto-play', (tester) async {
      await pumpCard(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(cancel.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(cancelled, 1);
      expect(played, 0);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });
}
