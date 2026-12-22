import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/sheet_menu.dart';
import 'package:plezy/kinora/sheet_page.dart';
import 'package:plezy/widgets/bottom_sheet_header.dart';

void main() {
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  testWidgets('Kinora: title left, round close right, round back on a sub-page, no icon and no hairline', (
    tester,
  ) async {
    debugKinoraPhoneLayoutOverride = true;
    var closed = false;
    var back = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              BottomSheetHeader(title: 'Menu', icon: Symbols.filter_alt_rounded, onClose: () => closed = true),
              BottomSheetHeader(title: 'Page', onBack: () => back = true, onClose: () {}),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Symbols.filter_alt_rounded), findsNothing, reason: 'no leading icon');
    expect(find.byType(Divider), findsNothing);
    expect(find.byType(KSheetCloseButton), findsNWidgets(2));
    expect(tester.getTopLeft(find.text('Menu')).dx, 20);
    // The title is left of the close; the close is a 44 px target.
    final close = find.byType(KSheetCloseButton).first;
    expect(tester.getSize(close).width, greaterThanOrEqualTo(44));
    expect(tester.getCenter(close).dx, greaterThan(tester.getTopLeft(find.text('Menu')).dx));
    await tester.tap(close);
    expect(closed, isTrue);
    await tester.tap(find.byType(KSheetBackButton));
    expect(back, isTrue);
  });

  testWidgets('both headers are the same height', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              BottomSheetHeader(title: 'A', onClose: () {}),
              BottomSheetHeader(title: 'B', onBack: () {}, onClose: () {}),
            ],
          ),
        ),
      ),
    );
    final heights = tester
        .widgetList<BottomSheetHeader>(find.byType(BottomSheetHeader))
        .map((w) => tester.getSize(find.byWidget(w)).height)
        .toSet();
    expect(heights.length, 1);
  });

  testWidgets('back arrow aligns with regular leading icons', (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    var backPressed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              BottomSheetHeader(title: 'Back', onBack: () => backPressed = true),
              const BottomSheetHeader(title: 'Icon', icon: Symbols.filter_alt_rounded),
            ],
          ),
        ),
      ),
    );

    final backArrow = find.byWidgetPredicate((widget) => widget is Icon && widget.icon == Symbols.arrow_back_rounded);
    final regularIcon = find.byWidgetPredicate((widget) => widget is Icon && widget.icon == Symbols.filter_alt_rounded);

    expect(backArrow, findsOneWidget);
    expect(regularIcon, findsOneWidget);
    expect(tester.getTopLeft(backArrow).dx, tester.getTopLeft(regularIcon).dx);
    expect(tester.getTopLeft(find.text('Back')).dx, tester.getTopLeft(find.text('Icon')).dx);

    await tester.tapAt(tester.getCenter(backArrow) + const Offset(20, 0));
    expect(backPressed, isTrue);
  });

  testWidgets('back button hover highlight is centered on the arrow', (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BottomSheetHeader(title: 'Back', onBack: () {}),
        ),
      ),
    );

    final backArrow = find.byWidgetPredicate((widget) => widget is Icon && widget.icon == Symbols.arrow_back_rounded);
    // The circular hover/press highlight of an InkResponse is centered on its
    // reference box, so the box itself must be centered on the arrow glyph.
    final backTarget = find.byType(InkResponse);

    expect(backTarget, findsOneWidget);
    expect(tester.getCenter(backTarget), tester.getCenter(backArrow));
  });
}
