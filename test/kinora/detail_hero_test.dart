import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_hero.dart';

class _Artwork extends StatefulWidget {
  const _Artwork();

  @override
  State<_Artwork> createState() => _ArtworkState();
}

class _ArtworkState extends State<_Artwork> {
  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.teal);
}

void main() {
  testWidgets('bouncing past the top stretches the artwork without rebuilding it from scratch', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: controller,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(
                child: KDetailHero(
                  height: 400,
                  scrollController: controller,
                  artwork: const _Artwork(),
                  content: const SizedBox(height: 40),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 1200)),
            ],
          ),
        ),
      ),
    );

    // The artwork's state stands for its image: were it unmounted and mounted
    // again, the image would be resolved and faded in again.
    final state = tester.state(find.byType(_Artwork));
    var minPixels = 0.0;
    var stretched = false;
    for (var round = 0; round < 2; round++) {
      final gesture = await tester.startGesture(const Offset(200, 200));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.state(find.byType(_Artwork)), same(state));
        if (controller.offset < minPixels) minPixels = controller.offset;
        if (tester.getSize(find.byType(_Artwork)).height == 400 && tester.getRect(find.byType(_Artwork)).height > 401) {
          stretched = true;
        }
      }
      await gesture.up();
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.state(find.byType(_Artwork)), same(state));
      }
      expect(controller.offset, closeTo(0, 0.5));
    }
    expect(minPixels, lessThan(-20), reason: 'the page did go past its top');
    expect(stretched, isTrue, reason: 'the artwork is scaled up while overscrolled');
  });
}
