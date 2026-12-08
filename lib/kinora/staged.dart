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
