import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/profile/avatar_crop_screen.dart';

Future<Uint8List> _png(int w, int h) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = Colors.teal);
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Matcher _rect(double l, double t, double r, double b) => predicate<Rect>(
  (rect) =>
      (rect.left - l).abs() < 1e-6 &&
      (rect.top - t).abs() < 1e-6 &&
      (rect.right - r).abs() < 1e-6 &&
      (rect.bottom - b).abs() < 1e-6,
  'rect ($l, $t, $r, $b)',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  group('avatarCropRectFor (viewer transform -> normalized crop rect)', () {
    // A 2:1 picture laid out at 560 x 280 (its short side fills the 280 circle).
    const content = Size(560, 280);

    test('untouched, centred: the middle square', () {
      final m = Matrix4.identity()..translateByDouble(-140, 0, 0, 1);
      expect(avatarCropRectFor(m, content: content), _rect(0.25, 0, 0.75, 1));
    });

    test('panned to the left edge', () {
      expect(avatarCropRectFor(Matrix4.identity(), content: content), _rect(0, 0, 0.5, 1));
    });

    test('zoomed 2x: half of the height, a quarter of the width of the 2:1 picture', () {
      // p -> 2p - (140, 0): the viewport shows scene x 70..210, y 0..140.
      final m = Matrix4.identity()
        ..translateByDouble(-140, 0, 0, 1)
        ..scaleByDouble(2, 2, 1, 1);
      expect(avatarCropRectFor(m, content: content), _rect(70 / 560, 0, 210 / 560, 0.5));
    });

    test('portrait picture, zoomed and panned down', () {
      const portrait = Size(280, 560);
      // 3x zoom, top-left of the viewport at scene (0, 280).
      final m = Matrix4.identity()
        ..translateByDouble(0, -3 * 280, 0, 1)
        ..scaleByDouble(3, 3, 1, 1);
      final r = avatarCropRectFor(m, content: portrait);
      expect(r.left, closeTo(0, 1e-9));
      expect(r.width, closeTo(1 / 3, 1e-9));
      expect(r.top, closeTo(0.5, 1e-9));
      expect(r.height, closeTo(1 / 6, 1e-9));
      // Always a square in picture pixels.
      expect(r.width * portrait.width, closeTo(r.height * portrait.height, 1e-6));
    });

    test('is clamped to the picture', () {
      final m = Matrix4.identity()..translateByDouble(500, 0, 0, 1);
      final r = avatarCropRectFor(m, content: content);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(1));
    });
  });

  group('AvatarCropScreen', () {
    Future<Rect?> run(WidgetTester tester, Uint8List bytes, Future<void> Function() interact) async {
      Rect? result;
      var done = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await Navigator.of(
                      context,
                    ).push<Rect>(MaterialPageRoute(builder: (_) => AvatarCropScreen(bytes: bytes)));
                    done = true;
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      // The picture decodes on the real event loop.
      for (var i = 0; i < 20 && find.byType(InteractiveViewer).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Let the route finish sliding in.
      await tester.pump(const Duration(milliseconds: 500));
      await interact();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(done, isTrue);
      return result;
    }

    testWidgets('"Usar" returns the square the viewer shows (centred at first)', (tester) async {
      final bytes = (await tester.runAsync(() => _png(200, 100)))!;
      final rect = await run(tester, bytes, () async {
        expect(find.text(t.common.cancel), findsOneWidget);
        await tester.tap(find.text(t.profiles.avatarPicker.cropUse));
      });
      expect(rect, _rect(0.25, 0, 0.75, 1));
    });

    testWidgets('pinch/pan: the viewer transform is what gets mapped to the crop rect', (tester) async {
      final bytes = (await tester.runAsync(() => _png(200, 100)))!;
      final rect = await run(tester, bytes, () async {
        final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
        // 2x zoom with the viewport on the picture's top-left corner.
        viewer.transformationController!.value = Matrix4.identity()..scaleByDouble(2, 2, 1, 1);
        await tester.pump();
        await tester.tap(find.text(t.profiles.avatarPicker.cropUse));
      });
      // Content is 560 x 280: the viewport shows scene 0..140 on both axes.
      expect(rect, _rect(0, 0, 140 / 560, 0.5));
    });

    testWidgets('"Cancelar" returns nothing', (tester) async {
      final bytes = (await tester.runAsync(() => _png(100, 100)))!;
      final rect = await run(tester, bytes, () async {
        await tester.tap(find.text(t.common.cancel));
      });
      expect(rect, isNull);
    });

    testWidgets('a picture that cannot be decoded shows the error and keeps "Usar" off', (tester) async {
      await tester.pumpWidget(MaterialApp(home: AvatarCropScreen(bytes: Uint8List.fromList([1, 2, 3]))));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(t.profiles.avatarPicker.importFailed), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsNothing);
    });
  });
}
