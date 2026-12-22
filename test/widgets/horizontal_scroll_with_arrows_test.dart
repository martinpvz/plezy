import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/horizontal_scroll_with_arrows.dart';

void main() {
  setUp(() {
    PlatformDetector.debugSetIsDesktopOSOverride(true);
    debugKinoraDesktopOverride = true;
  });
  tearDown(() {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    debugKinoraDesktopOverride = null;
  });

  Future<void> pumpRow(WidgetTester tester, {double startInset = 0, double? artworkCenter}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 200,
              child: HorizontalScrollWithArrows(
                startInset: startInset,
                artworkCenter: artworkCenter,
                builder: (controller) => ListView.builder(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  itemCount: 20,
                  itemBuilder: (_, i) => SizedBox(width: 150, child: Text('card $i')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('desktop: the back arrow sits clear of the start inset, centred on the artwork', (tester) async {
    await pumpRow(tester, startInset: 256, artworkCenter: 70);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 300));
    await mouse.moveTo(const Offset(600, 100));
    await tester.pumpAndSettle();
    // At rest there is nothing to go back to; go forward once.
    await tester.tap(find.byIcon(Symbols.chevron_right_rounded));
    await tester.pumpAndSettle();
    await mouse.moveTo(const Offset(601, 101));
    await tester.pumpAndSettle();

    final left = tester.getRect(find.byIcon(Symbols.chevron_left_rounded));
    final right = tester.getRect(find.byIcon(Symbols.chevron_right_rounded));
    expect(left.left, greaterThanOrEqualTo(256));
    expect(left.center.dy, 70);
    expect(right.center.dy, 70);
    expect(right.right, lessThanOrEqualTo(1000));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: find.byIcon(Symbols.chevron_left_rounded), matching: find.byType(AnimatedOpacity)).first,
          )
          .opacity,
      1,
    );
    // Clicking it goes back.
    await tester.tap(find.byIcon(Symbols.chevron_left_rounded));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, 0);
  });

  testWidgets('without an artwork centre the arrows are centred in the row', (tester) async {
    await pumpRow(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 300));
    await mouse.moveTo(const Offset(600, 100));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byIcon(Symbols.chevron_right_rounded)).center.dy, 100);
  });
}
