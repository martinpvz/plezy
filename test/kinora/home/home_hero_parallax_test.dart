import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/home_hero.dart';

void main() {
  const heroHeight = 400.0;

  testWidgets('the hero parallax follows the scroll while the hero is on its way out, then costs nothing', (
    tester,
  ) async {
    final scroll = ScrollController();
    final pages = PageController();
    final pageIndex = ValueNotifier<int>(0);
    final progress = ValueNotifier<double>(0);
    addTearDown(scroll.dispose);
    addTearDown(pages.dispose);
    addTearDown(pageIndex.dispose);
    addTearDown(progress.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: scroll,
          // The hero stays built however far the page scrolls, as in Home.
          scrollCacheExtent: const ScrollCacheExtent.pixels(5000),
          slivers: [
            SliverToBoxAdapter(
              child: KinoraHomeHero(
                itemCount: 2,
                height: heroHeight,
                controller: pages,
                pageIndex: pageIndex,
                indicatorProgress: progress,
                scrollController: scroll,
                artworkBuilder: (context, index, active, artSize) => const ColoredBox(color: Color(0xFF123456)),
                pageBuilder: (context, index) => const SizedBox.expand(),
                onPageChanged: (_) {},
                onTouchStart: () {},
                onTouchEnd: () {},
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 4000)),
          ],
        ),
      ),
    );

    final parallax = find.descendant(
      of: find.byType(KinoraHomeHero, skipOffstage: false),
      matching: find.byWidgetPredicate(
        (w) => w is ValueListenableBuilder<double> && w.child is RepaintBoundary,
        skipOffstage: false,
      ),
      skipOffstage: false,
    );
    expect(parallax, findsOneWidget);
    double shift() => tester
        .widget<Transform>(
          find
              .descendant(of: parallax, matching: find.byType(Transform, skipOffstage: false), skipOffstage: false)
              .first,
        )
        .transform
        .getTranslation()
        .y;

    var rebuilds = 0;
    final element = tester.element(parallax);
    debugOnRebuildDirtyWidget = (e, builtOnce) {
      if (identical(e, element)) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    expect(shift(), 0);
    scroll.jumpTo(100);
    await tester.pump();
    expect(shift(), closeTo(30, 1e-9));
    expect(rebuilds, 1);

    // Past the hero: the shift stops at the hero's height...
    scroll.jumpTo(heroHeight + 50);
    await tester.pump();
    expect(shift(), closeTo(heroHeight * 0.3, 1e-9));
    expect(rebuilds, 2);

    // ...and scrolling on does not rebuild it, tick after tick.
    for (var offset = heroHeight + 100; offset < 3000; offset += 80) {
      scroll.jumpTo(offset);
      await tester.pump();
    }
    expect(rebuilds, 2);
    expect(shift(), closeTo(heroHeight * 0.3, 1e-9));

    // Back at the top it follows again.
    scroll.jumpTo(200);
    await tester.pump();
    expect(shift(), closeTo(60, 1e-9));
    expect(rebuilds, 3);

    debugOnRebuildDirtyWidget = null;
  });
}
