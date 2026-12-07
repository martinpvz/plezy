import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/cycling_media_backdrop.dart';

/// An image that is already decoded (a cache hit on a device).
class _Decoded extends ImageProvider<_Decoded> {
  _Decoded(this.image);
  final ui.Image image;

  @override
  Future<_Decoded> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_Decoded>(this);

  @override
  ImageStreamCompleter loadImage(_Decoded key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone())));
}

/// An image that arrives when [ready] completes (a network load).
class _Loading extends ImageProvider<_Loading> {
  _Loading(this.ready);
  final Future<ImageInfo> ready;

  @override
  Future<_Loading> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_Loading>(this);

  @override
  ImageStreamCompleter loadImage(_Loading key, ImageDecoderCallback decode) => OneFrameImageStreamCompleter(ready);
}

void main() {
  const fade = Duration(milliseconds: 200);

  Widget host(ImageProvider provider, {VoidCallback? onFirstArtwork}) => MaterialApp(
    home: SizedBox(
      width: 320,
      height: 180,
      child: CyclingMediaBackdrop(
        mediaKey: 'movie',
        imagePaths: const ['/art.jpg'],
        client: null,
        imageProviderResolver: (_) => provider,
        width: 320,
        height: 180,
        fallbackColor: Colors.black,
        fadeInInitial: true,
        fadeDuration: fade,
        onFirstArtwork: onFirstArtwork,
      ),
    ),
  );

  List<double> opacities(WidgetTester tester) => [
    for (final image in tester.widgetList<RawImage>(find.byType(RawImage)))
      if (image.image != null) image.opacity?.value ?? 1.0,
  ];

  tearDown(() {
    imageCache.clear();
    imageCache.clearLiveImages();
  });

  testWidgets('fadeInInitial: an already decoded image is fully there in the first frame', (tester) async {
    final image = (await tester.runAsync(() => createTestImage(width: 4, height: 4)))!;
    var reported = 0;
    await tester.pumpWidget(host(_Decoded(image), onFirstArtwork: () => reported++));
    // (The first frame painted it at full opacity as the incoming layer; this
    // one makes it the settled layer.)
    await tester.pump();

    expect(opacities(tester), [1.0], reason: 'painted at once, nothing to fade from');
    expect(reported, 1);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(opacities(tester), [1.0], reason: 'and it never fades or flickers afterwards');
    }
    expect(reported, 1);
  });

  testWidgets('fadeInInitial: an image that has to load fades in once', (tester) async {
    final image = (await tester.runAsync(() => createTestImage(width: 4, height: 4)))!;
    final ready = Completer<ImageInfo>();
    var reported = 0;
    await tester.pumpWidget(host(_Loading(ready.future), onFirstArtwork: () => reported++));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacities(tester), isEmpty, reason: 'nothing stands in for it while it loads');
    expect(reported, 0);

    ready.complete(ImageInfo(image: image.clone()));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacities(tester).single, inExclusiveRange(0.0, 1.0));
    await tester.pump(fade);
    await tester.pump();
    expect(opacities(tester), [1.0]);
    expect(reported, 1);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(opacities(tester), [1.0]);
    }
  });
}
