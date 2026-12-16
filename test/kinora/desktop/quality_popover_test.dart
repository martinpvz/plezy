import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/playback_choice.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/models/transcode_quality_preset.dart';

KPlaybackChoice _choice() => KPlaybackChoice(
  itemKey: 'k',
  canTranscode: true,
  versions: const [
    MediaVersion(id: 'a', videoResolution: '4k'),
    MediaVersion(id: 'b', videoResolution: '1080'),
  ],
);

Widget _app(KPlaybackChoice choice, GlobalKey buttonKey, {Alignment alignment = const Alignment(0.2, -0.5)}) =>
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: alignment,
          child: Builder(
            builder: (context) => TextButton(
              key: buttonKey,
              onPressed: () {
                final box = buttonKey.currentContext!.findRenderObject()! as RenderBox;
                unawaited(
                  showKPlaybackChoicePopover(context, choice, anchor: box.localToGlobal(Offset.zero) & box.size),
                );
              },
              child: const Text('4K'),
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('opens under the button; a version keeps it open, a quality closes it', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final choice = _choice();
    final key = GlobalKey();
    await tester.pumpWidget(_app(choice, key));

    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();

    final popover = find.byKey(const ValueKey('kplay-popover'));
    expect(popover, findsOneWidget);
    final button = tester.getRect(find.byKey(key));
    final rect = tester.getRect(popover);
    expect(rect.top, closeTo(button.bottom + 8, 0.5));
    expect(rect.center.dx, closeTo(button.center.dx, 1));

    await tester.tap(find.byKey(const ValueKey('kplay-version-1')));
    await tester.pumpAndSettle();
    expect(choice.versionIndex, 1);
    expect(popover, findsOneWidget);

    await tester.tap(find.byKey(ValueKey('kplay-quality-${TranscodeQualityPreset.displayOrder[1].name}')));
    await tester.pumpAndSettle();
    expect(choice.preset, TranscodeQualityPreset.displayOrder[1]);
    expect(popover, findsNothing);
  });

  testWidgets('tapping outside dismisses it', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(_app(_choice(), key));
    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(40, 880));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kplay-popover')), findsNothing);
  });

  testWidgets('near the bottom edge it opens above the button and stays on screen', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(_app(_choice(), key, alignment: const Alignment(0.2, 0.95)));
    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();

    final button = tester.getRect(find.byKey(key));
    final rect = tester.getRect(find.byKey(const ValueKey('kplay-popover')));
    expect(rect.bottom, closeTo(button.top - 8, 0.5));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(900));
  });

  testWidgets('a short window keeps it inside, scrolling its content', (tester) async {
    tester.view.physicalSize = const Size(1440, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(_app(_choice(), key, alignment: const Alignment(0.2, 0.5)));
    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byKey(const ValueKey('kplay-popover')));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(420));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion opens and closes it at once', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final key = GlobalKey();
    await tester.pumpWidget(_app(_choice(), key));
    await tester.tap(find.text('4K'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('kplay-popover')), findsOneWidget);
    await tester.tapAt(const Offset(40, 880));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('kplay-popover')), findsNothing);
  });
}
