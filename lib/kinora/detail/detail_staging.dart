import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A [SliverList] that spreads its first build over a few frames.
///
/// The frame it is mounted in builds nothing, the next one the first
/// [firstCount] children, the one after that the rest (lazily, as any sliver
/// list). The detail page mounts it in the frame its hero content is built,
/// right after the card → detail flight lands: hero, first row and the rows
/// below it then cost one frame each instead of landing in a single long one.
class KStagedSliverList extends StatefulWidget {
  const KStagedSliverList({super.key, required this.children, this.firstCount = 3});

  final List<Widget> children;

  /// Children built in the first stage (typically a gap, a title and a row).
  final int firstCount;

  @override
  State<KStagedSliverList> createState() => _KStagedSliverListState();
}

class _KStagedSliverListState extends State<KStagedSliverList> {
  /// 0: nothing yet, 1: the first children, 2: everything.
  int _stage = 0;

  @override
  void initState() {
    super.initState();
    _advanceAfterFrame();
  }

  void _advanceAfterFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _stage >= 2) return;
      setState(() => _stage++);
      if (_stage < 2) _advanceAfterFrame();
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.children;
    final count = switch (_stage) {
      0 => 0,
      1 => widget.firstCount.clamp(0, all.length),
      _ => all.length,
    };
    return SliverList(
      delegate: SliverChildListDelegate(
        count == all.length ? all : all.sublist(0, count),
        addAutomaticKeepAlives: false,
      ),
    );
  }
}

/// Fixed-height slot for a horizontal row whose content is swapped (the
/// episodes of the season picked in the season menu).
///
/// The slot never changes height, so nothing below it moves. While [busy] the
/// content (the previous row, kept by the caller) is dimmed and ignores
/// touches; when the new content arrives the dim fades away over it. The dim
/// is a translucent box painted over the row: no opacity layer.
class KRowSwapSlot extends StatelessWidget {
  const KRowSwapSlot({super.key, required this.height, required this.busy, required this.child});

  final double height;
  final bool busy;
  final Widget child;

  static const double _dim = 0.6;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(ignoring: busy, child: child),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: busy ? _dim : 0),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            builder: (context, value, _) => value <= 0
                ? const SizedBox.shrink()
                : IgnorePointer(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, value))),
          ),
        ],
      ),
    );
  }
}
