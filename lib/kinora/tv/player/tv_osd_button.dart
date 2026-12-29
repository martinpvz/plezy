import 'package:flutter/material.dart';

import '../../motion.dart';
import '../tv_focus.dart';
import '../tv_glass.dart';
import '../tv_tokens.dart';

/// A round button of the TV player: glass at rest, solid white with a black glyph where the D-pad is.
class KTvOsdButton extends StatefulWidget {
  const KTvOsdButton({
    super.key,
    required this.node,
    required this.label,
    required this.onSelect,
    required this.onKey,
    required this.child,
    this.size = 88,
    this.bare = false,
  });

  /// One of the icons of a [KTvOsdCapsule], which is the glass.
  const KTvOsdButton.inCapsule({
    super.key,
    required this.node,
    required this.label,
    required this.onSelect,
    required this.onKey,
    required this.child,
  }) : size = KTvOsdCapsule.buttonSize,
       bare = true;

  final FocusNode node;
  final String label;
  final VoidCallback? onSelect;
  final KeyEventResult Function(FocusNode node, KeyEvent event) onKey;

  /// The glyph; its colour comes from the [IconTheme] (and [DefaultTextStyle]).
  final Widget child;
  final double size;
  final bool bare;

  @override
  State<KTvOsdButton> createState() => _KTvOsdButtonState();
}

class _KTvOsdButtonState extends State<KTvOsdButton> {
  late bool _focused = widget.node.hasFocus;

  @override
  Widget build(BuildContext context) {
    final color = _focused ? KTv.onFocus : Colors.white;
    return KTvFocusable(
      focusNode: widget.node,
      ring: false,
      shadow: false,
      scale: KTv.buttonFocusScale,
      scrollIntoView: false,
      borderRadius: BorderRadius.all(Radius.circular(widget.size / 2)),
      semanticLabel: widget.label,
      onSelect: widget.onSelect,
      onKeyEvent: widget.onKey,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: Container(
        width: widget.size,
        height: widget.size,
        alignment: Alignment.center,
        decoration: _focused
            ? const BoxDecoration(color: KTv.focusFill, shape: BoxShape.circle)
            : widget.bare
            ? null
            : const KTvGlassDecoration(),
        child: IconTheme(
          data: IconThemeData(color: color),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontFamily: 'Inter', fontSize: 26, fontWeight: FontWeight.w700, color: color),
            child: ExcludeSemantics(child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// The glass pill that holds the player's icon buttons, as on the phone.
class KTvOsdCapsule extends StatelessWidget {
  const KTvOsdCapsule({super.key, required this.children});

  static const double buttonSize = 64;
  static const double height = 80;

  /// [KTvOsdButton.inCapsule]s.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const KTvGlassDecoration(),
      child: Padding(
        padding: const EdgeInsets.all((height - buttonSize) / 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, child) in children.indexed) ...[if (i > 0) const SizedBox(width: 10), child],
          ],
        ),
      ),
    );
  }
}

/// The play glyph that turns into pause and back, as on the phone.
class KTvPlayPauseGlyph extends StatefulWidget {
  const KTvPlayPauseGlyph({super.key, required this.playing, this.size = 72});

  final bool playing;
  final double size;

  @override
  State<KTvPlayPauseGlyph> createState() => _KTvPlayPauseGlyphState();
}

class _KTvPlayPauseGlyphState extends State<KTvPlayPauseGlyph> with SingleTickerProviderStateMixin {
  late final _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: widget.playing ? 1 : 0,
  );
  late final _curve = CurvedAnimation(parent: _morph, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  @override
  void didUpdateWidget(KTvPlayPauseGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    if (KMotion.reduced(context)) {
      _morph.value = widget.playing ? 1 : 0;
    } else {
      widget.playing ? _morph.forward() : _morph.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedIcon(icon: AnimatedIcons.play_pause, progress: _curve, size: widget.size);
}
