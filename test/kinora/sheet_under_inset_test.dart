import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/sheet_page.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

void main() {
  Future<double> sheetListBottom(WidgetTester tester, {required bool under, required double inset}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(bottom: inset);
    tester.view.viewPadding = FakeViewPadding(bottom: inset);
    addTearDown(tester.view.reset);
    late BuildContext host;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: OverlaySheetHost(
          child: Scaffold(
            body: Builder(
              builder: (context) {
                host = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    unawaited(
      OverlaySheetController.of(host).show<void>(
        scrollsUnderInset: under,
        builder: (_) => KSheetPage(
          title: 'Sheet',
          child: Column(children: [for (var i = 0; i < 40; i++) SizedBox(height: 50, child: Text('Row $i'))]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = find.descendant(of: find.byType(KSheetPage), matching: find.byType(SingleChildScrollView));
    final bottom = tester.getBottomLeft(scroll).dy;
    // Scrolled to the end, the last row clears the inset in both cases.
    await tester.drag(scroll, const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('Row 39')).dy, lessThanOrEqualTo(844 - inset));
    return bottom;
  }

  testWidgets('an opted-in sheet scrolls under the home indicator', (tester) async {
    expect(await sheetListBottom(tester, under: true, inset: 34), 844);
  });

  testWidgets('a sheet that did not opt in stays above it', (tester) async {
    expect(await sheetListBottom(tester, under: false, inset: 34), 810);
  });

  testWidgets('no inset: both end at the screen edge', (tester) async {
    expect(await sheetListBottom(tester, under: true, inset: 0), 844);
    expect(await sheetListBottom(tester, under: false, inset: 0), 844);
  });
}
