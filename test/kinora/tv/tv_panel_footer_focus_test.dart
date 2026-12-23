import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/tv_list.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';

/// The D-pad between a side panel's rows and its bottom button.
void main() {
  Future<void> open(WidgetTester tester, {required Widget body, required Widget footer}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            page = context;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );
    unawaited(
      showKTvSidePanel<void>(
        page,
        builder: (_) => KTvPanelScaffold(title: 'Panel', body: body, footer: footer),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Key? focusedRow() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvListRow>()?.key;
  String? focusedButton() =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvPanelButton>()?.label;
  ScrollPosition position(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable).last).position;

  Widget rows(int count) => KTvListGroup(
    children: [
      for (var i = 0; i < count; i++) KTvListRow(key: ValueKey(i), label: 'Row $i', autofocus: i == 0, onSelect: () {}),
    ],
  );

  testWidgets('Up on the button goes back to the rows of a long list, and on to the first one', (tester) async {
    await open(
      tester,
      body: rows(20),
      footer: KTvPanelButton(label: 'Close', onSelect: () {}),
    );
    expect(position(tester).maxScrollExtent, greaterThan(0));
    expect(focusedRow(), const ValueKey(0));

    for (var i = 0; i < 40 && focusedButton() == null; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedButton(), 'Close');

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedRow(), const ValueKey(19));
    for (var i = 0; i < 19; i++) {
      await press(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(focusedRow(), const ValueKey(0));

    // And down again: nothing is left half way.
    for (var i = 0; i < 40 && focusedButton() == null; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedButton(), 'Close');
  });

  testWidgets('Up / Down on the button scroll a text with nothing to focus', (tester) async {
    await open(
      tester,
      body: const SizedBox(height: 3000, child: Text('A long synopsis')),
      footer: KTvPanelButton(label: 'Close', autofocus: true, onSelect: () {}),
    );
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(position(tester).pixels, 260);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(position(tester).pixels, 520);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(position(tester).pixels, 0);
    expect(focusedButton(), 'Close');
  });

  testWidgets('one button over another: Up / Down move between them, not the body', (tester) async {
    await open(
      tester,
      body: const SizedBox(height: 3000, child: Text('A long text')),
      footer: Column(
        children: [
          KTvPanelButton(label: 'Save', autofocus: true, onSelect: () {}),
          const SizedBox(height: 12),
          KTvPanelButton(label: 'Cancel', onSelect: () {}),
        ],
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedButton(), 'Cancel');
    expect(position(tester).pixels, 0);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedButton(), 'Save');
  });
}
