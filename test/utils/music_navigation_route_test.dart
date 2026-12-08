import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/device_performance.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/utils/music_navigation.dart';

import '../test_helpers/layer_audit.dart';

// The now-playing page used to fade in while it slid: the whole page in an
// opacity layer, an offscreen target whose size (what is on screen of the
// page) changes with every frame of the slide. Impeller's render-target cache
// only hands a target back for exactly the same size, so every frame of the
// transition allocated one.

const _frame120 = Duration(microseconds: 8333);

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).push(
              nowPlayingRoute(
                duration: const Duration(milliseconds: 400),
                builder: (context) => const ColoredBox(key: ValueKey('now-playing'), color: Colors.indigo),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tapAt(const Offset(200, 400));
  await tester.pump();
}

/// Nothing of the frame is drawn offscreen. (At rest the page holds the 2x2
/// filter that keeps the engine's backdrop target: see `KSlidePage`.)
void _expectNoLayer(WidgetTester tester, String when) {
  for (final pass in offscreenPasses(tester)) {
    expect(pass.isBackdrop, isTrue, reason: '$when: $pass');
    expect(pass.bounds?.size, const Size(2, 2), reason: '$when: $pass');
  }
}

void main() {
  setUp(() => DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto));
  tearDown(() {
    DevicePerformance.debugReset();
    debugKinoraPhoneLookOverride = null;
  });

  testWidgets('phones: the now-playing page comes up from the bottom edge with no offscreen layer', (tester) async {
    debugKinoraPhoneLookOverride = true;
    await _open(tester);
    final page = find.byKey(const ValueKey('now-playing'));
    var frames = 0;
    var lastTop = 800.0;
    for (var i = 0; i < 200 && tester.binding.transientCallbackCount > 0; i++) {
      await tester.pump(_frame120);
      frames++;
      _expectNoLayer(tester, 'frame $i');
      final top = tester.getTopLeft(page).dy;
      expect(top, lessThanOrEqualTo(lastTop), reason: 'frame $i');
      lastTop = top;
    }
    expect(frames, greaterThan(30));
    expect(tester.getTopLeft(page), Offset.zero);

    Navigator.of(tester.element(page)).pop();
    await tester.pump();
    for (var i = 0; i < 200 && tester.binding.transientCallbackCount > 0; i++) {
      await tester.pump(_frame120);
      _expectNoLayer(tester, 'pop frame $i');
    }
    expect(page, findsNothing);
  });

  testWidgets('TV and desktop keep the slide with a fade', (tester) async {
    debugKinoraPhoneLookOverride = false;
    await _open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(offscreenPasses(tester).map((pass) => pass.layer), [isA<OpacityLayer>()]);
    await tester.pumpAndSettle();
    expect(offscreenPasses(tester), isEmpty);
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);
  });
}
