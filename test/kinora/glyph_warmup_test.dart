import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glyph_warmup.dart';

void main() {
  setUp(KGlyphWarmup.debugReset);
  tearDown(() {
    KGlyphWarmup.enabled = false;
    KGlyphWarmup.debugReset();
  });

  testWidgets('is off under flutter test by default', (tester) async {
    expect(KGlyphWarmup.enabled, isFalse);
    KGlyphWarmup.requestAfterHomeSettled();
    expect(KGlyphWarmup.done, isFalse);
  });

  testWidgets('mounts for one frame, once per session', (tester) async {
    KGlyphWarmup.enabled = true;
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(),
          child: Stack(children: [KGlyphWarmupLayer()]),
        ),
      ),
    );
    expect(find.byType(RichText), findsNothing);

    KGlyphWarmup.requestAfterHomeSettled();
    KGlyphWarmup.requestAfterHomeSettled();
    await tester.pump(KGlyphWarmup.settleDelay + const Duration(milliseconds: 50));
    // Active: one RichText per style plus the rank digits.
    expect(find.byType(RichText), findsNWidgets(KGlyphWarmup.styles.length + 1));
    await tester.pump();
    await tester.pump();
    expect(find.byType(RichText), findsNothing);
    expect(KGlyphWarmup.active.value, isFalse);

    // Never again this session.
    KGlyphWarmup.requestAfterHomeSettled();
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(RichText), findsNothing);
  });
}
