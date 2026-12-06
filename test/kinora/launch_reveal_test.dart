import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/splash/kinora_launch_reveal.dart';
import 'package:plezy/kinora/splash/kinora_logo.dart';

void main() {
  setUp(KinoraLaunchReveal.debugReset);

  test('the logo path fills its SVG viewBox', () {
    final bounds = KinoraLogoPath.path.getBounds();
    expect(bounds.left, closeTo(KinoraLogoPath.viewBox.left, 3));
    expect(bounds.top, closeTo(KinoraLogoPath.viewBox.top, 3));
    expect(bounds.right, closeTo(KinoraLogoPath.viewBox.right, 3));
    expect(bounds.bottom, closeTo(KinoraLogoPath.viewBox.bottom, 3));
    // The reveal origin sits inside the mark (its middle block).
    final origin = Offset(
      KinoraLogoPath.viewBox.left + KinoraLogoPath.viewBox.width * KinoraLogoPath.revealOrigin.dx,
      KinoraLogoPath.viewBox.top + KinoraLogoPath.viewBox.height * KinoraLogoPath.revealOrigin.dy,
    );
    expect(KinoraLogoPath.path.contains(origin), isTrue);
  });

  test('relative commands match their absolute form', () {
    final abs = parseSvgPathData('M10 10 L20 10 L20 20 Z').getBounds();
    final rel = parseSvgPathData('m10 10 l10 0 v10 z').getBounds();
    expect(rel, abs);
  });

  Widget app() => MaterialApp(
    navigatorObservers: [KinoraLaunchObserver()],
    builder: (context, child) => KinoraLaunchReveal(child: child!),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Text('home'))),
        child: const Text('splash'),
      ),
    ),
  );

  Finder overlay() =>
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_RevealPainter');

  testWidgets('waits for the first real screen, reveals it, then leaves the tree', (tester) async {
    await tester.pumpWidget(app());
    expect(overlay(), findsNothing);

    await tester.tap(find.text('splash'));
    await tester.pump();
    expect(overlay(), findsOneWidget);

    await tester.pumpAndSettle();
    expect(overlay(), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('plays only once per process', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await tester.tap(find.text('splash'));
    await tester.pump();
    expect(overlay(), findsNothing);
  });
}
