import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/still_image.dart';

import '../test_helpers/frame_audit.dart';

// Why artwork is not an [Image].
//
// Device trace (120 Hz phone, profile build): the frame a pushed page lands
// in took 12.5 to 14.4 ms on the UI thread, 10 to 11 ms of it in layout, and
// the first frame of the pop 15 to 19 ms (layout 12.5 to 16 ms). Both are the
// page underneath: its route goes offstage and comes back, which flips
// TickerMode, and every Image depends on it. Each one resolves its provider
// again, leaves or rejoins its stream and is rebuilt; under a row's
// LayoutBuilder that happens inside layout and re-runs the row's layout.

/// An image stream a test feeds by hand.
class _Completer extends ImageStreamCompleter {
  void frame(ui.Image image) => setImage(ImageInfo(image: image.clone()));
  void fail() => reportError(exception: StateError('no image'), silent: true);

  int get listenerCount => _listeners;
  int _listeners = 0;

  @override
  void addListener(ImageStreamListener listener) {
    _listeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(ImageStreamListener listener) {
    _listeners--;
    super.removeListener(listener);
  }
}

class _Provider extends ImageProvider<_Provider> {
  _Provider(this.completer);
  final _Completer completer;

  /// Times it was resolved: an image widget asks for the key each time.
  int resolves = 0;

  @override
  Future<_Provider> obtainKey(ImageConfiguration configuration) {
    resolves++;
    return SynchronousFuture<_Provider>(this);
  }

