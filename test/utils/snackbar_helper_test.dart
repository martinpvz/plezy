import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/utils/snackbar_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  Future<BuildContext> pump(WidgetTester tester, {required Size size}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return context;
  }

  SnackBar shown(WidgetTester tester) => tester.widget<SnackBar>(find.byType(SnackBar));

  testWidgets('phone: a dark pill with a status icon, not a red or green block', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    final context = await pump(tester, size: const Size(412, 915));
    showErrorSnackBar(context, 'No se pudo');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final bar = shown(tester);
    expect(bar.backgroundColor, const Color(0xFF2C2C2E));
    expect(bar.behavior, SnackBarBehavior.floating);
    expect(bar.width, isNull);
    expect(find.byIcon(Icons.error), findsNothing);
    expect(find.text('No se pudo'), findsOneWidget);
    final style = DefaultTextStyle.of(tester.element(find.text('No se pudo'))).style;
    expect(style.fontFamily, 'Inter');
    expect(style.fontSize, 14);
  });

  testWidgets('tablet: the toast is capped at 420 px', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    final context = await pump(tester, size: const Size(1194, 834));
    showSuccessSnackBar(context, 'Guardado');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(shown(tester).width, 420);
    // 420 minus the 18 px padding on each side.
    expect(tester.getSize(find.descendant(of: find.byType(SnackBar), matching: find.byType(Row)).first).width, 384);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Plezy layout keeps the coloured snack bar', (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    final context = await pump(tester, size: const Size(412, 915));
    showErrorSnackBar(context, 'No se pudo');
    await tester.pump();
    expect(shown(tester).backgroundColor, Colors.red);
  });
}
