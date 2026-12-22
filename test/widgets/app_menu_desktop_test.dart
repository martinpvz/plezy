// ignore_for_file: unawaited_futures
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/app_menu.dart';

void main() {
  setUp(() => debugKinoraDesktopOverride = true);
  tearDown(() => debugKinoraDesktopOverride = null);

  final glass = find.byKey(const ValueKey('app-menu-glass'));
  String? picked;
  var done = false;
  final cardFocus = FocusNode();

  Future<void> open(WidgetTester tester, Offset at, {bool keyboard = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 700);
    addTearDown(tester.view.reset);
    picked = null;
    done = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.kinora),
        home: Scaffold(
          body: Center(
            child: Focus(focusNode: cardFocus, autofocus: true, child: const Text('card')),
          ),
        ),
      ),
    );
    final context = tester.element(find.text('card'));
    // Desktop never gets the phone's sheet, whatever the theme's platform.
    showAdaptiveAppMenu<String>(
      context,
      position: at,
      focusFirstItem: keyboard,
      entries: [
        const AppMenuItem(value: 'a', label: 'Marcar como visto'),
        const AppMenuItem(value: 'b', label: 'Calificar'),
        const AppMenuDivider(),
        const AppMenuItem(value: 'del', label: 'Eliminar', destructive: true),
      ],
    ).then((v) {
      picked = v;
      done = true;
    });
    await tester.pumpAndSettle();
  }

  testWidgets('opens at the pointer, as a glass menu of 38 px rows', (tester) async {
    await open(tester, const Offset(300, 200));
    expect(glass, findsOneWidget);
    final rect = tester.getRect(glass);
    expect(rect.topLeft, const Offset(300, 200));
    expect(rect.width, inInclusiveRange(280, 320));
    expect(tester.getSize(find.text('Calificar')).height, lessThan(38));
    final row = tester.getRect(
      find.ancestor(of: find.text('Calificar'), matching: find.byType(AnimatedContainer)).first,
    );
    expect(row.height, 38);
  });

  testWidgets('stays inside the window near every edge', (tester) async {
    for (final at in const [Offset(990, 690), Offset(5, 5), Offset(995, 5), Offset(5, 695)]) {
      await open(tester, at);
      final rect = tester.getRect(glass);
      expect(rect.left, greaterThanOrEqualTo(0), reason: '$at');
      expect(rect.top, greaterThanOrEqualTo(0), reason: '$at');
      expect(rect.right, lessThanOrEqualTo(1000), reason: '$at');
      expect(rect.bottom, lessThanOrEqualTo(700), reason: '$at');
      if (at.dx > 500) expect(rect.right, lessThanOrEqualTo(at.dx), reason: 'flips to the pointer\'s left: $at');
      if (at.dy > 350) expect(rect.bottom, lessThanOrEqualTo(at.dy), reason: 'flips above the pointer: $at');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Esc closes it and the focus goes back to the card', (tester) async {
    await open(tester, const Offset(300, 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
    expect(done, isTrue);
    expect(picked, isNull);
    expect(cardFocus.hasPrimaryFocus, isTrue);
  });

  testWidgets('a click outside closes it', (tester) async {
    await open(tester, const Offset(300, 200));
    await tester.tapAt(const Offset(900, 600));
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
    expect(done, isTrue);
    expect(picked, isNull);
  });

  testWidgets('a right click outside closes it', (tester) async {
    await open(tester, const Offset(300, 200));
    await tester.tapAt(const Offset(900, 600), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(glass, findsNothing);
  });

  testWidgets('the keyboard: first row focused, arrows move, Enter picks', (tester) async {
    await open(tester, const Offset(300, 200), keyboard: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, 'b');
  });

  testWidgets('opened with the mouse, an arrow key takes the first row', (tester) async {
    await open(tester, const Offset(300, 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, 'a');
  });

  testWidgets('a click on a row picks it', (tester) async {
    await open(tester, const Offset(300, 200));
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(picked, 'del');
  });

  testWidgets('a destructive row is red', (tester) async {
    await open(tester, const Offset(300, 200));
    final style = tester.widget<DefaultTextStyle>(
      find.ancestor(of: find.text('Eliminar'), matching: find.byType(DefaultTextStyle)).first,
    );
    expect(style.style.color, const Color(0xFFFF453A));
  });
}
