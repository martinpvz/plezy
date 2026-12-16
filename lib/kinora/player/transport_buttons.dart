import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../kinora.dart';
import 'player_glass.dart';

/// 78 pt glass play/pause. The glyph morphs (AnimatedIcons.play_pause) on a
/// spring whenever [isPlaying] changes, from wherever the last morph was.
class PlayerPlayPauseButton extends StatefulWidget {
  const PlayerPlayPauseButton({
    super.key,
    required this.isPlaying,
    required this.onPressed,
    required this.semanticLabel,
    this.size = 78,
  });

  final bool isPlaying;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final double size;

  @override
  State<PlayerPlayPauseButton> createState() => _PlayerPlayPauseButtonState();
}

class _PlayerPlayPauseButtonState extends State<PlayerPlayPauseButton> with SingleTickerProviderStateMixin {
  // Bounded: a spring overshoot is clamped, AnimatedIcon expects 0..1.
  late final AnimationController _morph = AnimationController(vsync: this, value: widget.isPlaying ? 1 : 0);

  @override
  void didUpdateWidget(PlayerPlayPauseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying == widget.isPlaying) return;
    final target = widget.isPlaying ? 1.0 : 0.0;
    if (KMotion.reduced(context)) {
      _morph.value = target;
    } else {
      KMotion.animateTo(_morph, target, spring: KMotion.smooth, velocity: _morph.velocity);
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: widget.onPressed != null,
      label: widget.semanticLabel,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: Pressable(
        onTap: widget.onPressed,
        pressedScale: 0.9,
        hoverScale: 1.06,
        child: PlayerGlassCircle(
          size: widget.size,
          child: AnimatedIcon(
            icon: AnimatedIcons.play_pause,
            progress: _morph,
            size: 36 * widget.size / 78,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// 58 pt (default) glass "−N / +N s" button. The circular arrow kicks a little in its
/// direction and springs back on every tap, like iOS.
class PlayerSeekButton extends StatefulWidget {
  const PlayerSeekButton({
    super.key,
    required this.seconds,
    required this.forward,
    required this.onPressed,
    required this.semanticLabel,
    this.size = 58,
  });

  final int seconds;
  final bool forward;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final double size;

  @override
  State<PlayerSeekButton> createState() => _PlayerSeekButtonState();
}

class _PlayerSeekButtonState extends State<PlayerSeekButton> with SingleTickerProviderStateMixin {
  late final AnimationController _kick = AnimationController.unbounded(vsync: this);

  void _handleTap() {
    widget.onPressed?.call();
    if (KMotion.reduced(context)) return;
    // Give the spring an impulse; it swings out and settles back at rest.
    _kick.animateWith(SpringSimulationFactory.impulse(_kick.value, widget.forward ? 12 : -12));
  }

  @override
  void dispose() {
    _kick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final color = enabled ? Colors.white : Colors.white.withValues(alpha: 0.35);
    final glyph = AnimatedBuilder(
      animation: _kick,
      builder: (context, child) => Transform.rotate(angle: _kick.value * 0.6, child: child),
      child: Transform.flip(
        flipX: widget.forward,
        child: AppIcon(Symbols.replay_rounded, fill: 0, weight: 500, color: color, size: 32 * widget.size / 58),
      ),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      onTap: enabled ? _handleTap : null,
      excludeSemantics: true,
      child: Pressable(
        onTap: enabled ? _handleTap : null,
        pressedScale: 0.9,
        hoverScale: 1.06,
        child: PlayerGlassCircle(
          size: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              glyph,
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${widget.seconds}',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: (widget.seconds >= 100 ? 8 : 10) * widget.size / 58,
                    fontWeight: FontWeight.w700,
                    color: color,
                    height: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Spring helpers that are not in the shared [KMotion] vocabulary.
class SpringSimulationFactory {
  SpringSimulationFactory._();

  /// A snappy spring that starts at [from] with [velocity] and returns to 0.
  static Simulation impulse(double from, double velocity) =>
      SpringSimulation(KMotion.snappy, from, 0, velocity, tolerance: const Tolerance(distance: 0.001, velocity: 0.01));
}
