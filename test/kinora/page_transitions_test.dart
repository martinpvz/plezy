import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/page_transitions.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            for (final platform in TargetPlatform.values) platform: const KinoraPageTransitionsBuilder(),
          },
        ),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          key: const ValueKey('home'),
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                    key: const ValueKey('settings'),
                    body: Center(
                      child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('back')),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );

  bool snapshotting(WidgetTester tester, String page) => tester
      .widget<SnapshotWidget>(
        find
            .ancestor(
              of: find.byKey(ValueKey(page), skipOffstage: false),
              matching: find.byType(SnapshotWidget, skipOffstage: false),
            )
            .first,
      )
      .controller
      .allowSnapshotting;

  testWidgets('the page underneath slides as a texture; the incoming page stays live', (tester) async {
    await pumpApp(tester);
    expect(snapshotting(tester, 'home'), isFalse);

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(snapshotting(tester, 'home'), isTrue);
    expect(snapshotting(tester, 'settings'), isFalse);
    expect(tester.getTopLeft(find.byKey(const ValueKey('settings'))).dx, greaterThan(0), reason: 'iOS slide');

    await tester.pumpAndSettle();
    expect(snapshotting(tester, 'home'), isFalse);
    expect(snapshotting(tester, 'settings'), isFalse);

    await tester.tap(find.text('back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(snapshotting(tester, 'home'), isTrue);
    expect(snapshotting(tester, 'settings'), isFalse);
    await tester.pumpAndSettle();
    expect(snapshotting(tester, 'home'), isFalse);
    expect(find.byKey(const ValueKey('settings')), findsNothing);
  });

  testWidgets('touching the page underneath while the one above leaves shows it live at once', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('settings')), findsOneWidget, reason: 'still leaving');
    expect(snapshotting(tester, 'home'), isTrue);

    final gesture = await tester.startGesture(const Offset(20, 500));
    await tester.pump(const Duration(milliseconds: 16));
    expect(snapshotting(tester, 'home'), isFalse);
    await gesture.up();
    await tester.pumpAndSettle();

    // The next push snapshots again.
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(snapshotting(tester, 'home'), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion: nothing is snapshotted', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester);
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(snapshotting(tester, 'home'), isFalse);
    await tester.pumpAndSettle();
  });
}
