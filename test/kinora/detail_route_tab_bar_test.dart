import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/hero_source.dart';
import 'package:plezy/kinora/shell/geometry.dart';

// A page flying back into a card that sits under the floating glass tab bar
// would land on top of the bar and then drop behind it. The list is scrolled
// first so the card lands clear of the bar.

const _screen = Size(400, 800);
const _barCover = 100.0; // the bar (and its gap) covers the bottom 100 px

class _DetailPage extends StatelessWidget {
  const _DetailPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('detail'),
    backgroundColor: Colors.blueGrey,
    body: Center(
      child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('pop')),
    ),
  );
}

Future<(ScrollController, ValueNotifier<KDetailRoute<void>?>)> _pump(WidgetTester tester) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final route = ValueNotifier<KDetailRoute<void>?>(null);
  addTearDown(route.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: KinoraShellInsets(
          data: const KShellInsetsData(bottom: _barCover, barBottom: 20),
          child: ListView(
            controller: controller,
            padding: const EdgeInsets.only(bottom: _barCover),
            children: [
              for (var i = 0; i < 12; i++)
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 100,
                      height: 150,
                      child: Builder(
                        builder: (context) => KHeroSource(
                          id: 'item$i',
                          child: GestureDetector(
                            onTap: () {
                              final r = KDetailRoute<void>.fromPendingCard(
                                builder: (context) => const _DetailPage(),
                                heroIds: ['item$i'],
                              );
                              route.value = r;
                              Navigator.of(context).push(r);
                            },
                            child: ColoredBox(color: Colors.red, child: Text('item$i')),
                          ),
                        ),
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
  return (controller, route);
}

Future<void> _open(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('detail')), findsOneWidget);
}

void main() {
  testWidgets('a card under the tab bar is scrolled clear before the page flies back', (tester) async {
    final (controller, route) = await _pump(tester);
    // Cards are 170 px apart starting at 10: item4 spans 690..840, mostly on
    // screen (up to 800) but its bottom part is under the bar (700..800).
    expect(tester.getRect(find.text('item4')).top, 690);
    await _open(tester, 'item4');

    await tester.tap(find.text('pop'));
    await tester.pump();
    expect(route.value!.debugClosesIntoCard, isTrue);
    expect(controller.offset, greaterThan(0));

    Rect? last;
    for (var i = 0; i < 200 && find.byKey(const ValueKey('detail')).evaluate().isNotEmpty; i++) {
      final clip = tester.renderObject<RenderClipRRect>(
        find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(ClipRRect)).first,
      );
      last = MatrixUtils.transformRect(clip.getTransformTo(null), clip.clipper!.getClip(clip.size).outerRect);
      // Still flying into the card: never handed off to a fade.
      expect(route.value!.debugClosesIntoCard, isTrue, reason: 'frame $i');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    final card = tester.getRect(find.text('item4'));
    expect(card.bottom, lessThanOrEqualTo(_screen.height - _barCover));
    expect(last, isNotNull);
    expect((last!.center - card.center).distance, lessThan(6));
  });

  testWidgets('a card clear of the tab bar does not scroll the list', (tester) async {
    final (controller, route) = await _pump(tester);
    await _open(tester, 'item1');
    await tester.tap(find.text('pop'));
    await tester.pump();
    expect(route.value!.debugClosesIntoCard, isTrue);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
  });
}
