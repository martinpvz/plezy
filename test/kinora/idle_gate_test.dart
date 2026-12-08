import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/idle_gate.dart';
import 'package:plezy/widgets/card_inflation_budget.dart';

void main() {
  late KIdleGate gate;

  setUp(() => gate = KIdleGate());

  Widget list() => Directionality(
    textDirection: TextDirection.ltr,
    child: KIdleGateScope(
      gate: gate,
      child: ListView.builder(itemExtent: 100, itemBuilder: (context, index) => Text('$index')),
    ),
  );

  /// Whether [future] has completed, as of now.
  bool Function() tracker(Future<void> future) {
    var done = false;
    future.then((_) => done = true);
    return () => done;
  }

  testWidgets('idle: nothing waits', (tester) async {
    await tester.pumpWidget(list());
    expect(gate.busy, isFalse);
    final done = tracker(gate.whenIdle());
    await tester.pump();
    expect(done(), isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('busy from the first pixel of a drag until the fling has stopped and settled', (tester) async {
    await tester.pumpWidget(list());
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(gate.busy, isTrue);
    final done = tracker(gate.whenIdle());

    // A finger resting on the screen mid-drag is still a scroll.
    await tester.pump(const Duration(seconds: 2));
    expect(gate.busy, isTrue);
    expect(done(), isFalse);

    await gesture.up();
    await tester.pump();
    expect(gate.busy, isFalse);

    // Flung before that has settled: busy for as long as the list moves.
    await tester.fling(find.byType(ListView), const Offset(0, -300), 3000);
    await tester.pump(const Duration(milliseconds: 100));
    expect(gate.busy, isTrue);
    expect(done(), isFalse);

    await tester.pumpAndSettle();
    expect(gate.busy, isFalse);
    expect(done(), isFalse, reason: 'not yet: the next fling may be a moment away');
    await tester.pump(gate.settle + gate.poll);
    expect(done(), isTrue);
  });

  testWidgets('a scroll that starts and ends between two looks still starts the settle time over', (tester) async {
    await tester.pumpWidget(list());
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    final done = tracker(gate.whenIdle());
    await gesture.up();
    await tester.pump();
    expect(gate.busy, isFalse);
    await tester.pump(const Duration(milliseconds: 150));

    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pump();
    expect(gate.busy, isFalse);
    await tester.pump(const Duration(milliseconds: 250));
    expect(done(), isFalse, reason: '400 ms after the first scroll, 250 after the second');
    await tester.pump(const Duration(milliseconds: 100));
    expect(done(), isTrue);
  });

  testWidgets('a scrollable that leaves the tree mid-scroll does not keep the gate shut', (tester) async {
    await tester.pumpWidget(list());
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(gate.busy, isTrue);

    await tester.pumpWidget(const SizedBox());
    expect(gate.busy, isFalse);
    await gesture.up();
  });

  testWidgets('busy while a page flies in or out, and while someone holds it', (tester) async {
    final route = Object();
    CardInflationBudget.background.setHeld(route, true);
    addTearDown(() => CardInflationBudget.background.setHeld(route, false));
    expect(gate.busy, isTrue);
    final done = tracker(gate.whenIdle());
    await tester.pump(const Duration(seconds: 1));
    expect(done(), isFalse);

    CardInflationBudget.background.setHeld(route, false);
    final owner = Object();
    gate.setBusy(owner, true);
    await tester.pump(const Duration(seconds: 1));
    expect(done(), isFalse);

    gate.setBusy(owner, false);
    await tester.pump(gate.settle + gate.poll);
    expect(done(), isTrue);
  });
}
