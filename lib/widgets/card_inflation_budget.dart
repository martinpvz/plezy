import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'skeleton_media_card.dart';
import 'sliver_child_memo.dart';

/// Global per-frame budget for inflating fresh media cards while scrolling.
///
/// Inflating a card (build + first layout + first paint) costs ~8ms on
/// low-end hardware, and a grid row entering the viewport inflates a whole
/// row of them in one frame — a guaranteed dropped frame. Callers ask
/// [tryTake] for a slot before inflating a *new* card during an active
/// scroll; when the budget is spent they render a [SkeletonMediaCard]
/// instead and upgrade it on a following frame (see
/// [SkeletonUpgradeScheduler]).
///
/// The budget is global, not per-list, so several hub rows entering in the
/// same frame share one cap instead of multiplying it. Cards that are
/// already built (memo hits) never consume a slot.
abstract final class CardInflationBudget {
  /// One fresh card per frame: a card costs ~8ms and an upgrade frame also
  /// pays the delegate walk, so two would already blow a 60Hz budget on the
  /// devices this exists for. Typical fling entry rate on a 3-column grid is
  /// under one card per frame, so the backlog stays near zero.
  static const int maxPerFrame = 1;

  static int _taken = 0;
  static bool _resetScheduled = false;

  /// Work for what nobody can see yet (rows and cards far from the viewport,
  /// built a slot a frame while the screen is at rest): held back while a
  /// screen says its frames are spoken for, such as a page flying in or out.
  static final BackgroundInflation background = BackgroundInflation();

  /// Claims an inflation slot for the current frame. Returns false when the
  /// frame's budget is already spent.
  static bool tryTake() {
    if (_taken >= maxPerFrame) return false;
    _taken++;
    if (!_resetScheduled) {
      _resetScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _resetScheduled = false;
        _taken = 0;
      });
    }
    return true;
  }

  @visibleForTesting
  static void reset() {
    _taken = 0;
    _resetScheduled = false;
  }

  /// Whether an enclosing scrollable is actively scrolling — the condition
  /// under which fresh inflations should be budgeted. Checks the nearest
  /// scrollable and the nearest vertical one: a card in a horizontal hub row
  /// enters either because its own row scrolls or because the vertical list
  /// carrying the row does.
  static bool isScrollingContext(BuildContext context) {
    if (Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ?? false) {
      return true;
    }
    return Scrollable.maybeOf(context, axis: Axis.vertical)?.position.isScrollingNotifier.value ?? false;
  }
}

/// See [CardInflationBudget.background].
class BackgroundInflation extends ChangeNotifier {
  final Set<Object> _holds = {};

  bool get paused => _holds.isNotEmpty;

  /// [owner] holds background work back ([held]) or lets it go on. Waiters
  /// are told when the last hold goes.
  void setHeld(Object owner, bool held) {
    if (held) {
      _holds.add(owner);
    } else if (_holds.remove(owner) && _holds.isEmpty) {
      notifyListeners();
    }
  }
}

/// For a state that waits on [CardInflationBudget.background]: instead of
/// asking again every frame while it is paused (which would keep the app
/// drawing frames for nothing), wait to be told.
mixin _WaitsForBackground<T extends StatefulWidget> on State<T> {
  bool _waiting = false;

  /// True, and a rebuild is on its way for when it ends, if background work
  /// is paused.
  bool waitWhilePaused() {
    if (!CardInflationBudget.background.paused) return false;
    if (!_waiting) {
      _waiting = true;
      CardInflationBudget.background.addListener(_resumed);
    }
    return true;
  }

  void _resumed() {
    CardInflationBudget.background.removeListener(_resumed);
    _waiting = false;
    // Not in the frame the hold ends in: that is the last frame of whatever
    // held it (the frame a page lands in).
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) setState(() {});
      })
      ..scheduleFrame();
  }

  @override
  void dispose() {
    if (_waiting) CardInflationBudget.background.removeListener(_resumed);
    super.dispose();
  }
}

