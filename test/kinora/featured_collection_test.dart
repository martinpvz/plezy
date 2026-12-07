import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/home/featured_collection.dart';
import 'package:plezy/kinora/tokens.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';

import '../test_helpers/media_items.dart';

MediaHub _hub(String title, {String? identifier, List<MediaItem>? items, int? size}) {
  final list = items ?? [testMediaItem(id: 'a', title: 'A'), testMediaItem(id: 'b', title: 'B')];
  return MediaHub(
    id: 'hub',
    identifier: identifier,
    title: title,
    type: 'movie',
    items: list,
    size: size ?? list.length,
  );
}

void main() {
  group('season detection', () {
    test('a Christmas hub, in the languages servers title it in', () {
      for (final title in [
        'Especial de temporada: Navidad en familia',
        'Christmas Movies',
        'Películas navideñas',
        'Films de Noël',
        'Weihnachtsfilme',
      ]) {
        expect(KSeasonTheme.forHub(_hub(title))?.season, KSeason.christmas, reason: title);
      }
    });

    test('other seasons get their own palette; an unnamed season a neutral one', () {
      expect(KSeasonTheme.forHub(_hub('Halloween'))?.season, KSeason.halloween);
      final neutral = KSeasonTheme.forHub(_hub('Especial de temporada: Verano'));
      expect(neutral?.season, KSeason.neutral);
      expect(neutral!.titleFor(_hub('Especial de temporada: Verano')), 'Verano');
      expect(KSeasonTheme.forHub(_hub('Anything', identifier: 'home.seasonal'))?.season, KSeason.neutral);
    });

    test('ordinary hubs stay plain rows', () {
      for (final title in ['Continue Watching', 'Recently Added Movies', 'Top Rated', 'Season 1']) {
        expect(KSeasonTheme.forHub(_hub(title)), isNull, reason: title);
      }
    });

    test('season titles come from the strings', () {
      expect(KSeasonTheme.christmas.titleFor(_hub('x')), t.kinoraHome.christmasTitle);
      expect(KSeasonTheme.halloween.titleFor(_hub('x')), t.kinoraHome.halloweenTitle);
    });
  });

  test('the sky paints for every season (and bakes its edge fades in)', () async {
    for (final theme in [KSeasonTheme.christmas, KSeasonTheme.halloween, KSeasonTheme.neutral]) {
      final recorder = ui.PictureRecorder();
      paintSeasonSky(Canvas(recorder), const Size(390, 560), theme, fadeColor: KColors.bg);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(390, 560);
      final bytes = (await image.toByteData())!;
      // Top-left pixel: faded into the page's black.
      expect(bytes.getUint8(0) + bytes.getUint8(1) + bytes.getUint8(2), lessThan(12), reason: '${theme.season}');
      // Middle of the section: the sky, not black.
      final mid = (280 * 390 + 60) * 4;
      expect(bytes.getUint8(mid) + bytes.getUint8(mid + 1) + bytes.getUint8(mid + 2), greaterThan(24));
      image.dispose();
      picture.dispose();
    }
  });

  testWidgets('the section: caps label, serif title, count, posters and the Explore pill', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final items = [
      testMediaItem(id: 'new', title: 'New One', addedAt: now - 3600),
      testMediaItem(id: 'old', title: 'Old One', addedAt: now - 90 * 86400),
      testMediaItem(id: 'third', title: 'Third'),
    ];
    final hub = _hub('Especial de temporada: Navidad', items: items, size: 24);
    var explored = 0;
    final tapped = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: KColors.bg,
          body: ListView(
            children: [
              KFeaturedCollection(
                hub: hub,
                theme: KSeasonTheme.forHub(hub)!,
                onExplore: () => explored++,
                onItemTap: (item) => tapped.add(item.id),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text(t.kinoraHome.featuredCollection.toUpperCase()), findsOneWidget);
    final title = find.text(t.kinoraHome.christmasTitle);
    expect(title, findsOneWidget);
    final style = tester.widget<Text>(title).style!;
    expect(style.fontFamily, 'Playfair Display');
    expect(style.fontStyle, FontStyle.italic);
    expect(style.fontSize, 42);
    expect(style.shadows, isNotEmpty, reason: 'the warm glow');
    expect(tester.getRect(title).left, KSpace.screenH);
    expect(find.text(t.kinoraHome.seasonalCount(n: 24)), findsOneWidget, reason: "the server's total, not the page");

    // Posters: 132×198, on the page inset.
    final posters = find.byWidgetPredicate((w) => w is ClipRRect && w.borderRadius == BorderRadius.circular(14));
    expect(posters, findsNWidgets(3));
    expect(tester.getSize(posters.first), const Size(132, 198));
    expect(tester.getRect(posters.first).left, KSpace.screenH);
    expect(find.text(t.kinoraHome.recentlyAddedBadge), findsOneWidget, reason: 'only the item added this fortnight');

    // Painted once into a texture: no blur, no mask layers.
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    final sky = tester.widgetList<RawImage>(find.byType(RawImage)).firstWhere((raw) => raw.fit == BoxFit.fill);
    expect(sky.image, isNotNull);
    final first = sky.image;
    await tester.drag(find.byType(ListView).first, const Offset(0, -60));
    await tester.pump();
    final again = tester.widgetList<RawImage>(find.byType(RawImage)).firstWhere((raw) => raw.fit == BoxFit.fill);
    expect(again.image, same(first), reason: 'scrolling reuses the texture');

    final explorePill = find
        .ancestor(of: find.text(t.kinoraHome.exploreAll), matching: find.byType(DecoratedBox))
        .first;
    expect(tester.getSize(explorePill).width, lessThan(300));
    expect(tester.getRect(explorePill).left, greaterThan(40));
    await tester.tap(find.text(t.kinoraHome.exploreAll));
    await tester.pumpAndSettle();
    expect(explored, 1);

    await tester.tapAt(tester.getCenter(posters.first));
    await tester.pumpAndSettle();
    expect(tapped, ['new']);
  });
}
