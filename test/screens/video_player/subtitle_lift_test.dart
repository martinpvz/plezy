import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/screens/video_player/subtitle_lift.dart';

import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';

/// The controls cover the bottom of the picture, where the subtitles are:
/// while they are up the subtitles ride above them, and the viewer's own
/// position comes back when they hide. One widget test per file (see
/// [installHdrStartupHarness]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('liftedSubtitlePosition', () {
    test('raises the default bottom position clear of the controls', () {
      expect(liftedSubtitlePosition(userPosition: 100, coverPercent: 13), 87);
    });

    test('keeps a position the viewer already placed higher', () {
      expect(liftedSubtitlePosition(userPosition: 70, coverPercent: 13), 70);
      expect(liftedSubtitlePosition(userPosition: 87, coverPercent: 13), 87);
    });

    test('a position below the bottom (up to 150) is lifted too', () {
      expect(liftedSubtitlePosition(userPosition: 140, coverPercent: 20), 80);
    });

    test('the cover scales with the surface on touch and desktop, and is fixed on TV', () {
      expect(controlsCoverPercent(family: ControlsFamily.touch, surfaceHeight: 400), 26);
      expect(controlsCoverPercent(family: ControlsFamily.touch, surfaceHeight: 800), 13);
      expect(controlsCoverPercent(family: ControlsFamily.desktop, surfaceHeight: 1000), 12.4);
      expect(controlsCoverPercent(family: ControlsFamily.tv, surfaceHeight: 540), 20);
      expect(controlsCoverPercent(family: ControlsFamily.tv, surfaceHeight: 1080), 20);
      expect(controlsCoverPercent(family: ControlsFamily.touch, surfaceHeight: 0), 0);
    });
  });

  group('SubtitleLift', () {
    test('writes once per change and puts the viewer\'s position back on hide', () {
      final writes = <int>[];
      final lift = SubtitleLift(apply: (p) async => writes.add(p));
      lift.sync(active: false, userPosition: 100, coverPercent: 13);
      expect(writes, isEmpty, reason: 'the open already wrote the viewer\'s own position');
      lift.sync(active: true, userPosition: 100, coverPercent: 13);
      lift.sync(active: true, userPosition: 100, coverPercent: 13);
      expect(writes, [87]);
      lift.sync(active: false, userPosition: 100, coverPercent: 13);
      lift.sync(active: false, userPosition: 100, coverPercent: 13);
      expect(writes, [87, 100]);
    });

    test('no write at all while the viewer placed them higher than the controls reach', () {
      final writes = <int>[];
      final lift = SubtitleLift(apply: (p) async => writes.add(p));
      lift.sync(active: true, userPosition: 70, coverPercent: 13);
      expect(writes, isEmpty, reason: 'no jump');
      lift.sync(active: false, userPosition: 70, coverPercent: 13);
      expect(writes, isEmpty);
    });

    test('reset forgets what was written, so an open that rewrote the style lifts again', () {
      final writes = <int>[];
      final lift = SubtitleLift(apply: (p) async => writes.add(p));
      lift.sync(active: true, userPosition: 100, coverPercent: 13);
      lift.reset();
      lift.sync(active: true, userPosition: 100, coverPercent: 13);
      expect(writes, [87, 87]);
    });
  });

  final harness = ServerLimitHarness();
  setUp(harness.setUp);
  tearDown(harness.tearDown);

  testWidgets('showing the controls lifts sub-pos and hiding them puts the viewer\'s position back', (tester) async {
    await runServerLimitPlayer(
      tester,
      harness: harness,
      preset: TranscodeQualityPreset.p1080_10mbps,
      refuses: (_, _) => false,
      body: (run) async {
        await pumpUntil(
          tester,
          () => run.key.currentState?.debugMediaControlsActiveForTesting ?? false,
          describe: () => 'never playing',
        );
        final chrome = run.key.currentState!.chromeController;
        chrome.hide(ignoreHolds: true);
        await tester.pump(const Duration(milliseconds: 100));
        run.propertyWrites.clear();

        chrome.show(restartAutoHide: false);
        await tester.pump(const Duration(milliseconds: 100));
        final lifted = run.propertyWrites.where((w) => w.$1 == 'sub-pos').map((w) => int.parse(w.$2)).toList();
        expect(lifted, hasLength(1));
        expect(lifted.single, lessThan(100));
        expect(lifted.single, greaterThan(60));

        chrome.hide(ignoreHolds: true);
        await tester.pump(const Duration(milliseconds: 100));
        final writes = run.propertyWrites.where((w) => w.$1 == 'sub-pos').map((w) => w.$2).toList();
        expect(writes.last, '100', reason: 'the viewer\'s own position is back');
      },
    );
  });
}