/// For a state that waits for the scrollables around it to stop: instead of
/// asking again on every frame of the scroll (a rebuild per pending row and
/// card, each frame, and frames drawn for nothing while a finger rests on the
/// screen mid-drag), wait to be told.
mixin _WaitsForScrollEnd<T extends StatefulWidget> on State<T> {
  final List<Listenable> _scrollWaits = [];
  bool _scrollWakeScheduled = false;

  /// Whether the state still wants the rebuild it asked for.
  bool get stillPending;

  /// True, and a rebuild is on its way for the frame after it stops, if a
  /// scrollable around this state is moving (see
  /// [CardInflationBudget.isScrollingContext]). [orWhen] brings the rebuild
  /// sooner: whatever else may end the wait while the scroll goes on.
  bool waitWhileScrolling({Listenable? orWhen}) {
    // Reading the scrollables subscribes this state to their position being
    // replaced, so a wait never outlives the position it listens to.
    final nearest = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    final vertical = Scrollable.maybeOf(context, axis: Axis.vertical)?.position.isScrollingNotifier;
    _stopWaitingForScroll();
    final nearestMoving = nearest?.value ?? false;
    final verticalMoving = !identical(vertical, nearest) && (vertical?.value ?? false);
    if (!nearestMoving && !verticalMoving) return false;
    if (nearestMoving) _waitOn(nearest!, _scrollChanged);
    if (verticalMoving) _waitOn(vertical!, _scrollChanged);
    if (orWhen != null) _waitOn(orWhen, _wokenEarly);
    return true;
  }

  void _waitOn(Listenable listenable, VoidCallback listener) {
    listenable.addListener(listener);
    _scrollWaits.add(listenable);
  }

  void _stopWaitingForScroll() {
    for (final listenable in _scrollWaits) {
      listenable
        ..removeListener(_scrollChanged)
        ..removeListener(_wokenEarly);
    }
    _scrollWaits.clear();
  }

  /// A scrollable stopped. Not in this frame: a scroll goes idle from its
  /// ticker or from layout, and that frame is the scroll's last.
  void _scrollChanged() {
    _stopWaitingForScroll();
    _rebuildNextFrame();
  }

  void _wokenEarly() {
    _stopWaitingForScroll();
    // Nothing may be marked dirty while building, laying out or painting.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      _rebuildNextFrame();
    } else if (mounted && stillPending) {
      setState(() {});
    }
  }

  void _rebuildNextFrame() {
    if (_scrollWakeScheduled) return;
    _scrollWakeScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _scrollWakeScheduled = false;
        if (mounted && stillPending) setState(() {});
      })
      ..scheduleFrame();
  }

  @override
  void dispose() {
    _stopWaitingForScroll();
    super.dispose();
  }
}

/// Re-arms a post-frame rebuild while budgeted skeletons are pending, so
/// every skeleton is upgraded to its real card within a frame or two of the
/// budget freeing up. The chain stops by itself: a build that emits no
/// skeleton schedules nothing.
mixin SkeletonUpgradeScheduler<T extends StatefulWidget> on State<T> {
  bool _skeletonUpgradeScheduled = false;

  void scheduleSkeletonUpgrade() {
    if (_skeletonUpgradeScheduled) return;
    _skeletonUpgradeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _skeletonUpgradeScheduled = false;
      if (mounted) setState(() {});
    });
  }

  /// Memoized card for [index]. A card not built yet when an enclosing
  /// scrollable is moving and this frame's [CardInflationBudget] is spent
  /// shows [skeleton] and builds on a following frame. [far], [offscreen],
  /// [farChanged] and [swapEpoch] are [BudgetedCard.whileScrolling]'s.
  ///
  /// Keyboard mode never shows a skeleton where the user can see it — focus
  /// moves onto whatever is on screen. With [isOnScreen], cells realized off
  /// screen (the cache extent a D-pad step scrolls a row into) still spread
  /// their inflation over frames through [BudgetedCard]; without it keyboard
  /// mode builds at once.
  Widget realizeBudgeted<I extends Object>(
    SliverChildMemo<I> memo,
    BuildContext context,
    int index,
    I item, {
    required Object epoch,
    Object? salt,
    required bool keyboardMode,
    bool Function()? isOnScreen,
    bool Function()? far,
    bool Function()? offscreen,
    Listenable? farChanged,
    Object? swapEpoch,
    required Widget Function() build,
    Widget Function() skeleton = _plainSkeleton,
  }) {
    final cached = memo.tryGet(index, item, epoch: epoch, salt: salt);
    if (cached != null) return cached;
    if (keyboardMode) {
      if (isOnScreen == null) return memo.widgetFor(index, item, epoch: epoch, salt: salt, build: build);
      return memo.widgetFor(
        index,
        item,
        epoch: epoch,
        salt: salt,
        build: () => BudgetedCard(urgent: isOnScreen, placeholder: skeleton(), builder: (_) => build()),
      );
    }
    // The cell budgets itself (see [BudgetedCard.whileScrolling]). The list
    // used to hand out a skeleton and setState itself on every frame until
    // none was left, which cost a hub row its header, its layout builder and
    // its list on each of those frames.
    return memo.widgetFor(
      index,
      item,
      epoch: epoch,
      salt: salt,
      build: () => BudgetedCard.whileScrolling(
        placeholderBuilder: skeleton,
        far: far,
        offscreen: offscreen,
        farChanged: farChanged,
        swapEpoch: swapEpoch,
        builder: (_) => build(),
      ),
    );
  }
}

