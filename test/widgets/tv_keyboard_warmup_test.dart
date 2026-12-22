import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/idle_gate.dart';
import 'package:plezy/widgets/tv_virtual_keyboard.dart';

void main() {
  late KIdleGate gate;
  var calls = 0;

  setUp(() {
    gate = KIdleGate();
    calls = 0;
  });

  Future<TvKeyboardWarmUp> start(WidgetTester tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          ctx = c;
          return const SizedBox();
        },
      ),
    );
    final watch = TvKeyboardWarmUp.start(() => ctx, warm: (_) => calls++, gate: gate);
    addTearDown(watch.cancel);
    return watch;
  }

  testWidgets('is not run at the fixed 3 s mark any more when keys are being pressed', (tester) async {
    final watch = await start(tester);
    // A key every second for 20 s: never quiet for 2 s.
    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(calls, 0);
    watch.cancel();
  });

  testWidgets('runs once, after Home has been up 3 s and no key arrived for 2 s', (tester) async {
    await start(tester);
    await tester.pump(const Duration(milliseconds: 2500));
    expect(calls, 0, reason: 'too early');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(calls, 0, reason: 'a key was just pressed');
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 30));
    expect(calls, 1, reason: 'once');
  });

  testWidgets('waits while the app is busy (a scroll)', (tester) async {
    await start(tester);
    final owner = Object();
    gate.setBusy(owner, true);
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 0);
    gate.setBusy(owner, false);
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 1);
  });

  testWidgets('stops when cancelled or when the screen is gone', (tester) async {
    final watch = await start(tester);
    watch.cancel();
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 0);

    var alive = true;
    final other = TvKeyboardWarmUp.start(() => alive ? null : null, warm: (_) => calls++, gate: gate);
    addTearDown(other.cancel);
    alive = false;
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 0);
  });
}