  @override
  ImageStreamCompleter loadImage(_Provider key, ImageDecoderCallback decode) => completer;
}

void main() {
  late ui.Image pixels;

  setUpAll(() async {
    pixels = await createTestImage(width: 4, height: 6);
  });

  setUp(() => PaintingBinding.instance.imageCache.clear());

  RawImage raw(WidgetTester tester) => tester.widget<RawImage>(find.byType(RawImage));

  testWidgets('shows its image, in the frame it is built when the image is there', (tester) async {
    final completer = _Completer()..frame(pixels);
    final frames = <(int?, bool)>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: StillImage(
            image: _Provider(completer),
            width: 40,
            height: 60,
            fit: BoxFit.cover,
            frameBuilder: (context, child, frame, sync) {
              frames.add((frame, sync));
              return child;
            },
          ),
        ),
      ),
    );
    expect(raw(tester).image, isNotNull);
    expect(raw(tester).fit, BoxFit.cover);
    expect(tester.getSize(find.byType(RawImage)), const Size(40, 60));
    expect(frames.last, (0, true));
    expect(tester.getSemantics(find.byType(RawImage)).label, isEmpty, reason: 'artwork is not announced');
  });

  testWidgets('an image that arrives later is not reported as there from the start', (tester) async {
    final completer = _Completer();
    final frames = <(int?, bool)>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StillImage(
          image: _Provider(completer),
          frameBuilder: (context, child, frame, sync) {
            frames.add((frame, sync));
            return child;
          },
        ),
      ),
    );
    expect(raw(tester).image, isNull);
    expect(frames.last, (null, false));

    completer.frame(pixels);
    await tester.pump();
    expect(raw(tester).image, isNotNull);
    expect(frames.last, (0, false));
  });

  testWidgets('keeps the frame in hand while another image is on its way', (tester) async {
    final first = _Completer()..frame(pixels);
    final second = _Completer();
    Widget image(_Provider provider) =>
        Directionality(textDirection: TextDirection.ltr, child: StillImage(image: provider));
    await tester.pumpWidget(image(_Provider(first)));
    final shown = raw(tester).image;
    expect(shown, isNotNull);

    await tester.pumpWidget(image(_Provider(second)));
    expect(raw(tester).image, same(shown), reason: 'gapless');
    expect(first.listenerCount, 0);
    // This widget's, and the image cache's until the image is there.
    expect(second.listenerCount, greaterThanOrEqualTo(1));

    second.frame(pixels);
    await tester.pump();
    expect(raw(tester).image, isNot(same(shown)));
  });

  testWidgets('a failed load goes to the error builder, and does not reach FlutterError', (tester) async {
    final completer = _Completer();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StillImage(
          image: _Provider(completer),
          errorBuilder: (context, error, stack) => const Text('broken'),
        ),
      ),
    );
    completer.fail();
    await tester.pump();
    expect(find.text('broken'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('a page covered and uncovered (TickerMode off and on)', () {
    const count = 40;

    final enabled = ValueNotifier<bool>(true);
    setUp(() => enabled.value = true);

    /// [count] images in rows, each row under a LayoutBuilder (a hub row's
    /// own), under a ticker mode that follows [enabled]. Nothing else changes
    /// when it flips: the page is one widget, as under a route.
    Widget page(Widget Function(int index) image) {
      final rows = Column(
        children: [
          for (var row = 0; row < 4; row++)
            LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  for (var i = 0; i < count ~/ 4; i++) SizedBox(width: 20, height: 30, child: image(row * 10 + i)),
                ],
              ),
            ),
        ],
      );
      return Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<bool>(
          valueListenable: enabled,
          builder: (context, enabled, child) => TickerMode(enabled: enabled, child: child!),
          child: rows,
        ),
      );
    }

    testWidgets('costs a StillImage nothing: no resolve, no rebuild, no layout', (tester) async {
      final providers = [for (var i = 0; i < count; i++) _Provider(_Completer()..frame(pixels))];
      await tester.pumpWidget(page((i) => StillImage(image: providers[i])));
      expect(find.byType(RawImage), findsNWidgets(count));
      final resolves = [for (final provider in providers) provider.resolves];

      for (final value in [false, true]) {
        enabled.value = value;
        final frame = await auditFrame(tester);
        expect(frame.built(TickerMode), 1);
        expect(frame.built(StillImage), 0, reason: 'enabled: $value, $frame');
        expect(frame.laidOut('_RenderLayoutBuilder'), 0, reason: '$frame');
        expect(frame.laidOut('RenderImage'), 0, reason: '$frame');
        expect([for (final provider in providers) provider.resolves], resolves);
        expect(
          [for (final provider in providers) provider.completer.listenerCount],
          everyElement(1),
          reason: 'still listening: the image cache keeps counting the image as live',
        );
      }
    });

    testWidgets('costs an Image a resolve, a rebuild and its row\'s layout (the reason for StillImage)', (
      tester,
    ) async {
      final providers = [for (var i = 0; i < count; i++) _Provider(_Completer()..frame(pixels))];
      await tester.pumpWidget(page((i) => Image(image: providers[i], gaplessPlayback: true)));
      final resolves = providers.fold<int>(0, (sum, provider) => sum + provider.resolves);

      enabled.value = false;
      final frame = await auditFrame(tester);
      expect(frame.built(Image), count, reason: '$frame');
      expect(frame.laidOut('_RenderLayoutBuilder'), 4);
      expect(providers.fold<int>(0, (sum, provider) => sum + provider.resolves), resolves + count);
    });

    testWidgets('pauses an animated image, as Image does', (tester) async {
      final completer = _Completer()..frame(pixels);
      final provider = _Provider(completer);
      await tester.pumpWidget(page((i) => i == 0 ? StillImage(image: provider) : const SizedBox()));
      expect(completer.listenerCount, 1);
      // A second frame: it is animated.
      completer.frame(pixels);
      await tester.pump();

      enabled.value = false;
      await tester.pump();
      expect(completer.listenerCount, 0, reason: 'no frames are asked for under a covered page');
      expect(raw(tester).image, isNotNull, reason: 'the frame in hand stays');

      enabled.value = true;
      await tester.pump();
      expect(completer.listenerCount, 1);
      await tester.pump();
      expect(raw(tester).image, isNotNull);
    });
  });
}
