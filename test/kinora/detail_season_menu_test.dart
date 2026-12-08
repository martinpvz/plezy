import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_season_menu.dart';

/// The season menu opens below its header when the list fits there, and
/// upwards when the header sits low on the screen (page scrolled to the top).
void main() {
  Future<Rect> openAt(WidgetTester tester, Rect anchor) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    unawaited(showKSeasonMenu(ctx, anchor: anchor, labels: const ['Season 1', 'Season 2', 'Season 3'], selected: 0));
    await tester.pumpAndSettle();
    final first = tester.getRect(find.text('Season 1'));
    final last = tester.getRect(find.text('Season 3'));
    return Rect.fromLTRB(first.left, first.top, last.right, last.bottom);
  }

  testWidgets('opens below a header high on the screen', (tester) async {
    const anchor = Rect.fromLTWH(20, 200, 200, 40);
    final menu = await openAt(tester, anchor);
    expect(menu.top, greaterThan(anchor.bottom));
  });

  testWidgets('opens above a header low on the screen, fully visible', (tester) async {
    const anchor = Rect.fromLTWH(20, 700, 200, 40);
    final menu = await openAt(tester, anchor);
    expect(menu.bottom, lessThan(anchor.top));
    expect(menu.top, greaterThan(0));
  });
}
