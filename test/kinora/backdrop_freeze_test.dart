import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/sheet.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

void main() {
  BackdropFilter filter(WidgetTester tester) => tester.widget(find.byType(BackdropFilter));

  testWidgets('glass stops reading its backdrop while a hosted sheet is open and comes back after it', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: GlassSurface(child: SizedBox(width: 120, height: 44))),
      ),
    );
    expect(filter(tester).enabled, isTrue);

    OverlaySheetController.openSheetCount.value++;
    await tester.pump();
    expect(filter(tester).enabled, isFalse);

    OverlaySheetController.openSheetCount.value--;
    await tester.pump();
    expect(filter(tester).enabled, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('a KSheet route freezes the page behind it from push to the end of its close', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Center(child: GlassSurface(child: SizedBox(width: 120, height: 44))),
      ),
    );
    expect(filter(tester).enabled, isTrue);

    unawaited(showKSheet<void>(navigatorKey.currentContext!, builder: (_) => const SizedBox(height: 200)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(filter(tester).enabled, isFalse);
    await tester.pumpAndSettle();
    expect(filter(tester).enabled, isFalse, reason: 'frozen for as long as the sheet is open');

    navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(filter(tester).enabled, isFalse, reason: 'and while it closes');
    await tester.pumpAndSettle();
    expect(filter(tester).enabled, isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
