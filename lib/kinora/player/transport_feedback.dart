import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../motion.dart';
import 'player_glass.dart';
import 'player_metrics.dart';

/// Kinora's confirmation of an accepted play/pause command while the chrome is
/// hidden (Space, K, media keys, remote): the centre glass circle of the
/// chrome, sized like its play/pause button, pops in on a soft spring, holds
/// and fades out. It reads as the same control surfacing for a moment.
///
/// Icon-only; [text] is only the semantics label (liveRegion), like Plezy's
/// `TransportFeedbackIndicator`, which this replaces under the Kinora look.
/// [anchor] (fractions of the available area) places its centre where the chrome's centre button sits (the chrome centres
/// that button between its top bar and bottom block, not on the frame).
class PlayerTransportFeedback extends StatefulWidget {
  const PlayerTransportFeedback({
    super.key,
    required this.icon,
    required this.text,
    required this.pulse,
    required this.metrics,
    this.anchor = const Offset(0.5, 0.5),
  });

  final IconData icon;
  final String text;

  /// Monotonic per accepted command; a change replays the pop.
  final int pulse;
  final KPlayerMetrics metrics;
  final Offset anchor;

  static const Duration totalDuration = Duration(milliseconds: 800);

  @override
  State<PlayerTransportFeedback> createState() => _PlayerTransportFeedbackState();
}

class _PlayerTransportFeedbackState extends State<PlayerTransportFeedback> with TickerProviderStateMixin {
  // Fade in / hold / fade out; the exit also eases the scale down a little.
  late final AnimationController _life = AnimationController(
    vsync: this,
    duration: PlayerTransportFeedback.totalDuration,
  );
  // Spring pop on entry (overshoots slightly, hence unbounded).
  late final AnimationController _pop = AnimationController.unbounded(vsync: this, value: 1);

  late final Animation<double> _opacity = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 16),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 56),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeIn)), weight: 28),
  ]).animate(_life);
  late final Animation<double> _exitScale = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 72),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.92).chain(CurveTween(curve: Curves.easeIn)), weight: 28),
  ]).animate(_life);

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _play();
    }
  }

  @override
  void didUpdateWidget(PlayerTransportFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulse != widget.pulse) _play();
  }

  void _play() {
    _life.forward(from: 0);
    if (KMotion.reduced(context)) {
      _pop.value = 1;
    } else {
      _pop.value = 0.85;
      KMotion.animateTo(_pop, 1, spring: KMotion.bouncy);
    }
  }

  @override
  void dispose() {
    _life.dispose();
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.reduced(context);
    final size = widget.metrics.playSize;
    final playing = widget.icon == Symbols.pause_rounded;
    final circle = PlayerGlassCircle(
      size: size,
      child: AnimatedIcon(
        icon: AnimatedIcons.play_pause,
        progress: AlwaysStoppedAnimation<double>(playing ? 1 : 0),
        size: 36 * size / 78,
        color: Colors.white,
      ),
    );
    return Semantics(
      container: true,
      liveRegion: true,
      excludeSemantics: true,
      label: widget.text,
      child: CustomSingleChildLayout(
        delegate: _CenterAt(widget.anchor),
        child: RepaintBoundary(
          child: FadeTransition(
            opacity: _opacity,
            child: reduced
                ? circle
                : ScaleTransition(
                    scale: _pop,
                    child: ScaleTransition(scale: _exitScale, child: circle),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Kinora's top-centre notice (speed, volume, chapter, backend switches…): a
/// glass capsule with icon and Inter label that fades and slides down a few
/// pixels on arrival. Same Semantics as Plezy's `PlayerToastIndicator`.
class PlayerNoticePill extends StatefulWidget {
  const PlayerNoticePill({super.key, required this.icon, required this.text, required this.metrics});

  final IconData icon;
  final String text;
  final KPlayerMetrics metrics;

  @override
  State<PlayerNoticePill> createState() => _PlayerNoticePillState();
}

class _PlayerNoticePillState extends State<PlayerNoticePill> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this, duration: KMotion.fast);
  late final Animation<double> _curve = CurvedAnimation(parent: _in, curve: KMotion.easeOut);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (KMotion.reduced(context)) {
      _in.value = 1;
    } else {
      _in.forward();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final reduced = KMotion.reduced(context);
    return Semantics(
      container: true,
      liveRegion: true,
      excludeSemantics: true,
      label: widget.text,
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.only(top: m.topInset, left: 16, right: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
              child: FadeTransition(
                opacity: _curve,
                child: reduced
                    ? _pill(m)
                    : SlideTransition(
                        position: Tween(begin: const Offset(0, -0.35), end: Offset.zero).animate(_curve),
                        child: _pill(m),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(KPlayerMetrics m) {
    return PlayerGlassCapsule(
      height: m.pillHeight,
      padding: EdgeInsets.symmetric(horizontal: m.desktop ? 16 : 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(widget.icon, fill: 1, color: Colors.white, size: m.pillFont + 5),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              widget.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: m.pillFont,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Loosely constrains the child and puts its centre at [fraction] of the area.
class _CenterAt extends SingleChildLayoutDelegate {
  const _CenterAt(this.fraction);

  final Offset fraction;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(size.width * fraction.dx - childSize.width / 2, size.height * fraction.dy - childSize.height / 2);

  @override
  bool shouldRelayout(_CenterAt old) => old.fraction != fraction;
}
