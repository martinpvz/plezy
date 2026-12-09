import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/home/home_hero.dart';

/// Home with its hero (page dots, auto-advance progress) and floating glass:
/// when nothing changes, nothing may animate, rebuild or schedule a frame.
void main() {
  testWidgets('idle Home: glass is not rebuilt and no frame is scheduled, also between progress steps', (tester) async {
    final scroll = ScrollController();
    final pages = PageController();
    final pageIndex = ValueNotifier<int>(0);
    final progress = ValueNotifier<double>(0);
    addTearDown(scroll.dispose);
    addTearDown(pages.dispose);
    addTearDown(pageIndex.dispose);
    addTearDown(progress.dispose);

    var glassBuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is GlassSurface) glassBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            CustomScrollView(
              controller: scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: KinoraHomeHero(
                    itemCount: 3,
                    height: 400,
                    controller: pages,
                    pageIndex: pageIndex,
                    indicatorProgress: progress,
                    scrollController: scroll,
                    artworkBuilder: (context, index, active, artSize) => const ColoredBox(color: Color(0xFF123456)),
                    pageBuilder: (context, index) => const Align(
                      alignment: Alignment.bottomLeft,
                      child: GlassCircle(child: SizedBox.shrink()),
                    ),
                    onPageChanged: (_) {},
                    onTouchStart: () {},
                    onTouchEnd: () {},
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 2000)),
              ],
            ),
            const Positioned(bottom: 20, left: 20, child: GlassSurface.nav(child: SizedBox(width: 200, height: 56))),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(glassBuilds, greaterThan(0));

    // A progress step moves the dot fill and settles in that one frame.
    final builds = glassBuilds;
    progress.value = 0.3;
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'the fill steps, it does not glide');

    // A second of idle: nothing schedules a frame, nothing rebuilds glass.
    for (var i = 0; i < 120; i++) {
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(glassBuilds, builds, reason: 'idle glass must not be rebuilt');
  });
}
