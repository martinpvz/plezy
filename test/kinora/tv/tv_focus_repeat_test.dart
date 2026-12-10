import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/motion/bitmap_scale.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';

void main() {
  tearDown(() {
    KTvKeyRepeat.reset();
    KTvKeyRepeat.clock = () => DateTime.now().millisecondsSinceEpoch;
  });

  test('KTvKeyRepeat is fast only shortly after a repeat event', () {
    var now = 1000000;
    KTvKeyRepeat.clock = () => now;
    const normal = Duration(milliseconds: 150);
    expect(KTvKeyRepeat.pick(normal, KTvKeyRepeat.fastFocus), normal);
    KTvKeyRepeat.note();
    expect(KTvKeyRepeat.pick(normal, KTvKeyRepeat.fastFocus), KTvKeyRepeat.fastFocus);
    now += 500;
    expect(KTvKeyRepeat.pick(normal, KTvKeyRepeat.fastFocus), normal);
  });

  testWidgets('focus scale is a bitmap while it moves, a plain transform at rest, and shorter on a held key', (
    tester,
  ) async {
    final a = FocusNode();
    final b = FocusNode();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            KTvFocusable(focusNode: a, scrollIntoView: false, child: const SizedBox(width: 100, height: 100)),
            KTvFocusable(focusNode: b, scrollIntoView: false, child: const SizedBox(width: 100, height: 100)),
          ],
        ),
      ),
    );
    KBitmapScale scaleOf(int i) => tester.widget<KBitmapScale>(find.byType(KBitmapScale).at(i));
    a.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(scaleOf(0).bitmap, isTrue);
    await tester.pumpAndSettle();
    expect(scaleOf(0).bitmap, isFalse);
    expect(scaleOf(0).scale, KTv.focusScale);

    // Held key: focus settles within the short duration.
    KTvKeyRepeat.note();
    b.requestFocus();
    await tester.pump();
    await tester.pump();
    await tester.pump(KTvKeyRepeat.fastFocus + const Duration(milliseconds: 20));
    await tester.pump();
    expect(scaleOf(1).bitmap, isFalse);
    expect(scaleOf(1).scale, KTv.focusScale);
    expect(scaleOf(0).scale, 1);
  });
}
