import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/focus/locked_hub_controller.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/formatters.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/kinora/home/card_overlays.dart';
import 'package:plezy/kinora/hero_source.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/media_progress_bar.dart';
import 'package:plezy/widgets/hub_section.dart';
import 'package:plezy/utils/layout_constants.dart';
import 'package:plezy/widgets/media_grid_delegate.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';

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

  tearDown(() {
    TvDetectionService.debugSetAppleTVOverride(null);
  });

  testWidgets('custom item callbacks own pointer actions', (tester) async {
    final item = testMediaItem(
      id: 'pointer_item',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Pointer Movie',
    );
    MediaItem? tappedItem;
    MediaItem? longPressedItem;

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(
          hub: _hubWith(item),
          focusMemory: HubFocusMemory(),
          icon: Symbols.live_tv_rounded,
          onItemTap: (value) => tappedItem = value,
          onItemLongPress: (value) => longPressedItem = value,
        ),
      ),
    );

    await tester.tap(find.text('Pointer Movie'));
    expect(tappedItem, same(item));

    await tester.longPress(find.text('Pointer Movie'));
    expect(longPressedItem, same(item));
  });

  testWidgets('custom item callbacks own D-pad actions', (tester) async {
    final item = testMediaItem(
      id: 'dpad_item',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'D-pad Movie',
    );
    final hubKey = GlobalKey<HubSectionState>();
    MediaItem? tappedItem;
    MediaItem? longPressedItem;

    await tester.pumpWidget(
      InputModeTracker(
        child: _TestApp(
          child: HubSection(
            key: hubKey,
            hub: _hubWith(item),
            focusMemory: HubFocusMemory(),
            icon: Symbols.live_tv_rounded,
            onItemTap: (value) => tappedItem = value,
            onItemLongPress: (value) => longPressedItem = value,
          ),
        ),
      ),
    );

    hubKey.currentState!.requestFocusAt(0);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(tappedItem, same(item));

    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    expect(longPressedItem, same(item));
  });

  testWidgets('programmatic hub focus scrolls the page only in keyboard mode', (tester) async {
    // Regression: switching to the Explore tab hands focus to the first hub;
    // in touch mode that must not scroll the page (it hid the app bar and
    // search field). Keyboard/D-pad focus keeps scrolling the hub into view.
    final item = testMediaItem(
      id: 'scroll_item',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Scroll Movie',
    );
    final hubKey = GlobalKey<HubSectionState>();
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);

    await tester.pumpWidget(
      InputModeTracker(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scrollController,
              child: Column(
                children: [
                  const SizedBox(height: 900),
                  HubSection(
                    key: hubKey,
                    hub: _hubWith(item),
                    focusMemory: HubFocusMemory(),
                    icon: Symbols.live_tv_rounded,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    hubKey.currentState!.requestFocusFromMemory();
    await tester.pumpAndSettle();
    expect(scrollController.offset, 0, reason: 'touch-mode programmatic focus must not scroll the page');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(InputModeTracker.currentMode, InputMode.keyboard, reason: 'arrow key must enter keyboard mode');
    hubKey.currentState!.requestFocusFromMemory();
    await tester.pumpAndSettle();
    expect(scrollController.offset, greaterThan(0), reason: 'keyboard-mode focus scrolls the hub into view');
  });

  testWidgets('grid poster override uses dense 2:3 TV geometry', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    final item = testMediaItem(
      id: 'poster_episode',
      backend: MediaBackend.plex,
      kind: MediaKind.episode,
      title: 'Poster Episode',
      parentIndex: 1,
      index: 2,
      thumbPath: '/episode-thumb.jpg',
      grandparentThumbPath: '/series-poster.jpg',
    );

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(
          hub: _hubWith(item),
          focusMemory: HubFocusMemory(),
          icon: Symbols.live_tv_rounded,
          cardSizing: HubCardSizing.grid,
          episodePosterModeOverride: EpisodePosterMode.seriesPoster,
        ),
      ),
    );

    final mediaCard = tester.widget<MediaCard>(find.byType(MediaCard));
    expect(mediaCard.episodePosterModeOverride, EpisodePosterMode.seriesPoster);

    final poster = find.descendant(of: find.byType(MediaCard), matching: find.byType(ClipRRect)).first;
    final posterSize = tester.getSize(poster);
    expect(posterSize.height / posterSize.width, closeTo(1.5, 0.001));

    final outerPadding = tester.widget<Padding>(
      find.descendant(of: find.byType(HubSection), matching: find.byType(Padding)).first,
    );
    expect(outerPadding.padding.resolve(TextDirection.ltr).bottom, 0);
  });

  testWidgets('clip-only hub keeps 16:9 cards in a poster episode mode', (tester) async {
    // Clips (home videos) are wide in every mode; only episode/mixed hubs
    // should fold the poster preference back to 2:3 (#2036).
    final item = testMediaItem(
      id: 'home_video',
      backend: MediaBackend.plex,
      kind: MediaKind.clip,
      title: 'Home Video',
      thumbPath: '/video-frame.jpg',
    );

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(
          hub: _hubWith(item),
          focusMemory: HubFocusMemory(),
          icon: Symbols.movie_rounded,
          episodePosterModeOverride: EpisodePosterMode.seriesPoster,
        ),
      ),
    );

    final poster = find.descendant(of: find.byType(MediaCard), matching: find.byType(ClipRRect)).first;
    final posterSize = tester.getSize(poster);
    expect(posterSize.width / posterSize.height, closeTo(16 / 9, 0.001));
  });

  testWidgets('wide hub row cards match the episode grid cell at equal width', (tester) async {
    // One widening scheme (#2039 plan item 3): the row adopts the grid's
    // packed wide cell (1.8x extent before the ceil), never poster cell x 1.5.
    // At 480dp / density 3 the schemes diverge: 240dp vs the old 180dp.
    // Desktop: Kinora phones size their rows from the design instead (below).
    _useDesktopPlatform();
    tester.view.physicalSize = const Size(1440, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final item = testMediaItem(
      id: 'clip_wide',
      backend: MediaBackend.plex,
      kind: MediaKind.clip,
      title: 'Home Video',
      thumbPath: '/video-frame.jpg',
    );

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: _hubWith(item), focusMemory: HubFocusMemory(), icon: Symbols.movie_rounded),
      ),
    );

    final geometry = MediaGridGeometry.resolve(
      context: tester.element(find.byType(HubSection)),
      crossAxisExtent: 480,
      density: LibraryDensity.defaultValue,
      useWideAspectRatio: true,
    );
    final mediaCard = tester.widget<MediaCard>(find.byType(MediaCard));
    expect(mediaCard.width, geometry.itemWidth);
    expect(mediaCard.width, 240);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('hub row cards follow the grid-spacing setting and re-lay out live', (tester) async {
    // #2226: the home rows honour the same setting as the library grid. A
    // row is one row of the grid: its card is the grid's packed cell, and
    // neighbours sit the grid gutter apart — except Tight, where the row
    // keeps its historical 4px (2px per side) so nothing moves on update.
    // Desktop: Kinora phones size their rows from the design instead (below).
    _useDesktopPlatform();
    tester.view.physicalSize = const Size(1440, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final items = [
      for (var i = 0; i < 3; i++)
        testMediaItem(id: 'movie_$i', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Movie $i'),
    ];
    final hub = MediaHub(id: 'movies', title: 'Movies', type: 'movie', items: items, size: items.length);

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: hub, focusMemory: HubFocusMemory(), icon: Symbols.movie_rounded),
      ),
    );

    double cardPitch() {
      final cards = find.byType(MediaCard);
      return tester.getTopLeft(cards.at(1)).dx - tester.getTopLeft(cards.at(0)).dx;
    }

    for (final spacing in GridSpacing.values) {
      await SettingsService.instance.write(SettingsService.gridSpacing, spacing);
      await tester.pump();

      final geometry = MediaGridGeometry.resolve(
        context: tester.element(find.byType(HubSection)),
        crossAxisExtent: 480,
        density: LibraryDensity.defaultValue,
      );
      final card = tester.widget<MediaCard>(find.byType(MediaCard).first);
      expect(card.width, geometry.itemWidth, reason: '$spacing: row card must be the grid cell');

      final expectedGap = spacing == GridSpacing.tight ? 4.0 : spacing.gridGap;
      expect(cardPitch(), closeTo(card.width! + expectedGap, 0.01), reason: '$spacing: card pitch');
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Kinora phone rows: three posters with a peek, 12pt apart, aligned to the page inset', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532); // 390 x 844 @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final items = [
      for (var i = 0; i < 4; i++)
        testMediaItem(id: 'movie_$i', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Movie $i'),
    ];
    final hub = MediaHub(id: 'movies', title: 'Movies', type: 'movie', items: items, size: items.length);

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: hub, focusMemory: HubFocusMemory(), icon: Symbols.movie_rounded),
      ),
    );

    final cards = find.byType(MediaCard);
    final card = tester.widget<MediaCard>(cards.first);
    // (390 - 20 inset - 3 x 12 gap - 22 peek) / 3 = 104pt of artwork, plus
    // the card's own 3pt padding on each side.
    expect(card.width, closeTo(104 + 6, 0.01));
    expect(card.height, closeTo(104 * 1.5, 0.01));
    expect(tester.getTopLeft(cards.at(0)).dx + 3, closeTo(20, 0.01), reason: 'artwork starts at the page inset');
    final pitch = tester.getTopLeft(cards.at(1)).dx - tester.getTopLeft(cards.at(0)).dx;
    expect(pitch - card.width! + 6, closeTo(12, 0.01), reason: '12pt between artworks');
  });

  testWidgets('Kinora phone Continue Watching is a landscape row', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final movie = testMediaItem(
      id: 'movie_cw',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Movie',
      durationMs: 100 * 60000,
      viewOffsetMs: 40 * 60000,
    );
    await tester.pumpWidget(
      _TestApp(
        child: HubSection(
          hub: _hubWith(movie),
          focusMemory: HubFocusMemory(),
          icon: Symbols.play_arrow_rounded,
          isInContinueWatching: true,
        ),
      ),
    );

    final card = tester.widget<MediaCard>(find.byType(MediaCard));
    expect(card.height, closeTo((card.width! - 6) * 168 / 244, 0.01), reason: 'the canvas card: 244×168');

    // Title and progress sit inside the artwork (Apple TV "Up Next"), over a
    // scrim; nothing hangs under the card.
    final overlay = find.byType(KContinueCardOverlay);
    expect(overlay, findsOneWidget);
    final title = find.descendant(of: overlay, matching: find.text('Movie'));
    expect(title, findsOneWidget);
    expect(find.text('Movie'), findsOneWidget, reason: 'no second caption under the card');
    final art = tester.getRect(overlay);
    expect(art.height, closeTo(card.height!, 0.01));
    expect(art.contains(tester.getRect(title).bottomLeft), isTrue);
    expect(find.descendant(of: overlay, matching: find.byType(KProgressBar)), findsOneWidget);
    expect(
      find.descendant(of: overlay, matching: find.text(formatTimeLeft(const Duration(minutes: 60)))),
      findsOneWidget,
    );
    expect(find.descendant(of: overlay, matching: find.byType(BackdropFilter)), findsNothing);
    final row = tester.getRect(find.byType(HubSection));
    expect(row.bottom - art.bottom, lessThan(16), reason: 'no caption band reserved under the row');
    expect(card.mixedHubContext, isTrue, reason: 'movies show their backdrop, not a cropped poster');
    expect(card.episodePosterModeOverride, EpisodePosterMode.episodeThumbnail);
  });

  testWidgets('a reordered phone row moves each card with its item and slides it to its new slot', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final items = [
      for (var i = 0; i < 3; i++)
        testMediaItem(id: 'movie_$i', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Movie $i'),
    ];
    MediaHub hubOf(List<MediaItem> items) =>
        MediaHub(id: 'movies', title: 'Movies', type: 'movie', items: items, size: items.length);
    final memory = HubFocusMemory();
    Widget row(List<MediaItem> items) => _TestApp(
      child: HubSection(hub: hubOf(items), focusMemory: memory, icon: Symbols.movie_rounded),
    );
    Finder cardOf(String title) => find.ancestor(of: find.text(title), matching: find.byType(MediaCard));
    // Where a card is drawn (its transform, a slide in progress included).
    double drawnLeft(String title) {
      final box = tester.renderObject<RenderBox>(cardOf(title));
      return box.localToGlobal(Offset.zero).dx;
    }

    await tester.pumpWidget(row(items));
    final slots = [for (final item in items) drawnLeft(item.title!)];
    final states = {for (final item in items) item.title!: tester.state(cardOf(item.title!))};
    final sources = {
      for (final item in items)
        item.title!: tester.element(find.descendant(of: cardOf(item.title!), matching: find.byType(KHeroSource))),
    };

    // What was watched moves to the front.
    final reordered = [items[2], items[0], items[1]];
    await tester.pumpWidget(row(reordered));

    for (final item in items) {
      expect(tester.state(cardOf(item.title!)), same(states[item.title!]), reason: 'the card moved with its item');
      expect(
        tester.element(find.descendant(of: cardOf(item.title!), matching: find.byType(KHeroSource))),
        same(sources[item.title!]),
        reason: 'and so did what a flying detail page hides and lands on',
      );
    }
    // Nothing jumps: on the frame of the swap every card is drawn where it was.
    expect(drawnLeft('Movie 2'), closeTo(slots[2], 0.5));
    expect(drawnLeft('Movie 0'), closeTo(slots[0], 0.5));
    expect(drawnLeft('Movie 1'), closeTo(slots[1], 0.5));

    await tester.pump(const Duration(milliseconds: 80));
    expect(drawnLeft('Movie 2'), inExclusiveRange(slots[0], slots[2]), reason: 'on its way to the front');
    expect(drawnLeft('Movie 0'), inExclusiveRange(slots[0], slots[1]));

    await tester.pumpAndSettle();
    expect(drawnLeft('Movie 2'), closeTo(slots[0], 0.01));
    expect(drawnLeft('Movie 0'), closeTo(slots[1], 0.01));
    expect(drawnLeft('Movie 1'), closeTo(slots[2], 0.01));
  });

  testWidgets('an item listed twice in a row does not share a key', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final item = testMediaItem(id: 'twice', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Twice');
    final other = testMediaItem(id: 'other', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Other');
    MediaHub hubOf(List<MediaItem> items) =>
        MediaHub(id: 'movies', title: 'Movies', type: 'movie', items: items, size: items.length);
    final memory = HubFocusMemory();

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: hubOf([item, other, item]), focusMemory: memory, icon: Symbols.movie_rounded),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(MediaCard), findsNWidgets(3));

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: hubOf([other, item, item]), focusMemory: memory, icon: Symbols.movie_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(MediaCard), findsNWidgets(3));
  });

  testWidgets('TV shelf wide cards use the rail wide formula, not a tall-card multiplier', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final item = testMediaItem(
      id: 'clip_wide_tv',
      backend: MediaBackend.plex,
      kind: MediaKind.clip,
      title: 'Home Video',
      thumbPath: '/video-frame.jpg',
    );

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: _hubWith(item), focusMemory: HubFocusMemory(), icon: Symbols.movie_rounded),
      ),
    );

    double expectedFor(GridSpacing spacing) => TvBrowseRailLayout.cardWidthFor(
      availableWidth: 960,
      density: LibraryDensity.defaultValue,
      useWideLayout: true,
      scale: TvLayoutConstants.scaleForSize(const Size(960, 540)),
      horizontalPadding: TvLayoutConstants.shelfHorizontalInset * 2,
      itemGap: spacing.gridGap,
    );
    // TV defaults to normal spacing, so the gutter is there from first launch.
    expect(tester.widget<MediaCard>(find.byType(MediaCard)).width, expectedFor(GridSpacing.normal));

    // The shelf fits its cards around the grid-spacing gutter too (#2226).
    await SettingsService.instance.write(SettingsService.gridSpacing, GridSpacing.spacious);
    await tester.pump();
    expect(expectedFor(GridSpacing.spacious), lessThan(expectedFor(GridSpacing.normal)));
    expect(tester.widget<MediaCard>(find.byType(MediaCard)).width, expectedFor(GridSpacing.spacious));
  });

  testWidgets('shows a provider result count in the existing hub header only when supplied', (tester) async {
    final item = testMediaItem(
      id: 'counted_item',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Counted Movie',
    );
    final hub = MediaHub(id: 'counted_hub', title: 'Popular', type: 'mixed', items: [item], size: 237, more: true);

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: hub, focusMemory: HubFocusMemory(), icon: Symbols.movie_rounded),
      ),
    );
    expect(find.text(t.explore.totalResults(n: 237)), findsNothing);

    await tester.pumpWidget(
      _TestApp(
        child: HubSection(hub: hub, focusMemory: HubFocusMemory(), icon: Symbols.movie_rounded, totalResults: 237),
      ),
    );
    expect(find.text(t.explore.totalResults(n: 237)), findsOneWidget);
  });

  testWidgets('restores within one owner but resets for a fresh owner', (tester) async {
    final items = [
      for (var index = 0; index < 3; index++)
        testMediaItem(id: 'item_$index', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Item $index'),
    ];
    MediaHub hub(String id) => MediaHub(id: id, title: id, type: 'movie', items: items, size: items.length);

    final ownerA = HubFocusMemory();
    final ownerB = HubFocusMemory();
    String? focusedItemId;

    Future<void> mount({
      required HubFocusMemory owner,
      required String hubId,
      required GlobalKey<HubSectionState> key,
    }) async {
      await tester.pumpWidget(
        _TestApp(
          child: HubSection(
            key: key,
            hub: hub(hubId),
            focusMemory: owner,
            icon: Symbols.movie_rounded,
            onFocusedItemChanged: (item) => focusedItemId = item.id,
          ),
        ),
      );
    }

    final firstMountKey = GlobalKey<HubSectionState>();
    await mount(owner: ownerA, hubId: 'detail_episodes', key: firstMountKey);
    firstMountKey.currentState!.requestFocusAt(2);
    await tester.pumpAndSettle();
    expect(focusedItemId, 'item_2');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final remountKey = GlobalKey<HubSectionState>();
    await mount(owner: ownerA, hubId: 'detail_episodes', key: remountKey);
    remountKey.currentState!.requestFocusFromMemory();
    await tester.pumpAndSettle();
    expect(focusedItemId, 'item_2');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final secondHubKey = GlobalKey<HubSectionState>();
    await mount(owner: ownerA, hubId: 'detail_extras', key: secondHubKey);
    secondHubKey.currentState!.requestFocusFromMemory();
    await tester.pumpAndSettle();
    expect(focusedItemId, 'item_2');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final freshOwnerKey = GlobalKey<HubSectionState>();
    await mount(owner: ownerB, hubId: 'detail_episodes', key: freshOwnerKey);
    freshOwnerKey.currentState!.requestFocusFromMemory();
    await tester.pumpAndSettle();
    expect(focusedItemId, 'item_0');
  });

  testWidgets('visual focus follows the played item when the hub reorders', (tester) async {
    final items = [
      for (var index = 0; index < 3; index++)
        testMediaItem(id: 'item_$index', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Item $index'),
    ];
    MediaHub hub(List<MediaItem> hubItems) => MediaHub(
      id: 'continue_watching',
      title: 'Continue Watching',
      type: 'mixed',
      items: hubItems,
      size: hubItems.length,
    );

    final memory = HubFocusMemory();
    final hubKey = GlobalKey<HubSectionState>();
    String? focusedItemId;

    Future<void> mount(List<MediaItem> hubItems) async {
      await tester.pumpWidget(
        InputModeTracker(
          child: _TestApp(
            child: HubSection(
              key: hubKey,
              hub: hub(hubItems),
              focusMemory: memory,
              icon: Symbols.play_circle_rounded,
              isInContinueWatching: true,
              onFocusedItemChanged: (item) => focusedItemId = item.id,
            ),
          ),
        ),
      );
    }

    await mount(items);
    hubKey.currentState!.requestFocusAt(1);
    await tester.pumpAndSettle();
    expect(focusedItemId, 'item_1');

    // Playback progress moved the played item to the front (#1987).
    await mount([items[1], items[0], items[2]]);
    await tester.pumpAndSettle();

    // Live focus followed to index 0: moving right lands on the neighbor in
    // the new order, not two past the stale position.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focusedItemId, 'item_0');

    // The remembered position follows a reorder too: memory now points at
    // item_0 (index 1), which the next reorder moves back to index 0.
    await mount([items[0], items[1], items[2]]);
    await tester.pumpAndSettle();
    hubKey.currentState!.requestFocusFromMemory();
    await tester.pumpAndSettle();
    expect(focusedItemId, 'item_0');
  });

  testWidgets('visual focus reaches the next episode when it lands a refresh after the finished one left', (
    tester,
  ) async {
    final movieA = testMediaItem(id: 'movie_a', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Movie A');
    final movieC = testMediaItem(id: 'movie_c', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Movie C');
    final episode1 = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.plex,
      kind: MediaKind.episode,
      grandparentId: 'show_1',
      title: 'S01E01',
    );
    final episode2 = testMediaItem(
      id: 'episode_2',
      backend: MediaBackend.plex,
      kind: MediaKind.episode,
      grandparentId: 'show_1',
      title: 'S01E02',
    );
    final memory = HubFocusMemory();
    final hubKey = GlobalKey<HubSectionState>();
    String? focusedItemId;

    Future<void> mount(List<MediaItem> hubItems) async {
      await tester.pumpWidget(
        InputModeTracker(
          child: _TestApp(
            child: HubSection(
              key: hubKey,
              hub: MediaHub(
                id: 'continue_watching',
                title: 'Continue Watching',
                type: 'mixed',
                items: hubItems,
                size: hubItems.length,
              ),
              focusMemory: memory,
              icon: Symbols.play_circle_rounded,
              isInContinueWatching: true,
              onFocusedItemChanged: (item) => focusedItemId = item.id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount([movieA, episode1, movieC]);
    hubKey.currentState!.requestFocusAt(1);
    await tester.pumpAndSettle();
    expect(focusedItemId, episode1.id);

    // Continue Watching evicts the finished episode at once; only the later
    // refetch brings the next one in at the front (#2814).
    await mount([movieA, movieC]);
    await mount([episode2, movieA, movieC]);

    expect(focusedItemId, episode2.id);
  });
}

MediaHub _hubWith(MediaItem item) {
  return MediaHub(id: 'live_tv_hub', title: 'Live TV', type: 'mixed', items: [item], size: 1, serverId: item.serverId);
}

class _TestApp extends StatelessWidget {
  final Widget child;

  const _TestApp({required this.child});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: monoTheme(MonoPalette.dark),
      home: Scaffold(body: ListView(children: [child])),
    );
  }
}

/// Runs the test on a desktop platform, outside the Kinora phone layout.
/// The test resets the override at the end of its body (the binding checks
/// foundation debug variables before tear-downs run).
void _useDesktopPlatform() {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
}
