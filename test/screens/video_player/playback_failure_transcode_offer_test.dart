import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/models.dart';
import 'package:plezy/screens/video_player/playback_failure_action.dart';

import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';

bool offers({
  bool isLive = false,
  bool isOffline = false,
  bool hasOpenRequest = true,
  bool serverSupportsTranscoding = true,
  bool wasTranscoding = false,
  bool firstFrameRendered = false,
  bool fallbackAlreadyUsed = false,
  String? cause,
}) => offersFailureTranscode(
  isLive: isLive,
  isOffline: isOffline,
  hasOpenRequest: hasOpenRequest,
  serverSupportsTranscoding: serverSupportsTranscoding,
  wasTranscoding: wasTranscoding,
  firstFrameRendered: firstFrameRendered,
  fallbackAlreadyUsed: fallbackAlreadyUsed,
  cause: cause,
);

/// A direct play that failed before its first frame offers the server
/// transcode, through the same forced reload as the HTTP 500 dialog. One
/// widget test per file (see [installHdrStartupHarness]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('offersFailureTranscode', () {
    test('a direct play that never drew a frame, on a server that can transcode, offers it', () {
      expect(offers(), isTrue);
    });

    test('nothing to offer for live, downloads, transcodes, rendered frames or a used fallback', () {
      expect(offers(isLive: true), isFalse);
      expect(offers(isOffline: true), isFalse);
      expect(offers(hasOpenRequest: false), isFalse);
      expect(offers(serverSupportsTranscoding: false), isFalse);
      expect(offers(wasTranscoding: true), isFalse);
      expect(offers(firstFrameRendered: true), isFalse);
      expect(offers(fallbackAlreadyUsed: true), isFalse);
    });

    test('an audio-output or core failure is not a file the server can convert', () {
      expect(offers(cause: PlayerError.audioOutputFailed), isFalse);
      expect(offers(cause: PlayerError.playerInitFailed), isFalse);
    });
  });

  final harness = ServerLimitHarness();
  setUp(harness.setUp);
  tearDown(harness.tearDown);

  testWidgets('a failed direct play shows the offer once and picking it opens a forced transcode', (tester) async {
    await runServerLimitPlayer(
      tester,
      harness: harness,
      preset: TranscodeQualityPreset.original,
      refusalLog: null,
      refuses: (_, url) => url == serverLimitRawUrl,
      body: (run) async {
        final offer = find.text(t.messages.playbackFailedTranscode);
        await pumpUntil(
          tester,
          () => offer.evaluate().isNotEmpty,
          describe: () => 'loadfiles=${run.loadfileUrls}, no offer on the failure view',
        );
        expect(find.text(t.common.retry), findsOneWidget);
        expect(find.text(t.common.back), findsOneWidget);
        expect(run.dialogTitle, findsNothing, reason: 'not the HTTP 500 dialog');
        expect(run.loadfileUrls, [serverLimitRawUrl]);

        await tester.tap(offer);
        await pumpUntil(
          tester,
          () => run.loadfileUrls.length == 2,
          describe: () => 'loadfiles=${run.loadfileUrls}, no second open',
        );
        expect(run.loadfileUrls[1], serverLimitTranscodeUrl(TranscodeQualityPreset.original));
        expect(run.client.requests.last.forceTranscode, isTrue);
        await pumpUntil(
          tester,
          () => run.key.currentState!.debugMediaControlsActiveForTesting,
          describe: () => 'the transcode never came up as playback',
        );
        expect(offer, findsNothing);
      },
    );
  });
}
