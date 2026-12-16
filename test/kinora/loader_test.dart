import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/loader.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: disableAnimations),
    child: Center(child: child),
  ),
);

void main() {
  group('KLoader.dotsAt', () {
    test('rest pose at t=0 is a cross with dimmed dots', () {
      final d = KLoader.dotsAt(40, 0);
      // u = 1, c = 20, R = 11. Dot 0 starts at the top (angle -pi/2).
      expect(d[0].center.dx, closeTo(20, 1e-9));
      expect(d[0].center.dy, closeTo(9, 1e-9));
      expect(d[1].center.dx, closeTo(31, 1e-9));
      expect(d[1].center.dy, closeTo(20, 1e-9));
      expect(d[2].center.dx, closeTo(20, 1e-9));
      expect(d[2].center.dy, closeTo(31, 1e-9));
      expect(d[3].center.dx, closeTo(9, 1e-9));
      for (final x in d) {
        expect(x.radius, closeTo(3.6, 1e-9));
        expect(x.opacity, closeTo(0.6, 1e-9));
      }
    });

    test('mid-hop of dot 0 bulges outward and brightens', () {
      // q = 0.5 at m = 260: e = 0.5, lift = 3, angle = pi/4 - pi/2.
      final d = KLoader.dotsAt(40, 260)[0];
      final a = math.pi / 4 - math.pi / 2;
      expect(d.center.dx, closeTo(20 + 14 * math.cos(a), 1e-9));
      expect(d.center.dy, closeTo(20 + 14 * math.sin(a), 1e-9));
      expect(d.radius, closeTo(4.4, 1e-9));
      expect(d.opacity, closeTo(1.0, 1e-9));
    });

    test('dots are staggered by 110ms', () {
      final d = KLoader.dotsAt(40, 110);
      // dot 1 has just started (q = 0); dot 0 is past its start.
      expect(d[1].opacity, closeTo(0.6, 1e-9));
      expect(d[0].opacity, greaterThan(0.6));
    });

    test('after one full cycle each dot has moved to the next slot', () {
      final d0 = KLoader.dotsAt(40, 0);
      final d1 = KLoader.dotsAt(40, 1000);
      for (var i = 0; i < 4; i++) {
        expect(d1[i].center.dx, closeTo(d0[(i + 1) % 4].center.dx, 1e-9));
        expect(d1[i].center.dy, closeTo(d0[(i + 1) % 4].center.dy, 1e-9));
      }
    });

    test('scales with size', () {
      final a = KLoader.dotsAt(40, 300)[2];
      final b = KLoader.dotsAt(80, 300)[2];
      expect(b.center.dx, closeTo(a.center.dx * 2, 1e-9));
      expect(b.radius, closeTo(a.radius * 2, 1e-9));
    });
  });

  group('KLoader widget', () {
    testWidgets('ticks while visible, stops under TickerMode(enabled: false)', (tester) async {
      await tester.pumpWidget(_host(const KLoader()));
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pumpWidget(_host(const TickerMode(enabled: false, child: KLoader())));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('no ticker with animations disabled', (tester) async {
      await tester.pumpWidget(_host(const KLoader(), disableAnimations: true));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(KLoader), findsOneWidget);
    });

    testWidgets('static fallback is a cross of four dots at 0.8 opacity', (tester) async {
      final d = KLoader.staticDots(40);
      expect(d, hasLength(4));
      expect(d[0].center.dx, closeTo(20, 1e-9));
      expect(d[0].center.dy, closeTo(9, 1e-9));
      for (final x in d) {
        expect(x.opacity, 0.8);
        expect(x.radius, closeTo(3.6, 1e-9));
      }
    });

    testWidgets('clamps tiny sizes to 20', (tester) async {
      await tester.pumpWidget(_host(const KLoader(size: 8)));
      expect(tester.getSize(find.byType(CustomPaint).last), const Size.square(20));
    });

    testWidgets('keeps its size under a full-width sliver (the phone Search loading state)', (tester) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 412,
            height: 600,
            child: CustomScrollView(slivers: [SliverToBoxAdapter(child: KLoader())]),
          ),
        ),
      );
      final paint = find.descendant(of: find.byType(KLoader), matching: find.byType(CustomPaint)).last;
      expect(tester.getSize(paint), const Size.square(32));
      expect(tester.getCenter(paint).dx, closeTo(tester.getCenter(find.byType(CustomScrollView)).dx, 0.5));
    });

    testWidgets('is labelled for screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(const KLoader()));
      expect(find.bySemanticsLabel('Loading...'), findsOneWidget);
      handle.dispose();
    });
  });
}
