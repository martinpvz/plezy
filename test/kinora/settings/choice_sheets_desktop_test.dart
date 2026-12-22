// ignore_for_file: unawaited_futures
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/dialogs.dart';

void main() {
  final cardFocus = FocusNode();
  late BuildContext ctx;
  final dialog = find.byKey(const ValueKey('kdesktop-dialog'));

  setUp(() => debugKinoraDesktopOverride = true);
  tearDown(() => debugKinoraDesktopOverride = null);

  Future<void> pump(WidgetTester tester, {bool keyboard = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      InputModeTracker(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.kinora),
          home: Scaffold(
            body: Builder(
              builder: (c) {
                ctx = c;
                return Focus(focusNode: cardFocus, autofocus: true, child: const Text('card'));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('desktop goes through the dialog for mouse and keyboard', (tester) async {
    await pump(tester);
    expect(useKinoraChoiceSheets(ctx), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // keyboard mode
    await tester.pump();
    expect(useKinoraChoiceSheets(ctx), isTrue);
    unawaited(showKConfirmSheet(ctx, title: 'T', message: 'M', confirmText: 'OK'));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    final rect = tester.getRect(dialog);
    expect(rect.width, 420);
    expect(rect.center.dx, 600);
    expect(rect.center.dy, closeTo(400, 1));
  });

  testWidgets('Enter confirms the main button', (tester) async {
    await pump(tester);
    bool? result;
    showConfirmDialog(ctx, title: 'T', message: 'M', confirmText: 'Sí').then((v) => result = v);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(dialog, findsNothing);
    expect(cardFocus.hasPrimaryFocus, isTrue);
  });

  testWidgets('a destructive action is red and Enter does not run it', (tester) async {
    await pump(tester);
    bool? result;
    showConfirmDialog(
      ctx,
      title: 'T',
      message: 'M',
      confirmText: 'Eliminar',
      isDestructive: true,
    ).then((v) => result = v);
    await tester.pumpAndSettle();
    final confirm = tester.widget<Container>(
      find.descendant(of: find.byKey(const ValueKey('kconfirm-confirm')), matching: find.byType(Container)).at(1),
    );
    expect((confirm.decoration! as BoxDecoration).color, const Color(0xFFFF453A));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(cardFocus.hasPrimaryFocus, isTrue);
  });

  testWidgets('Esc cancels and a click outside cancels', (tester) async {
    await pump(tester);
    bool? result;
    showConfirmDialog(ctx, title: 'T', message: 'M', confirmText: 'Sí').then((v) => result = v);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(dialog, findsNothing);

    result = null;
    showConfirmDialog(ctx, title: 'T', message: 'M', confirmText: 'Sí').then((v) => result = v);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('Tab stays inside the dialog', (tester) async {
    await pump(tester);
    showConfirmDialog(ctx, title: 'T', message: 'M', confirmText: 'Sí');
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(cardFocus.hasFocus, isFalse);
      final inside = find.ancestor(
        of: find.byWidget(FocusManager.instance.primaryFocus!.context!.widget),
        matching: dialog,
      );
      expect(inside, findsWidgets);
    }
  });

  testWidgets('a choice dialog: arrows move, Enter picks', (tester) async {
    await pump(tester);
    int? picked;
    showKChoiceSheet(
      ctx,
      title: 'Elegir',
      options: const [
        KChoiceOption(title: 'Uno'),
        KChoiceOption(title: 'Dos'),
        KChoiceOption(title: 'Tres'),
      ],
    ).then((v) => picked = v);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, 2);
  });

  testWidgets('a rename dialog: Enter in the field saves', (tester) async {
    await pump(tester);
    String? name;
    showTextInputDialog(
      ctx,
      title: 'Nombre',
      labelText: 'Nombre',
      hintText: 'x',
      initialValue: 'Lista',
    ).then((v) => name = v);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Mi lista');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(name, 'Mi lista');
  });

  testWidgets('long button labels go on two lines instead of running out of the dialog', (tester) async {
    await pump(tester);
    unawaited(
      showKConfirmSheet(
        ctx,
        title: 'T',
        message: 'M',
        confirmText: 'Eliminar también',
        cancelText: 'Conservar archivo',
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final frame = tester.getRect(dialog);
    final confirm = tester.getRect(find.byKey(const ValueKey('kconfirm-confirm')));
    final cancel = tester.getRect(find.byKey(const ValueKey('kconfirm-cancel')));
    expect(frame.contains(confirm.topLeft) && frame.contains(confirm.bottomRight), isTrue);
    expect(frame.contains(cancel.topLeft) && frame.contains(cancel.bottomRight), isTrue);
    expect(confirm.top, greaterThan(cancel.bottom - 1));
    expect(confirm.width, lessThan(frame.width - 48), reason: 'a capsule keeps the width of its label');
  });

  testWidgets('a rename dialog has a Cancel that closes it without saving', (tester) async {
    await pump(tester);
    var done = false;
    String? result;
    unawaited(
      showTextInputDialog(ctx, title: 'Nombre', labelText: 'Nombre', hintText: 'Lista').then((value) {
        result = value;
        done = true;
      }),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Otra');
    await tester.tap(find.byKey(const ValueKey('kform-cancel')));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(result, isNull);
    expect(dialog, findsNothing);
  });

  testWidgets('phones keep the bottom sheet', (tester) async {
    debugKinoraDesktopOverride = false;
    await pump(tester);
    showKConfirmSheet(ctx, title: 'T', message: 'M', confirmText: 'OK');
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });
}
