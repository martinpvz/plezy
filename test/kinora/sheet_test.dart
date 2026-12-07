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

  for (final hosted in [false, true]) {
    final label = hosted ? 'hosted sheet' : 'showKSheet';

    testWidgets('$label: the first frame is exactly off screen and the rise never jumps', (tester) async {
      final context = await _pumpApp(tester, hosted: hosted);
      if (hosted) {
        unawaited(OverlaySheetController.of(context).show<void>(builder: (_) => _content()));
      } else {
        unawaited(showKSheet<void>(context, builder: (_) => _content()));
      }
      await tester.pump();
      // Laid out and placed by its own height in the same frame: not by the
      // screen height first and its real height a frame later.
      final first = _sheetRect(tester);
      expect(first.height, lessThan(400));
      expect(first.top, _screen.height, reason: 'hidden by exactly its own height');

      var previous = first.top;
      var largestStep = 0.0;
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        final top = _sheetRect(tester).top;
        largestStep = largestStep < previous - top ? previous - top : largestStep;
        previous = top;
      }
      expect(previous, lessThan(first.top), reason: 'it is rising');
      expect(largestStep, lessThan(first.height * 0.35), reason: 'a spring frame, never a jump');
      await tester.pumpAndSettle();
      expect(_sheetRect(tester).bottom, _screen.height);
    });
  }

  testWidgets('a taller sheet replacing an open one starts off screen too', (tester) async {
    final context = await _pumpApp(tester, hosted: true);
    final controller = OverlaySheetController.of(context);
    unawaited(controller.show<void>(builder: (_) => const SizedBox(height: 120)));
    await tester.pumpAndSettle();
    final short = _sheetRect(tester).height;

    unawaited(controller.show<void>(builder: (_) => const SizedBox(height: 420)));
    await tester.pump();
    final tall = _sheetRect(tester);
    expect(tall.height, greaterThan(short + 200));
    expect(tall.top, _screen.height, reason: 'not placed by the previous sheet\'s height');
    await tester.pumpAndSettle();
  });

  group('lists inside a hosted sheet', () {
    Widget list(int rows) => SizedBox(
      height: 300,
      child: ListView(
        key: const ValueKey('list'),
        children: [for (var i = 0; i < rows; i++) SizedBox(height: 60, child: Center(child: Text('Row $i')))],
      ),
    );

    double listOffset(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(of: find.byKey(const ValueKey('list')), matching: find.byType(Scrollable)),
        )
        .position
        .pixels;

    testWidgets('a pull down at the top of the list drags the sheet, not the list, and dismisses it', (tester) async {
      final context = await _pumpApp(tester, hosted: true);
      unawaited(OverlaySheetController.of(context).show<void>(builder: (_) => list(20)));
      await tester.pumpAndSettle();
      final rest = _sheetRect(tester);

      final gesture = await tester.startGesture(rest.center);
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(listOffset(tester), 0, reason: 'the list does not rubber-band under the finger');
      expect(_sheetRect(tester).top - rest.top, greaterThan(100), reason: 'the sheet follows it instead');
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(KSheetSurface), findsNothing);
    });

    testWidgets('the list still scrolls, and bounces at its end', (tester) async {
      final context = await _pumpApp(tester, hosted: true);
      unawaited(OverlaySheetController.of(context).show<void>(builder: (_) => list(20)));
      await tester.pumpAndSettle();
      final rest = _sheetRect(tester);

      await tester.drag(find.byKey(const ValueKey('list')), const Offset(0, -200));
      await tester.pump();
      expect(listOffset(tester), greaterThan(100));
      expect(_sheetRect(tester), rest);

      final position = tester
          .state<ScrollableState>(
            find.descendant(of: find.byKey(const ValueKey('list')), matching: find.byType(Scrollable)),
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      final gesture = await tester.startGesture(rest.center);
      await gesture.moveBy(const Offset(0, -30));
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(position.pixels, greaterThan(position.maxScrollExtent), reason: 'iOS bounce past the end');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(KSheetSurface), findsOneWidget);
    });

    testWidgets('a list that fits does not swallow the drag', (tester) async {
      final context = await _pumpApp(tester, hosted: true);
      unawaited(OverlaySheetController.of(context).show<void>(builder: (_) => list(3)));
      await tester.pumpAndSettle();
      final rest = _sheetRect(tester);

      await _slowDrag(tester, rest.center, const Offset(0, 20));
      await tester.pumpAndSettle();
      expect(find.byType(KSheetSurface), findsNothing);
    });
  });

  test('rubberBand is the inverse of unRubberBand and stays under the limit', () {
    for (final x in [0.0, 10.0, 80.0, 400.0]) {
      final y = KSheet.rubberBand(x);
      expect(y, lessThan(KSheet.overdrag));
      expect(KSheet.unRubberBand(y), closeTo(x, 0.01));
    }
  });
}
