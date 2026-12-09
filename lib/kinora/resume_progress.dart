import '../media/media_item.dart';

/// When Kinora treats an item as "started" (progress bar, "Reanudar",
/// "quedan N min") instead of unplayed ("Reproducir", no bar).
///
/// The classic Plezy widgets compared `viewOffset > 0` but drew a proportional
/// [LinearProgressIndicator], so a few seconds in were an invisible sliver.
/// Kinora's capsule bars never go thinner than a dot, which made a movie that
/// had just begun look resumed. Playback reporting is unchanged; this only
/// gates what the UI shows.
const int kMinResumeOffsetMs = 60 * 1000;

/// Minimum fraction of the runtime that also counts as started (short items).
const double kMinResumeFraction = 0.01;

/// Whether [offsetMs] of [durationMs] is meaningful progress: at least 60 s or
/// 1 % of the runtime, and not finished.
bool hasMeaningfulProgress(int? offsetMs, int? durationMs) {
  if (offsetMs == null || durationMs == null || durationMs <= 0) return false;
  if (offsetMs <= 0 || offsetMs >= durationMs) return false;
  return offsetMs >= kMinResumeOffsetMs || offsetMs / durationMs >= kMinResumeFraction;
}

extension KinoraResumeProgress on MediaItem {
  /// Started but not finished, past the Kinora threshold.
  bool get hasResumeProgress => hasMeaningfulProgress(viewOffsetMs, durationMs);
}
