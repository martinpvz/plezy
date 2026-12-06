import 'package:flutter/gestures.dart';

/// A pan recognizer that only claims the gesture when the finger's travel
/// since pointer-down satisfies [accepts] (e.g. "mostly to the right").
///
/// Who wins against nested scrollables depends on *when* a pointer is added:
/// recognizers that see the pointer first also see each move first, so on a
/// tie they accept first. Add the pointer from a translucent [Listener] that
/// sits above the content to beat inner scrollables (edge swipes, pull-down at
/// the top of a list), or from an ancestor [Listener] to let inner scrollables
/// win (horizontal card rows keep scrolling).
class KDirectionalDragRecognizer extends PanGestureRecognizer {
  KDirectionalDragRecognizer({required this.accepts, super.debugOwner}) : super(allowedButtonsFilter: _primaryOnly) {
    // Never start from an arena sweep (a tap that nobody claimed); only from
    // real travel in the accepted direction. onEnd may still fire without
    // onStart in that case: callers must ignore an end they did not start.
    onlyAcceptDragOnThreshold = true;
  }

  /// Decides, from the total travel since pointer-down, whether the drag is
  /// ours. Only consulted once the travel exceeds the touch slop.
  final bool Function(Offset travel) accepts;

  static bool _primaryOnly(int buttons) => buttons == kPrimaryButton;

  final Map<int, Offset> _downAt = {};
  Offset _travel = Offset.zero;

  /// True while a pointer is being tracked (between down and up/cancel).
  bool get isTracking => _downAt.isNotEmpty;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _downAt[event.pointer] = event.position;
    _travel = Offset.zero;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    final start = _downAt[event.pointer];
    if (start != null && event is PointerMoveEvent) _travel = event.position - start;
    super.handleEvent(event);
    if (event is PointerUpEvent || event is PointerCancelEvent) _downAt.remove(event.pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _downAt.clear();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) {
    return _travel.distance > computeHitSlop(pointerDeviceKind, gestureSettings) && accepts(_travel);
  }

  @override
  String get debugDescription => 'k directional drag';
}
