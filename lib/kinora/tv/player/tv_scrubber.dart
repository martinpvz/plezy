import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../media/media_source_info.dart';
import '../../../mpv/mpv.dart';
import '../../../services/scrub_preview_source.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/video_controls/widgets/timeline_slider.dart' show ScrubFrameView;
import '../../motion.dart';
import '../tv_tokens.dart';

/// The TV player's progress bar: a 12 px track that grows to 1.5x with a knob
/// while the bar has focus, elapsed and remaining time under it, and, while a
/// D-pad seek is pending, a thumbnail + time + chapter bubble above it
/// (Reproductor mockup).
///
/// The only part of the OSD that follows the position stream: everything lives
/// in one [RepaintBoundary] with narrow builders, so a position tick repaints
/// this strip and nothing else. The bar itself is plain boxes (no blur), and
/// the focus growth is a transform.
class KTvScrubber extends StatelessWidget {
  const KTvScrubber({
    super.key,
    required this.player,
    required this.focused,
    required this.preview,
    this.chapters = const [],
    this.thumbnailDataBuilder,
  });

  final Player player;

  /// Whether the bar has the D-pad focus.
  final ValueListenable<bool> focused;

  /// The pending seek target while the D-pad is stepping; null otherwise.
  final ValueListenable<Duration?> preview;
  final List<MediaChapter> chapters;
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;

  static const double barHeight = 12;
  static const double bubbleWidth = 320;
  static const double bubbleHeight = 180;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: StreamBuilder<Duration>(
        stream: player.streams.duration,
        initialData: player.state.duration,
        builder: (context, durationSnapshot) {
          final duration = durationSnapshot.data ?? Duration.zero;
          return StreamBuilder<Duration>(
            stream: player.streams.position,
            initialData: player.state.position,
            builder: (context, positionSnapshot) {
              return ValueListenableBuilder<Duration?>(
                valueListenable: preview,
                builder: (context, pending, _) {
                  return ValueListenableBuilder<bool>(
                    valueListenable: focused,
                    builder: (context, hasFocus, _) {
                      final raw = positionSnapshot.data ?? Duration.zero;
                      final position = _clamp(pending ?? raw, duration);
                      return _body(context, position, duration, hasFocus, pending != null);
                    },
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  static Duration _clamp(Duration position, Duration duration) {
    if (position.isNegative) return Duration.zero;
    if (duration > Duration.zero && position > duration) return duration;
    return position;
  }

  String? _chapterAt(Duration position) {
    String? label;
    final ms = position.inMilliseconds;
    for (final chapter in chapters) {
      final start = chapter.startTimeOffset;
      if (start == null || start > ms) continue;
      label = chapter.title;
    }
    return label;
  }

  Widget _body(BuildContext context, Duration position, Duration duration, bool hasFocus, bool seeking) {
    final fraction = duration.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final remaining = duration > position ? duration - position : Duration.zero;
    const timeStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 26,
      fontWeight: FontWeight.w600,
      color: Color(0xD9FFFFFF),
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Bar(fraction: fraction, grown: hasFocus),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(formatDurationTimestamp(position), style: timeStyle),
                Text('-${formatDurationTimestamp(remaining)}', style: timeStyle),
              ],
            ),
          ],
        ),
        if (seeking && hasFocus)
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final x = (constraints.maxWidth * fraction).clamp(
                  bubbleWidth / 2,
                  constraints.maxWidth - bubbleWidth / 2,
                );
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: x - bubbleWidth / 2,
                      bottom: 100,
                      width: bubbleWidth,
                      child: _Bubble(
                        frame: thumbnailDataBuilder?.call(position),
                        time: formatDurationTimestamp(position),
                        chapter: _chapterAt(position),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.grown});

  final double fraction;
  final bool grown;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: grown ? 1.5 : 1),
      duration: KMotion.d(context, const Duration(milliseconds: 150)),
      curve: Curves.easeOut,
      builder: (context, scale, child) =>
          Transform(alignment: Alignment.center, transform: Matrix4.diagonal3Values(1, scale, 1), child: child),
      child: SizedBox(
        height: KTvScrubber.barHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0x47FFFFFF), borderRadius: BorderRadius.all(Radius.circular(6))),
              ),
            ),
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fraction,
                child: const DecoratedBox(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.all(Radius.circular(6))),
                ),
              ),
            ),
            if (grown)
              Positioned.fill(
                child: Align(
                  alignment: Alignment(fraction * 2 - 1, 0),
                  child: const SizedBox(
                    width: 28,
                    height: 28,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Color(0x80000000), blurRadius: 12, offset: Offset(0, 4))],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.frame, required this.time, required this.chapter});

  final ScrubFrame? frame;
  final String time;
  final String? chapter;

  @override
  Widget build(BuildContext context) {
    final frame = this.frame;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: KTvScrubber.bubbleWidth,
          height: KTvScrubber.bubbleHeight,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF1A3E4C),
            borderRadius: const BorderRadius.all(Radius.circular(14)),
            border: Border.all(color: Colors.white, width: 3),
          ),
          child: frame == null ? null : ScrubFrameView(frame: frame),
        ),
        const SizedBox(height: 10),
        Text(
          time,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w700, color: Colors.white),
        ),
        if (chapter != null)
          Text(
            chapter!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: KTv.textSmall,
              fontWeight: FontWeight.w500,
              color: Color(0xB3FFFFFF),
            ),
          ),
      ],
    );
  }
}
