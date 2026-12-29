import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/player/tv_player_strip.dart';
import 'package:plezy/kinora/tv/player/tv_quick_row.dart';
import 'package:plezy/kinora/tv/player/tv_quick_tracks.dart';
import 'package:plezy/kinora/tv/player/tv_track_panel.dart';
import 'package:plezy/kinora/tv/player/tv_video_controls.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/services/playback_subtitle_resolver.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/watch_together_fakes.dart';

KTvQuickTrack _track(
  String code, {
  String? title,
  bool selected = false,
  bool isDefault = false,
  bool forced = false,
  int? channels,
}) => KTvQuickTrack(
  language: ktvLanguageKey([code]),
  titles: [title],
  selected: selected,
  isDefault: isDefault,
  forced: forced,
  channels: channels,
);

List<String> _combos(List<KTvQuickTrack> audio, List<KTvQuickTrack> subs, {String user = 'es', String? sub}) => [
  for (final c in ktvQuickCombos(audio: audio, subtitles: subs, audioLanguage: user, subtitleLanguage: sub)) '$c',
];

/// A player whose selection follows what is picked.
class _Player extends FakeSyncPlayer {
  _Player(this.tracks, this.selection) : super(duration: const Duration(minutes: 49));

  Tracks tracks;
  TrackSelection selection;
  final picked = <String>[];
  final _tracks = StreamController<Tracks>.broadcast(); // ignore: close_sinks
  final _track = StreamController<TrackSelection>.broadcast(); // ignore: close_sinks

  @override
  PlayerState get state => super.state.copyWith(tracks: tracks, track: selection);

