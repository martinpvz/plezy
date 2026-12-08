import 'dart:async';

import 'package:flutter/widgets.dart';

import '../widgets/card_inflation_budget.dart';

/// Tells background work (network passes, cache writes, lists published to
/// the screen) when the user is moving something, so it can step aside: with
/// frames due every 8 ms, a decoded page, a saved cache or a rebuilt row in
/// the middle of a scroll is a frame presented late.
///
/// The user is moving something while any scrollable under a
/// [KIdleGateScope] scrolls (dragged, flung or animated), while a page route
/// flies in or out ([CardInflationBudget.background] is held), or while
/// someone holds the gate with [setBusy].
///
/// Work asks [busy] before each step and awaits [whenIdle] when it is: that
/// completes once nothing has moved for [settle], so a pause between two
/// flings does not count as rest.
class KIdleGate {
  KIdleGate({this.settle = const Duration(milliseconds: 300), this.poll = const Duration(milliseconds: 100)});

  /// The app's gate, fed by the [KIdleGateScope] at its root.
  static final KIdleGate instance = KIdleGate();

  /// How long nothing must have moved before waiting work goes on.
  final Duration settle;

  /// How often waiting work looks again.
  final Duration poll;

  final Set<BuildContext> _scrolling = {};
  final Set<Object> _holds = {};

  // Bumped by everything that counts as movement, so that a scroll that
  // starts and ends between two looks is still seen.
  int _activity = 0;
  int _seenActivity = 0;
  Duration _quiet = Duration.zero;
  Timer? _timer;
  Completer<void>? _idle;

  /// Whether something is moving right now.
  bool get busy {
    // A scrollable taken out of the tree (or handed another position)
    // mid-scroll never says it stopped: the gate must not stay shut for it.
    if (_scrolling.isNotEmpty) _scrolling.removeWhere((context) => !_stillScrolling(context));
    return _scrolling.isNotEmpty || _holds.isNotEmpty || CardInflationBudget.background.paused;
  }

  static bool _stillScrolling(BuildContext context) {
    if (!context.mounted) return false;
    final scrollable = context.findAncestorStateOfType<ScrollableState>();
    return scrollable != null && scrollable.position.isScrollingNotifier.value;
  }

  /// [owner] keeps the gate busy ([busy]) or lets go of it.
  void setBusy(Object owner, bool busy) {
    if (busy ? _holds.add(owner) : _holds.remove(owner)) _activity++;
  }

  /// Feeds the gate a scrollable's notifications. Never claims them.
  bool handleScroll(ScrollNotification notification) {
    final context = notification.context;
    if (context == null) return false;
    if (notification is ScrollEndNotification) {
      _scrolling.remove(context);
    } else if (notification is ScrollStartNotification || notification is ScrollUpdateNotification) {
      _scrolling.add(context);
    } else {
      return false;
    }
    _activity++;
    return false;
  }

  /// Completes at once when nothing is moving; otherwise when nothing has
  /// moved for [settle].
  Future<void> whenIdle() {
    final waiting = _idle;
    if (waiting != null) return waiting.future;
    if (!busy) return Future<void>.value();
    final idle = _idle = Completer<void>();
    _quiet = Duration.zero;
    _seenActivity = _activity;
    _timer = Timer.periodic(poll, _look);
    return idle.future;
  }

  void _look(Timer timer) {
    if (busy || _activity != _seenActivity) {
      _seenActivity = _activity;
      _quiet = Duration.zero;
      return;
    }
    _quiet += poll;
    if (_quiet < settle) return;
    timer.cancel();
    _timer = null;
    final idle = _idle;
    _idle = null;
    idle?.complete();
  }

  /// Forgets what is moving and lets waiting work go on.
  @visibleForTesting
  void reset() {
    _scrolling.clear();
    _holds.clear();
    _timer?.cancel();
    _timer = null;
    final idle = _idle;
    _idle = null;
    idle?.complete();
  }
}

/// Feeds [gate] the scrolls of everything below it. One at the app's root
/// sees every route.
class KIdleGateScope extends StatelessWidget {
  const KIdleGateScope({super.key, this.gate, required this.child});

  /// Defaults to [KIdleGate.instance].
  final KIdleGate? gate;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(onNotification: (gate ?? KIdleGate.instance).handleScroll, child: child);
}
