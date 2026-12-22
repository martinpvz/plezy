import '../../media/live_tv_support.dart';
import 'tv_background_suspend_state.dart';

/// Whether backgrounding may release the native video pipeline after its
/// grace period.
///
/// Retained live sessions stay paused with their player open because stopping
/// one would discard its capture buffer and time-shift position.
bool shouldSuspendPlayerForTvBackground({
  required bool isAndroid,
  required bool isTv,
  required bool isLive,
  required bool alreadySuspended,
}) {
  return isAndroid && isTv && !isLive && !alreadySuspended;
}

/// Whether the current TV live session must be closed before suspension.
bool shouldStopLiveSessionForTvBackground({required bool isTv, required LiveTvBackgroundPolicy? policy}) {
  return isTv && policy == LiveTvBackgroundPolicy.stopAndExit;
}

/// Whether a TV that was away longer than the suspend grace must come back paused.
///
/// A TV in standby can stay asleep for hours; a video that played when it went
/// to sleep must not start by itself on wake. [hiddenAt] and [now] are wall
/// clock because timers may not run while the device sleeps. Phones, tablets,
/// desktop, cars and Watch Together rooms keep resuming whatever the absence.
bool shouldStayPausedAfterTvAbsence({
  required bool isTv,
  required bool isAutomotive,
  required bool inWatchTogetherRoom,
  required DateTime? hiddenAt,
  required DateTime now,
  Duration grace = TvBackgroundSuspendState.playerSuspendGrace,
}) {
  if (!isTv || isAutomotive || inWatchTogetherRoom || hiddenAt == null) return false;
  return now.difference(hiddenAt) > grace;
}