/// A card realized ahead of need — in a scrollable's cache extent, where a
/// row entering it would otherwise inflate all its cards in one frame — that
/// inflates on the first frame with a free [CardInflationBudget] slot. Until
/// then it shows [placeholder] and retries every frame, rebuilding only
/// itself. [urgent] is asked on every attempt: while it returns true (the card
/// is, or is about to be, on screen) the card builds at once regardless of the
/// budget.
///
/// Hand it out as a stable widget (a [SliverChildMemo] entry): a new instance
/// of an already-built card rebuilds immediately, which is the unbudgeted
/// behavior.
class BudgetedCard extends StatefulWidget {
  const BudgetedCard({
    super.key,
    required bool Function() this.urgent,
    required this.builder,
    this.placeholder = const SizedBox.shrink(),
  }) : placeholderBuilder = null,
       swapEpoch = null,
       far = null,
       offscreen = null,
       farChanged = null;

  /// A card that waits for a slot only while a scrollable around it is
  /// moving, and builds at once when everything is at rest.
  ///
  /// The built card is kept: rebuilding this widget does not rebuild it. A
  /// new instance in its place (the cell's item changed) starts over.
  ///
  /// With a [swapEpoch], a new instance under the same one keeps showing the
  /// card of the instance it replaces until a slot comes for its own, at
  /// rest too: a list handed new data swaps its cards one a frame, without a
  /// placeholder in between, instead of building them all in the frame the
  /// data lands. Give another [swapEpoch] whenever the old card must not stay
  /// (another size or layout; or cells trading items, when cards carry a
  /// [GlobalKey] of their item: the old card and the new one for the same
  /// item would be on screen together).
  ///
  /// While [offscreen] answers true nobody can see the card yet, and it
  /// waits for a slot even at rest. While [far] answers true it is not even
  /// about to be seen, and takes no slot from a scroll either: those belong
  /// to what the scroll brings in. It does not ask again on every frame of
  /// that scroll: it waits for the scroll to stop, or for [farChanged] to
  /// say that [far] may answer differently now.
  const BudgetedCard.whileScrolling({
    super.key,
    required this.builder,
    this.placeholderBuilder,
    this.swapEpoch,
    this.far,
    this.offscreen,
    this.farChanged,
  }) : urgent = null,
       placeholder = const SizedBox.shrink();

  final bool Function()? urgent;
  final WidgetBuilder builder;
  final Widget placeholder;

  /// [placeholder], made only if it is shown.
  final Widget Function()? placeholderBuilder;

  /// The rest is [BudgetedCard.whileScrolling]'s. [far] and [offscreen] are
  /// asked on every attempt.
  final Object? swapEpoch;
  final bool Function()? far;
  final bool Function()? offscreen;
  final Listenable? farChanged;

  @override
  State<BudgetedCard> createState() => _BudgetedCardState();
}

class _BudgetedCardState extends State<BudgetedCard> with _WaitsForBackground, _WaitsForScrollEnd {
  bool _built = false;

  @override
  bool get stillPending => !_built;
  bool _retryScheduled = false;

  /// [BudgetedCard.whileScrolling] only: what the cell shows — its card once
  /// built, before that its placeholder or the card of the widget it replaced.
  Widget? _shown;

  /// [_shown] is a card (this widget's, or the one it replaced).
  bool _showsCard = false;

