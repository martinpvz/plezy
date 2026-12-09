import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/backdrop_freeze.dart';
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

  int backdropLayers(WidgetTester tester) => tester.layers.whereType<BackdropFilterLayer>().length;

  testWidgets('while frozen exactly one keep-alive backdrop filter is in the frame', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: BackdropGroup(
          child: const KBackdropFreezeKeep(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlassSurface(child: SizedBox(width: 120, height: 44)),
                  GlassSurface(child: SizedBox(width: 120, height: 44)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(backdropLayers(tester), 2, reason: 'the two glass surfaces; the keep is off');

    OverlaySheetController.openSheetCount.value++;
    await tester.pump();
    await tester.pump();
    expect(backdropLayers(tester), 1, reason: 'glass dropped its filters; one keeps the target alive');

    OverlaySheetController.openSheetCount.value--;
    await tester.pump();
    await tester.pump();
    expect(backdropLayers(tester), 2);
    await tester.pumpAndSettle();
  });

  testWidgets('glass inside a sheet keeps its blur while the page under it is frozen', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Center(
          child: GlassSurface(key: Key('page'), child: SizedBox(width: 120, height: 44)),
        ),
      ),
    );
    unawaited(
      showKSheet<void>(
        navigatorKey.currentContext!,
        builder: (_) => const SizedBox(
          height: 200,
          child: GlassSurface(key: Key('inside'), child: SizedBox(height: 44)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    bool enabled(String key) => tester
        .widget<BackdropFilter>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(BackdropFilter)))
        .enabled;
    expect(enabled('page'), isFalse);
    expect(enabled('inside'), isTrue);
  });
}
