import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_controls.dart';

/// The synopsis fade paints the paragraph once, in one layer, with no
/// ShaderMask and no clipped second copy.
void main() {
  testWidgets('KLastLineFade holds one Text, no ShaderMask or clip, behind a RepaintBoundary', (tester) async {
    const text = Text('one two three four five six seven eight nine ten', maxLines: 2, overflow: TextOverflow.clip);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 200, child: KLastLineFade(lineHeight: 20, child: text)),
        ),
      ),
    );
    final fade = find.byType(KLastLineFade);
    expect(find.descendant(of: fade, matching: find.byType(Text)), findsOneWidget);
    expect(find.descendant(of: fade, matching: find.byType(ShaderMask)), findsNothing);
    expect(find.descendant(of: fade, matching: find.byType(ClipRect)), findsNothing);
    expect(find.descendant(of: fade, matching: find.byType(RepaintBoundary)), findsWidgets);
  });

  testWidgets('KLastLineFade clears the end of the last line only', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: const SizedBox(
                width: 200,
                height: 40,
                child: KLastLineFade(
                  lineHeight: 20,
                  clearWidth: 50,
                  rampWidth: 50,
                  child: ColoredBox(color: Colors.white, child: SizedBox(width: 200, height: 40)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final image = await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return boundary.toImage();
    });
    final data = (await tester.runAsync(() => image!.toByteData()))!;
    int redAt(int x, int y) => data.getUint8((y * image!.width + x) * 4);
    expect(redAt(190, 10), 255, reason: 'upper line untouched');
    expect(redAt(10, 30), 255, reason: 'start of the last line opaque');
    expect(redAt(195, 30), lessThan(10), reason: 'end of the last line cleared');
  });
}
