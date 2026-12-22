import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../widgets/app_icon.dart';

/// How much of a season has been watched: what the season selectors mark.
///
/// Only a season with a known leaf total and at least one watched leaf has
/// one: not started, or counts the server did not send, show nothing.
@immutable
class KSeasonProgress {
  const KSeasonProgress._(this.viewed, this.total);

  /// Watched episodes, 1 up to [total].
  final int viewed;

  /// Episodes in the season, positive.
  final int total;

  /// Every episode watched: the app's white check.
  bool get isDone => viewed >= total;

  /// Part of the season watched: the ring, filled to [fraction].
  bool get isPartial => !isDone;

  double get fraction => viewed / total;

  /// The progress of [viewed] of [total] episodes; null when either is
  /// unknown or nothing was watched.
  static KSeasonProgress? from({required int? total, required int? viewed}) {
    if (total == null || viewed == null || total <= 0 || viewed <= 0) return null;
    return KSeasonProgress._(math.min(viewed, total), total);
  }

  /// The progress of [season] (a Plex, Jellyfin or Emby season row).
  static KSeasonProgress? of(MediaItem season) => from(total: season.leafWatchTotal, viewed: season.viewedLeafCount);

  /// What a screen reader says for the mark.
  String get semanticLabel => isDone
      ? t.kinoraDetail.seasonWatched
      : t.kinoraDetail.seasonProgress(viewed: viewed.toString(), total: total.toString());

  @override
  bool operator ==(Object other) => other is KSeasonProgress && other.viewed == viewed && other.total == total;

  @override
  int get hashCode => Object.hash(viewed, total);
}

/// The mark beside a season's name: the white check circle the episode cards
/// use when [progress] is complete, a small ring filled to the watched share
/// otherwise. White; [onLight] swaps to black for a white (focused) surface.
///
/// A plain [CustomPaint] (no animation, no layer): it repaints only when its
/// progress changes.
class KSeasonProgressMark extends StatelessWidget {
  const KSeasonProgressMark({super.key, required this.progress, this.size = 18, this.onLight = false});

  final KSeasonProgress progress;

  /// Diameter.
  final double size;
  final bool onLight;

  @override
  Widget build(BuildContext context) {
    final ink = onLight ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    final Widget mark;
    if (progress.isDone) {
      mark = DecoratedBox(
        decoration: BoxDecoration(color: onLight ? ink : const Color(0xE6FFFFFF), shape: BoxShape.circle),
        child: Center(
          child: AppIcon(
            Symbols.check_rounded,
            size: size * 0.78,
            weight: 700,
            color: onLight ? const Color(0xFFFFFFFF) : const Color(0xFF000000),
          ),
        ),
      );
    } else {
      mark = CustomPaint(
        painter: _RingPainter(fraction: progress.fraction, color: ink),
      );
    }
    return Semantics(
      label: progress.semanticLabel,
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(width: size, height: size, child: mark),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.16;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: 0.28);
    canvas.drawOval(rect, track);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * fraction, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.fraction != fraction || old.color != color;
}
