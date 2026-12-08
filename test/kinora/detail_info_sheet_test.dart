import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_info.dart';

/// Opening "MÁS" must not cost the engine a screen-sized target: nothing in
/// the sheet snapshots the page, and its close button reads no backdrop.
void main() {
  testWidgets('the info sheet holds no backdrop filter and no snapshot', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BackdropGroup(
            child: KDetailInfoSheet(title: 'Title', synopsis: 'Synopsis', closeLabel: 'Close', onClose: () {}),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(SnapshotWidget), findsNothing);
    expect(find.byTooltip('Close'), findsOneWidget);
  });
}
