import 'dart:math' as math;

/// Which chrome sits over the picture, for how much of it the controls cover.
enum ControlsFamily { touch, desktop, tv }

/// How far up the bottom of the controls reaches, as a percentage of the
/// subtitle frame's height (`sub-pos` counts 1 % of it per point).
///
/// Touch (phone and tablet) and desktop chrome are a fixed number of logical
/// pixels at the bottom (scrubber, time labels and the pill row: see
/// `KPlayerMetrics`), so their share depends on the surface's [surfaceHeight];
/// the TV chrome lives in a fixed canvas, so its share is constant. These are
/// measured from the layouts, not reported by them: a layout change there
/// needs a change here.
double controlsCoverPercent({required ControlsFamily family, required double surfaceHeight}) {
  // Up to the title over the bar, with the quick audio row under the buttons.
  if (family == ControlsFamily.tv) return 46;
  if (surfaceHeight <= 0) return 0;
  final coverPx = family == ControlsFamily.desktop ? 124.0 : 104.0;
  return (coverPx / surfaceHeight * 100).clamp(0.0, 60.0);
}

/// The `sub-pos` for subtitles while the controls cover [coverPercent] of the
/// frame: the viewer's own [userPosition] or, when that would sit under the
/// controls, just above them. Never lower than the viewer's own choice, so a
/// position they already put higher does not move.
int liftedSubtitlePosition({required int userPosition, required double coverPercent}) {
  final clear = (100 - coverPercent).floor();
  return math.min(userPosition, clear).clamp(0, 150);
}

/// Writes the subtitle position that goes with the controls' state, once per
/// change: lifted while they are up, the viewer's own again when they hide.
///
/// The first inactive sync writes nothing: the open already put the viewer's
/// position there. [reset] forgets what was written, for an open that wrote
/// the viewer's position over it.
class SubtitleLift {
  SubtitleLift({required this.apply});

  final Future<void> Function(int position) apply;
  int? _written;

  void sync({required bool active, required int userPosition, required double coverPercent}) {
    if (!active && _written == null) return;
    final target = active
        ? liftedSubtitlePosition(userPosition: userPosition, coverPercent: coverPercent)
        : userPosition;
    if (target == _written || (_written == null && target == userPosition)) return;
    _written = active ? target : null;
    apply(target);
  }

  void reset() => _written = null;
}
