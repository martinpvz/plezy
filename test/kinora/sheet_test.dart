import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/sheet.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

const _screen = Size(400, 800);

Widget _content() => Column(
  key: const ValueKey('content'),
  mainAxisSize: MainAxisSize.min,
  children: [for (var i = 0; i < 4; i++) SizedBox(height: 60, child: Center(child: Text('Row $i')))],
);

Future<BuildContext> _pumpApp(WidgetTester tester, {bool hosted = false}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext ctx;
  final home = Scaffold(
    body: Builder(
      builder: (context) {
        ctx = context;
        return const SizedBox.expand();
      },
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android, brightness: Brightness.dark),
      home: hosted ? OverlaySheetHost(child: home) : home,
    ),
  );
  return ctx;
}

Rect _sheetRect(WidgetTester tester) => tester.getRect(find.byType(KSheetSurface));

Future<void> _slowDrag(WidgetTester tester, Offset start, Offset step, {int steps = 10}) async {
  final gesture = await tester.startGesture(start);
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(step);
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(milliseconds: 200));
  await gesture.up();
}

void main() {
  testWidgets('showKSheet springs up to rest with the Kinora surface and grabber', (tester) async {
    final context = await _pumpApp(tester);
    unawaited(showKSheet<void>(context, builder: (_) => _content()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_sheetRect(tester).bottom, greaterThan(_screen.height), reason: 'still rising');
    await tester.pumpAndSettle();
    expect(_sheetRect(tester).bottom, _screen.height);
    expect(find.byType(KSheetGrabber), findsOneWidget);
  });

  testWidgets('a long drag down dismisses; a short one springs back', (tester) async {
    final context = await _pumpApp(tester);
    var closed = false;
    unawaited(showKSheet<void>(context, builder: (_) => _content()).then((_) => closed = true));
    await tester.pumpAndSettle();
    final rest = _sheetRect(tester);

    await _slowDrag(tester, rest.center, const Offset(0, 4));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_sheetRect(tester).top, greaterThan(rest.top), reason: 'springs, does not snap');
    await tester.pumpAndSettle();
    expect(_sheetRect(tester), rest);
    expect(closed, isFalse);

    await _slowDrag(tester, rest.center, const Offset(0, 20));
    await tester.pumpAndSettle();
    expect(find.byType(KSheetSurface), findsNothing);
    expect(closed, isTrue);
  });

  testWidgets('a fast flick dismisses even when short', (tester) async {
    final context = await _pumpApp(tester);
    unawaited(showKSheet<void>(context, builder: (_) => _content()));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(KSheetSurface), const Offset(0, 60), 1500);
    await tester.pumpAndSettle();
    expect(find.byType(KSheetSurface), findsNothing);
  });

  testWidgets('pulling up rubber-bands and comes back', (tester) async {
    final context = await _pumpApp(tester);
    unawaited(showKSheet<void>(context, builder: (_) => _content()));
    await tester.pumpAndSettle();
    final rest = _sheetRect(tester);

    final gesture = await tester.startGesture(rest.center);
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final lifted = rest.top - _sheetRect(tester).top;
    expect(lifted, greaterThan(10));
    expect(lifted, lessThan(KSheet.overdrag), reason: '300 px of finger, resisted');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_sheetRect(tester), rest);
  });

  testWidgets('the scrim fades with the drag', (tester) async {
    final context = await _pumpApp(tester);
    unawaited(showKSheet<void>(context, builder: (_) => _content()));
    await tester.pumpAndSettle();
    Color scrim() => tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .map((b) => b.color)
        .firstWhere((c) => c.r == 0 && c.g == 0 && c.b == 0 && c.a > 0);
    final atRest = scrim().a;
    expect(atRest, closeTo(KSheet.scrimOpacity, 0.01));

    final gesture = await tester.startGesture(_sheetRect(tester).center);
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scrim().a, lessThan(atRest));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('hosted sheets on phones use the Kinora surface and drag to dismiss', (tester) async {
    final context = await _pumpApp(tester, hosted: true);
    unawaited(OverlaySheetController.of(context).show<void>(builder: (_) => _content()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_sheetRect(tester).bottom, greaterThan(_screen.height), reason: 'springing up');
    await tester.pumpAndSettle();
    final rest = _sheetRect(tester);
    expect(rest.bottom, _screen.height);
    expect(find.byType(KSheetGrabber), findsOneWidget);

    await _slowDrag(tester, rest.center, const Offset(0, 20));
    await tester.pumpAndSettle();
    expect(find.byType(KSheetSurface), findsNothing);
  });

  test('rubberBand is the inverse of unRubberBand and stays under the limit', () {
    for (final x in [0.0, 10.0, 80.0, 400.0]) {
      final y = KSheet.rubberBand(x);
      expect(y, lessThan(KSheet.overdrag));
      expect(KSheet.unRubberBand(y), closeTo(x, 0.01));
    }
  });
}
