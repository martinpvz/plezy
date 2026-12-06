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

  testWidgets('ProgressiveBlur really blurs what is behind it, progressively', (tester) async {
    final image = await capture(tester, const ProgressiveBlur(tint: Color(0x00000000)));
    // Top: untouched stripes (white row 0-9, black row 10-19).
    expect(await red(tester, image, 4), greaterThan(240));
    expect(await red(tester, image, 14), lessThan(40));
    // Bottom: stripes are blurred into grey.
    final a = await red(tester, image, 284);
    final b = await red(tester, image, 294);
    expect((a - b).abs(), lessThan(40));
    expect(a, inInclusiveRange(60, 200));
  });

  testWidgets('strength 0 paints nothing', (tester) async {
    final image = await capture(tester, const ProgressiveBlur(strength: 0));
    expect(await red(tester, image, 284), greaterThan(240));
    expect(await red(tester, image, 294), lessThan(15));
  });
}
