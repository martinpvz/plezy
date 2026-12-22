import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/sheet.dart';
import 'package:plezy/utils/dialogs.dart';

void main() {
  // Opening a sheet from a page's own context must not rebuild the page: that build would land on the first
  // frame of the sheet's animation.
  testWidgets('opening and closing a sheet does not rebuild the page that opened it', (tester) async {
    var builds = 0;
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            builds++;
            page = context;
            return const Scaffold(body: Text('Page'));
          },
        ),
      ),
    );
    expect(builds, 1);

    final result = showKSheet<void>(page, builder: (_) => const SizedBox(height: 200, child: Text('Sheet')));
    await tester.pumpAndSettle();
    expect(find.text('Sheet'), findsOneWidget);
    expect(builds, 1);

    dismissDialogsOwnedBy(ModalRoute.of(tester.element(find.text('Page')))!);
    await tester.pumpAndSettle();
    await result;
    expect(find.text('Sheet'), findsNothing);
    expect(builds, 1);
  });
}
