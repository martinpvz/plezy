import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/settings/value_sheet.dart';

Future<List<int>> _pump(
  WidgetTester tester, {
  int value = 150,
  int min = 100,
  int max = 300,
  int step = 10,
  List<int> presets = const [100, 150, 200, 300],
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final saved = <int>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: KValueSheetBody(
            title: 'Maximum Volume',
            description: 'Allow boost',
            suffix: '%',
            min: min,
            max: max,
            value: value,
            step: step,
            presets: presets,
            onSave: (v) async => saved.add(v),
          ),
        ),
      ),
    ),
  );
  return saved;
}

String _valueLabel(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('value-sheet-value'))).data!;

void main() {
  testWidgets('shows the value with its suffix and no overflow', (tester) async {
    await _pump(tester);
    expect(_valueLabel(tester), '150 %');
    expect(find.byType(Slider), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('minus and plus step and clamp to the bounds', (tester) async {
    await _pump(tester, value: 290);
    await tester.tap(find.byKey(const ValueKey('value-sheet-plus')));
    await tester.pump();
    expect(_valueLabel(tester), '300 %');
    await tester.tap(find.byKey(const ValueKey('value-sheet-plus')));
    await tester.pump();
    expect(_valueLabel(tester), '300 %');

    for (var i = 0; i < 30; i++) {
      await tester.tap(find.byKey(const ValueKey('value-sheet-minus')));
      await tester.pump();
    }
    expect(_valueLabel(tester), '100 %');
  });

  testWidgets('long press repeats the step', (tester) async {
    await _pump(tester, value: 100);
    final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('value-sheet-plus'))));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 500));
    await g.up();
    await tester.pump();
    expect(int.parse(_valueLabel(tester).split(' ').first), greaterThan(120));
  });

  testWidgets('a preset selects its value', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('200 %').last);
    await tester.pump();
    expect(_valueLabel(tester), '200 %');
  });

  testWidgets('Save passes the value to onSave', (tester) async {
    final saved = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('value-sheet-plus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('value-sheet-save')));
    await tester.pump();
    expect(saved, [160]);
  });

  testWidgets('no slider when there are more than 400 steps', (tester) async {
    await _pump(tester, min: 0, max: 3600, step: 1, value: 10, presets: const []);
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('pill chips report taps', (tester) async {
    String selected = 'a';
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: KPillChips<String>(
              values: const ['a', 'b', 'c'],
              selected: selected,
              labelOf: (v) => v.toUpperCase(),
              onSelected: (v) => setState(() => selected = v),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('B'));
    await tester.pump();
    expect(selected, 'b');
  });

  testWidgets('plus while editing discards the typed text and steps from the value', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('value-sheet-value')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('value-sheet-field')), '290');
    await tester.tap(find.byKey(const ValueKey('value-sheet-plus')));
    await tester.pump();
    expect(_valueLabel(tester), '160 %');
    await tester.tap(find.byKey(const ValueKey('value-sheet-save')));
    await tester.pump();
    expect(find.byKey(const ValueKey('value-sheet-field')), findsNothing);
  });

  testWidgets('losing focus commits the typed value', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('value-sheet-value')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('value-sheet-field')), '220');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(_valueLabel(tester), '220 %');
  });
}
