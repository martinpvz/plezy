import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../motion.dart';

/// One shared horizontal scroll offset for every row of the phone EPG.
///
/// The guide rows are lazily built slivers of the page's vertical scroll, so
/// they cannot share one horizontal [Scrollable]. Instead each row forwards
/// its horizontal drags here, and this runs the same iOS physics a
/// [Scrollable] would (rubber-band past the edges, [BouncingScrollPhysics]
/// fling and spring back). Rows paint their cells through a [Flow] that
/// listens to this notifier, so a scroll frame repaints the visible rows with
/// new transforms — no widget rebuilds, no relayout, no setState per frame.
///
/// [chunk] only changes every [chunkWidth] pixels; rows rebuild their cell
/// set on it, so only the cells near the viewport are ever built.
class KGuideScrollController extends ChangeNotifier implements ValueListenable<double> {
  KGuideScrollController({required TickerProvider vsync}) : _anim = AnimationController.unbounded(vsync: vsync) {
    _anim.addListener(() => _set(_anim.value));
  }

  static const double chunkWidth = 440;
  static const ScrollPhysics _physics = BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  final AnimationController _anim;
  final ValueNotifier<int> chunk = ValueNotifier(0);

  double _value = 0;
  double _viewport = 0;
  double _content = 0;
  double _devicePixelRatio = 3;
  bool _dragging = false;

  @override
  double get value => _value;

  double get viewport => _viewport;
  double get maxExtent => math.max(0, _content - _viewport);

  /// Called by the guide on layout. Clamps a resting offset that no longer
  /// fits (e.g. after rotation).
  void setDimensions({required double viewport, required double content, required double devicePixelRatio}) {
    _viewport = viewport;
    _content = content;
    _devicePixelRatio = devicePixelRatio;
    if (!_dragging && !_anim.isAnimating && (_value < 0 || _value > maxExtent)) _set(_value.clamp(0.0, maxExtent));
  }

  ScrollMetrics _metrics() => FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: maxExtent,
    pixels: _value,
    viewportDimension: _viewport,
    axisDirection: AxisDirection.right,
    devicePixelRatio: _devicePixelRatio,
  );

  /// A finger went down on a row: catch the running fling (interruptible).
  void dragStart() {
    _anim.stop();
    _dragging = true;
  }

  void dragUpdate(double dx) {
    if (!_dragging) dragStart();
    _set(_value - _physics.applyPhysicsToUserOffset(_metrics(), dx));
  }

  void dragEnd(double velocityX) {
    _dragging = false;
    final simulation = _physics.createBallisticSimulation(_metrics(), -velocityX);
    if (simulation == null) return;
    _anim.value = _value;
    _anim.animateWith(simulation);
  }

  void jumpTo(double offset) {
    _anim.stop();
    _set(offset.clamp(0.0, maxExtent));
  }

  /// Spring to [offset] from the current position and velocity.
  void animateTo(double offset, {bool reduced = false}) {
    final target = offset.clamp(0.0, maxExtent);
    if (reduced) return jumpTo(target);
    _anim.stop();
    _anim.value = _value;
    _anim.animateWith(SpringSimulation(KMotion.smooth, _value, target, _anim.velocity));
  }

  void _set(double v) {
    if (v == _value) return;
    _value = v;
    notifyListeners();
    final c = (v / chunkWidth).floor();
    if (c != chunk.value) chunk.value = c;
  }

  @override
  void dispose() {
    _anim.dispose();
    chunk.dispose();
    super.dispose();
  }
}

/// Forwards horizontal drags on a guide row to the shared controller. Vertical
/// drags keep going to the page (directional gesture arena).
class KGuideDragRegion extends StatelessWidget {
  const KGuideDragRegion({super.key, required this.controller, required this.child});
  final KGuideScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => controller.dragStart(),
      onHorizontalDragUpdate: (d) => controller.dragUpdate(d.primaryDelta ?? d.delta.dx),
      onHorizontalDragEnd: (d) => controller.dragEnd(d.primaryVelocity ?? 0),
      onHorizontalDragCancel: () => controller.dragEnd(0),
      child: child,
    );
  }
}
