import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/card_inflation_budget.dart';
import 'package:plezy/widgets/sliver_child_memo.dart';

class _UpgradeHost extends StatefulWidget {
  const _UpgradeHost();

  @override
  State<_UpgradeHost> createState() => _UpgradeHostState();
}

class _UpgradeHostState extends State<_UpgradeHost> with SkeletonUpgradeScheduler {
  int builds = 0;
  int pendingSkeletons = 2;

  @override
  Widget build(BuildContext context) {
    builds++;
    if (pendingSkeletons > 0) {
      pendingSkeletons--;
      scheduleSkeletonUpgrade();
    }
    return const SizedBox();
  }
}

class _Card extends StatelessWidget {
  const _Card();

  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// A 100px-per-item list whose cards go through [realizeBudgeted]. With a
/// 600px test viewport and no cache extent exactly six items are realized
/// per screen, so a 300px scroll lets three fresh items enter.
class _BudgetedList extends StatefulWidget {
  const _BudgetedList({
    required this.controller,
    required this.keyboardMode,
    this.probeOnScreen = false,
    this.keepReplacedCards = false,
  });

  /// Cells handed a new item keep the card they showed until the new one is
  /// built (`swapEpoch`).
  final bool keepReplacedCards;

  final ScrollController controller;
  final bool keyboardMode;

  /// Passes an [realizeBudgeted] `isOnScreen` probe and a 200px cache extent,
  /// so items 6 and 7 are realized off screen below the viewport.
  final bool probeOnScreen;

  @override
  State<_BudgetedList> createState() => _BudgetedListState();
}

class _BudgetedListState extends State<_BudgetedList> with SkeletonUpgradeScheduler {
  final List<Object> _items = List.generate(30, (_) => Object());
  final SliverChildMemo<Object> _memo = SliverChildMemo<Object>();
  int cardBuilds = 0;
  int skeletonBuilds = 0;
  int listBuilds = 0;

  /// New data for the cell at [index], as a refresh landing would hand it.
  void replaceItem(int index) => setState(() => _items[index] = Object());

  @override
  Widget build(BuildContext context) {
    listBuilds++;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ListView.builder(
        controller: widget.controller,
        scrollCacheExtent: ScrollCacheExtent.pixels(widget.probeOnScreen ? 200 : 0),
        itemExtent: 100,
        itemCount: _items.length,
        itemBuilder: (context, index) => realizeBudgeted(
          _memo,
          context,
          index,
          _items[index],
          epoch: 0,
          keyboardMode: widget.keyboardMode,
          swapEpoch: widget.keepReplacedCards ? 0 : null,
          isOnScreen: widget.probeOnScreen
              ? () => index * 100 < widget.controller.offset + 600 && (index + 1) * 100 > widget.controller.offset
              : null,
          build: () {
            cardBuilds++;
            return const _Card();
          },
          skeleton: () {
            skeletonBuilds++;
            return const _Skeleton();
          },
        ),
      ),
    );
  }
}

void _exhaustBudget() {
  while (CardInflationBudget.tryTake()) {}
}

