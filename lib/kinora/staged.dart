import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Shows [placeholder] for the first [stage] frames it is in the tree, then
/// what [builder] makes, for good.
///
/// For the parts of a page that would show their placeholder first anyway
/// (artwork that has to load): the first frame of a pushed page is built and
/// laid out in full before the page can start to move, and everything in it
/// is paid for at once. Tiles given stages 1, 2, 3... spread that over the
/// frames that follow, a few each, while the page is still on its way in.
///
/// Stage 0 builds at once. The count is of frames since this widget was
/// first built, whatever is on screen; it does not start over when the
/// widget is rebuilt.
class KStaged extends StatefulWidget {
  const KStaged({super.key, required this.stage, required this.placeholder, required this.builder, this.done});

  final int stage;

  /// Once true, a [KStaged] made from then on builds at once. For a lazy
  /// list whose staging is only for its first frames: a child it drops and
  /// makes again later (scrolled far off and back) must not wait again, or
  /// it would hold the placeholder's size for a few frames while in view.
  final ValueListenable<bool>? done;
  final Widget placeholder;
  final WidgetBuilder builder;

  @override
  State<KStaged> createState() => _KStagedState();
}

class _KStagedState extends State<KStaged> {
  late int _framesLeft = (widget.done?.value ?? false) ? 0 : widget.stage;

  @override
  void initState() {
    super.initState();
    if (_framesLeft > 0) _wait();
  }

  void _wait() {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        _framesLeft--;
        if (_framesLeft > 0) {
          _wait();
        } else {
          setState(() {});
        }
      }, debugLabel: 'KStaged.wait')
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => _framesLeft > 0 ? widget.placeholder : widget.builder(context);
}

/// Lets [perFrame] of the [KStagedRow]s made while a page slides in build per
/// frame, in the order they were made (top to bottom), however many there are.
///
/// A [KStaged] with a fixed stage says "frame n", and the rows of a list do
/// not know how many rows came before them. A queue does the counting.
class KStageQueue {
  KStageQueue({this.perFrame = 2});

  /// Rows let through to build each frame.
  final int perFrame;

  final List<_KStagedRowState> _waiting = [];
  bool _scheduled = false;

  void _enter(_KStagedRowState row) {
    _waiting.add(row);
    _schedule();
  }

  void _leave(_KStagedRowState row) => _waiting.remove(row);

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        // The frame that made the rows has just been drawn; the next builds
        // the first of them.
        for (var i = 0; i < perFrame && _waiting.isNotEmpty; i++) {
          _waiting.removeAt(0)._release();
        }
        if (_waiting.isNotEmpty) _schedule();
      }, debugLabel: 'KStageQueue.release')
      ..scheduleFrame();
  }
}

/// A row of a lazy list that shows [placeholder] until its [queue] lets it
/// through, then what [builder] makes, for good. With no [queue], or once
/// [done] is true (the page has landed), it builds at once: a row the list
/// makes again later must not wait, or it would hold the placeholder's size
/// while in view.
class KStagedRow extends StatefulWidget {
  const KStagedRow({super.key, this.queue, this.done, required this.placeholder, required this.builder});

  final KStageQueue? queue;
  final ValueListenable<bool>? done;
  final Widget placeholder;
  final WidgetBuilder builder;

  @override
  State<KStagedRow> createState() => _KStagedRowState();
}

class _KStagedRowState extends State<KStagedRow> {
  late bool _waiting = widget.queue != null && !(widget.done?.value ?? false);

  @override
  void initState() {
    super.initState();
    if (_waiting) widget.queue!._enter(this);
  }

  void _release() {
    if (!mounted) return;
    setState(() => _waiting = false);
  }

  @override
  void dispose() {
    widget.queue?._leave(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _waiting ? widget.placeholder : widget.builder(context);
}
