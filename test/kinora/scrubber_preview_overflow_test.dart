import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/player/scrubber.dart';
import 'package:plezy/services/scrub_preview_source.dart';

// 1x1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  for (final w in [320.0, 360.0]) {
    for (final scale in [1.0, 1.3, 2.0, 3.0]) {
      for (final withFrame in [true, false]) {
        testWidgets('scrub preview $w x$scale frame=$withFrame', (tester) async {
          tester.view.physicalSize = Size(w, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: PlayerScrubber(
                      position: const Duration(minutes: 3),
                      duration: const Duration(hours: 2),
                      onSeek: (_) {},
                      onSeekEnd: (_) {},
                      thumbnailDataBuilder: withFrame ? (_) => BytesScrubFrame(_png) : null,
                    ),
                  ),
                ),
              ),
            ),
          );
          final g = await tester.startGesture(tester.getCenter(find.byType(PlayerScrubber)));
          await g.moveBy(const Offset(40, 0));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 400));
          await g.moveBy(const Offset(-200, 0));
          await tester.pump(const Duration(milliseconds: 400));
          await g.up();
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
