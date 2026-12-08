import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Whether one row of a vertical scroll view is close enough to the viewport
/// to be worth building what it shows.
///
/// A [CustomScrollView] builds and lays out every sliver it is given, however
/// far below the fold: on a Home with 37 rows that is ~150 cards for the four
/// rows on screen. A row under a [SliverProximityRow] reads [near] and leaves
/// its cards out until it is about to be seen.
class RowProximity extends ChangeNotifier {
  bool? _near;

  /// True until the row has been laid out once (nothing is known about it),
  /// then true while the row is within the margin of the viewport.
  bool get near => _near ?? true;

  /// Whether any of the row is inside the viewport, as of its last layout.
  /// Changes are not announced: ask when it matters.
  bool get visible => _visible ?? true;
  bool? _visible;

  bool _notifyScheduled = false;
  bool _disposed = false;

  /// Called from layout. The first answer is read by the row's own first
  /// build (it runs inside that layout); later changes are announced after
  /// the frame, since nothing may be marked dirty while laying out.
  void _report(bool near, bool visible) {
    _visible = visible;
    final previous = _near;
    if (previous == near) return;
    _near = near;
    if (previous == null || _notifyScheduled) return;
    _notifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (_disposed) return;
      notifyListeners();
    }, debugLabel: 'RowProximity.notify');
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Hands a row its [RowProximity]. Reading it with [maybeOf] subscribes the
/// reader to changes.
class RowProximityScope extends InheritedNotifier<RowProximity> {
  const RowProximityScope({super.key, required RowProximity proximity, required super.child})
    : super(notifier: proximity);

  static RowProximity? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RowProximityScope>()?.notifier;
}

/// A `SliverToBoxAdapter` that tells its child, through [RowProximityScope],
/// whether it is within [marginFactor] viewports of the visible area.
class SliverProximityRow extends StatefulWidget {
  const SliverProximityRow({super.key, this.marginFactor = 0.5, required this.child});

  /// How far outside the viewport, in viewport heights, a row counts as near.
  final double marginFactor;
  final Widget child;

  @override
  State<SliverProximityRow> createState() => _SliverProximityRowState();
}

class _SliverProximityRowState extends State<SliverProximityRow> {
  final RowProximity _proximity = RowProximity();

  @override
  void dispose() {
    _proximity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ProximitySliver(
      proximity: _proximity,
      marginFactor: widget.marginFactor,
      child: RowProximityScope(proximity: _proximity, child: widget.child),
    );
  }
}

class _ProximitySliver extends SingleChildRenderObjectWidget {
  const _ProximitySliver({required this.proximity, required this.marginFactor, super.child});

  final RowProximity proximity;
  final double marginFactor;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderProximitySliver(proximity, marginFactor);

  @override
  void updateRenderObject(BuildContext context, _RenderProximitySliver renderObject) {
    renderObject
      ..proximity = proximity
      ..marginFactor = marginFactor;
  }
}

class _RenderProximitySliver extends RenderSliverToBoxAdapter {
  _RenderProximitySliver(this.proximity, this._marginFactor);

  RowProximity proximity;

  double _marginFactor;
  set marginFactor(double value) {
    if (value == _marginFactor) return;
    _marginFactor = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    // Before the child: a row built for the first time in this layout reads
    // the answer straight away. Its own extent is not known yet, so only the
    // far side of the viewport can rule it out.
    final child = this.child;
    _report(child != null && child.hasSize ? child.size.height : double.infinity);
    super.performLayout();
    _report(geometry!.scrollExtent);
  }

  void _report(double extent) {
    // The row may sit inside a SliverPadding (or any other sliver wrapper).
    RenderObject? viewport = parent;
    while (viewport != null && viewport is! RenderViewportBase) {
      viewport = viewport.parent;
    }
    if (viewport is! RenderViewport || constraints.axis != Axis.vertical) {
      proximity._report(true, true);
      return;
    }
    final pixels = viewport.offset.pixels;
    final margin = constraints.viewportMainAxisExtent * _marginFactor;
    final leading = constraints.precedingScrollExtent;
    final trailing = pixels + constraints.viewportMainAxisExtent;
    proximity._report(
      leading < trailing + margin && leading + extent > pixels - margin,
      leading < trailing && leading + extent > pixels,
    );
  }
}
