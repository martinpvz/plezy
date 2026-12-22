import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/tv_list.dart';

void main() {
  void wide(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget host(Widget child) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 1000, child: child),
      ),
    ),
  );

  testWidgets('the value sits at the right edge, not mid-row', (tester) async {
    wide(tester);
    await tester.pumpWidget(host(KTvListRow(label: 'Retraso', value: '45%', onSelect: () {})));
    // 1000 wide, 28 padding: the value ends at the padded edge.
    expect(tester.getTopRight(find.text('45%')).dx, closeTo(1000 - 28, 0.5));
  });

  testWidgets('a long value stops at 45 % of the row and the label stays', (tester) async {
    wide(tester);
    await tester.pumpWidget(host(KTvListRow(label: 'Desentrelazado', value: 'x' * 200, onSelect: () {})));
    expect(tester.getSize(find.text('x' * 200)).width, lessThanOrEqualTo(1000 * 0.45));
    expect(find.text('Desentrelazado'), findsOneWidget);
    expect(tester.getSize(find.text('Desentrelazado')).width, greaterThan(100));
  });

  testWidgets('focus does not grow the row inside a clipped group', (tester) async {
    wide(tester);
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      host(
        KTvListGroup(
          children: [KTvListRow(focusNode: node, label: 'Uno', onSelect: () {})],
        ),
      ),
    );
    final before = tester.getRect(find.text('Uno'));
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Uno')), before);
  });
}
