import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../motion.dart';
import 'player_glass.dart';

/// Touch double-tap seek feedback: a soft ripple that blooms from the tapped
/// side of the frame and a "−10 / +10" bubble on that side.
///
/// Every change of [seconds] (a new tap in the burst) re-blooms the ripple and
/// gives the bubble a small spring pop, starting from the current values so
/// rapid taps never snap. [label] renders the amount (callers pass their own
/// formatter so long holds read as M:SS); the sign is a separate glyph.
class PlayerSeekFeedback extends StatefulWidget {
  const PlayerSeekFeedback({
    super.key,
    required this.isForward,
    required this.seconds,
    required this.label,
    required this.semanticLabel,
  });

  final bool isForward;
  final ValueListenable<int> seconds;
  final String Function(int seconds) label;
  final String Function(int seconds) semanticLabel;

  @override
  State<PlayerSeekFeedback> createState() => _PlayerSeekFeedbackState();
}

class _PlayerSeekFeedbackState extends State<PlayerSeekFeedback> with TickerProviderStateMixin {
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final AnimationController _pop = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void initState() {
    super.initState();
    widget.seconds.addListener(_onTap);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onTap();
    });
  }

  @override
  void didUpdateWidget(PlayerSeekFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seconds != widget.seconds) {
      oldWidget.seconds.removeListener(_onTap);
      widget.seconds.addListener(_onTap);
    }
    if (oldWidget.isForward != widget.isForward) _onTap();
  }

  void _onTap() {
    if (!mounted || KMotion.reduced(context)) return;
    _ripple.forward(from: 0);
    _pop.value = 0.82;
    KMotion.animateTo(_pop, 1, spring: KMotion.bouncy, velocity: _pop.velocity);
  }

  @override
  void dispose() {
    widget.seconds.removeListener(_onTap);
    _ripple.dispose();
    _pop.dispose();
    super.dispose();
  }

  static const TextStyle _amountStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: Colors.white,
    height: 1,
    letterSpacing: -0.2,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final forward = widget.isForward;
    final size = MediaQuery.sizeOf(context);
    final bubble = ValueListenableBuilder<int>(
      valueListenable: widget.seconds,
      builder: (context, seconds, _) {
        return Semantics(
          container: true,
          liveRegion: true,
          excludeSemantics: true,
          label: widget.semanticLabel(seconds),
          child: PlayerGlassCapsule(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  forward ? Symbols.fast_forward_rounded : Symbols.fast_rewind_rounded,
                  fill: 1,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(forward ? '+' : '−', style: _amountStyle),
                Text(widget.label(seconds), style: _amountStyle),
              ],
            ),
          ),
        );
      },
    );

    return Stack(
      children: [
        // Ripple: a large circle centred just off the tapped edge, clipped to
        // that half of the frame, growing and fading.
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _ripple,
            builder: (context, _) => CustomPaint(
              painter: _RipplePainter(progress: _ripple.value, forward: forward),
              size: size,
            ),
          ),
        ),
        Align(
          alignment: forward ? const Alignment(0.62, 0) : const Alignment(-0.62, 0),
          child: AnimatedBuilder(
            animation: _pop,
            builder: (context, child) => Transform.scale(scale: _pop.value, child: child),
            child: bubble,
          ),
        ),
      ],
    );
  }
}

class _RipplePainter extends CustomPainter {
  _RipplePainter({required this.progress, required this.forward});

  final double progress;
  final bool forward;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final half = Rect.fromLTWH(forward ? size.width * 0.55 : 0, 0, size.width * 0.45, size.height);
    canvas.save();
    canvas.clipRect(half);
    final centre = Offset(forward ? size.width * 1.05 : -size.width * 0.05, size.height / 2);
    final eased = Curves.easeOutCubic.transform(progress);
    final radius = size.height * (0.45 + 0.6 * eased);
    final alpha = (1 - progress) * 0.16;
    canvas.drawCircle(centre, radius, Paint()..color = Colors.white.withValues(alpha: alpha));
    // The resting arc behind the bubble, the YouTube/Apple "half disc".
    canvas.drawCircle(
      centre,
      size.height * 0.95,
      Paint()..color = Colors.white.withValues(alpha: 0.06 * (1 - progress)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.progress != progress || old.forward != forward;
}