  @override
  void didUpdateWidget(BudgetedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.urgent == null && oldWidget.urgent == null && !identical(widget.builder, oldWidget.builder)) {
      _built = false;
      if (widget.swapEpoch == null || widget.swapEpoch != oldWidget.swapEpoch) {
        _shown = null;
        _showsCard = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final urgent = widget.urgent;
    if (!_built) {
      final bool isUrgent;
      var mayTake = true;
      if (urgent != null) {
        isUrgent = urgent();
      } else {
        final scrolling = CardInflationBudget.isScrollingContext(context);
        final far = widget.far?.call() ?? false;
        final offscreen = far || (widget.offscreen?.call() ?? false);
        final swapping = _showsCard;
        isUrgent = !scrolling && !offscreen && !swapping;
        mayTake = !(scrolling && far);
        if ((offscreen || swapping) && waitWhilePaused()) {
          return _shown ??= widget.placeholderBuilder?.call() ?? widget.placeholder;
        }
      }
      // The slot is claimed even for urgent cards so deferred ones in the same
      // frame wait for the next.
      final took = mayTake && CardInflationBudget.tryTake();
      if (!took && !isUrgent) {
        // Without a slot to hope for until the scroll stops (or the card is
        // no longer far), there is nothing to ask for frame after frame.
        if (mayTake || !waitWhileScrolling(orWhen: widget.farChanged)) _scheduleRetry();
        if (urgent != null) return widget.placeholder;
        return _shown ??= widget.placeholderBuilder?.call() ?? widget.placeholder;
      }
      _built = true;
      if (urgent == null) {
        _showsCard = true;
        return _shown = widget.builder(context);
      }
    }
    if (urgent == null) return _shown ??= widget.builder(context);
    return widget.builder(context);
  }

  void _scheduleRetry() {
    if (_retryScheduled) return;
    _retryScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _retryScheduled = false;
      if (mounted && !_built) setState(() {});
    });
  }
}

/// What a row shows (its list of cards), for a row that a scroll view built
/// far from its viewport: left out until [show], or until the screen is at
/// rest and a frame has a free [CardInflationBudget] slot for it. While a
/// scrollable around it moves it waits for that to stop, without rebuilding.
///
/// A scroll view builds every sliver it is given. Rows that bring their
/// cards with them cost a Home of 37 rows ~150 cards in the frame its data
/// lands; rows that never build them make every fling pay for them instead.
/// So: nothing for the rows out of sight in that frame, then one row or one
/// card per frame while nothing moves, until all of them are there.
class BudgetedRow extends StatefulWidget {
  const BudgetedRow({
    super.key,
    required this.show,
    required this.generation,
    required this.onAdmitted,
    required this.builder,
  });

  /// Build the content now: the row is near the viewport, or already built.
  final bool show;

  /// Bumped by the owner to take the content out again (until [show] or the
  /// next free slot).
  final int generation;

  /// The content went in on a free slot; the owner passes [show] from now on.
  /// Called while building: it must not mark anything dirty.
  final VoidCallback onAdmitted;

  final WidgetBuilder builder;

  @override
  State<BudgetedRow> createState() => _BudgetedRowState();
}

class _BudgetedRowState extends State<BudgetedRow> with _WaitsForBackground, _WaitsForScrollEnd {
  bool _admitted = false;

  @override
  bool get stillPending => !_admitted && !widget.show;
  bool _retryScheduled = false;

  @override
  void didUpdateWidget(BudgetedRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.generation != oldWidget.generation) _admitted = false;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.show && !_admitted) {
      if (waitWhilePaused()) return const SizedBox.shrink();
      // Scrolling: the frames belong to what the scroll brings in, and the
      // row is told when it stops. At rest: the next frame may have a slot.
      if (waitWhileScrolling()) return const SizedBox.shrink();
      if (!CardInflationBudget.tryTake()) {
        _scheduleRetry();
        return const SizedBox.shrink();
      }
      widget.onAdmitted();
    }
    _admitted = true;
    return widget.builder(context);
  }

  void _scheduleRetry() {
    if (_retryScheduled) return;
    _retryScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _retryScheduled = false;
      if (mounted && !_admitted && !widget.show) setState(() {});
    });
  }
}

Widget _plainSkeleton() => const SkeletonMediaCard();
