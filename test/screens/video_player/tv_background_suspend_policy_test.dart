import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/live_tv_support.dart';
import 'package:plezy/screens/video_player/tv_background_suspend_policy.dart';
import 'package:plezy/screens/video_player/tv_background_suspend_state.dart';

void main() {
  test('Android TV VOD releases the player after the background grace period', () {
    expect(
      shouldSuspendPlayerForTvBackground(isAndroid: true, isTv: true, isLive: false, alreadySuspended: false),
      isTrue,
    );
  });

  test('live TV retains its tuned session and time-shift state', () {
    expect(
      shouldSuspendPlayerForTvBackground(isAndroid: true, isTv: true, isLive: true, alreadySuspended: false),
      isFalse,
    );
  });

  test('non-Android and non-TV players do not use the TV suspend flow', () {
    expect(
      shouldSuspendPlayerForTvBackground(isAndroid: false, isTv: true, isLive: false, alreadySuspended: false),
      isFalse,
    );
    expect(
      shouldSuspendPlayerForTvBackground(isAndroid: true, isTv: false, isLive: false, alreadySuspended: false),
      isFalse,
    );
  });

  test('an already suspended player is not scheduled again', () {
    expect(
      shouldSuspendPlayerForTvBackground(isAndroid: true, isTv: true, isLive: false, alreadySuspended: true),
      isFalse,
    );
  });

  test('TV backgrounding stops non-resumable live sessions', () {
    expect(shouldStopLiveSessionForTvBackground(isTv: true, policy: LiveTvBackgroundPolicy.stopAndExit), isTrue);
  });

  test('TV backgrounding retains capture-buffer sessions', () {
    expect(shouldStopLiveSessionForTvBackground(isTv: true, policy: LiveTvBackgroundPolicy.retainSession), isFalse);
  });

  test('non-TV backgrounding does not use the TV live-session policy', () {
    expect(shouldStopLiveSessionForTvBackground(isTv: false, policy: LiveTvBackgroundPolicy.stopAndExit), isFalse);
  });

  group('shouldStayPausedAfterTvAbsence', () {
    final hiddenAt = DateTime(2026, 1, 1, 20);
    bool stay({bool tv = true, bool car = false, bool room = false, required Duration away}) =>
        shouldStayPausedAfterTvAbsence(
          isTv: tv,
          isAutomotive: car,
          inWatchTogetherRoom: room,
          hiddenAt: hiddenAt,
          now: hiddenAt.add(away),
        );

    test('a TV away longer than the grace stays paused', () {
      expect(stay(away: TvBackgroundSuspendState.playerSuspendGrace + const Duration(seconds: 1)), isTrue);
      expect(stay(away: const Duration(hours: 10)), isTrue);
    });

    test('a short absence keeps resuming', () {
      expect(stay(away: const Duration(seconds: 5)), isFalse);
      expect(stay(away: TvBackgroundSuspendState.playerSuspendGrace), isFalse);
    });

    test('phones, cars and rooms keep resuming after any absence', () {
      expect(stay(tv: false, away: const Duration(hours: 10)), isFalse);
      expect(stay(car: true, away: const Duration(hours: 10)), isFalse);
      expect(stay(room: true, away: const Duration(hours: 10)), isFalse);
    });

    test('an unknown hide time keeps resuming', () {
      expect(
        shouldStayPausedAfterTvAbsence(
          isTv: true,
          isAutomotive: false,
          inWatchTogetherRoom: false,
          hiddenAt: null,
          now: hiddenAt,
        ),
        isFalse,
      );
    });
  });
}
