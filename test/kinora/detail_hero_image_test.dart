import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_hero_image.dart';
import 'package:plezy/kinora/tokens.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';

import '../test_helpers/media_items.dart';

void main() {
  tearDown(KDetailHeroImage.debugReset);

  test('the hero box: phones keep 0.76 of the height, landscape tablets a lower band, width is the viewport', () {
    expect(KDetailHeroImage.boxFor(const Size(412, 915)), const Size(412, 640));
    expect(KDetailHeroImage.boxFor(const Size(412, 915), tablet: true), const Size(412, 640));
    expect(KDetailHeroImage.boxFor(const Size(1366, 1024), tablet: true).height, closeTo(614.4, 0.01));
    expect(KDetailHeroImage.boxFor(const Size(1180, 820), tablet: true), const Size(1180, 500));
    expect(KDetailHeroImage.boxFor(const Size(820, 1180), tablet: true), const Size(820, 640));
    expect(kinoraDetailHeroHeight(const Size(1180, 820)), 623.2, reason: 'not a tablet: the phone rule');
  });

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
        child: SizedBox(
          width: 300,
          height: 400,
          child: KDetailHeroPlaceholder(source: ValueNotifier<ui.Image?>(source)),
        ),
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

  group('how long a tap waits for the artwork its card warmed', () {
    // An absolute URL needs no server client; nothing in a test answers it,
    // so the image stays "loading" for as long as the test looks.
    final item = testMediaItem(
      id: 'movie-1',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Movie',
      artPath: 'https://images.example.test/art.jpg',
      serverId: 'server-1',
    );

    Future<bool> waitsAfterWarm(WidgetTester tester, {required bool onDisk}) async {
      KDetailHeroImage.debugIsOnDisk = (_) async => onDisk;
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      KDetailHeroImage.warm(tester.element(find.byType(SizedBox)), item, null);
      await tester.pump(); // the disk lookup answers
      if (KDetailHeroImage.isReady(item.globalKey)) return false; // the load failed at once: nothing to hold for
      var done = false;
      unawaited(KDetailHeroImage.whenReady([item.globalKey]).then((_) => done = true));
      await tester.pump();
      final waited = !done;
      await tester.pump(KDetailHeroImage.tapHold + const Duration(milliseconds: 1));
      expect(done, isTrue, reason: 'never past the hold');
      return waited;
    }

    testWidgets('not at all when it still has to be downloaded', (tester) async {
      expect(await waitsAfterWarm(tester, onDisk: false), isFalse);
    });

    testWidgets('a few frames at most when its file is on the device', (tester) async {
      expect(await waitsAfterWarm(tester, onDisk: true), isTrue);
      expect(KDetailHeroImage.tapHold, lessThanOrEqualTo(const Duration(milliseconds: 120)));
    });
  });

  testWidgets('a source that arrives late fills a missing stand-in, and is never swapped afterwards', (tester) async {
    final first = (await tester.runAsync(() => createTestImage(width: 20, height: 30)))!;
    final second = (await tester.runAsync(() => createTestImage(width: 30, height: 30)))!;
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final source = ValueNotifier<ui.Image?>(null);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(width: 300, height: 400, child: KDetailHeroPlaceholder(source: source)),
      ),
    );
    expect(find.byType(RawImage), findsNothing);

    // The listenable alone brings it in: nobody rebuilds the placeholder.
    source.value = first;
    await tester.pump();
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    final shown = raw.image;
    expect(shown, isNotNull);
    expect(raw.opacity!.value, 0, reason: 'fades in, it does not pop');
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<RawImage>(find.byType(RawImage)).opacity!.value, 1);

    source.value = second;
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, same(shown));
  });
}
