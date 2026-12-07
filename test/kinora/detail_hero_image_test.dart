import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_hero_image.dart';
import 'package:plezy/kinora/tokens.dart';

void main() {
  tearDown(KDetailHeroImage.debugReset);

  test('a tap with nothing warming does not wait', () async {
    expect(KDetailHeroImage.isReady('nobody'), isFalse);
    var done = false;
    unawaited(KDetailHeroImage.whenReady(['nobody']).then((_) => done = true));
    await Future<void>.delayed(Duration.zero);
    expect(done, isTrue);
  });

  testWidgets('the stand-in is the card artwork as a tiny, darkened texture; none means the surface colour', (
    tester,
  ) async {
    final source = (await tester.runAsync(() => createTestImage(width: 200, height: 300)))!;
    addTearDown(source.dispose);

    final thumb = KDetailHeroPlaceholder.blurredThumb(source);
    addTearDown(thumb.dispose);
    expect(thumb.width, 40);
    expect(thumb.height, 60);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(width: 300, height: 400, child: KDetailHeroPlaceholder(source: source)),
      ),
    );
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(raw.image, isNotNull);
    expect(raw.image!.width, 40, reason: 'a few dozen pixels stretched: no live blur');
    expect(raw.fit, BoxFit.cover);
    expect(raw.color, isNotNull, reason: 'darkened');
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(width: 300, height: 400, child: KDetailHeroPlaceholder(key: ValueKey('none'), source: null)),
      ),
    );
    expect(find.byType(RawImage), findsNothing);
    expect(tester.widget<ColoredBox>(find.byType(ColoredBox)).color, KColors.surface);
  });

  testWidgets('a source that arrives late fills a missing stand-in, and is never swapped afterwards', (tester) async {
    final first = (await tester.runAsync(() => createTestImage(width: 20, height: 30)))!;
    final second = (await tester.runAsync(() => createTestImage(width: 30, height: 30)))!;
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    Widget host(ui.Image? source) => Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(width: 300, height: 400, child: KDetailHeroPlaceholder(source: source)),
    );
    await tester.pumpWidget(host(null));
    expect(find.byType(RawImage), findsNothing);
    await tester.pumpWidget(host(first));
    final shown = tester.widget<RawImage>(find.byType(RawImage)).image;
    expect(shown, isNotNull);
    await tester.pumpWidget(host(second));
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, same(shown));
  });
}
