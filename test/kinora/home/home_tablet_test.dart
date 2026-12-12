import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/home_hero.dart';
import 'package:plezy/kinora/home/top10_row.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/hub_section.dart';
import 'package:plezy/widgets/media_card.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

void main() {
  setUp(() => debugKinoraPhoneLayoutOverride = true);
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  Future<double> heroHeight(WidgetTester tester, Size size) async {
    late double h;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            h = kinoraHeroHeightFor(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return h;
  }

  group('hero height', () {
    testWidgets('phone keeps kinoraHeroHeight', (tester) async {
      const s = Size(412, 915);
      expect(await heroHeight(tester, s), kinoraHeroHeight(s));
    });

    testWidgets('tablet landscape is about 54% of the height', (tester) async {
      expect(await heroHeight(tester, const Size(1180, 820)), closeTo(820 * 0.54, 0.01));
      expect(await heroHeight(tester, const Size(1280, 800)), closeTo(800 * 0.54, 0.01));
    });

    testWidgets('tablet portrait is about 58%, capped, and follows rotation', (tester) async {
      expect(await heroHeight(tester, const Size(820, 1180)), closeTo(684.4, 0.01));
      expect(await heroHeight(tester, const Size(1180, 820)), closeTo(442.8, 0.01));
      expect(await heroHeight(tester, const Size(820, 1180)), closeTo(684.4, 0.01));
    });
  });

  group('hero content', () {
    Future<void> pumpPage(WidgetTester tester, Size size) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KinoraHeroPage(
              item: testMediaItem(id: 'a', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Glacier'),
              client: null,
              onPlay: () {},
              onOpen: () {},
            ),
          ),
        ),
      );
    }

    testWidgets('the Resume/Play pill is scaled by cardScale on tablets only', (tester) async {
      double pillHeight() => tester
          .getSize(
            find
                .ancestor(
                  of: find.text('Play').evaluate().isEmpty ? find.text('Resume') : find.text('Play'),
                  matching: find.byType(Container),
                )
                .first,
          )
          .height;
      await pumpPage(tester, const Size(412, 915));
      expect(pillHeight(), 46);
      await pumpPage(tester, const Size(1180, 820));
      expect(pillHeight(), closeTo(46 * KTablet.cardScale, 0.01));
      await pumpPage(tester, const Size(820, 1180));
      expect(pillHeight(), closeTo(46 * KTablet.cardScale, 0.01));
    });

    testWidgets('tablet landscape is left-aligned, others centred', (tester) async {
      await pumpPage(tester, const Size(1180, 820));
      final left = tester.getTopLeft(find.text('Play').evaluate().isEmpty ? find.text('Resume') : find.text('Play')).dx;
      expect(left, lessThan(300));
      expect(left, greaterThanOrEqualTo(kKinoraTabletHeroInset));

      await pumpPage(tester, const Size(820, 1180));
      final c = tester.getCenter(find.text('Play').evaluate().isEmpty ? find.text('Resume') : find.text('Play')).dx;
      expect(c, closeTo(410, 60));

      await pumpPage(tester, const Size(412, 915));
      final p = tester.getCenter(find.text('Play').evaluate().isEmpty ? find.text('Resume') : find.text('Play')).dx;
      expect(p, closeTo(206, 40));
    });
  });

  group('card widths', () {
    test('phone values unchanged', () {
      expect(kinoraHubCardWidth(412, wide: false), closeTo((412 - 20 - 3 * 12 - 22) / 3 + 6, 3));
      expect(kinoraHubCardWidth(2000, wide: false), 156);
      expect(kinoraHubCardWidth(2000, wide: true), 346);
    });

    test('tablet caps scale by cardScale', () {
      expect(kinoraHubCardWidth(2000, wide: false, tablet: true), 150 * KTablet.cardScale + 6);
      expect(kinoraHubCardWidth(2000, wide: true, tablet: true), 340 * KTablet.cardScale + 6);
      expect(kinoraHubCardWidth(820, wide: false, tablet: true), greaterThan(kinoraHubCardWidth(820, wide: false)));
    });

    testWidgets('Top 10 posters scale on tablets only', (tester) async {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
      Future<Size> poster(Size size) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: Scaffold(
              body: KTop10Row(
                items: [
                  for (var i = 0; i < 3; i++)
                    testMediaItem(id: 'm$i', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'M$i'),
                ],
              ),
            ),
          ),
        );
        return tester.getSize(find.byType(MediaCard).first);
      }

      expect(await poster(const Size(412, 915)), const Size(112, 168));
      final t = await poster(const Size(820, 1180));
      expect(t.width, closeTo(112 * KTablet.cardScale, 0.01));
      expect(t.height, closeTo(168 * KTablet.cardScale, 0.01));
    });
  });
}