void main() {
  setUp(CardInflationBudget.reset);

  testWidgets('budget grants maxPerFrame slots and resets on the next frame', (tester) async {
    await tester.pumpWidget(const SizedBox());

    for (var i = 0; i < CardInflationBudget.maxPerFrame; i++) {
      expect(CardInflationBudget.tryTake(), isTrue);
    }
    expect(CardInflationBudget.tryTake(), isFalse);

    // In production tryTake only runs during builds, where a frame is in
    // flight; here the takes happened between frames, so schedule one for
    // the post-frame reset to ride on.
    tester.binding.scheduleFrame();
    await tester.pump();

    expect(CardInflationBudget.tryTake(), isTrue);
  });

  testWidgets('skeleton upgrade chain re-arms per frame and stops when drained', (tester) async {
    await tester.pumpWidget(const _UpgradeHost());
    final state = tester.state<_UpgradeHostState>(find.byType(_UpgradeHost));
    expect(state.builds, 1);

    // Each pump runs the post-frame setState, upgrading one pending skeleton.
    await tester.pump();
    expect(state.builds, 2);
    await tester.pump();
    expect(state.builds, 3);

    // Drained: no reschedule, no further rebuilds.
    await tester.pump();
    expect(state.builds, 3);
  });

  group('realizeBudgeted', () {
    Future<_BudgetedListState> pumpList(
      WidgetTester tester,
      ScrollController controller, {
      bool keyboardMode = false,
      bool probeOnScreen = false,
      bool keepReplacedCards = false,
    }) async {
      await tester.pumpWidget(
        _BudgetedList(
          controller: controller,
          keyboardMode: keyboardMode,
          probeOnScreen: probeOnScreen,
          keepReplacedCards: keepReplacedCards,
        ),
      );
      return tester.state<_BudgetedListState>(find.byType(_BudgetedList));
    }

    /// Advances a 600px scroll animation to its midpoint (300px) with the
    /// frame budget already spent, so the three items entering the viewport
    /// are built while the scrollable still reports itself as scrolling.
    Future<void> scrollMidAnimationWithSpentBudget(WidgetTester tester, ScrollController controller) async {
      unawaited(controller.animateTo(600, duration: const Duration(milliseconds: 100), curve: Curves.linear));
      await tester.pump();
      _exhaustBudget();
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.offset, 300);
    }

    testWidgets('ignores a spent budget when nothing is scrolling', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      _exhaustBudget();

      final state = await pumpList(tester, controller);

      expect(state.cardBuilds, 6);
      expect(state.skeletonBuilds, 0);
    });

    testWidgets('emits skeletons for fresh items entering during a scroll, then upgrades them', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final state = await pumpList(tester, controller);
      state.cardBuilds = 0;

      await scrollMidAnimationWithSpentBudget(tester, controller);
      expect(state.skeletonBuilds, 3);
      expect(state.cardBuilds, 0);
      expect(find.byType(_Skeleton), findsNWidgets(3));

      // The upgrade chain realizes every skeleton once the scroll settles;
      // indices 6..11 end up on screen, each built as a card exactly once.
      await tester.pumpAndSettle();
      expect(find.byType(_Skeleton), findsNothing);
      expect(find.byType(_Card), findsNWidgets(6));
      expect(state.cardBuilds, 6);
    });

    testWidgets('the cells upgrade themselves: the list is not rebuilt for them', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final state = await pumpList(tester, controller);
      await scrollMidAnimationWithSpentBudget(tester, controller);
      expect(find.byType(_Skeleton), findsNWidgets(3));
      state.listBuilds = 0;

      await tester.pumpAndSettle();
      expect(find.byType(_Skeleton), findsNothing);
      expect(state.listBuilds, 0);
    });

    testWidgets('a cell handed a new item mid-scroll keeps its card until its slot comes', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final state = await pumpList(tester, controller, keepReplacedCards: true);
      expect(state.cardBuilds, 6);

      // Scrolling, budget spent, and items 4 and 5 (on screen throughout) are
      // replaced, as when a refresh lands while the list is still moving.
      unawaited(controller.animateTo(200, duration: const Duration(milliseconds: 100), curve: Curves.linear));
      await tester.pump();
      state
        ..replaceItem(4)
        ..replaceItem(5);
      _exhaustBudget();
      await tester.pump(const Duration(milliseconds: 10));
      expect(state.cardBuilds, 6, reason: 'no slot this frame');
      // The only placeholder is the cell the scroll brought in; the two
      // replaced cells still show the cards they had.
      expect(find.byType(_Skeleton), findsOneWidget);
      expect(find.byType(_Card), findsNWidgets(6));

      await tester.pumpAndSettle();
      expect(find.byType(_Skeleton), findsNothing);
      // 4 and 5 once more each, plus the two cells the 200px brought in.
      expect(state.cardBuilds, 10);
    });

    testWidgets('keyboard mode without an on-screen probe never budgets', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final state = await pumpList(tester, controller, keyboardMode: true);
      state.cardBuilds = 0;

      await scrollMidAnimationWithSpentBudget(tester, controller);
      expect(state.skeletonBuilds, 0);
      expect(state.cardBuilds, 3);
      expect(find.byType(_Skeleton), findsNothing);
    });

    testWidgets('keyboard mode spreads off-screen cells over frames and builds on-screen ones at once', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      _exhaustBudget();

      final state = await pumpList(tester, controller, keyboardMode: true, probeOnScreen: true);

      // The six on-screen items ignore the spent budget; the two in the cache
      // extent wait for a slot each, one per frame.
      expect(find.byType(_Card), findsNWidgets(6));
      expect(find.byType(_Skeleton, skipOffstage: false), findsNWidgets(2));
      await tester.pump();
      expect(find.byType(_Skeleton, skipOffstage: false), findsOneWidget);
      await tester.pump();
      expect(find.byType(_Skeleton, skipOffstage: false), findsNothing);
      expect(state.cardBuilds, 8);
    });

    testWidgets('a deferred keyboard-mode cell that scrolls on screen builds without waiting for a slot', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      _exhaustBudget();
      final state = await pumpList(tester, controller, keyboardMode: true, probeOnScreen: true);
      expect(find.byType(_Skeleton, skipOffstage: false), findsNWidgets(2));

      controller.jumpTo(200);
      _exhaustBudget();
      await tester.pump();

      // Items 6 and 7 are now on screen and built despite the spent budget;
      // 8 and 9 entered the cache extent and wait in their place.
      expect(find.byType(_Card), findsNWidgets(6));
      expect(find.byType(_Skeleton, skipOffstage: false), findsNWidgets(2));
      expect(state.cardBuilds, 8);
    });
  });
  testWidgets('BudgetedRow: rows out of sight go in one a frame at rest, not at all while held back', (tester) async {
    final shown = ValueNotifier<bool>(false);
    addTearDown(shown.dispose);
    final owner = Object();
    addTearDown(() => CardInflationBudget.background.setHeld(owner, false));
    var admitted = 0;
    Widget rows() => Directionality(
      textDirection: TextDirection.ltr,
      child: ValueListenableBuilder<bool>(
        valueListenable: shown,
        builder: (context, show, _) => Column(
          children: [
            for (var i = 0; i < 4; i++)
              BudgetedRow(
                // The first row is in sight from the start, the last comes into sight.
                show: i == 0 || (i == 3 && show),
                generation: 0,
                onAdmitted: () => admitted++,
                builder: (context) => const _Card(),
              ),
          ],
        ),
      ),
    );

    CardInflationBudget.background.setHeld(owner, true);
    await tester.pumpWidget(rows());
    expect(find.byType(_Card), findsOneWidget, reason: 'a row in sight is built whatever the budget');
    await tester.pump();
    await tester.pump();
    expect(find.byType(_Card), findsOneWidget, reason: 'held back: nothing goes in');
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'and nothing asks for frames meanwhile');

    // Coming into sight does not wait for anything.
    shown.value = true;
    await tester.pump();
    expect(find.byType(_Card), findsNWidgets(2));
    expect(admitted, 0);

    CardInflationBudget.background.setHeld(owner, false);
    await tester.pump(); // the frame the hold ended in
    expect(find.byType(_Card), findsNWidgets(2));
    await tester.pump();
    expect(find.byType(_Card), findsNWidgets(3));
    await tester.pump();
    expect(find.byType(_Card), findsNWidgets(4));
    expect(admitted, 2);
  });

  group('while a scroll is on', () {
    /// Counts the rebuilds of [T] until the returned callback is called.
    (int Function() count, VoidCallback stop) countRebuilds<T extends Widget>() {
      var n = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is T) n++;
      };
      return (() => n, () => debugOnRebuildDirtyWidget = null);
    }

    /// A vertical list whose pending rows or cards start waiting on the
    /// scroll: held back until a drag is under way, then let go.
    Future<TestGesture> dragWithPending(WidgetTester tester, List<Widget> pending) async {
      final owner = Object();
      CardInflationBudget.background.setHeld(owner, true);
      addTearDown(() => CardInflationBudget.background.setHeld(owner, false));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(child: Column(children: [const SizedBox(height: 2000), ...pending])),
        ),
      );
      expect(find.byType(_Card, skipOffstage: false), findsNothing);

      final gesture = await tester.startGesture(const Offset(300, 300));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      CardInflationBudget.background.setHeld(owner, false);
      await tester.pump(); // the frame the hold ended in
      await tester.pump(); // each asks once, and finds the list moving
      return gesture;
    }

    testWidgets('BudgetedRow: pending rows are not rebuilt each frame, and go in once it stops', (tester) async {
      var admitted = 0;
      final gesture = await dragWithPending(tester, [
        for (var i = 0; i < 3; i++)
          BudgetedRow(show: false, generation: 0, onAdmitted: () => admitted++, builder: (context) => const _Card()),
      ]);
      final (rebuilds, stop) = countRebuilds<BudgetedRow>();
      addTearDown(stop);

      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(rebuilds(), 0, reason: 'nothing asks again on every frame of the scroll');
      expect(admitted, 0);
      // A finger resting mid-drag: the list is still "scrolling", and nobody
      // keeps the app drawing frames.
      await tester.pump(const Duration(milliseconds: 8));
      expect(tester.binding.hasScheduledFrame, isFalse);

      await gesture.up();
      await tester.pumpAndSettle();
      stop();
      expect(admitted, 3);
      expect(find.byType(_Card, skipOffstage: false), findsNWidgets(3));
      // One rebuild when the scroll stops, then one a frame for a slot.
      expect(rebuilds(), 3 + 2 + 1);
    });

    testWidgets('BudgetedCard: a far card waits for the scroll to stop without rebuilding', (tester) async {
      final gesture = await dragWithPending(tester, [
        for (var i = 0; i < 3; i++)
          BudgetedCard.whileScrolling(
            far: () => true,
            placeholderBuilder: () => const _Skeleton(),
            builder: (context) => const _Card(),
          ),
      ]);
      final (rebuilds, stop) = countRebuilds<BudgetedCard>();
      addTearDown(stop);

      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(rebuilds(), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byType(_Card, skipOffstage: false), findsNothing);

      await gesture.up();
      await tester.pumpAndSettle();
      stop();
      expect(find.byType(_Card, skipOffstage: false), findsNWidgets(3));
      expect(find.byType(_Skeleton, skipOffstage: false), findsNothing);
    });

    testWidgets('BudgetedCard: a card that stops being far mid-scroll takes a slot then', (tester) async {
      var far = true;
      final farChanged = ChangeNotifier();
      addTearDown(farChanged.dispose);
      final gesture = await dragWithPending(tester, [
        for (var i = 0; i < 2; i++)
          BudgetedCard.whileScrolling(
            far: () => far,
            farChanged: farChanged,
            placeholderBuilder: () => const _Skeleton(),
            builder: (context) => const _Card(),
          ),
      ]);
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 8));
      expect(find.byType(_Card, skipOffstage: false), findsNothing);

      far = false;
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      farChanged.notifyListeners();
      // Still dragging: one card a frame, as for any card the scroll brings in.
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 8));
      expect(find.byType(_Card, skipOffstage: false), findsOneWidget);
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 8));
      expect(find.byType(_Card, skipOffstage: false), findsNWidgets(2));

      await gesture.up();
      await tester.pumpAndSettle();
    });
  });
}
