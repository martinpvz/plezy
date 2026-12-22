import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/shell/tab_stack.dart';

import '../test_helpers/frame_audit.dart';

/// A page that depends on `MediaQuery` the way live TV and the library
/// Scaffolds do, and counts its builds.
class _Page extends StatelessWidget {
  const _Page(this.log);
  final List<double> log;

  @override
  Widget build(BuildContext context) {
    log.add(MediaQuery.viewInsetsOf(context).bottom);
    return const SizedBox();
  }
}

void main() {
  testWidgets('a hidden tab is not rebuilt while the keyboard moves; the visible one still sees it', (tester) async {
    addTearDown(tester.view.reset);
    final first = <double>[], second = <double>[];
    Widget app(int index) => MaterialApp(
      home: KinoraFadeIndexedStack(index: index, children: [_Page(first), _Page(second)]),
    );
    await tester.pumpWidget(app(1));
    first.clear();
    second.clear();

    final cost = await auditFrames(() async {
      for (var i = 1; i <= 20; i++) {
        tester.view.viewInsets = FakeViewPadding(bottom: i * 10.0);
        await tester.pump(const Duration(milliseconds: 8));
      }
    });
    expect(first, isEmpty, reason: 'hidden tab rebuilt ${first.length} times; ${cost.buildCount} builds in all');
    expect(second.length, 20);
    expect(second.last, 200 / tester.view.devicePixelRatio);

    // Switching to the tab shows it with the real insets, and the fade keeps
    // painting the outgoing tab with the real insets too.
    await tester.pumpWidget(app(0));
    expect(first.last, 200 / tester.view.devicePixelRatio);
    expect(second.last, 200 / tester.view.devicePixelRatio);
    await tester.pumpAndSettle();
    second.clear();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(second, isEmpty);
    expect(first.last, 300 / tester.view.devicePixelRatio);
  });
}
