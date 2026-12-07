import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/kinora.dart';

class _Stripes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    for (var y = 0.0; y < size.height; y += 10) {
      canvas.drawRect(
        Rect.fromLTWH(0, y, size.width, 10),
        Paint()..color = (y ~/ 10).isEven ? const Color(0xFFFFFFFF) : const Color(0xFF000000),
      );
    }
  }

  @override
  bool shouldRepaint(_Stripes oldDelegate) => false;
}

void main() {
  Future<ui.Image> capture(WidgetTester tester, Widget overlay) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 100,
              height: 300,
              child: Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: _Stripes())),
                  Positioned.fill(child: overlay),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() => boundary.toImage()))!;
  }

  Future<int> red(WidgetTester tester, ui.Image image, int y) async {
    final data = (await tester.runAsync(() => image.toByteData()))!;
    return data.getUint8((y * image.width + 50) * 4);
  }

  testWidgets('ProgressiveBlur is a smooth scrim toward the tint, with no backdrop read', (tester) async {
    final image = await capture(tester, const ProgressiveBlur(tint: Color(0xFF000000)));
    expect(find.byType(BackdropFilter), findsNothing, reason: 'must stay cheap over scrolling content');
    // Top: untouched stripes (white row 0-9).
    expect(await red(tester, image, 4), greaterThan(235));
    // Middle: white rows darkened, but not gone.
    final mid = await red(tester, image, 144);
    expect(mid, inInclusiveRange(60, 220));
    // Bottom: the tint wins.
    expect(await red(tester, image, 294), lessThan(15));
    expect(await red(tester, image, 284), lessThan(40));
  });

  test('the ramp is monotonic, clear at begin and full at end', () {
    expect(ProgressiveBlur.ease(0), 0);
    expect(ProgressiveBlur.ease(1), 1);
    var last = -1.0;
    for (final t in ProgressiveBlur.stops) {
      final v = ProgressiveBlur.ease(t);
      expect(v, greaterThanOrEqualTo(last));
      last = v;
    }
  });

  testWidgets('strength 0 paints nothing', (tester) async {
    final image = await capture(tester, const ProgressiveBlur(strength: 0));
    expect(await red(tester, image, 284), greaterThan(240));
    expect(await red(tester, image, 294), lessThan(15));
  });
}
