import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/utils/download_eta.dart';

void main() {
  final t0 = DateTime(2026, 1, 1, 12);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  group('DownloadSpeedTracker', () {
    test('has no speed until it has enough samples over enough time', () {
      final tracker = DownloadSpeedTracker();
      for (var s = 0; s <= 3; s++) {
        tracker.record('k', status: DownloadStatus.downloading, downloadedBytes: s * 1000000, now: at(s));
      }
      expect(tracker.speed('k'), isNull, reason: '4 events in 3 s is not steady yet');
      for (var s = 4; s <= 6; s++) {
        tracker.record('k', status: DownloadStatus.downloading, downloadedBytes: s * 1000000, now: at(s));
      }
      expect(tracker.speed('k'), closeTo(1000000, 1));
    });

    test('smooths a noisy reported speed instead of following the last sample', () {
      final tracker = DownloadSpeedTracker();
      var bytes = 0;
      final speeds = [2e6, 2e6, 2e6, 2e6, 2e6, 2e6, 2e6, 2e6, 2e6, 2e6];
      for (var s = 0; s < speeds.length; s++) {
        bytes += speeds[s].round();
        tracker.record(
          'k',
          status: DownloadStatus.downloading,
          downloadedBytes: bytes,
          reportedSpeed: speeds[s],
          now: at(s),
        );
      }
      final steady = tracker.speed('k')!;
      // One bad second (a stall) moves the average only a little.
      bytes += 100000;
      tracker.record('k', status: DownloadStatus.downloading, downloadedBytes: bytes, reportedSpeed: 1e5, now: at(10));
      final after = tracker.speed('k')!;
      expect(after, lessThan(steady));
      expect(after, greaterThan(steady * 0.85));
    });

    test('falls back to the byte delta when the speed is not reported', () {
      final tracker = DownloadSpeedTracker();
      for (var s = 0; s <= 8; s++) {
        tracker.record('k', status: DownloadStatus.downloading, downloadedBytes: s * 500000, now: at(s));
      }
      expect(tracker.speed('k'), closeTo(500000, 1));
    });

    test('ignores events that arrive in a burst', () {
      final tracker = DownloadSpeedTracker();
      for (var i = 0; i < 40; i++) {
        tracker.record(
          'k',
          status: DownloadStatus.downloading,
          downloadedBytes: i * 1000,
          now: t0.add(Duration(milliseconds: i * 10)),
        );
      }
      expect(tracker.speed('k'), isNull);
    });

    test('pausing or failing forgets the history, and a counter that goes back restarts it', () {
      final tracker = DownloadSpeedTracker();
      for (var s = 0; s <= 8; s++) {
        tracker.record('k', status: DownloadStatus.downloading, downloadedBytes: s * 1000000, now: at(s));
      }
      expect(tracker.speed('k'), isNotNull);
      tracker.record('k', status: DownloadStatus.paused, downloadedBytes: 8000000, now: at(9));
      expect(tracker.speed('k'), isNull);

      for (var s = 10; s <= 20; s++) {
        tracker.record('k', status: DownloadStatus.downloading, downloadedBytes: s * 1000000, now: at(s));
      }
      expect(tracker.speed('k'), isNotNull);
      tracker.record('k', status: DownloadStatus.downloading, downloadedBytes: 0, now: at(21));
      expect(tracker.speed('k'), isNull);
    });
  });

  group('TimeLeftStabilizer', () {
    test('quantizes: whole minutes, never zero, five minute steps from an hour', () {
      expect(TimeLeftStabilizer.quantize(const Duration(seconds: 5)), const Duration(minutes: 1));
      expect(TimeLeftStabilizer.quantize(const Duration(seconds: 61)), const Duration(minutes: 2));
      expect(TimeLeftStabilizer.quantize(const Duration(minutes: 61)), const Duration(minutes: 65));
      expect(TimeLeftStabilizer.quantize(const Duration(minutes: 100)), const Duration(minutes: 100));
    });

    test('does not flicker on a one-minute wobble and counts down on its own', () {
      final s = TimeLeftStabilizer();
      expect(s.update(const Duration(minutes: 8)), const Duration(minutes: 8));
      // 8 -> 9 -> 8 -> 9 is noise: the text stays.
      expect(s.update(const Duration(minutes: 9)), const Duration(minutes: 8));
      expect(s.update(const Duration(minutes: 8)), const Duration(minutes: 8));
      expect(s.update(const Duration(minutes: 9)), const Duration(minutes: 8));
      // It counts down as the real value does.
      expect(s.update(const Duration(minutes: 7)), const Duration(minutes: 7));
      expect(s.update(const Duration(minutes: 6)), const Duration(minutes: 6));
    });

    test('rises when the estimate is clearly worse', () {
      final s = TimeLeftStabilizer()..update(const Duration(minutes: 4));
      expect(s.update(const Duration(minutes: 12)), const Duration(minutes: 12));
    });

    test('null clears it, and it starts again from the next estimate', () {
      final s = TimeLeftStabilizer()..update(const Duration(minutes: 4));
      expect(s.update(null), isNull);
      expect(s.update(const Duration(minutes: 30)), const Duration(minutes: 30));
    });
  });
}
