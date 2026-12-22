import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';
import 'package:plezy/screens/video_player/lost_transcode_evidence.dart';
import 'package:plezy/screens/video_player/media_reload_outcome.dart';
import 'package:plezy/screens/video_player/playback_transition_gate.dart';
import 'package:plezy/screens/video_player/spurious_eof_recovery.dart';
import 'package:plezy/screens/video_player/wakelock_controller.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';
import '../../test_helpers/watch_together_fakes.dart';

/// A transcode that played and then answers 404 lost its server session (Plex
/// ends one nobody asked about for three minutes): the video reopens at the
/// position instead of showing "file unreadable" or ending. One widget test
/// per file (see [installHdrStartupHarness]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SpuriousEofRecovery.recoverLostTranscode', () {
    ({SpuriousEofRecovery recovery, List<Duration> reloads}) build({
      bool transcoding = true,
      bool serverStopped = false,
      bool live = false,
    }) {
      final reloads = <Duration>[];
      final recovery = SpuriousEofRecovery(
        isLive: live,
        isOffline: () => false,
        isTranscoding: () => transcoding,
        transitionGate: PlaybackTransitionGate(),
        player: () => FakeSyncPlayer(position: const Duration(minutes: 12), duration: const Duration(hours: 1)),
        metadata: () => testMediaItem(durationMs: 3600000),
        transportFaultSeen: () => false,
        serverStoppedSession: () => serverStopped,
        reload: ({required Duration resumePosition, required String reason}) async {
          reloads.add(resumePosition);
          return MediaReloadOutcome.opened;
        },
        wakelock: WakelockController(platformToggle: (_) async {}),
      );
      return (recovery: recovery, reloads: reloads);
    }

    test('reloads once at the position and spends the shared budget', () async {
      final r = build();
      expect(await r.recovery.recoverLostTranscode(), isTrue);
      expect(r.reloads, [const Duration(minutes: 12)]);
      expect(await r.recovery.recoverLostTranscode(), isTrue);
      expect(r.reloads, hasLength(2));
      // Budget spent: park instead of reload-looping.
      expect(await r.recovery.recoverLostTranscode(), isTrue);
      expect(r.reloads, hasLength(2));
      expect(r.recovery.parked, isTrue);
    });

    test('a direct play, live TV, or a session the server stopped is not reloaded', () async {
      final direct = build(transcoding: false);
      expect(await direct.recovery.recoverLostTranscode(), isFalse);
      expect(direct.reloads, isEmpty);
      final live = build(live: true);
      expect(await live.recovery.recoverLostTranscode(), isFalse);
      final stopped = build(serverStopped: true);
      expect(await stopped.recovery.recoverLostTranscode(), isTrue);
      expect(stopped.reloads, isEmpty, reason: 'no new session behind an admin stop');
      expect(stopped.recovery.parked, isTrue);
    });
  });

  final harness = ServerLimitHarness();
  setUp(harness.setUp);
  tearDown(harness.tearDown);

  group('LostTranscodeEvidence', () {
    const plex = 'https://plex.example:32400/video/:/transcode/universal/session/abc/base/index.m3u8';
    const jellyfin = 'https://jf.example/videos/42/master.m3u8?PlaySessionId=abc';

    test('a lone 404, such as a subtitle fetch, is not a lost session', () {
      final e = LostTranscodeEvidence();
      expect(e.add('https: HTTP error 404 Not Found'), isFalse);
      expect(e.add('https: HTTP error 404 Not Found'), isFalse);
    });

    test('a 404 with the hls failure, in either order and for both backends, recovers once', () {
      for (final url in [plex, jellyfin]) {
        final e = LostTranscodeEvidence();
        expect(e.add('hls: Failed to open segment 7 of playlist 0'), isFalse);
        expect(e.add('https: HTTP error 404 Not Found ($url)'), isTrue);
        // Spent: the trailing lines of the same loss start nothing new.
        expect(e.add('hls: Failed to open segment 8 of playlist 0'), isFalse);

        expect(e.add('https: HTTP error 404 Not Found ($url)'), isTrue);
        expect(e.add('hls: Failed to reload playlist 0'), isFalse);
      }
    });

    test('a keepalive 404 is both halves', () {
      final e = LostTranscodeEvidence();
      expect(e.add("http: keepalive request failed for '$plex' with error: -875574520 (404) when opening url"), isTrue);
    });

    test('evidence expires and resets with the open', () {
      var now = DateTime(2026);
      final e = LostTranscodeEvidence(now: () => now);
      e.add('hls: Failed to open segment 7 of playlist 0');
      now = now.add(const Duration(minutes: 1));
      expect(e.add('https: HTTP error 404 Not Found'), isFalse);
      e.reset();
      expect(e.add('hls: Failed to reload playlist 0'), isFalse);
    });
  });

  testWidgets('a 404 after the first frame of a transcode reopens it instead of the unreadable dialog', (tester) async {
    await runServerLimitPlayer(
      tester,
      harness: harness,
      preset: TranscodeQualityPreset.p1080_10mbps,
      refuses: (_, _) => false,
      body: (run) async {
        await pumpUntil(
          tester,
          () => run.key.currentState?.debugMediaControlsActiveForTesting ?? false,
          describe: () => 'loadfiles=${run.loadfileUrls}, never playing',
        );
        expect(run.loadfileUrls, hasLength(1));

        void log(String text, {String level = 'warn'}) => (run.key.currentState!.player! as PlayerBase)
            .handlePlayerEvent('log-message', {'prefix': 'ffmpeg', 'level': level, 'text': text});

        // A sidecar subtitle the server no longer has: not the video's business.
        log('https: HTTP error 404 Not Found');
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(run.loadfileUrls, hasLength(1), reason: 'a subtitle 404 must not reload the video');
        expect(find.text(t.messages.mediaUnreadableTitle), findsNothing);

        // The stream's own failure completes the pair: one reload.
        log('hls: Failed to open segment 7 of playlist 0');
        await pumpUntil(
          tester,
          () => run.loadfileUrls.length == 2,
          describe: () => 'loadfiles=${run.loadfileUrls}, no reopen after the 404',
        );
        expect(run.loadfileUrls[1], run.loadfileUrls[0]);
        expect(find.text(t.messages.mediaUnreadableTitle), findsNothing);
      },
    );
  });
}
