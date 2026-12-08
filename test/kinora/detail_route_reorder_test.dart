import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/hero_source.dart';

// The row a detail page was opened from is reordered (Continue Watching
// moves what was just watched to the front) while the page is up, or while it
// is flying back into its card.

const _screen = Size(400, 800);
const _cardSize = Size(100, 150);
const _rowTop = 300.0;

Rect _slot(int index) => Rect.fromLTWH(20.0 + index * 120, _rowTop, _cardSize.width, _cardSize.height);

class _Harness {
  final ValueNotifier<List<String>> order = ValueNotifier(['a', 'b', 'c']);
  KDetailRoute<bool>? route;
}

/// A row of cards. [stableKeys]: each card's element follows its item when
/// the row is reordered (what hub rows do); without, the elements stay put and
/// are handed other items (what an index-built list does).
Future<_Harness> _pumpRow(WidgetTester tester, {required bool stableKeys}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = _Harness();
  addTearDown(h.order.dispose);
  final keys = <String, GlobalKey>{};
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: ValueListenableBuilder<List<String>>(
          valueListenable: h.order,
          builder: (context, order, _) => Stack(
            children: [
              for (var i = 0; i < order.length; i++)
                Positioned.fromRect(
                  key: stableKeys ? keys.putIfAbsent(order[i], GlobalKey.new) : null,
                  rect: _slot(i),
                  child: KHeroSource(
                    id: order[i],
                    child: GestureDetector(
                      onTap: () {
                        final route = KDetailRoute<bool>.fromPendingCard(
                          builder: (context) => const _DetailPage(),
                          heroIds: [order[i]],
                        );
                        h.route = route;
                        Navigator.of(context).push(route);
                      },
                      child: ColoredBox(
                        color: Colors.red,
                        child: Text(order[i], key: ValueKey('card-${order[i]}')),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  return h;
}

class _DetailPage extends StatelessWidget {
  const _DetailPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('detail'),
      backgroundColor: Colors.blueGrey,
      body: Center(
        child: TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('pop')),
      ),
    );
  }
}

Finder get _detail => find.byKey(const ValueKey('detail'));

Rect _pageRect(WidgetTester tester) => tester.getRect(_detail);

/// Whether any card on the page underneath is not being painted.
List<String> _hiddenCards(WidgetTester tester) => [
  for (final e in find.byType(KPaintHidden, skipOffstage: false).evaluate())
    if ((e.widget as KPaintHidden).hidden)
      (find
                  .descendant(
                    of: find.byWidget(e.widget, skipOffstage: false),
                    matching: find.byType(Text, skipOffstage: false),
                  )
                  .evaluate()
                  .first
                  .widget
              as Text)
          .data!,
];

/// Runs the exit to its end, checking on every frame that no card other
/// than [allowed] is hidden. Returns the last rect of the page.
Future<Rect?> _finishExit(WidgetTester tester, {Set<String> allowed = const {}}) async {
  Rect? last;
  for (var i = 0; i < 200 && _detail.evaluate().isNotEmpty; i++) {
    last = _pageRect(tester);
    expect(_hiddenCards(tester).toSet().difference(allowed), isEmpty, reason: 'frame $i');
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
  return last;
}

void main() {
  for (final stableKeys in [false, true]) {
    final kind = stableKeys ? 'cards keyed by item' : 'cards built by position';

    group('row reordered ($kind)', () {
      testWidgets('while the page is up: nothing stays hidden and the page lands on its item, wherever it is now', (
        tester,
      ) async {
        final h = await _pumpRow(tester, stableKeys: stableKeys);
        await tester.tap(find.byKey(const ValueKey('card-c')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(_hiddenCards(tester), ['c'], reason: 'only the touched card, while the page grows out of it');
        await tester.pumpAndSettle();
        expect(KHeroRegistry.debugHiddenIds, isEmpty);

        // What was watched moves to the front.
        h.order.value = ['c', 'a', 'b'];
        await tester.pump();
        expect(KHeroRegistry.debugHiddenIds, isEmpty);

        await tester.tap(find.text('pop'));
        await tester.pump();
        // Never a card of another item: the slot `c` used to be in now shows `b`.
        final last = await _finishExit(tester, allowed: {'c'});
        expect(last, isNotNull);
        if (h.route!.debugClosesIntoCard) {
          expect((last!.center - _slot(0).center).distance, lessThan(40), reason: 'landed on c, now first');
        }
        expect((last!.center - _slot(2).center).distance, greaterThan(100), reason: 'not on the slot c left');
        expect(KHeroRegistry.debugHiddenIds, isEmpty);
        expect(_hiddenCards(tester), isEmpty);
      });

      testWidgets('while the page flies back: the flight is given up for the fade and every card shows', (
        tester,
      ) async {
        final h = await _pumpRow(tester, stableKeys: stableKeys);
        await tester.tap(find.byKey(const ValueKey('card-c')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('pop'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(h.route!.debugClosesIntoCard, isTrue);
        expect(_hiddenCards(tester), ['c']);

        h.order.value = ['c', 'a', 'b'];
        await tester.pump(const Duration(milliseconds: 16));
        // The frame after the reorder is laid out, the route has seen it.
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          h.route!.debugClosesIntoCard,
          isFalse,
          reason: 'the card moved: fade out, do not fly to the wrong place',
        );
        expect(_hiddenCards(tester), isEmpty, reason: 'no black slot, in the old place or the new one');
        expect(KHeroRegistry.debugHiddenIds, isEmpty);

        await _finishExit(tester);
        expect(_detail, findsNothing);
        expect(KHeroRegistry.debugHiddenIds, isEmpty);
      });

      testWidgets('the card leaves the row while the page flies back: fade, nothing hidden', (tester) async {
        final h = await _pumpRow(tester, stableKeys: stableKeys);
        await tester.tap(find.byKey(const ValueKey('card-c')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('pop'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(h.route!.debugClosesIntoCard, isTrue);

        h.order.value = ['a', 'b'];
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 16));
        expect(h.route!.debugClosesIntoCard, isFalse);
        await _finishExit(tester);
        expect(_detail, findsNothing);
        expect(KHeroRegistry.debugHiddenIds, isEmpty);
      });

      testWidgets('the card left the row while the page was up: fade from the start', (tester) async {
        final h = await _pumpRow(tester, stableKeys: stableKeys);
        await tester.tap(find.byKey(const ValueKey('card-c')));
        await tester.pumpAndSettle();
        h.order.value = ['a', 'b'];
        await tester.pump();

        await tester.tap(find.text('pop'));
        await tester.pump();
        expect(h.route!.debugClosesIntoCard, isFalse);
        await _finishExit(tester);
        expect(_detail, findsNothing);
        expect(KHeroRegistry.debugHiddenIds, isEmpty);
      });
    });
  }

  testWidgets('a hidden card handed another item shows itself at once', (tester) async {
    final h = await _pumpRow(tester, stableKeys: false);
    await tester.tap(find.byKey(const ValueKey('card-c')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_hiddenCards(tester), ['c']);

    // Mid-open: the slot that is hidden for `c` is handed `b`.
    h.order.value = ['c', 'a', 'b'];
    await tester.pump(const Duration(milliseconds: 16));
    expect(_hiddenCards(tester), isEmpty);
    expect(KHeroRegistry.debugHiddenIds, isEmpty);
    await tester.pumpAndSettle();
    expect(_hiddenCards(tester), isEmpty);
  });

  testWidgets('a route removed mid-flight leaves nothing hidden', (tester) async {
    final h = await _pumpRow(tester, stableKeys: true);
    await tester.tap(find.byKey(const ValueKey('card-b')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_hiddenCards(tester), ['b']);

    h.route!.navigator!.removeRoute(h.route!);
    // The route is disposed once its overlay entry is gone, and shows the
    // card again after that frame.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_hiddenCards(tester), isEmpty);
    expect(KHeroRegistry.debugHiddenIds, isEmpty);
  });
}
