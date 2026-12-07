import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/hero_source.dart';

// 1x1 transparent PNG.
final _pixel = MemoryImage(
  Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]),
);

const _cardRect = Rect.fromLTWH(40, 300, 100, 150);
const _screen = Size(400, 800);

class _Harness {
  Future<bool?>? result;
  KDetailRoute<bool>? route;
}

Future<_Harness> _pumpHome(WidgetTester tester, {Widget Function(BuildContext)? page}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = _Harness();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fromRect(
                rect: _cardRect,
                child: KHeroSource(
                  id: 'item-1',
                  image: _pixel,
                  child: GestureDetector(
                    onTap: () {
                      final route = KDetailRoute<bool>.fromPendingCard(
                        builder: page ?? (context) => const _DetailPage(),
                      );
                      h.route = route;
                      h.result = Navigator.of(context).push(route);
                    },
                    child: const ColoredBox(key: ValueKey('card'), color: Colors.red),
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
  const _DetailPage({this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('detail'),
      backgroundColor: Colors.blueGrey,
      body: Column(
        children: [
          const SizedBox(height: 60),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('pop true')),
          ?child,
        ],
      ),
    );
  }
}

Rect _pageRect(WidgetTester tester) => tester.getRect(find.byKey(const ValueKey('detail')));

double _cardOpacity(WidgetTester tester) {
  final hidden = tester.widget<KPaintHidden>(
    find
        .ancestor(
          of: find.byKey(const ValueKey('card'), skipOffstage: false),
          matching: find.byType(KPaintHidden, skipOffstage: false),
        )
        .first,
  );
  return hidden.hidden ? 0 : 1;
}

/// A slow, deliberate drag: [steps] moves of [step], one frame apart.
Future<void> _slowDrag(WidgetTester tester, Offset start, Offset step, {int steps = 12}) async {
  final gesture = await tester.startGesture(start);
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(step);
    await tester.pump(const Duration(milliseconds: 50));
  }
  // Hold still so the release carries no fling velocity.
  await tester.pump(const Duration(milliseconds: 200));
  await gesture.up();
}

void main() {
  testWidgets('opens out of the touched card and settles full screen', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();

    expect(h.route!.hero, isNotNull, reason: 'the touched KHeroSource is the pending snapshot');
    expect(h.route!.hero!.rect, _cardRect);

    await tester.pump(const Duration(milliseconds: 60));
    // Mid-flight: the frame is between the card and the screen, the card's
    // artwork flies in it and the source card is hidden.
    final mid = _pageRect(tester);
    expect(mid.width, greaterThan(_cardRect.width));
    expect(mid.width, lessThan(_screen.width));
    expect(find.byType(Image), findsOneWidget);
    expect(_cardOpacity(tester), 0);

    await tester.pumpAndSettle();
    expect(_pageRect(tester), Offset.zero & _screen);
    expect(find.byType(Image), findsNothing, reason: 'artwork is gone once the page is fully in');
    expect(_cardOpacity(tester), 1, reason: 'card shows again once covered');
  });

  testWidgets('without a pending card the page slides in from the trailing edge', (tester) async {
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const SizedBox()));
    KHeroRegistry.takePending(); // nothing stale from other tests
    final route = KDetailRoute<bool>.fromPendingCard(builder: (_) => const _DetailPage());
    unawaited(nav.currentState!.push(route));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(route.hero, isNull);
    final mid = _pageRect(tester);
    expect(mid.left, greaterThan(0));
    expect(mid.width, _screen.width, reason: 'slides, does not scale');
    await tester.pumpAndSettle();
    expect(_pageRect(tester), Offset.zero & _screen);
  });

  testWidgets('dragging right past the threshold shrinks back into the card and pops with the result', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();
    h.route!.dismissResult = true;

    final gesture = await tester.startGesture(const Offset(200, 400));
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(20, 2));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Following the finger: moved right and scaled down, card hidden.
    final dragged = _pageRect(tester);
    expect(dragged.left, greaterThan(40));
    expect(dragged.width, lessThan(_screen.width));
    expect(_cardOpacity(tester), 0);
    await gesture.up();

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('detail')), findsOneWidget, reason: 'still flying back');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('detail')), findsNothing);
    expect(await h.result, isTrue);
    expect(_cardOpacity(tester), 1);
  });

  testWidgets('the frame lands on the card rect while it flies back', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    unawaited(h.route!.navigator!.maybePop());
    await tester.pump();
    // Sample the flight: the clip frame converges on the card.
    Rect? last;
    for (var i = 0; i < 40 && find.byKey(const ValueKey('detail')).evaluate().isNotEmpty; i++) {
      final clip = tester.renderObject<RenderClipRRect>(
        find.ancestor(of: find.byKey(const ValueKey('detail')), matching: find.byType(ClipRRect)).first,
      );
      final rrect = clip.clipper!.getClip(clip.size);
      last = MatrixUtils.transformRect(clip.getTransformTo(null), rrect.outerRect);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(last, isNotNull);
    expect(last!.center.dx, closeTo(_cardRect.center.dx, 6));
    expect(last.center.dy, closeTo(_cardRect.center.dy, 6));
    await tester.pumpAndSettle();
    expect(await h.result, isNull);
  });

  testWidgets('a short drag springs back to full screen', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    await _slowDrag(tester, const Offset(200, 400), const Offset(4, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_pageRect(tester), isNot(Offset.zero & _screen), reason: 'springs, does not snap');
    await tester.pumpAndSettle();

    expect(_pageRect(tester), Offset.zero & _screen);
    expect(h.route!.isCurrent, isTrue);
    expect(h.route!.isActive, isTrue);
  });

  testWidgets('pulling down at the top dismisses, pushing up does not', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    await _slowDrag(tester, const Offset(200, 400), const Offset(0, -15));
    await tester.pumpAndSettle();
    expect(h.route!.isCurrent, isTrue);

    await _slowDrag(tester, const Offset(200, 300), const Offset(0, 15));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail')), findsNothing);
  });

  testWidgets('horizontal rows inside the page keep scrolling; the edge still swipes back', (tester) async {
    final rowController = ScrollController(initialScrollOffset: 300);
    addTearDown(rowController.dispose);
    final h = await _pumpHome(
      tester,
      page: (_) => _DetailPage(
        child: SizedBox(
          height: 160,
          child: ListView.builder(
            key: const ValueKey('row'),
            controller: rowController,
            scrollDirection: Axis.horizontal,
            itemCount: 30,
            itemBuilder: (_, i) => const SizedBox(width: 120, child: Card()),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    final rowCenter = tester.getCenter(find.byKey(const ValueKey('row')));
    await _slowDrag(tester, rowCenter, const Offset(15, 0));
    await tester.pumpAndSettle();
    expect(h.route!.isCurrent, isTrue, reason: 'the row took the drag');
    expect(rowController.offset, lessThan(300));

    await _slowDrag(tester, Offset(4, rowCenter.dy), const Offset(15, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail')), findsNothing, reason: 'edge swipe beats the row');
  });

  testWidgets('Navigator.pop(result) runs the exit and returns the result', (tester) async {
    final h = await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('pop true'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_pageRect(tester).width, lessThan(_screen.width), reason: 'shrinking toward the card');
    expect(_cardOpacity(tester), 0);
    await tester.pumpAndSettle();
    expect(await h.result, isTrue);
    expect(_cardOpacity(tester), 1);
  });

  testWidgets('reduced motion fades instead of flying', (tester) async {
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: _screen, disableAnimations: true),
        child: MaterialApp(navigatorKey: nav, home: const SizedBox()),
      ),
    );
    final route = KDetailRoute<bool>(
      builder: (_) => const _DetailPage(),
      hero: const KHeroSnapshot(id: 'x', rect: _cardRect, borderRadius: BorderRadius.zero),
    );
    unawaited(nav.currentState!.push(route));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_pageRect(tester), Offset.zero & _screen, reason: 'no geometry, only opacity');
    await tester.pumpAndSettle();
  });
}
