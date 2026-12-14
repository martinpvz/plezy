import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/home/card_overlays.dart';
import 'package:plezy/kinora/home/home_hero.dart';
import 'package:plezy/kinora/onboarding/welcome_view.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/value_sheet.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/theme/mono_theme.dart';

import '../test_helpers/media_items.dart';

/// Kinora's pills, chips and hero blocks at 320 px wide, Spanish, with large
/// system text: each must lay out without a RenderFlex overflow.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Inter')
      ..addFont(
        Future.value(
          ByteData.view(Uint8List.fromList(File('assets/fonts/InterVariable.ttf').readAsBytesSync()).buffer),
        ),
      );
    await loader.load();
    await LocaleSettings.setLocale(AppLocale.es);
  });
  tearDownAll(() => LocaleSettings.setLocaleSync(AppLocale.en));
  setUp(() => debugKinoraPhoneLayoutOverride = true);
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  Future<void> pumpAt(WidgetTester tester, double scale, Widget child) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: c!,
        ),
        home: Scaffold(body: child),
      ),
    );
    await tester.pump();
  }

  for (final scale in [1.3, 2.0]) {
    testWidgets('home hero Reanudar pill x$scale', (tester) async {
      await pumpAt(
        tester,
        scale,
        KinoraHeroPage(
          item: testMediaItem(
            id: 'a',
            backend: MediaBackend.plex,
            kind: MediaKind.movie,
            title: 'Glacier',
            durationMs: 7200000,
            viewOffsetMs: 2000000,
          ),
          client: null,
          onPlay: () {},
          onOpen: () {},
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Reanudar'), findsOneWidget);
    });

    testWidgets('pill chips x$scale', (tester) async {
      await pumpAt(
        tester,
        scale,
        Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: KPillChips<int>(
              values: const [5, 10, 30, 60, 120],
              selected: 30,
              labelOf: (v) => '$v min',
              onSelected: (_) {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('welcome view x$scale', (tester) async {
      await pumpAt(tester, scale, KWelcomeView(onStart: () {}));
      expect(tester.takeException(), isNull);
    });

    testWidgets('next-episode capsule on a continue card x$scale', (tester) async {
      await pumpAt(
        tester,
        scale,
        Center(
          child: SizedBox(
            width: 240,
            height: 135,
            child: KContinueCardOverlay(
              item: testMediaItem(
                id: 'e',
                backend: MediaBackend.plex,
                kind: MediaKind.episode,
                title: 'Episodio con un título muy largo',
                index: 12,
                parentIndex: 3,
                durationMs: 2700000,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