  @override
  PlayerStreams get streams {
    final s = super.streams;
    return PlayerStreams(
      playing: s.playing,
      completed: s.completed,
      buffering: s.buffering,
      position: s.position,
      duration: s.duration,
      seekable: s.seekable,
      buffer: s.buffer,
      volume: s.volume,
      rate: s.rate,
      tracks: _tracks.stream,
      track: _track.stream,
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

  @override
  Future<void> selectAudioTrack(AudioTrack track) async {
    picked.add('audio:${track.id}');
    selection = selection.copyWith(audio: track);
    _track.add(selection);
  }

  @override
  Future<void> selectSubtitleTrack(SubtitleTrack track) async {
    picked.add('sub:${track.id}');
    selection = selection.copyWith(subtitle: track);
    _track.add(selection);
  }

  void setSelection(TrackSelection next) {
    selection = next;
    _track.add(next);
  }

  void setTracks(Tracks next) {
    tracks = next;
    _tracks.add(next);
  }
}

const _es = AudioTrack(id: '1', language: 'spa', channels: 6, isDefault: true);
const _en = AudioTrack(id: '2', language: 'eng', channels: 6);
const _subEs = SubtitleTrack(id: '1', language: 'spa');
const _subEn = SubtitleTrack(id: '2', language: 'eng');

_Player _film({
  List<AudioTrack> audio = const [_es, _en],
  List<SubtitleTrack> subtitle = const [_subEs, _subEn],
  AudioTrack? selected = _es,
  SubtitleTrack subtitleSelected = SubtitleTrack.off,
}) => _Player(Tracks(audio: audio, subtitle: subtitle), TrackSelection(audio: selected, subtitle: subtitleSelected));

void main() {
  group('quick combinations', () {
    test('Spanish user with es + en audio', () {
      final audio = [_track('spa', selected: true, isDefault: true), _track('eng')];
      expect(_combos(audio, [_track('spa'), _track('eng')]), ['es', 'en+es', 'en']);
    });

    test('no Spanish audio: original with subtitles, then alone', () {
      expect(_combos([_track('eng', selected: true)], [_track('spa', selected: true)]), ['en+es', 'en']);
    });

    test('only one combination: the current one alone', () {
      expect(_combos([_track('spa', selected: true)], const []), ['es']);
      expect(_combos([_track('spa', selected: true)], [_track('spa')]), ['es']);
    });

    test('commentary and audio description are never picked', () {
      final audio = [
        _track('eng', title: "Director's Commentary", channels: 8),
        _track('eng', title: 'Audio Description'),
        _track('eng', channels: 2),
        _track('spa', title: 'Comentarios del director', selected: true),
      ];
      expect(ktvPickAudio(audio, 'en')!.channels, 2);
      // What is playing cannot be named, and Spanish has no real track.
      expect(ktvCurrentCombo(audio, const []), isNull);
      expect(_combos(audio, const []), ['en']);
    });

    test('one entry per language: in use, else default, else most channels', () {
      final audio = [_track('eng', channels: 2), _track('eng', channels: 8), _track('eng', isDefault: true)];
      expect(ktvPickAudio(audio, 'en'), same(audio[2]));
      expect(ktvPickAudio(audio.sublist(0, 2), 'en'), same(audio[1]));
      final used = _track('eng', selected: true);
      expect(ktvPickAudio([...audio, used], 'en'), same(used));
    });

    test('forced subtitles are not offered and count as none', () {
      final audio = [_track('eng', selected: true)];
      final forced = _track('spa', forced: true, selected: true);
      expect(ktvPickSubtitle([forced], 'es'), isNull);
      expect(ktvCurrentCombo(audio, [forced]), const KTvQuickCombo('en'));
    });

    test('SDH only when there is no regular one', () {
      final sdh = _track('spa', title: 'Español (SDH)');
      final regular = _track('spa');
      expect(ktvPickSubtitle([sdh, regular], 'es'), same(regular));
      expect(ktvPickSubtitle([sdh], 'es'), same(sdh));
    });

    test('untagged tracks only appear when they are playing', () {
      final audio = [_track('spa', isDefault: true), _track('und')];
      expect(_combos(audio, [_track('und')]), ['es']);
      expect(_combos([_track('spa'), _track('und', selected: true)], const []), ['und', 'es']);
    });

    test('anime: ja + en audio with es subtitles', () {
      final audio = [_track('jpn', isDefault: true, selected: true), _track('eng')];
      expect(_combos(audio, [_track('spa', selected: true)]), ['ja+es', 'ja']);
    });

    test('what is playing goes first when it is none of the three', () {
      final audio = [_track('spa', isDefault: true), _track('eng'), _track('fre', selected: true)];
      expect(_combos(audio, [_track('spa'), _track('eng')]), ['fr', 'es', 'en+es']);
    });

    test('the profile subtitle language wins over the audio one', () {
      expect(_combos([_track('jpn', selected: true), _track('eng')], [_track('eng')], user: 'fr', sub: 'en'), [
        'ja+en',
        'ja',
      ]);
    });

    test('a profile that listens in English and reads in Spanish', () {
      final audio = [_track('spa', isDefault: true), _track('eng', selected: true)];
      final subs = [_track('spa', selected: true), _track('eng')];
      expect(_combos(audio, subs, user: 'en', sub: 'es'), ['en', 'en+es', 'es']);
      expect(_combos([audio.last], subs, user: 'en', sub: 'es'), ['en', 'en+es']);
    });

    test("two Spanish dubs under one tag: the device's region, unless the other is in use", () {
      final audio = [
        _track('spa', title: 'Español (España)', isDefault: true, channels: 8),
        _track('spa', title: 'Español (Latinoamérica)', channels: 6),
      ];
      expect(ktvPickAudio(audio, 'es', region: 'MX'), same(audio[1]));
      expect(ktvPickAudio(audio, 'es', region: 'ES'), same(audio[0]));
      expect(ktvPickAudio(audio, 'es'), same(audio[0]));
      final used = [_track('spa', title: 'Castellano', selected: true), audio[1]];
      expect(ktvPickAudio(used, 'es', region: 'MX'), same(used[0]));
      // Only the other dub says what it is.
      final plain = [_track('spa', title: 'Castellano', isDefault: true), _track('spa', title: 'Español')];
      expect(ktvPickSubtitle(plain, 'es', region: 'MX'), same(plain[1]));
    });
  });

  group('quick row in the TV OSD', () {
    setUp(() async {
      await LocaleSettings.setLocale(AppLocale.es);
      await initializeDateFormatting('es');
      resetSharedPreferencesForTest();
      await SettingsService.getInstance();
      debugKinoraTvLookOverride = true;
      TvDetectionService.debugSetAppleTVOverride(true);
    });

    tearDown(() {
      debugKinoraTvLookOverride = null;
      TvDetectionService.debugReset();
      LocaleSettings.setLocaleSync(AppLocale.en);
    });

    Future<void> pumpOsd(
      WidgetTester tester,
      Player player, {
      TrackControlsState Function()? state,
      List<MediaChapter> chapters = const [],
      ValueNotifier<bool>? hasFirstFrame,
      StateSetter? Function(StateSetter)? onSetter,
    }) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<PlaybackStateProvider>(
          create: (_) => PlaybackStateProvider(),
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  onSetter?.call(setState);
                  return KTvVideoControls(
                    player: player,
                    metadata: testMediaItem(id: 'e5', kind: MediaKind.episode, title: 'Aguas quietas'),
                    onPlayPause: () {},
                    chapters: chapters,
                    seekTimeSmall: 10,
                    onSeekEnd: (_) {},
                    getReplayIcon: (_) => Icons.replay_10,
                    getForwardIcon: (_) => Icons.forward_10,
                    hasFirstFrame: hasFirstFrame,
                    trackControlsState: state?.call() ?? const TrackControlsState(),
                  );
                },
              ),
            ),
          ),
        ),
      );
      tester.state<KTvVideoControlsState>(find.byType(KTvVideoControls)).requestPlayPauseFocus();
      await tester.pump();
    }

    Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 400));
    }

    const down = LogicalKeyboardKey.arrowDown;
    const up = LogicalKeyboardKey.arrowUp;
    const left = LogicalKeyboardKey.arrowLeft;
    const right = LogicalKeyboardKey.arrowRight;
    const ok = LogicalKeyboardKey.select;

    String? focus() => FocusManager.instance.primaryFocus?.debugLabel;

    /// The row of the panel under the D-pad.
    String? row() {
      String? found;
      FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
        if (e.widget.key case ValueKey<String>(:final value)) found = value;
        return found == null;
      });
      return found;
    }

    List<String> pills(WidgetTester tester) => [
      for (final e in find.descendant(of: find.byType(KTvQuickRow), matching: find.byType(Text)).evaluate())
        (e.widget as Text).data!,
    ];

    /// The label of the pill carrying the check.
    String? checked(WidgetTester tester) {
      final row = tester.widget<KTvQuickRow>(find.byType(KTvQuickRow));
      return row.choices.where((c) => c.selected).firstOrNull?.label;
    }

    const esEn = ['Español', 'Inglés con subtítulos en español', 'Inglés', 'Más…'];

    testWidgets('centred under the buttons, inside the safe area; focus stays where it opened', (tester) async {
      await pumpOsd(tester, _film());
      expect(pills(tester), esEn);
      expect(checked(tester), 'Español');
      expect(focus(), 'KTvOsd.playPause');
      // The canvas is drawn at half size on this 960 wide screen.
      final first = tester.getRect(find.byKey(const ValueKey('ktv-quick-0')));
      final last = tester.getRect(find.byKey(const ValueKey('ktv-quick-more')));
      expect((first.left + last.right) / 2, moreOrLessEquals(480, epsilon: 0.5));
      expect(first.bottom, lessThanOrEqualTo((1080 - 48) / 2));
    });

    testWidgets('keys: Down enters on the one in use, ends stop, Up returns', (tester) async {
      await pumpOsd(tester, _film(selected: _en));
      await key(tester, right);
      expect(focus(), 'KTvOsd.forward');
      await key(tester, down);
      expect(focus(), 'KTvOsd.quick2');
      for (var i = 0; i < 5; i++) {
        await key(tester, right);
      }
      expect(focus(), 'KTvOsd.quick3');
      for (var i = 0; i < 5; i++) {
        await key(tester, left);
      }
      expect(focus(), 'KTvOsd.quick0');
      await key(tester, down); // No chapters: nothing below.
      expect(focus(), 'KTvOsd.quick0');
      await key(tester, up);
      expect(focus(), 'KTvOsd.forward');
    });

    testWidgets('OK applies both tracks, only the check moves and focus stays', (tester) async {
      final player = _film();
      final audio = <String>[];
      final subs = <String>[];
      await pumpOsd(
        tester,
        player,
        state: () => TrackControlsState(
          onAudioTrackChanged: (t) => audio.add(t.id),
          onSubtitleTrackChanged: (t) => subs.add(t.id),
        ),
      );
      await key(tester, down);
      await key(tester, right);
      await key(tester, ok);
      expect(player.picked, ['audio:2', 'sub:1']);
      expect(audio, ['2']);
      expect(subs, ['1']);
      expect(pills(tester), esEn);
      expect(checked(tester), 'Inglés con subtítulos en español');
      expect(focus(), 'KTvOsd.quick1');

      player.picked.clear();
      await key(tester, right);
      await key(tester, ok);
      expect(player.picked, ['sub:no']);
      expect(checked(tester), 'Inglés');
      expect(pills(tester), esEn);
    });

    testWidgets('a forced subtitle is left alone when choosing no subtitles', (tester) async {
      const forced = SubtitleTrack(id: '3', language: 'spa', isForced: true);
      final player = _film(subtitle: const [_subEs, forced], subtitleSelected: forced);
      await pumpOsd(tester, player);
      expect(checked(tester), 'Español');
      await key(tester, down);
      await key(tester, right);
      await key(tester, right);
      await key(tester, ok);
      expect(player.picked, ['audio:2']);
    });

    testWidgets('the order survives the OSD being unmounted', (tester) async {
      final player = _film();
      await pumpOsd(tester, player);
      // Something outside the three, then the file opens the OSD again.
      await player.selectSubtitleTrack(_subEn);
      await tester.pumpWidget(const SizedBox());
      await pumpOsd(tester, player);
      expect(pills(tester), esEn);
      expect(checked(tester), isNull);
    });

    testWidgets('a new track list recomputes; a pill that goes away gives focus back', (tester) async {
      final player = _film();
      await pumpOsd(tester, player);
      await key(tester, down);
      player.setTracks(const Tracks(audio: [_es]));
      await tester.pump();
      await tester.pump();
      expect(find.byType(KTvQuickRow), findsNothing);
      expect(focus(), 'KTvOsd.playPause');
    });

    testWidgets('an untagged track keeps its own name after switching away, or with nothing selected', (tester) async {
      const plain = AudioTrack(id: '9', codec: 'aac', channels: 2);
      final player = _film(audio: const [plain, _es, _en], subtitle: const [], selected: plain);
      await pumpOsd(tester, player);
      final names = pills(tester);
      expect(names.toSet(), hasLength(names.length));
      expect(checked(tester), names.first);

      await key(tester, down);
      await key(tester, right);
      await key(tester, ok);
      expect(player.picked, hasLength(1));
      expect(pills(tester), names);
      expect(checked(tester), names[1]);

      // A reopen can leave no audio track marked for a moment.
      player.setSelection(const TrackSelection());
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(pills(tester), names);
      expect(checked(tester), isNull);
    });

    testWidgets('hidden with one combination and on live TV; the buttons keep their place', (tester) async {
      await pumpOsd(tester, _film(audio: const [_es], subtitle: const []));
      expect(find.byType(KTvQuickRow), findsNothing);
      final without = tester.getRect(find.bySemanticsLabel(t.videoControls.audioLabel).first);
      expect(without.bottom, lessThanOrEqualTo((1080 - 68) / 2));
      await tester.pumpWidget(const SizedBox());
      await pumpOsd(tester, _film(), state: () => const TrackControlsState(isLive: true));
      expect(find.byType(KTvQuickRow), findsNothing);
    });

    testWidgets('a lone audio is listed, by the name the server gives it while it converts', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      const lone = AudioTrack(id: '1', codec: 'aac');
      final player = _Player(
        const Tracks(audio: [lone], subtitle: [_subEs]),
        const TrackSelection(audio: lone, subtitle: SubtitleTrack.off),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: KTvTrackPanel(
                player: player,
                state: TrackControlsState(
                  isTranscoding: true,
                  sourceAudioTracks: [MediaAudioTrack(id: 9, displayTitle: 'English (DTS-HD MA 3.0)', selected: true)],
                ),
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(t.videoControls.audioLabel), findsOneWidget);
      expect(find.textContaining('DTS-HD MA 3.0'), findsOneWidget);
      expect(find.text(t.videoControls.subtitlesLabel), findsOneWidget);
    });

    testWidgets('Más… opens the panel and closing it comes back', (tester) async {
      await pumpOsd(tester, _film());
      await key(tester, down);
      for (var i = 0; i < 3; i++) {
        await key(tester, right);
      }
      await key(tester, ok);
      expect(find.byType(KTvTrackPanel), findsOneWidget);
      await key(tester, left);
      await tester.pump();
      expect(focus(), 'KTvOsd.quick3');
    });

    testWidgets('opened again while it is still leaving, the panel has the focus', (tester) async {
      await pumpOsd(tester, _film());
      for (var i = 0; i < 3; i++) {
        await key(tester, right);
      }
      expect(focus(), 'KTvOsd.audio');
      await key(tester, ok);
      await tester.pump(const Duration(milliseconds: 400));
      expect(row(), 'ktv-track-0');

      // Left closes it; before it is gone, the other icon.
      await tester.sendKeyEvent(left);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(focus(), 'KTvOsd.audio');
      expect(find.byType(KTvTrackPanel), findsOneWidget);
      await tester.sendKeyEvent(left);
      await tester.pump();
      await tester.sendKeyEvent(ok);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(row(), 'ktv-track-2', reason: 'on the subtitles, which are off');

      await key(tester, left);
      await tester.pump(const Duration(milliseconds: 400));
      expect(focus(), 'KTvOsd.subtitles');
      expect(find.byType(KTvTrackPanel), findsNothing);
    });

    testWidgets('the audio icon lands on an audio even when none is marked', (tester) async {
      await pumpOsd(tester, _film(selected: null));
      for (var i = 0; i < 3; i++) {
        await key(tester, right);
      }
      expect(focus(), 'KTvOsd.audio');
      await key(tester, ok);
      expect(row(), 'ktv-track-0');
    });

    testWidgets('with chapters: Down opens the strip and Up comes back to the row', (tester) async {
      await pumpOsd(
        tester,
        _film(),
        chapters: [MediaChapter(id: 1, index: 0, startTimeOffset: 0, endTimeOffset: 60000, title: 'Uno')],
      );
      await key(tester, down);
      expect(focus(), 'KTvOsd.quick0');
      await key(tester, down);
      expect(find.byType(KTvPlayerStrip), findsOneWidget);
      await tester.pump();
      await key(tester, up);
      await tester.pump();
      expect(find.byType(KTvPlayerStrip), findsNothing);
      expect(focus(), 'KTvOsd.quick0');
    });

    testWidgets('server switches: audio is awaited before the subtitle, then the pill has focus again', (tester) async {
      final log = <String>[];
      final audioDone = Completer<void>();
      final hasFrame = ValueNotifier<bool>(true);
      addTearDown(hasFrame.dispose);
      var audioId = 1;
      var choice = const PlaybackSourceSubtitleChoice.off();
      StateSetter? rebuild;
      await pumpOsd(
        tester,
        _film(audio: const [_es], subtitle: const []),
        hasFirstFrame: hasFrame,
        onSetter: (s) => rebuild = s,
        state: () => TrackControlsState(
          isTranscoding: true,
          sourceAudioTracks: [
            MediaAudioTrack(id: 1, languageCode: 'spa', selected: true, isDefault: true),
            MediaAudioTrack(id: 2, languageCode: 'eng', selected: false),
          ],
          selectedAudioStreamId: audioId,
          sourceSubtitleTracks: [MediaSubtitleTrack(id: 7, languageCode: 'spa', selected: false, forced: false)],
          selectedSubtitleChoice: choice,
          onSwitchAudioStreamId: (id) async {
            log.add('audio:$id');
            hasFrame.value = false;
            await audioDone.future;
            rebuild!(() => audioId = id);
            log.add('audio done');
          },
          onSwitchSubtitle: (next) async {
            log.add('sub:${next.sourceStreamId}');
            rebuild!(() => choice = next);
          },
        ),
      );
      await key(tester, down);
      await key(tester, right);
      await key(tester, ok);
      expect(log, ['audio:2']);
      audioDone.complete();
      await tester.pump();
      expect(log, ['audio:2', 'audio done', 'sub:7']);
      hasFrame.value = true;
      await tester.pump();
      await tester.pump();
      expect(focus(), 'KTvOsd.quick1');
      expect(checked(tester), 'Inglés con subtítulos en español');
    });

    testWidgets('a local subtitle goes in before the server reopens the file for the audio', (tester) async {
      final player = _film(audio: const [_es], subtitle: const [_subEs]);
      await pumpOsd(
        tester,
        player,
        state: () => TrackControlsState(
          isTranscoding: true,
          sourceAudioTracks: [
            MediaAudioTrack(id: 1, languageCode: 'spa', selected: true, isDefault: true),
            MediaAudioTrack(id: 2, languageCode: 'eng', selected: false),
          ],
          selectedAudioStreamId: 1,
          onSwitchAudioStreamId: (id) async => player.picked.add('server audio:$id'),
        ),
      );
      await key(tester, down);
      await key(tester, right);
      await key(tester, ok);
      expect(player.picked, ['sub:1', 'server audio:2']);
    });

    testWidgets('long labels never leave the safe width', (tester) async {
      await pumpOsd(tester, _film());
      final context = tester.element(find.byType(KTvQuickRow));
      final long = [
        for (var i = 0; i < 3; i++)
          KTvQuickChoice('Inglés con subtítulos en noruego bokmål $i ' * 2, selected: i == 0, apply: () async {}),
      ];
      final fitted = KTvQuickRow.fit(context, long);
      expect(fitted.length, lessThan(3));
      expect(fitted.first.selected, isTrue);
    });
  });
}
