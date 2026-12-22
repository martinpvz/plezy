import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

void main() {
  testWidgets('touching a hosted sheet while it leaves does not strand it on screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext host;
    final before = OverlaySheetController.openSheetCount.value;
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
    var done = false;
    unawaited(
      OverlaySheetController.of(host)
          .show<void>(
            builder: (_) => const SizedBox(height: 420, child: Center(child: Text('Sheet'))),
          )
          .then((_) => done = true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sheet'), findsOneWidget);

    // Flick it away...
    await tester.fling(find.text('Sheet'), const Offset(0, 60), 900);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    // ...and swipe down on it once more while it is still leaving.
    final gesture = await tester.startGesture(const Offset(195, 800));
    await gesture.moveBy(const Offset(0, 25), timeStamp: const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, 5), timeStamp: const Duration(milliseconds: 32));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up(timeStamp: const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    // The exit must finish by itself: no stuck sheet, no dead scrim.
    expect(find.text('Sheet'), findsNothing);
    expect(done, isTrue);
    expect(OverlaySheetController.openSheetCount.value, before);
  });
}
