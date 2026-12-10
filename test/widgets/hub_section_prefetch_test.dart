import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/locked_hub_controller.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/hub_section.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/row_image_prefetch.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  tearDown(() => RowImagePrefetcher.debugOnPrecache = null);

  List<MediaItem> movies(int n) => [
    for (var i = 0; i < n; i++)
      testMediaItem(
        id: 'movie_$i',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'Movie $i',
        thumbPath: 'https://img.test/poster_$i.jpg',
      ),
  ];

  Future<ScrollController> pumpRow(WidgetTester tester, List<MediaItem> items) async {
    tester.view.physicalSize = const Size(1170, 2532); // 390 x 844 @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final hub = MediaHub(id: 'movies', title: 'Movies', type: 'movie', items: items, size: items.length);
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: Scaffold(
          body: ListView(
            children: [HubSection(hub: hub, focusMemory: HubFocusMemory(), icon: Symbols.movie_rounded)],
          ),
        ),
      ),
    );
    await tester.pump();
    return tester.widget<ListView>(find.byType(ListView).last).controller!;
  }

  testWidgets('a phone row warms the posters past its right edge, then follows the scroll', (tester) async {
    final precached = <ImageProvider>[];
    RowImagePrefetcher.debugOnPrecache = precached.add;

    final controller = await pumpRow(tester, movies(14));

    // Three posters and a peek are on screen; the next ones are warmed
    // without being built.
    expect(precached, hasLength(3));
    expect(find.text('Movie 7'), findsNothing, reason: 'warming builds no card');
    final firstBatch = precached.length;

    controller.jumpTo(600);
    await tester.pump();
    expect(precached.length, greaterThan(firstBatch));

    // Moving within the same window asks for nothing again.
    final seen = precached.length;
    controller.jumpTo(601);
    await tester.pump();
    expect(precached.length, seen);
  });

  testWidgets('the warmed provider is the one the card requests', (tester) async {
    final precached = <ImageProvider>[];
    RowImagePrefetcher.debugOnPrecache = precached.add;

    final controller = await pumpRow(tester, movies(14));
    expect(precached, isNotEmpty);

    controller.jumpTo(300);
    await tester.pump();
    final shown = [
      for (final w in tester.allWidgets)
        if (w.runtimeType.toString() == '_FadeInNetworkImage') (w as dynamic).image as ImageProvider,
    ];
    expect(shown, isNotEmpty);
    expect(precached.where(shown.contains), isNotEmpty, reason: 'same URL, cache key and decode size');
  });

  testWidgets('a short row warms nothing', (tester) async {
    final precached = <ImageProvider>[];
    RowImagePrefetcher.debugOnPrecache = precached.add;
    await pumpRow(tester, movies(4));
    expect(precached, isEmpty);
    expect(find.byType(MediaCard), findsWidgets);
  });
}
