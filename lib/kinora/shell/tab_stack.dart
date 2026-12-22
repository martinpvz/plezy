import 'package:flutter/widgets.dart';

import '../motion.dart';

/// [IndexedStack] replacement for the phone shell that cross-fades quickly
/// between tabs instead of cutting.
///
/// Every child stays mounted (state, scroll and focus are kept exactly like
/// [IndexedStack]); only the selected child and, during the fade, the previous
/// one are painted. Only the upper of the two fades (outgoing on top fades
/// out, incoming on top fades in) so a switch costs a single opacity layer for
/// [duration]. Hidden children are excluded from focus, hit testing and
/// tickers, and their scroll notifications are not bubbled to the shell.
class KinoraFadeIndexedStack extends StatefulWidget {
  const KinoraFadeIndexedStack({super.key, required this.index, required this.children, this.duration = KMotion.fast});

  final int index;
  final List<Widget> children;
  final Duration duration;

  @override
  State<KinoraFadeIndexedStack> createState() => _KinoraFadeIndexedStackState();
}

class _KinoraFadeIndexedStackState extends State<KinoraFadeIndexedStack> with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(vsync: this, duration: widget.duration, value: 1)
    ..addStatusListener(_onStatus);
  late final Animation<double> _fadeIn = CurvedAnimation(parent: _fade, curve: KMotion.standard);
  late final Animation<double> _fadeOut = ReverseAnimation(_fadeIn);
  int? _previous;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previous != null) setState(() => _previous = null);
  }

  @override
  void didUpdateWidget(KinoraFadeIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    _fade.duration = widget.duration;
    if (oldWidget.index != widget.index) {
      final previous = oldWidget.index;
      final valid = previous >= 0 && previous < widget.children.length && previous != widget.index;
      _previous = valid ? previous : null;
      if (_previous == null || widget.duration == Duration.zero) {
        _previous = null;
        _fade.value = 1;
      } else {
        _fade.forward(from: 0);
      }
    } else if (_previous != null && _previous! >= widget.children.length) {
      _previous = null;
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  Animation<double> _opacityFor(int i) {
    final previous = _previous;
    if (previous == null) return kAlwaysCompleteAnimation;
    // Only the child painted on top fades; the one beneath stays opaque.
    final top = previous > widget.index ? previous : widget.index;
    if (i != top) return kAlwaysCompleteAnimation;
    return i == widget.index ? _fadeIn : _fadeOut;
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.index.clamp(0, widget.children.isEmpty ? 0 : widget.children.length - 1);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _TabSlot(
            visible: i == index || i == _previous,
            selected: i == index,
            opacity: _opacityFor(i),
            child: widget.children[i],
          ),
      ],
    );
  }
}

/// One tab. Its widget/element shape never changes with [visible]/[selected],
/// so toggling them never remounts the tab.
class _TabSlot extends StatelessWidget {
  const _TabSlot({required this.visible, required this.selected, required this.opacity, required this.child});

  final bool visible;
  final bool selected;
  final Animation<double> opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: !visible,
      child: NotificationListener<ScrollNotification>(
        // Swallow scroll notifications from tabs that aren't on screen so a
        // background tab's programmatic scroll can't minimise the bar.
        onNotification: (_) => !selected,
        child: ExcludeFocus(
          excluding: !selected,
          child: IgnorePointer(
            ignoring: !selected,
            child: TickerMode(
              enabled: selected,
              child: _HiddenInsets(
                hidden: !visible,
                child: FadeTransition(opacity: opacity, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hides the keyboard from a tab nobody can see. Every page that reads
/// `MediaQuery` (or sits in a resizing Scaffold) is rebuilt on each frame the
/// keyboard moves; for a hidden tab that was hundreds of widgets per frame
/// (live TV: 381-645) for a result that is never painted. A visible tab,
/// the outgoing one during the fade included, gets the real insets, so what
/// is painted never changes. The [MediaQuery] is always inserted so the tree
/// keeps its shape when a tab is shown or hidden.
class _HiddenInsets extends StatelessWidget {
  const _HiddenInsets({required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: hidden ? mq.copyWith(viewInsets: EdgeInsets.zero) : mq,
      child: child,
    );
  }
}
