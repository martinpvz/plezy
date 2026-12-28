import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../utils/formatters.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_tokens.dart';

/// The end-of-episode card of the TV player (SiguienteEpisodio mockup):
/// thumbnail, title, synopsis, "Play next" with a countdown ring and "View
/// credits". 860 px wide on the 1920 canvas, flat fill (no blur over video).
///
/// Behaviour is the screen's: [countdown] is its auto-play seconds
/// (<= 0: waiting for a press), [onPlayNext] / [onCancel] its callbacks, and
/// the two focus nodes are the ones the screen focuses.
class KTvPlayNextCard extends StatefulWidget {
  const KTvPlayNextCard({
    super.key,
    required this.episode,
    required this.countdown,
    required this.thumbnail,
    required this.playFocusNode,
    required this.cancelFocusNode,
    required this.onPlayNext,
    required this.onCancel,
  });

  final MediaItem episode;
  final ValueListenable<int> countdown;
  final Widget? thumbnail;
  final FocusNode playFocusNode;
  final FocusNode cancelFocusNode;
  final VoidCallback onPlayNext;
  final VoidCallback onCancel;

  static const double width = 860;

  @override
  State<KTvPlayNextCard> createState() => _KTvPlayNextCardState();
}

class _KTvPlayNextCardState extends State<KTvPlayNextCard> {
  /// The countdown the card started from, the ring's full circle.
  int _total = 0;

  KeyEventResult _onKey(FocusNode self, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight && self == widget.playFocusNode) {
      widget.cancelFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft && self == widget.cancelFocusNode) {
      widget.playFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    // Up / Down / the other horizontal edge stay on the card.
    if (key.isDpadDirection) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final episode = widget.episode;
    final minutes = episode.durationMs == null ? null : formatDurationTextual(episode.durationMs!);
    final numbers = episode.parentIndex != null && episode.index != null
        ? seasonEpisodeCode(episode.parentIndex!, episode.index!)
        : null;
    final meta = [?episode.grandparentTitle, ?numbers, ?minutes].join(' · ');
    final summary = episode.summary;
    return Container(
      width: KTvPlayNextCard.width,
      padding: const EdgeInsets.all(32),
      decoration: const BoxDecoration(color: Color(0xFF1C1C1E), borderRadius: BorderRadius.all(Radius.circular(28))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.kinoraPlayer.nextEpisode.toUpperCase(),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: KTv.textSmall,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              color: Color(0x99FFFFFF),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 300,
                height: 169,
                clipBehavior: Clip.antiAlias,
                decoration: const BoxDecoration(
                  color: Color(0xFF3A4150),
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
                child: widget.thumbnail,
              ),
              const SizedBox(width: 28),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      episode.title ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: KColors.text,
                      ),
                    ),
                    if (meta.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: KTv.textSmall,
                            fontWeight: FontWeight.w500,
                            color: Color(0xA6FFFFFF),
                          ),
                        ),
                      ),
                    if (summary != null && summary.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          summary,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: KTv.textSmall,
                            height: 1.4,
                            color: Color(0xCCFFFFFF),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                KTvButton(
                  label: t.videoControls.playNext,
                  primary: true,
                  focusNode: widget.playFocusNode,
                  leading: ListenableBuilder(
                    listenable: widget.playFocusNode,
                    builder: (context, _) => ValueListenableBuilder<int>(
                      valueListenable: widget.countdown,
                      builder: (context, seconds, _) {
                        if (seconds > _total) _total = seconds;
                        return _CountdownRing(
                          seconds: seconds,
                          total: _total,
                          color: widget.playFocusNode.hasFocus ? KTv.onFocus : KColors.text,
                        );
                      },
                    ),
                  ),
                  onSelect: widget.onPlayNext,
                  onKeyEvent: _onKey,
                ),
                const SizedBox(width: KTv.buttonGap),
                KTvButton(
                  label: t.kinoraPlayer.viewCredits,
                  focusNode: widget.cancelFocusNode,
                  onSelect: widget.onCancel,
                  onKeyEvent: _onKey,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The 48 px ring inside "Play next": the remaining share of the countdown as
/// an arc that sweeps down continuously between the per-second ticks, the
/// second count in its centre. With no countdown (auto-play off) it is a plain
/// ring with a play glyph.
class _CountdownRing extends StatelessWidget {
  const _CountdownRing({required this.seconds, required this.total, required this.color});

  final int seconds;
  final int total;

  /// The button's foreground.
  final Color color;

  @override
  Widget build(BuildContext context) {
    final active = seconds > 0 && total > 0;
    return SizedBox.square(
      dimension: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // The arc for second n sweeps to (n-1)/total over the next second.
          TweenAnimationBuilder<double>(
            tween: Tween(end: active ? math.max(0.0, (seconds - 1) / total) : 1.0),
            duration: active ? const Duration(seconds: 1) : Duration.zero,
            curve: Curves.linear,
            builder: (context, value, _) =>
                CustomPaint(size: const Size.square(48), painter: _RingPainter(value, color)),
          ),
          if (active)
            Text(
              '$seconds',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: KTv.textSmall,
                fontWeight: FontWeight.w800,
                color: color,
                height: 1,
              ),
            )
          else
            Icon(Icons.play_arrow_rounded, size: 30, color: color),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.color);

  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.1;
    final arc = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: 0.18);
    canvas.drawArc(arc, 0, math.pi * 2, false, track);
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(arc, -math.pi / 2, math.pi * 2 * value, false, fill);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) => oldDelegate.value != value || oldDelegate.color != color;
}
