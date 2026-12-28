import 'dart:async';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:plezy/kinora/loader.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_episodes.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_widgets.dart' show kTvDetailDebugArtProvider;
import 'package:plezy/kinora/tv/tv_baked_art.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/widgets/media_progress_bar.dart';
import 'package:plezy/media/ids.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/focusable_action_bar.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/library_change_event.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_rating.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/media/media_part.dart';
import 'package:plezy/media/media_stream.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/hero_source.dart';
import 'package:plezy/kinora/reveal_alpha.dart';
import 'package:plezy/kinora/detail/detail.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/mixins/deletion_aware.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/providers/watch_state_store.dart';
import 'package:plezy/screens/media_detail_screen.dart';
import 'package:plezy/screens/video_player_screen.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/navigation/profile_navigation_scope.dart';
import 'package:plezy/services/playback_initialization_types.dart';
import 'package:plezy/services/plex_mappers.dart';

import '../test_helpers/frame_audit.dart';
import '../test_helpers/download_fixtures.dart';
import '../test_helpers/layer_audit.dart';
import '../test_helpers/paged_fakes.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/offline_watch_sync_service.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/layout_constants.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/utils/watch_state_notifier.dart';
import 'package:plezy/utils/deletion_notifier.dart';
import 'package:plezy/utils/library_content_notifier.dart';
import 'package:plezy/utils/video_player_navigation.dart';
import 'package:plezy/widgets/collapsible_text.dart';
import 'package:plezy/widgets/cycling_media_backdrop.dart';
import 'package:plezy/widgets/episode_card.dart';
import 'package:plezy/widgets/fitted_metadata_line.dart';
import 'package:plezy/widgets/fitting_title_text.dart';
import 'package:plezy/widgets/focusable_tab_chip.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/media_details_sheet.dart';
import 'package:provider/provider.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/profile_navigation.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';

/// A desktop-OS theme: [PlatformDetector.isMobile] reads the theme platform,
/// so narrow-window layouts can be exercised without the phone layout.
ThemeData _desktopTheme() => monoTheme(MonoPalette.dark).copyWith(platform: TargetPlatform.macOS);

/// Pushes a bare page over the title page and takes it off again: a sheet, the player or the cast page. The title
/// page is the heaviest one, and a rebuild of it would land on the first frame of each of those transitions.
Future<FrameCost> openAndCloseOver(WidgetTester tester, NavigatorState navigator) async {
  Future<void> frames(int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  final route = MaterialPageRoute<void>(builder: (_) => const SizedBox(key: ValueKey('over')));
  final cost = await auditFrames(() async {
    unawaited(navigator.push(route));
    while (!route.animation!.isCompleted) {
      await frames(1);
    }
    await frames(5);
    navigator.pop();
    while (route.animation!.value > 0.1) {
      await frames(1);
    }
  });
  await frames(30);
  expect(find.byKey(const ValueKey('over')), findsNothing);
  return cost;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Tablet-sized windows get the Kinora phone layout too; these tests pin Plezy's.
    debugKinoraPhoneLayoutOverride = false;
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(true);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    TvDetectionService.debugSetAppleTVOverride(null);
  });

  testWidgets('TV detail scales fallback title to fit logo bounds', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const title = 'The Surprisingly Long Movie Title That Needs Two Whole Lines';
    final movie = testMediaItem(
      id: 'movie_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      title: title,
      summary: 'A compact viewport should make the fallback title shrink before it can overlap the detail text.',
    );

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();

    final titleText = tester.widget<Text>(find.text(title));
    final baseFontSize = 56 * TvLayoutConstants.scaleForSize(const Size(800, 480));
    expect(titleText.style?.fontSize, isNotNull);
    expect(titleText.style!.fontSize!, lessThan(baseFontSize));
  });

  testWidgets('TV detail exposes hero information as one semantic node', (tester) async {
    final semantics = tester.ensureSemantics();
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final movie = testMediaItem(
      id: 'semantic_movie',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      title: 'Semantic Movie',
      summary: 'One concise detail announcement.',
      year: 2025,
      genres: ['Drama', 'Mystery'],
    );

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final information = find.bySemanticsIdentifier('tv_detail_information');
    expect(information, findsOneWidget);
    final node = tester.getSemantics(information);
    expect(node.label, contains('Semantic Movie'));
    // The year follows the title directly: the line leads with it instead of
    // the redundant "Movie" type label.
    expect(node.label, contains('Semantic Movie, 2025'));
    expect(node.label, contains('Drama, Mystery'));
    expect(node.label, contains('One concise detail announcement.'));
    // The block is activatable: select/tap opens the full details sheet
    // showing everything the fitted line and truncated summary omit (#2042).
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(tester.widget<Semantics>(information).properties.onTap, isNotNull);

    // Visual content and the separate action row remain present.
    expect(find.text('Semantic Movie'), findsOneWidget);
    expect(find.text('One concise detail announcement.'), findsOneWidget);
    expect(find.byType(FocusableActionBar), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('TV detail hero info block opens the full details sheet on select', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const summary =
        'A cybersecurity expert becomes a whistleblower after uncovering secrets about aliens, putting him on '
        'the run from a corporation. Meanwhile, a meteorologist tracks a storm that never ends, and every '
        'agency denies any connection between the two events.';
    const movie = MediaItem.plex(
      id: 'movie_details_sheet',
      kind: MediaKind.movie,
      title: 'Disclosure Day',
      summary: summary,
      year: 2026,
      contentRating: 'PG-13',
      durationMs: 8700000,
      genres: ['Science Fiction', 'Mystery', 'Action'],
      ratings: [
        MediaRatingSource(source: 'rottenTomatoesCritic', value: 8.0),
        MediaRatingSource(source: 'rottenTomatoesAudience', value: 6.9),
        MediaRatingSource(source: 'imdb', value: 7.4),
      ],
    );

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // The reveal autofocuses the play button for movies; UP from the action
    // row lands on the hero information block.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_detail_info');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final sheet = find.byType(MediaDetailsSheet);
    expect(sheet, findsOneWidget);
    // Full description, not the hero's line-capped copy.
    final sheetSummary = tester.widget<Text>(find.descendant(of: sheet, matching: find.text(summary)));
    expect(sheetSummary.maxLines, isNull);
    // Every rating badge and metadata field the fitted hero line may shed.
    expect(find.descendant(of: sheet, matching: find.text('80%')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('69%')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('7.4')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('2026  •  PG-13  •  2 h 25 min')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Science Fiction  •  Mystery  •  Action')), findsOneWidget);

    // D-pad back closes the sheet and restores focus to the hero block.
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pumpAndSettle();
    expect(find.byType(MediaDetailsSheet), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_detail_info');
  });

  testWidgets('TV detail reveals without waiting for directional input', (tester) async {
    await SettingsService.getInstance();

    final movie = testMediaItem(
      id: 'movie_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      title: 'Idle Reveal Movie',
      summary: 'The detail foreground should appear without needing a D-pad frame.',
    );

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );

    final revealGate = find.byWidgetPredicate(
      (widget) => widget is AnimatedOpacity && widget.duration == const Duration(milliseconds: 160),
      description: 'TV detail reveal AnimatedOpacity',
    );
    expect(revealGate, findsOneWidget);
    expect(tester.widget<AnimatedOpacity>(revealGate).opacity, 0);

    await tester.pump();

    expect(tester.widget<AnimatedOpacity>(revealGate).opacity, 1);
  });

  testWidgets('TV detail metadata line shows every rating source the item carries', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const movie = MediaItem.plex(
      id: 'movie_1',
      kind: MediaKind.movie,
      title: 'Multi Source Movie',
      summary: 'The TV detail metadata line should badge each attributed score.',
      rating: 6.2,
      ratings: [
        MediaRatingSource(source: 'rottenTomatoesCritic', value: 6.2),
        MediaRatingSource(source: 'rottenTomatoesAudience', value: 8.7),
        MediaRatingSource(source: 'imdb', value: 7.4),
      ],
    );

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('62%'), findsOneWidget);
    expect(find.text('87%'), findsOneWidget);
    expect(find.text('7.4'), findsOneWidget);
    expect(find.byType(SvgPicture), findsNWidgets(3));
    expect(find.textContaining('★ 6.2', findRichText: true), findsNothing);
    // The redundant type label no longer opens the line.
    expect(find.text('Movie'), findsNothing);
  });

  testWidgets('TV detail metadata line still renders a single available rating', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // What a hub listing yields when the server sent only the audience scalar.
    const movie = MediaItem.plex(
      id: 'movie_1',
      kind: MediaKind.movie,
      title: 'Audience Rating Movie',
      summary: 'The TV detail metadata line should use the available audience source badge.',
      ratings: [MediaRatingSource(source: 'rottenTomatoesAudience', value: 8.7)],
    );

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('87%'), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('TV detail metadata line keeps quality labels for the sheet and every field on screen', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // The #1893 shape: a Plex detail response with all four attributed scores
    // used to push the quality labels past the right edge of the line.
    final movie = MediaItem.plex(
      id: 'movie_1',
      serverId: ServerId('server_1'),
      kind: MediaKind.movie,
      title: 'Quality Movie',
      summary: 'The quality labels stay visible next to the scores.',
      year: 2017,
      contentRating: 'PG-13',
      durationMs: 6360000,
      mediaVersions: const [MediaVersion(id: 'v1', videoResolution: '1080')],
      ratings: const [
        MediaRatingSource(source: 'rottenTomatoesCritic', value: 9.2),
        MediaRatingSource(source: 'rottenTomatoesAudience', value: 8.1),
        MediaRatingSource(source: 'imdb', value: 7.4),
        MediaRatingSource(source: 'tmdb', value: 6.4),
      ],
    );

    final client = _FakeMediaServerClient(
      show: movie,
      childrenByParent: {},
      mediaSourcesById: {
        movie.id: MediaSourceInfo(
          videoUrl: '',
          audioTracks: [],
          subtitleTracks: [],
          chapters: [],
          mediaSourceId: 'v1',
          mediaIndex: 0,
        ),
      },
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: ChangeNotifierProvider<MultiServerProvider>.value(
            value: provider,
            child: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    // Year opens the line; the type label is gone.
    expect(find.text('Movie'), findsNothing);
    expect(find.text('2017'), findsOneWidget);
    // Stream quality describes the file, not the title: off the hero line,
    // on the action row's playback status instead (#2217).
    final information = find.byKey(const ValueKey('tv_detail_information_semantics'));
    expect(find.descendant(of: information, matching: find.text('1080p')), findsNothing);
    expect(
      find.descendant(of: find.byKey(const ValueKey('detail_playback_tracks')), matching: find.text('1080p')),
      findsOneWidget,
    );

    // Desktop chip order: year, certification, runtime.
    final fieldXs = [
      for (final text in ['2017', 'PG-13', '1 h 46 min']) tester.getTopLeft(find.text(text)).dx,
    ];
    expect(fieldXs, orderedEquals([...fieldXs]..sort()));
    expect(tester.getBottomRight(find.text('1 h 46 min')).dx, lessThanOrEqualTo(1280));

    // The test font's 1 em/char advance roughly doubles text width, so at this
    // viewport most of the ratings slot legitimately gives way — shed as the
    // least useful part instead of shoving the quality label off the line. Any
    // score that does fit must sit fully on screen, never past the right edge.
    for (final rating in find.byType(SvgPicture).evaluate()) {
      expect(tester.getBottomRight(find.byWidget(rating.widget)).dx, lessThanOrEqualTo(1280));
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_detail_info');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(MediaDetailsSheet), findsOneWidget);
    expect(find.descendant(of: find.byType(MediaDetailsSheet), matching: find.textContaining('1080p')), findsOneWidget);
  });

  testWidgets('TV detail defaults to first regular season when specials precede it', (tester) async {
    await SettingsService.getInstance();

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final specials = testMediaItem(
      id: 'season_0',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Specials',
      index: 0,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final season1 = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final specialEpisode = testMediaItem(
      id: 'episode_special_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Special 1',
      index: 1,
      parentId: specials.id,
      parentIndex: specials.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode1 = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 1',
      index: 1,
      parentId: season1.id,
      parentIndex: season1.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );

    final descendantsCompleter = Completer<List<MediaItem>>();
    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [specials, season1],
        specials.id: [specialEpisode],
        season1.id: [episode1],
      },
      pendingPlayableDescendants: descendantsCompleter.future,
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Season 1'), findsOneWidget);
    expect(find.text('Specials'), findsNothing);
    expect(find.text('S1 E1'), findsWidgets); // the play button and the hero line spell it the same way
  });

  testWidgets('TV detail exposes each season as its episode hub leading options item', (tester) async {
    await SettingsService.getInstance();

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season1 = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final season2 = testMediaItem(
      id: 'season_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 2',
      index: 2,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode1 = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 1',
      index: 1,
      parentId: season1.id,
      parentIndex: season1.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode2 = testMediaItem(
      id: 'episode_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 2',
      index: 1,
      parentId: season2.id,
      parentIndex: season2.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );

    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season1, season2],
        season1.id: [episode1],
        season2.id: [episode2],
      },
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Every season hub surfaces its own season as the leading options item —
    // the D-pad path to mark a whole season watched/unwatched (#2156).
    final rail = tester.widget<TvBrowseRail>(find.byType(TvBrowseRail));
    expect(rail.leadingItemForHub, isNotNull);
    final seasonHubs = rail.hubs.where((hub) => hub.id.startsWith('detail_season_')).toList();
    expect(seasonHubs, hasLength(2));
    expect(rail.leadingItemForHub!(seasonHubs[0])?.id, season1.id);
    expect(rail.leadingItemForHub!(seasonHubs[1])?.id, season2.id);

    // Non-season hubs (flatten episodes, actors, extras, related) get none.
    const flattenHub = MediaHub(id: 'detail_episodes', title: 'Episodes', type: 'episode', items: <MediaItem>[]);
    expect(rail.leadingItemForHub!(flattenHub), isNull);
  });
  testWidgets('TV detail reveal still waits for the supplemental sections', (tester) async {
    // Counterpart to the test above: the early paint does NOT move the TV
    // reveal. `_isTvDetailReadyToReveal` additionally requires extras, related
    // hubs, seasons and the first episode page, and those deliberately start
    // only once the on-deck lookup settles — starting them at the early paint
    // measured worse, because they contend with it rather than overlap.
    // Pinned so the phone/desktop win is never restated as an all-platform one.
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season1 = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode1 = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 1',
      index: 1,
      parentIndex: season1.index,
      parentId: season1.id,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );

    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season1],
        season1.id: [episode1],
      },
    )..onDeckGate = Completer<void>();
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );

    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 200));

    // Target the reveal gate specifically: the detail tree also builds a
    // scroll-linked app-bar scrim whose opacity is 0 at rest, so matching on
    // AnimatedOpacity by type would pass no matter what the gate does.
    double revealOpacity() => tester.widget<AnimatedOpacity>(find.byKey(tvDetailRevealGateKey)).opacity;

    // The item was published early and the metadata phase is over...
    expect(client.earlyPaints, hasLength(1));
    expect(find.byType(KLoader), findsNothing);
    // ...yet TV shows nothing but the backdrop, because the reveal gate also
    // waits on extras, related hubs, seasons and the first episode page — none
    // of which have started, since they run after the on-deck lookup settles.
    expect(revealOpacity(), 0, reason: 'the early paint must not be claimed as a TV win');

    // Let the held lookup finish so teardown is not left holding a suspended
    // future and a client mid-request.
    client.onDeckGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('TV detail summary uses light theme foreground color', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const summary = 'Light theme detail text should stay readable.';
    final movie = testMediaItem(
      id: 'movie_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      title: 'Readable Movie',
      summary: summary,
    );
    final theme = monoTheme(MonoPalette.light);

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: theme,
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final summaryText = tester.widget<Text>(find.text(summary));
    expect(summaryText.style?.color, theme.colorScheme.onSurface.withValues(alpha: 0.78));
  });

  testWidgets('TV detail shows every season tab and prefetches adjacent first page', (tester) async {
    await SettingsService.getInstance();

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season1 = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final season2 = testMediaItem(
      id: 'season_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 2',
      index: 2,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode1 = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 1',
      index: 1,
      parentId: season1.id,
      parentIndex: season1.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode2 = testMediaItem(
      id: 'episode_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 2',
      index: 1,
      parentId: season2.id,
      parentIndex: season2.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );

    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season1, season2],
        season1.id: [episode1],
        season2.id: [episode2],
      },
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Every season tab is derived from the season list, so both appear
    // immediately. TV warms only the selected first page plus the adjacent first
    // page; it still does not walk the whole show or load page 2+.
    expect(find.text('Season 1'), findsOneWidget);
    expect(find.text('Season 2'), findsOneWidget);
    expect(client.childrenPageCalls.map((call) => call.parentId), containsAll([season1.id, season2.id]));
    expect(client.childrenPageCalls.every((call) => call.start == 0 && call.size == 200), isTrue);
  });

  testWidgets('TV detail keeps every season tab when a season episode load fails', (tester) async {
    await SettingsService.getInstance();

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season1 = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final season2 = testMediaItem(
      id: 'season_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 2',
      index: 2,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode1 = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 1',
      index: 1,
      parentId: season1.id,
      parentIndex: season1.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode2 = testMediaItem(
      id: 'episode_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 2',
      index: 1,
      parentId: season2.id,
      parentIndex: season2.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );

    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season1, season2],
        season1.id: [episode1],
        season2.id: [episode2],
      },
      childrenPageErrors: {season1.id: Exception('season cache failed')},
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Season 1'), findsOneWidget);
    expect(find.text('Season 2'), findsOneWidget);
  });

  group('Kinora TV: opening a title', () {
    setUp(() async {
      debugKinoraTvLookOverride = true;
      resetSharedPreferencesForTest(initialAsync: {'tv_detail_autoplay_content': false});
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
    });
    tearDown(() {
      debugKinoraTvLookOverride = null;
      kTvDetailDebugArtProvider = null;
    });

    final movie = testMediaItem(
      id: 'movie_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      title: 'The Movie',
      serverId: 'server_1',
      serverName: 'Server',
      artPath: '/art',
    );

    Future<ui.Image> solid(WidgetTester tester, Color color) async => (await tester.runAsync(() {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 64, 36), Paint()..color = color);
      return recorder.endRecording().toImage(64, 36);
    }))!;

    /// Presses a blue card on a grey page; the title's artwork (green) and its
    /// record are held back until the returned gates open.
    Future<({Completer<ImageInfo> art, Completer<void> record, Future<Color> Function() pixel, ui.Image artwork})>
    press(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final card = await solid(tester, const Color(0xFF2040FF));
      final artwork = await solid(tester, const Color(0xFF20C040));
      addTearDown(card.dispose);
      addTearDown(artwork.dispose);
      final gate = _GatedImage();
      kTvDetailDebugArtProvider = (_) => gate;
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {})..metadataGate = Completer<void>();
      final screen = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: screen,
          child: TranslationProvider(
            child: ChangeNotifierProvider<MultiServerProvider>.value(
              value: testMultiServer(clients: [client]).provider,
              child: MaterialApp(
                theme: monoTheme(MonoPalette.dark),
                builder: (_, navigator) => withProfileNavigationScope(child: navigator!),
                home: Builder(
                  builder: (context) => Scaffold(
                    backgroundColor: const Color(0xFF808080),
                    body: Center(
                      child: KTvFocusable(
                        autofocus: true,
                        onSelect: () => Navigator.of(context).push(mediaDetailRoute(metadata: movie)),
                        child: SizedBox(
                          width: 160,
                          height: 90,
                          child: RawImage(image: card, fit: BoxFit.cover),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();

      Future<Color> pixel() async {
        final boundary = screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await tester.runAsync(() async {
          final image = await boundary.toImage();
          final data = await image.toByteData();
          // Up and right: the scrims are at the left and the bottom.
          final at = (100 * image.width + 820) * 4;
          image.dispose();
          return data!.buffer.asUint8List(at, 4);
        });
        return Color.fromARGB(255, bytes![0], bytes[1], bytes[2]);
      }

      return (art: gate.gate, record: client.metadataGate!, pixel: pixel, artwork: artwork);
    }

    testWidgets('never shows black while the artwork is on its way: the pressed card lends its colours', (
      tester,
    ) async {
      final page = await press(tester);
      for (var ms = 0; ms <= 1500; ms += 100) {
        final color = await page.pixel();
        expect(color.computeLuminance(), greaterThan(0.03), reason: 'black at $ms ms');
        await tester.pump(const Duration(milliseconds: 100));
      }
      // The page rests on the card's blue.
      final waiting = await page.pixel();
      expect(waiting.b, greaterThan(waiting.g + 0.3));

      // The artwork arrives: it dissolves in over the colours.
      page.art.complete(ImageInfo(image: page.artwork.clone()));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect((await page.pixel()).computeLuminance(), greaterThan(0.03));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      final settled = await page.pixel();
      expect(settled.g, greaterThan(settled.b + 0.3));
      // One bitmap again, nothing left of the opening.
      expect(tester.state<KTvBakedArtState>(find.byType(KTvBakedArt)).opening, isFalse);
      page.record.complete();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (name, settle) in [
      ('while the page is still landing', Duration(milliseconds: 80)),
      ('while its record is still loading', Duration(milliseconds: 600)),
    ]) {
      testWidgets('Back works $name', (tester) async {
        final page = await press(tester);
        await tester.pump(settle);
        expect(find.byType(MediaDetailScreen), findsOneWidget);
        // As Android delivers it: a key nobody handles comes back as the system's Back.
        final down = await tester.sendKeyDownEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 90));
        final up = await tester.sendKeyUpEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        if (!down && !up) await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(MediaDetailScreen), findsNothing);
        page.record.complete();
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group('Kinora TV episodes screen', () {
    setUp(() {
      debugKinoraTvLookOverride = true;
      // The page would autoplay its content on arrival.
      resetSharedPreferencesForTest(initialAsync: {'tv_detail_autoplay_content': false});
      SettingsService.resetForTesting();
    });
    tearDown(() => debugKinoraTvLookOverride = null);

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season1 = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    List<MediaItem> episodesOf(int n) => [
      for (var i = 0; i < n; i++)
        testMediaItem(
          id: 'episode_${i + 1}',
          backend: MediaBackend.jellyfin,
          kind: MediaKind.episode,
          title: 'Episode ${i + 1}',
          index: i + 1,
          parentId: season1.id,
          parentIndex: 1,
          grandparentId: show.id,
          serverId: show.serverId,
          serverName: show.serverName,
        ),
    ];

    Future<void> pumpPage(WidgetTester tester, _FakeMediaServerClient client) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        TranslationProvider(
          child: ChangeNotifierProvider<MultiServerProvider>.value(
            value: testMultiServer(clients: [client]).provider,
            child: MaterialApp(
              theme: monoTheme(MonoPalette.dark),
              home: withProfileNavigationScope(child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> openEpisodes(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    testWidgets('a season of more than one page keeps loading as focus nears the end of the row', (tester) async {
      await SettingsService.getInstance();
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1],
          season1.id: episodesOf(450),
        },
      );
      await pumpPage(tester, client);
      await openEpisodes(tester);
      expect(find.byType(KTvEpisodesScreen), findsOneWidget);
      List<int?> starts() => [
        for (final c in client.childrenPageCalls)
          if (c.parentId == season1.id) c.start,
      ];
      expect(starts(), [0], reason: 'one page of 200 so far');
      for (var i = 0; i < 185; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pumpAndSettle();
      expect(starts(), contains(200), reason: 'the second page was asked for before the row ran out');
    });

    testWidgets('a failed season load keeps Temporadas y episodios and Reintentar loads it', (tester) async {
      await SettingsService.getInstance();
      final errors = <String, Object>{season1.id: Exception('season failed')};
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1],
          season1.id: episodesOf(3),
        },
        childrenPageErrors: errors,
      );
      await pumpPage(tester, client);
      await openEpisodes(tester);
      expect(find.byType(KTvEpisodesScreen), findsOneWidget);
      expect(find.text(t.tvDetail.noEpisodes), findsNothing, reason: 'a failure is not "no episodes"');
      expect(find.text(t.messages.episodesLoadFailed), findsOneWidget);
      expect(find.text(t.common.retry), findsOneWidget);
      errors.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text(t.messages.episodesLoadFailed), findsNothing);
      expect(find.text('Episode 1'), findsWidgets);
    });
  });

  testWidgets('TV detail completes adjacent prefetch after focus moves to that season', (tester) async {
    await SettingsService.getInstance();

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season1 = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final season2 = testMediaItem(
      id: 'season_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 2',
      index: 2,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode1 = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 1',
      index: 1,
      parentId: season1.id,
      parentIndex: season1.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode2 = testMediaItem(
      id: 'episode_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 2',
      index: 1,
      parentId: season2.id,
      parentIndex: season2.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final season2Completer = Completer<List<MediaItem>>();
    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season1, season2],
        season1.id: [episode1],
      },
      childrenPageFutures: {season2.id: season2Completer.future},
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    tester.state<TvBrowseRailState>(find.byType(TvBrowseRail)).requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.descendant(of: find.byType(MediaCard), matching: find.text('Episode 2')), findsNothing);

    season2Completer.complete([episode2]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.descendant(of: find.byType(MediaCard), matching: find.text('Episode 2')), findsOneWidget);
  });

  testWidgets('TV detail hero, rail cards, and Play all follow the focused episode', (tester) async {
    final semantics = tester.ensureSemantics();
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      summary: 'The show summary.',
      genres: ['Drama', 'Mystery'],
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'The One Where the Title Matters',
      summary: 'The episode summary.',
      index: 1,
      durationMs: 1380000,
      parentId: season.id,
      parentIndex: season.index,
      grandparentId: show.id,
      grandparentTitle: show.title,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode2 = testMediaItem(
      id: 'episode_2',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'The One After',
      index: 2,
      durationMs: 1500000,
      parentId: season.id,
      parentIndex: season.index,
      grandparentId: show.id,
      grandparentTitle: show.title,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season],
        season.id: [episode, episode2],
      },
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    tester.state<TvBrowseRailState>(find.byType(TvBrowseRail)).requestFocus();
    await tester.pump();

    final heroTitle = find.byKey(const ValueKey('tv_detail_episode_title'));
    final information = find.bySemanticsIdentifier('tv_detail_information');

    // The hero line is the readable copy of the title (#2217).
    expect(heroTitle, findsOneWidget);
    expect(tester.widget<Text>(heroTitle).data, 'The One Where the Title Matters');
    expect(find.text('The episode summary.'), findsOneWidget);
    // The title sits above the episode's metadata line, inside the block that
    // opens the details sheet.
    final metadataLine = find.byType(FittedMetadataLine);
    expect(tester.getBottomLeft(heroTitle).dy, lessThanOrEqualTo(tester.getTopLeft(metadataLine).dy));
    expect(
      find.descendant(of: find.byKey(const ValueKey('tv_detail_information_semantics')), matching: heroTitle),
      findsOneWidget,
    );
    expect(tester.getSemantics(information).label, contains('The Show, The One Where the Title Matters, S1 E1'));

    // Genres are the show's and never change while browsing: not a hero row.
    // They stay in the announcement because the sheet the block opens has them.
    expect(find.text('Drama  •  Mystery'), findsNothing);
    expect(tester.getSemantics(information).label, contains('Drama, Mystery'));

    // Rail cards sit inside their own show: the episode title is the headline
    // and the subtitle identifies it by number and runtime — no show name.
    final cards = find.byType(MediaCard);
    expect(find.descendant(of: cards, matching: find.text('The One Where the Title Matters')), findsOneWidget);
    expect(find.descendant(of: cards, matching: find.text('S1 E1 · 23 min')), findsOneWidget);
    expect(find.descendant(of: cards, matching: find.text('The One After')), findsOneWidget);
    expect(find.descendant(of: cards, matching: find.text('S1 E2 · 25 min')), findsOneWidget);
    expect(find.descendant(of: cards, matching: find.text('The Show')), findsNothing);

    // Play agrees with the hero: the focused episode, not a stale on-deck.
    expect(find.text('S1 E1'), findsWidgets);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<Text>(heroTitle).data, 'The One After');
    expect(find.text('S1 E2'), findsWidgets);
    expect(find.text('S1 E1'), findsNothing);
    semantics.dispose();
  });

  testWidgets('TV detail hero adds the scores from the focused episode\'s own fetch (#2539)', (tester) async {
    final semantics = tester.ensureSemantics();
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.plex,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    ).copyWith(ratings: const [MediaRatingSource(source: 'imdb', value: 8.4)]);
    final season = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.plex,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    // Rail entries as a Plex children listing sends them: the scalar TMDB
    // pair only.
    MediaItem episode(String id, int index, double tmdb) =>
        testMediaItem(
          id: id,
          backend: MediaBackend.plex,
          kind: MediaKind.episode,
          title: 'Episode $index',
          index: index,
          parentId: season.id,
          parentIndex: season.index,
          grandparentId: show.id,
          grandparentTitle: show.title,
          serverId: show.serverId,
          serverName: show.serverName,
        ).copyWith(
          ratings: [MediaRatingSource(source: 'tmdb', value: tmdb)],
        );
    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season],
        season.id: [episode('ep1', 1, 7.7), episode('ep2', 2, 7.1)],
      },
      // Episode 1's own `/library/metadata/{id}` adds the `Rating[]` array;
      // episode 2's fetch returns its listing entry unchanged.
      rawItems: {
        'ep1': {
          'ratingKey': 'ep1',
          'type': 'episode',
          'title': 'Episode 1',
          'parentRatingKey': season.id,
          'grandparentRatingKey': show.id,
          'parentIndex': 1,
          'index': 1,
          'audienceRating': 7.7,
          'audienceRatingImage': 'themoviedb://image.rating',
          'Rating': [
            {'image': 'imdb://image.rating', 'value': 7.8, 'type': 'audience'},
            {'image': 'themoviedb://image.rating', 'value': 7.7, 'type': 'audience'},
          ],
        },
      },
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1920, height: 1080, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final information = find.bySemanticsIdentifier('tv_detail_information');
    String announced() => tester.getSemantics(information).label;

    tester.state<TvBrowseRailState>(find.byType(TvBrowseRail)).requestFocus();
    await tester.pump();
    // The listing's score alone until the episode's fetch lands — never the
    // show's IMDb standing in for the episode's.
    expect(announced(), contains('TMDB 77%'));
    expect(announced(), isNot(contains('IMDb')));

    // Past the playback probe's debounce: the fetch it already makes carries
    // the episode's IMDb score.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(announced(), contains('TMDB 77%, IMDb 7.8'));
    expect(
      find.descendant(of: find.byKey(const ValueKey('tv_detail_information_semantics')), matching: find.text('7.8')),
      findsOneWidget,
    );

    // The scores belong to that episode alone.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(announced(), contains('Episode 2'));
    expect(announced(), contains('TMDB 71%'));
    expect(announced(), isNot(contains('IMDb')));
    semantics.dispose();
  });

  testWidgets('TV detail action row ends with the tracks Play will use, off the focus path', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // The episode's cached media source, as the item's own fetch leaves it:
    // Plex-selected English audio, no subtitle row selected.
    final source = MediaSourceInfo(
      videoUrl: '',
      audioTracks: [
        MediaAudioTrack(id: 101, index: 1, codec: 'truehd', languageCode: 'eng', channels: 8, selected: true),
        MediaAudioTrack(id: 102, index: 2, codec: 'aac', languageCode: 'jpn', channels: 2, selected: false),
      ],
      subtitleTracks: [
        MediaSubtitleTrack(id: 201, index: 3, codec: 'srt', languageCode: 'eng', selected: false, forced: false),
      ],
      chapters: const [],
    );
    const version = MediaVersion(id: 'v1', videoResolution: '1080', videoCodec: 'hevc');
    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.plex,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.plex,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.plex,
      kind: MediaKind.episode,
      title: 'Pilot',
      index: 1,
      parentId: season.id,
      parentIndex: season.index,
      grandparentId: show.id,
      grandparentTitle: show.title,
      serverId: show.serverId,
      serverName: show.serverName,
      mediaVersions: const [version],
    );
    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season],
        season.id: [episode],
      },
      mediaSourcesById: {episode.id: source},
    );
    final provider = testMultiServer(clients: [client]).provider;

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1920, height: 1080, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    // Past the track probe's debounce: the hero's episode is fetched and its
    // media source read from the cache.
    await tester.pump(const Duration(milliseconds: 400));

    // The row's trailing status is the player's own ladder run over the
    // source rows Play will use: Plex-selected English audio, subtitles off
    // (no row selected).
    final status = find.byKey(const ValueKey('detail_playback_tracks'));
    expect(status, findsOneWidget);
    expect(
      tester.widget<Semantics>(status).properties.label,
      'Audio & Subtitles: 1080p, HEVC, English · TrueHD · 7.1, Off',
    );
    // The test font's 1 em/char advance sheds the codec detail at this width; the
    // track itself stays.
    final audioText = find.textContaining('English');
    expect(audioText, findsOneWidget);

    // At the screen's right edge — outside the hero's 60% text column, not
    // right-aligned within it — sitting on the action row's baseline, in the
    // hero's own ink rather than the muted chip colour.
    final bar = tester.getRect(find.byType(FocusableActionBar));
    final statusRect = tester.getRect(status);
    expect(statusRect.right, closeTo(1920 - 24, 1)); // spotlightLeft at this scale
    expect(statusRect.left, greaterThan(1920 * 0.60));
    expect(statusRect.bottom, closeTo(bar.bottom, 1));
    expect(statusRect.center.dy, greaterThan(bar.center.dy));
    final ink = tester.widget<Text>(audioText).style!.color!;
    expect(ink.a, 1.0);

    // It is information, not a sixth button: RIGHT past the last action stays
    // on the last action.
    tester.state<TvBrowseRailState>(find.byType(TvBrowseRail)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'detail_more');
  });

  group('saved-source detail prediction', () {
    Future<GlobalKey<NavigatorState>> pumpDetail(
      WidgetTester tester,
      _FakeMediaServerClient client, {
      DownloadProvider? downloads,
    }) async {
      await SettingsService.getInstance();
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final provider = testMultiServer(clients: [client]).provider;
      final navigator = GlobalKey<NavigatorState>();
      final observer = RouteObserver<PageRoute<dynamic>>();
      await tester.pumpWidget(
        TranslationProvider(
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<MultiServerProvider>.value(value: provider),
              if (downloads != null) ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
            ],
            child: MaterialApp(
              navigatorKey: navigator,
              navigatorObservers: [observer],
              theme: monoTheme(MonoPalette.dark),
              home: ProfileNavigationScope(
                navigatorKey: navigator,
                routeObserver: observer,
                mainScaffoldMessengerKey: GlobalKey<ScaffoldMessengerState>(),
                child: MediaDetailScreen(metadata: client.show, isOffline: downloads != null),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      return navigator;
    }

    String status(WidgetTester tester) =>
        tester.widget<Semantics>(find.byKey(const ValueKey('detail_playback_tracks'))).properties.label!;

    Future<void> settleSelection(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    testWidgets('a page opened over the TV title page does not rebuild it', (tester) async {
      final raw = _previewItem('movie');
      final movie = PlexMappers.mediaItemFromCacheJson(raw, serverId: ServerId('server_1'));
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {'movie': raw});
      final navigator = await pumpDetail(tester, client);
      final cost = await openAndCloseOver(tester, navigator.currentState!);
      expect(cost.built(MediaDetailScreen), 0, reason: '$cost');
    });

    testWidgets('nonzero movie selection changes both picture and tracks, including reverse and removed preference', (
      tester,
    ) async {
      final raw = _previewItem('movie');
      final movie = PlexMappers.mediaItemFromCacheJson(raw, serverId: ServerId('server_1'));
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {'movie': raw});
      await saveMediaVersionPreferenceFor(movie, index: 1, versions: movie.mediaVersions!);
      await pumpDetail(tester, client);
      expect(status(tester), contains('4K'));
      expect(status(tester), contains('Japanese'));
      expect(status(tester), isNot(contains('English')));
      final itemReads = client.itemReads;

      await saveMediaVersionPreferenceFor(movie, index: 0, versions: movie.mediaVersions!);
      await settleSelection(tester);
      expect(status(tester), contains('1080p'));
      expect(status(tester), contains('English'));
      expect(status(tester), isNot(contains('Japanese')));
      await saveMediaVersionPreferenceFor(movie, index: 1, versions: movie.mediaVersions!);
      await settleSelection(tester);
      expect(status(tester), contains('Japanese'));
      final settings = await SettingsService.getInstance();
      await settings.write(
        SettingsService.mediaVersionPreferences,
        SettingsService.mediaVersionPreferences.defaultValue,
      );
      await settleSelection(tester);
      expect(status(tester), contains('English'));
      expect(client.itemReads, itemReads, reason: 'selection changes reuse item metadata, not its derived source');
    });

    testWidgets('return refresh resolves reordered and removed sources instead of reusing the old probe', (
      tester,
    ) async {
      final raw = _previewItem('movie');
      final movie = PlexMappers.mediaItemFromCacheJson(raw, serverId: ServerId('server_1'));
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {'movie': raw});
      await saveMediaVersionPreferenceFor(movie, index: 1, versions: movie.mediaVersions!);
      final navigator = await pumpDetail(tester, client);
      expect(status(tester), contains('Japanese'));
      Future<void> returnAfterChanging(List<dynamic> media) async {
        unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SizedBox())));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        client.rawItems['movie'] = {...raw, 'Media': media};
        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await settleSelection(tester);
      }

      final versions = raw['Media'] as List;
      await returnAfterChanging(versions.reversed.toList());
      expect(status(tester), contains('4K'));
      expect(status(tester), contains('Japanese'));
      await returnAfterChanging([versions.first]);
      expect(status(tester), contains('1080p'));
      expect(status(tester), contains('English'));
      expect(status(tester), isNot(contains('Japanese')));
    });

    testWidgets('the track probe uses the item the page already read instead of reading it again', (tester) async {
      final raw = _previewItem('movie');
      final movie = PlexMappers.mediaItemFromCacheJson(raw, serverId: ServerId('server_1'));
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {'movie': raw});
      await pumpDetail(tester, client);

      expect(status(tester), contains('English'), reason: 'the probe ran and painted its tracks');
      expect(client.onDeckReads, 1, reason: 'the page read the item once');
      expect(client.itemReads, 0, reason: 'the probe took that read instead of asking for the item again');
      expect(client.sourceReads, 1);
    });

    testWidgets('unavailable saved source falls back to the same playable version and part as Play', (tester) async {
      final raw = _previewItem('movie', alternateAccessible: false, firstPartAccessible: false);
      final movie = PlexMappers.mediaItemFromCacheJson(raw, serverId: ServerId('server_1'));
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {'movie': raw});
      await saveMediaVersionPreferenceFor(movie, index: 1, versions: movie.mediaVersions!);
      await pumpDetail(tester, client);
      expect(status(tester), contains('1080p'));
      expect(status(tester), contains('English'));
      expect(status(tester), isNot(contains('French')));
      expect(status(tester), isNot(contains('Japanese')));
    });

    testWidgets('old selection probe cannot publish after preference change or screen disposal', (tester) async {
      final raw = _previewItem('movie');
      final movie = PlexMappers.mediaItemFromCacheJson(raw, serverId: ServerId('server_1'));
      final gate = Completer<void>();
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {'movie': raw})
        ..sourceGate = gate;
      await saveMediaVersionPreferenceFor(movie, index: 1, versions: movie.mediaVersions!);
      await pumpDetail(tester, client);
      client.sourceGate = null;
      await saveMediaVersionPreferenceFor(movie, index: 0, versions: movie.mediaVersions!);
      await settleSelection(tester);
      expect(status(tester), contains('English'));
      gate.complete();
      await tester.pump();
      expect(status(tester), isNot(contains('Japanese')));
      final disposedGate = Completer<void>();
      client.sourceGate = disposedGate;
      await saveMediaVersionPreferenceFor(movie, index: 1, versions: movie.mediaVersions!);
      await settleSelection(tester);
      await tester.pumpWidget(const SizedBox());
      disposedGate.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('sibling episode focus rematches the series signature against its own reordered sources', (
      tester,
    ) async {
      final rawFirst = _previewItem('ep1', episode: true);
      final rawSecond = _previewItem('ep2', episode: true, reverseVersions: true, sourceIdBase: 200);
      final first = PlexMappers.mediaItemFromCacheJson(rawFirst, serverId: ServerId('server_1'));
      final second = PlexMappers.mediaItemFromCacheJson(rawSecond, serverId: ServerId('server_1'));
      final show = testMediaItem(id: 'show', backend: MediaBackend.plex, kind: MediaKind.show, serverId: 'server_1');
      final season = testMediaItem(
        id: 'season',
        backend: MediaBackend.plex,
        kind: MediaKind.season,
        parentId: 'show',
        index: 1,
        serverId: 'server_1',
      );
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          'show': [season],
          'season': [first, second],
        },
        rawItems: {'ep1': rawFirst, 'ep2': rawSecond},
      )..onDeckEpisode = first;
      await saveMediaVersionPreferenceFor(first, index: 1, versions: first.mediaVersions!);
      await pumpDetail(tester, client);
      expect(status(tester), contains('Japanese'));
      tester.state<TvBrowseRailState>(find.byType(TvBrowseRail)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settleSelection(tester);
      expect(find.text('S1 E2'), findsWidgets);
      expect(status(tester), contains('4K'));
      expect(status(tester), contains('Japanese'));
      expect(status(tester), isNot(contains('English')));
    });

    testWidgets('offline picture labels use the completed nonzero download without probing server tracks', (
      tester,
    ) async {
      final raw = _previewItem('offline-movie');
      final movie = PlexMappers.mediaItemFromCacheJson(raw, serverId: ServerId('server_1'));
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {'offline-movie': raw});
      await saveMediaVersionPreferenceFor(movie, index: 0, versions: movie.mediaVersions!);
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(database);
      JellyfinApiCache.initialize(database);
      await tester.runAsync(
        () => database.insertDownload(
          serverId: ServerId('server_1'),
          ratingKey: movie.id,
          globalKey: movie.globalKey,
          type: 'movie',
          status: DownloadStatus.completed.index,
          mediaIndex: 1,
          mediaSourceId: movie.mediaVersions![1].id,
        ),
      );
      final manager = DownloadManagerService(
        database: database,
        storageService: DownloadStorageService.instance,
        clientResolver: (serverId, {clientScopeId}) => null,
      )..recoveryFuture = Future<void>.value();
      final downloads = DownloadProvider.forTesting(downloadManager: manager, database: database);
      await tester.runAsync(downloads.ensureInitialized);
      downloads.debugSeedState(
        ownedDownloadKeys: {movie.globalKey},
        metadata: {movie.globalKey: movie},
        downloads: {movie.globalKey: DownloadProgress(globalKey: movie.globalKey, status: DownloadStatus.completed)},
      );
      addTearDown(() async {
        downloads.dispose();
        manager.dispose();
        await database.close();
      });
      await pumpDetail(tester, client, downloads: downloads);
      expect(status(tester), contains('4K'));
      expect(status(tester), isNot(contains('1080p')));
      expect(status(tester), isNot(contains('Japanese')));
      expect(status(tester), isNot(contains('Off')));
      expect(client.itemReads, 0);
      expect(client.sourceReads, 0);
      expect(client.earlyPaints, isEmpty);
    });
  });

  testWidgets('TV detail episode activation bypasses the open-details preference', (tester) async {
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.episodeAction, EpisodeAction.details);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode 1',
      index: 1,
      parentId: season.id,
      parentIndex: season.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final client = _FakeMediaServerClient(
      show: show,
      childrenByParent: {
        show.id: [season],
        season.id: [episode],
      },
    );
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    PlexApiCache.initialize(database);
    JellyfinApiCache.initialize(database);
    final manager = MultiServerManager()..debugRegisterClientForTesting(client);
    final multiServerProvider = testMultiServerProvider(manager);
    final offlineWatch = OfflineWatchSyncService(database: database, serverManager: manager);
    final downloadManager = DownloadManagerService(
      database: database,
      storageService: DownloadStorageService.instance,
      clientResolver: (serverId, {clientScopeId}) => null,
    )..recoveryFuture = Future<void>.value();
    final downloadProvider = DownloadProvider.forTesting(downloadManager: downloadManager, database: database);
    await downloadProvider.ensureInitialized();
    addTearDown(() async {
      downloadProvider.dispose();
      downloadManager.dispose();
      offlineWatch.dispose();
      multiServerProvider.dispose();
      manager.dispose();
      await database.close();
    });

    final navigatorKey = GlobalKey<NavigatorState>();
    final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
            ChangeNotifierProvider<DownloadProvider>.value(value: downloadProvider),
            ChangeNotifierProvider<OfflineWatchSyncService>.value(value: offlineWatch),
          ],
          child: MaterialApp(
            navigatorKey: navigatorKey,
            navigatorObservers: [observer],
            theme: monoTheme(MonoPalette.dark),
            home: withProfileNavigationScope(
              child: SizedBox(width: 1280, height: 720, child: MediaDetailScreen(metadata: show)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.descendant(of: find.byType(MediaCard), matching: find.text('Episode 1')), findsOneWidget);
    observer.pushedRouteNames.clear();
    tester.state<TvBrowseRailState>(find.byType(TvBrowseRail)).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(observer.pushedRouteNames, contains(kVideoPlayerRouteName));
  });

  group('phone layout', () {
    MediaItem buildShow({String? summary}) => testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      summary: summary,
      leafCount: 4,
      viewedLeafCount: 0,
      serverId: 'server_1',
      serverName: 'Server',
    );

    MediaItem buildSeason(MediaItem show, int index) => testMediaItem(
      id: 'season_$index',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season $index',
      index: index,
      leafCount: 2,
      viewedLeafCount: 0,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );

    MediaItem buildEpisode(MediaItem show, MediaItem season, int index) => testMediaItem(
      id: '${season.id}_episode_$index',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Episode S${season.index}E$index',
      index: index,
      durationMs: 30 * 60 * 1000,
      parentId: season.id,
      parentIndex: season.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );

    Future<void> pumpPhoneDetail(
      WidgetTester tester,
      _FakeMediaServerClient client,
      MediaItem show, {
      String? initialSeasonId,
      int? initialSeasonIndex,
      String? initialEpisodeId,
      NavigatorObserver? observer,
      ThemeData? theme,
      KHeroSnapshot? pushedFromCard,
    }) async {
      TvDetectionService.debugSetAppleTVOverride(false);
      await SettingsService.getInstance();
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(db);
      JellyfinApiCache.initialize(db);
      final downloadManager = DownloadManagerService(
        database: db,
        storageService: DownloadStorageService.instance,
        clientResolver: (serverId, {clientScopeId}) => null,
      );
      downloadManager.recoveryFuture = Future<void>.value();
      final downloadProvider = DownloadProvider.forTesting(downloadManager: downloadManager, database: db);
      await downloadProvider.ensureInitialized();

      // testMultiServer disposes the manager as well as its provider;
      // MultiServerProvider does not own the manager, and manager.dispose() is
      // what closes its status/progress controllers and the registered client.
      final multi = testMultiServer(clients: [client]);
      final multiServerProvider = multi.provider;
      final watchStateOverlay = WatchStateStore();
      final offlineWatch = OfflineWatchSyncService(database: db, serverManager: multi.manager);

      addTearDown(() async {
        watchStateOverlay.dispose();
        offlineWatch.dispose();
        downloadProvider.dispose();
        downloadManager.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        TranslationProvider(
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
              ChangeNotifierProvider<DownloadProvider>.value(value: downloadProvider),
              ChangeNotifierProvider<WatchStateStore>.value(value: watchStateOverlay),
              ChangeNotifierProvider<OfflineWatchSyncService>.value(value: offlineWatch),
            ],
            child: MaterialApp(
              navigatorObservers: [?observer],
              theme: theme ?? monoTheme(MonoPalette.dark),
              home: withProfileNavigationScope(
                child: pushedFromCard == null
                    ? MediaDetailScreen(
                        metadata: show,
                        initialSeasonId: initialSeasonId,
                        initialSeasonIndex: initialSeasonIndex,
                        initialEpisodeId: initialEpisodeId,
                      )
                    : Builder(
                        builder: (context) => Center(
                          child: TextButton(
                            onPressed: () => Navigator.of(context).push(
                              KDetailRoute<bool>(
                                hero: pushedFromCard,
                                // As the app pushes it (mediaDetailRoute).
                                artworkOnOpen: false,
                                bitmapScaleOnOpen: false,
                                builder: (_) => withProfileNavigationScope(child: MediaDetailScreen(metadata: show)),
                              ),
                            ),
                            child: const Text('open'),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      );

      if (pushedFromCard != null) return;
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Finder episodeCardFor(String title) => find.ancestor(of: find.text(title), matching: find.byType(EpisodeCard));

    bool episodeRowWatched(WidgetTester tester, String title) {
      final card = episodeCardFor(title);
      expect(card, findsOneWidget, reason: 'episode row "$title" should be visible');
      return tester.any(find.descendant(of: card, matching: find.byIcon(Symbols.check_rounded)));
    }

    bool episodeRowHasProgress(WidgetTester tester, String title) {
      final card = episodeCardFor(title);
      expect(card, findsOneWidget, reason: 'episode row "$title" should be visible');
      // MediaProgressBar draws a Kinora capsule off TV, a LinearProgressIndicator on TV.
      return tester.any(find.descendant(of: card, matching: find.byType(MediaProgressBar)));
    }

    Future<void> emit(WidgetTester tester, void Function() send) async {
      send();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    _FakeMediaServerClient singleSeasonClient(MediaItem show) {
      final season = buildSeason(show, 1);
      return _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season],
          season.id: [buildEpisode(show, season, 1)],
        },
      );
    }

    testWidgets('a page opened over the phone title page does not rebuild it', (tester) async {
      debugKinoraPhoneLayoutOverride = null;
      final show = buildShow();
      await pumpPhoneDetail(tester, singleSeasonClient(show), show);
      await tester.pump(const Duration(seconds: 1));
      final navigator = Navigator.of(tester.element(find.byType(MediaDetailScreen)));
      final cost = await openAndCloseOver(tester, navigator);
      expect(cost.built(MediaDetailScreen), 0, reason: '$cost');
    });

    testWidgets('phone hero title fallback uses the light theme foreground', (tester) async {
      // The hero scrim washes artwork toward the near-white light background;
      // the old hard-coded white title vanished into it on bright covers.
      final show = buildShow();
      final theme = monoTheme(MonoPalette.light);
      await pumpPhoneDetail(tester, singleSeasonClient(show), show, theme: theme);

      final heroTitle = tester.widget<FittingTitleText>(find.byType(FittingTitleText).first);
      expect(heroTitle.style?.color, theme.colorScheme.onSurface);
      final shadow = heroTitle.style?.shadows?.single;
      expect(shadow, isNotNull);
      expect(shadow!.color.computeLuminance(), greaterThan(0.5), reason: 'light theme halos with a light shadow');
    });

    testWidgets('paints the item before the on-deck lookup settles', (tester) async {
      // Jellyfin needs a second round trip for on-deck; the phone/desktop
      // layout must not wait for it. Scoped to non-TV deliberately: on TV the
      // foreground stays at opacity 0 until `_isTvDetailReadyToReveal` is
      // satisfied, which this change does not move (see the TV counterpart).
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      MediaItem episode(int number, {required int viewCount}) => testMediaItem(
        id: 'episode_$number',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.episode,
        title: 'Episode $number',
        index: number,
        parentIndex: season1.index,
        parentId: season1.id,
        grandparentId: show.id,
        serverId: show.serverId,
        serverName: show.serverName,
        viewCount: viewCount,
      );

      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1],
          season1.id: [episode(1, viewCount: 1), episode(2, viewCount: 0)],
        },
      )..onDeckGate = Completer<void>();

      await pumpPhoneDetail(tester, client, show);

      // On-deck is still in flight, but the item has landed.
      expect(client.earlyPaints, hasLength(1));
      expect(find.byType(KLoader), findsNothing, reason: 'painted without waiting for on-deck');

      // Settling with no on-deck must not drop the episode-derived fallback
      // that `_ensureFallbackOnDeckEpisode` supplies.
      client.onDeckGate!.complete();
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('S1 E2'), findsOneWidget, reason: 'fallback survives a settled empty on-deck');
      expect(find.text('S1 E1'), findsNothing);
    });

    testWidgets('returning from playback refreshes watch state without the full-screen loader', (tester) async {
      // The post-playback refresh used to re-run _loadFullMetadata, which
      // raises _isLoadingMetadata — build then swaps the whole detail subtree
      // for a spinner — and refetches seasons, episodes and extras.
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final episode1 = buildEpisode(show, season1, 1);
      final episode2 = buildEpisode(show, season1, 2);

      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1],
          season1.id: [episode1, episode2],
        },
      )..onDeckEpisode = episode1;
      final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);

      await pumpPhoneDetail(tester, client, show, observer: observer);

      expect(find.text('S1 E1'), findsOneWidget, reason: 'play button targets the on-deck episode');
      expect(find.text('1. Episode S1E1'), findsOneWidget);
      final childrenCallsBeforePlayback = client.childrenPageCalls.length;
      observer.pushedRouteNames.clear();

      // The next fetchItemWithOnDeck — the post-playback refresh — reports
      // the following episode as on deck.
      client.onDeckEpisode = episode2;

      await tester.tap(
        find.descendant(of: find.byType(FocusableActionBar), matching: find.byIcon(Symbols.play_arrow_rounded)),
      );
      // Pump the push, the immediate pop, and the refresh round-trip one
      // frame at a time: the old full-reload path swapped in a loading
      // scaffold here and unmounted the episode list.
      for (var i = 0; i < 8; i++) {
        await tester.pump();
        expect(find.byType(KLoader), findsNothing, reason: 'playback return must not raise the full-screen loader');
        expect(
          find.text('1. Episode S1E1'),
          findsOneWidget,
          reason: 'loaded episode rows must survive the playback return',
        );
      }
      await tester.pump(const Duration(milliseconds: 300));

      expect(observer.pushedRouteNames, contains(kVideoPlayerRouteName));
      // Watch state did refresh: the play button now targets the next episode.
      expect(find.text('S1 E2'), findsOneWidget);
      // The lightweight refresh fetches the item + on-deck only — no season
      // or episode page refetch, no early-paint (both are full-loader work).
      expect(client.childrenPageCalls.length, childrenCallsBeforePlayback);
      expect(client.earlyPaints, hasLength(1));
    });

    testWidgets('deleting a first-route detail cancels plain Play while preferences resolve', (tester) async {
      final movie = testMediaItem(
        id: 'deleted_movie',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Deleted movie',
        serverId: 'server_1',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
      final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);
      await pumpPhoneDetail(tester, client, movie, observer: observer);
      observer.pushedRouteNames.clear();
      final play = find.ancestor(
        of: find.descendant(of: find.byType(FocusableActionBar), matching: find.byIcon(Symbols.play_arrow_rounded)),
        matching: find.byType(FilledButton),
      );
      final detail = tester.state(find.byType(MediaDetailScreen)) as DeletionAware;
      // Invoke the real control synchronously so deletion lands during Play's
      // first await, before its preferences continuation can push the player.
      tester.widget<FilledButton>(play).onPressed!();
      detail.onDeletionEvent(
        DeletionEvent(
          itemId: movie.id,
          serverId: ServerId('server_1'),
          parentChain: const [],
          mediaType: 'movie',
          origin: DeletionOrigin.serverPush,
        ),
      );
      await tester.pumpAndSettle();
      expect(observer.pushedRouteNames, isNot(contains(kVideoPlayerRouteName)));
      expect(find.text(t.messages.mediaUnavailable), findsOneWidget);
    });

    testWidgets('deleting a first-route show cancels its pending download options', (tester) async {
      final show = buildShow();
      final client = _FakeMediaServerClient(show: show, childrenByParent: const {});
      await pumpPhoneDetail(tester, client, show);
      await tester.tap(find.byTooltip(t.downloads.downloadNow));
      await tester.pumpAndSettle();
      expect(find.text(t.downloads.unwatchedOnly), findsOneWidget);
      DeletionNotifier().notify(
        DeletionEvent(
          itemId: show.id,
          serverId: ServerId('server_1'),
          parentChain: const [],
          mediaType: 'show',
          origin: DeletionOrigin.serverPush,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.downloads.unwatchedOnly));
      await tester.pumpAndSettle();
      expect(find.text(t.downloads.keepSynced), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(t.messages.mediaUnavailable), findsOneWidget);
    });

    testWidgets('shows directors when they are the only additional info', (tester) async {
      final movie = testMediaItem(
        id: 'director_only',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'Director-only metadata',
        directors: ['Jane Director'],
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      await pumpPhoneDetail(tester, client, movie);

      expect(find.text('Director'), findsOneWidget);
      expect(find.text('Jane Director'), findsOneWidget);
    });

    testWidgets('omits the director row for an empty list', (tester) async {
      final movie = testMediaItem(
        id: 'no_directors',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'No directors',
        studio: 'Example Studio',
        directors: const [],
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      await pumpPhoneDetail(tester, client, movie);

      expect(find.text('Example Studio'), findsOneWidget);
      expect(find.text('Director'), findsNothing);
    });

    testWidgets('movie with multiple versions gets a split segment that plays the picked version', (tester) async {
      // Issue #1881: the split Play chevron makes multiple versions visible
      // on the detail screen and runs the existing Play Version flow.
      final versions = [MediaVersion(id: 'v1', videoResolution: '1080'), MediaVersion(id: 'v2', videoResolution: '4k')];
      final movie = testMediaItem(
        id: 'multi_version',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Multi Version',
        serverId: 'server_1',
        serverName: 'Server',
        mediaVersions: versions,
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
      final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);

      await pumpPhoneDetail(tester, client, movie, observer: observer);

      final chevron = find.descendant(
        of: find.byType(FocusableActionBar),
        matching: find.byIcon(Symbols.keyboard_arrow_down_rounded),
      );
      expect(chevron, findsOneWidget);

      await tester.tap(chevron);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The existing version picker (a choice sheet on phones), listing every
      // version. Scoped to the sheet: the hero's quality chip also renders the
      // resolution label.
      Finder inDialog(String text) => find.descendant(of: find.byType(KChoiceSheetBody), matching: find.text(text));
      expect(inDialog(t.mediaMenu.playVersion), findsOneWidget);
      expect(inDialog(versions[0].displayLabel), findsOneWidget);
      expect(inDialog(versions[1].displayLabel), findsOneWidget);

      await tester.tap(inDialog(versions[1].displayLabel));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Jellyfin can transcode, so the quality picker follows; keep Original.
      await tester.tap(inDialog(t.videoControls.qualityOriginal));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(observer.pushedRouteNames, contains(kVideoPlayerRouteName));
      // The pick is remembered so Continue Watching / plain Play resume it.
      final saved = await savedMediaVersionPreferenceFor(movie);
      expect(saved?.index, 1);
    });

    testWidgets('single-version movie keeps the plain play button', (tester) async {
      final movie = testMediaItem(
        id: 'single_version',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Single Version',
        serverId: 'server_1',
        serverName: 'Server',
        mediaVersions: [MediaVersion(id: 'v1', videoResolution: '1080')],
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      await pumpPhoneDetail(tester, client, movie);

      expect(
        find.descendant(
          of: find.byType(FocusableActionBar),
          matching: find.byIcon(Symbols.keyboard_arrow_down_rounded),
        ),
        findsNothing,
      );
    });

    testWidgets('hero chip strip sheds chips by usefulness instead of wrapping', (tester) async {
      // The hero metadata strip is a single run: when it cannot fit, chips
      // drop by usefulness — rating badges from the end first, then the
      // quality label, certification, and runtime — never by wrapping onto a
      // second run the height clip would hide. The interactive Rate chip and
      // the year go last and first, respectively. Phone widths take the
      // scores off the strip onto a row of their own, where the strip's
      // shedding can no longer hide every one of them (#2569).
      final movie =
          testMediaItem(
            id: 'chip_movie',
            backend: MediaBackend.jellyfin,
            kind: MediaKind.movie,
            title: 'Chip Movie',
            year: 2017,
            contentRating: 'PG-13',
            durationMs: 6360000,
            mediaVersions: [MediaVersion(id: 'v1', videoResolution: '1080')],
            serverId: 'server_1',
            serverName: 'Server',
          ).copyWith(
            // Unbranded sources (Plex's critic and audience scores, a bare
            // unattributed score) render a square icon plus the bare value
            // text, so each badge is findable by its formatted value.
            ratings: const [
              MediaRatingSource(source: 'critic', value: 9.2),
              MediaRatingSource(source: 'audience', value: 7.4),
              MediaRatingSource(source: '', value: 6.4),
            ],
          );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      // Narrow windows on a desktop OS keep this hero; touch phones get the
      // Kinora layout (covered by its own tests below).
      await pumpPhoneDetail(tester, client, movie, theme: _desktopTheme());

      Future<void> resizeTo(double width) async {
        tester.view.physicalSize = Size(width, 2400);
        debugKinoraPhoneLayoutOverride = width < 600 ? null : false;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }

      final rate = t.mediaMenu.rate;
      void expectChips({required List<String> present, required List<String> absent}) {
        // The info rows below the hero repeat some values (e.g. the content
        // rating), so scope every lookup to the strip: the Wrap carrying the
        // always-present Rate chip.
        final strip = find.ancestor(of: find.text(rate), matching: find.byType(Wrap)).first;
        Finder chip(String text) => find.descendant(of: strip, matching: find.text(text));
        for (final text in present) {
          expect(chip(text), findsOneWidget, reason: '"$text" should be on the strip');
        }
        for (final text in absent) {
          expect(chip(text), findsNothing, reason: '"$text" should have been dropped');
        }
        // Single run: every survivor sits on the same line as the always-kept
        // Rate chip.
        final rateDy = tester.getCenter(find.text(rate)).dy;
        for (final text in present) {
          expect(tester.getCenter(chip(text)).dy, moreOrLessEquals(rateDy, epsilon: 4));
        }
        expect(tester.takeException(), isNull);
      }

      // 1100 wide: everything fits (test font ~13px/char puts the full strip
      // near 740px against ~1068px of hero width).
      expectChips(present: ['2017', 'PG-13', '1 h 46 min', '1080p', '9.2', '7.4', '6.4', rate], absent: []);

      // The scores pill sheds badges from the end before anything else.
      await resizeTo(660);
      expectChips(present: ['2017', 'PG-13', '1 h 46 min', '1080p', '9.2', rate], absent: ['7.4', '6.4']);

      void expectScoresRow(List<String> scores) {
        final rateDy = tester.getCenter(find.text(rate)).dy;
        final rowDy = tester.getCenter(find.text(scores.first)).dy;
        expect(rowDy, greaterThan(rateDy + 20), reason: 'the scores row sits beneath the strip');
        for (final score in scores) {
          expect(find.text(score), findsOneWidget, reason: '"$score" should be on the scores row');
          expect(tester.getCenter(find.text(score)).dy, moreOrLessEquals(rowDy, epsilon: 4));
        }
      }

      // Phone width: every score moves to its own row, and the strip sheds
      // the quality label and the certification — never the runtime, year,
      // or Rate.
      await resizeTo(420);
      expectChips(present: ['2017', '1 h 46 min', rate], absent: ['9.2', '7.4', '6.4', '1080p', 'PG-13']);
      expectScoresRow(['9.2', '7.4', '6.4']);

      // Down to the bone: the strip keeps the year and the interactive Rate
      // chip, and the scores row still has room for all three.
      await resizeTo(320);
      expectChips(present: ['2017', rate], absent: ['1 h 46 min', '1080p', 'PG-13', '9.2']);
      expectScoresRow(['9.2', '7.4', '6.4']);
    });

    testWidgets('phone-width hero centres the title, chip rows and actions; wider heroes stay left', (tester) async {
      // The compact hero mirrors the collection page's stacked header; a
      // 400px logo centred in a tablet-wide hero would float, so the wide
      // hero keeps its bottom-left column.
      final movie = testMediaItem(
        id: 'centered_movie',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Centered Movie',
        year: 2017,
        genres: const ['Drama'],
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      // Narrow windows on a desktop OS keep this hero; touch phones get the
      // Kinora layout (covered by its own tests below).
      await pumpPhoneDetail(tester, client, movie, theme: _desktopTheme());

      final rate = t.mediaMenu.rate;
      Finder strip() => find.ancestor(of: find.text(rate), matching: find.byType(Wrap)).first;
      Finder genres() => find.ancestor(of: find.text('Drama'), matching: find.byType(Wrap)).first;
      Finder title() => find.byType(FittingTitleText).first;
      Finder actions() => find.byType(FocusableActionBar).first;
      double centerX(Finder finder) => tester.getCenter(finder).dx;

      // 1100 wide: everything hugs the 16px hero inset.
      for (final finder in [strip(), genres(), actions()]) {
        expect(tester.getTopLeft(finder).dx, moreOrLessEquals(16, epsilon: 1));
      }
      expect(tester.widget<FittingTitleText>(title()).textAlign, isNull);

      tester.view.physicalSize = const Size(420, 2400);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 420 wide: every row sits on the screen's centre line.
      for (final finder in [strip(), genres(), actions()]) {
        expect(centerX(finder), moreOrLessEquals(210, epsilon: 1));
      }
      expect(tester.widget<FittingTitleText>(title()).textAlign, TextAlign.center);
      expect(tester.takeException(), isNull);
    });

    testWidgets('logo-less title gets a wider slot than the logo and shrinks to fit it', (tester) async {
      // #1796: the fallback title used to be laid out in the 400px logo slot
      // and ellipsized on its second line with most of a desktop hero still
      // empty beside it. It gets twice the logo slot — not the whole hero,
      // where a one-line title stops reading as a title block — and a title
      // still too long for two lines of that shrinks instead of ellipsizing.
      const title = 'A Title Long Enough To Need The Whole Wide Hero';
      final movie = testMediaItem(
        id: 'wide_title_movie',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: title,
        year: 2017,
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      await pumpPhoneDetail(tester, client, movie);

      final titleFinder = find.descendant(of: find.byType(FittingTitleText), matching: find.text(title));
      final paragraph = tester.renderObject<RenderParagraph>(titleFinder);
      // Twice the 400px logo slot inside the 1068px hero column.
      expect(paragraph.constraints.maxWidth, moreOrLessEquals(800, epsilon: 1));

      // 47 glyphs at the 40px base need 1880px, more than two 800px lines:
      // the size drops until the title fits without an ellipsis.
      final style = tester.widget<Text>(titleFinder).style!;
      expect(style.fontSize, lessThan(40));
      final painter = TextPainter(
        text: TextSpan(text: title, style: style),
        maxLines: 2,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: paragraph.constraints.maxWidth);
      expect(painter.didExceedMaxLines, isFalse);
      painter.dispose();
    });

    Future<void> toPhone(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('touch phone gets the Kinora layout: white play pill, hero badges, info at the bottom', (tester) async {
      final movie = testMediaItem(
        id: 'kinora_movie',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Norte',
        summary: 'A mountain guide crosses the valley to find her brother before winter closes the passes.',
        year: 2024,
        studio: 'Ventisca Films',
        contentRating: 'PG-13',
        durationMs: 7560000,
        genres: const ['Drama', 'Adventure'],
        countries: const ['Mexico'],
        mediaVersions: const [
          MediaVersion(
            id: 'v1',
            videoResolution: '4k',
            parts: [
              MediaPart(
                id: 'p1',
                streams: [
                  MediaStream(id: 's1', kind: MediaStreamKind.video, codec: 'hevc', dolbyVision: true),
                  MediaStream(
                    id: 's2',
                    kind: MediaStreamKind.audio,
                    codec: 'truehd',
                    language: 'English',
                    title: 'TrueHD Atmos 7.1',
                    channels: 8,
                  ),
                  MediaStream(id: 's3', kind: MediaStreamKind.subtitle, language: 'English', title: 'SDH'),
                ],
              ),
            ],
          ),
        ],
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      await pumpPhoneDetail(tester, client, movie);
      await toPhone(tester);

      expect(find.byType(KDetailHero), findsOneWidget);
      expect(find.byType(KDetailTopBar), findsOneWidget);
      // Nothing in the scrolling page reads the backdrop (the action row's
      // glass circles are flat there); the fixed top bar keeps real glass.
      expect(find.byType(KGlassIconButton), findsWidgets);
      expect(
        find.descendant(of: find.byType(CustomScrollView), matching: find.byType(BackdropFilter)),
        findsNothing,
        reason: 'a backdrop read inside scrolling content re-runs on every scroll and route frame',
      );
      expect(
        find.descendant(of: find.byType(KDetailTopBar), matching: find.byType(BackdropFilter)),
        findsWidgets,
        reason: 'the floating back/share circles stay glass',
      );
      // The wide hero's chip strip and M3 action bar are gone.
      expect(find.byType(FocusableActionBar), findsNothing);
      final pill = tester.widget<KPlayPill>(find.byType(KPlayPill));
      expect(pill.label, t.common.play);

      // Badges are derived from the stream info, all 13px tall on one line.
      for (final type in [KSolidBadge, KDolbyBadge]) {
        expect(find.byType(type), findsWidgets);
      }
      expect(find.text('SDH'), findsWidgets);
      for (final element in find.byType(KOutlineBadge).evaluate()) {
        expect(element.size!.height, kBadgeHeight);
      }

      // Bottom information section, reachable by scrolling.
      await tester.scrollUntilVisible(
        find.text(t.kinoraDetail.information),
        400,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      final bottomSdh = find.descendant(of: find.byType(KAccessibilityNote), matching: find.byType(DecoratedBox));
      expect(bottomSdh, findsOneWidget);
      expect(tester.getSize(bottomSdh).width, lessThan(80));
      expect(find.text('Ventisca Films'), findsWidgets);
      expect(find.text('© 2024 Ventisca Films'), findsOneWidget);

      // Phone: Technical details and Languages stack in one column.
      final tech = find.text(t.kinoraDetail.technicalSheet);
      final languages = find.text(t.kinoraDetail.languages);
      expect(tester.getTopLeft(languages).dx, tester.getTopLeft(tech).dx);
      expect(tester.getTopLeft(languages).dy, greaterThan(tester.getTopLeft(tech).dy));

      // Tablet landscape: the two blocks sit side by side.
      debugKinoraPhoneLayoutOverride = true;
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.scrollUntilVisible(
        tech,
        400,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      expect(tester.getTopLeft(languages).dy, tester.getTopLeft(tech).dy);
      expect(tester.getTopLeft(languages).dx, greaterThan(tester.getTopLeft(tech).dx + 200));
      expect(tester.takeException(), isNull);
    });

    group('quality button', () {
      MediaItem movieWith(List<MediaVersion> versions) => testMediaItem(
        id: 'quality_movie',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Norte',
        durationMs: 7200000,
        mediaVersions: versions,
        serverId: 'server_1',
        serverName: 'Server',
      );

      const v1080 = MediaVersion(id: 'v1', videoResolution: '1080');
      const v4k = MediaVersion(id: 'v2', videoResolution: '4k');
      final button = find.byKey(const ValueKey('kdetail-quality-button'));
      final sheetTitle = find.text(t.kinoraDetail.playInTitle);

      Future<void> settle(WidgetTester tester) async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      Future<void> playAndRead(
        WidgetTester tester,
        _RecordingNavigatorObserver observer,
        void Function(VideoPlayerScreen player) check,
      ) async {
        await tester.tap(find.byType(KPlayPill));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(observer.pushedRouteNames, contains(kVideoPlayerRouteName));
        check(observer.lastPlayer(tester.element(find.byType(MediaDetailScreen))));
      }

      testWidgets('shows the resolution Play delivers; a quality pick closes the sheet and Play uses it', (
        tester,
      ) async {
        final movie = movieWith(const [v1080]);
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
        final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);
        await pumpPhoneDetail(tester, client, movie, observer: observer);
        await toPhone(tester);
        tester.view.physicalSize = const Size(430, 932); // a wide phone: all four side buttons fit
        await tester.pump();

        // Right after Play, before the watch button; the version split is gone.
        expect(button, findsOneWidget);
        expect(find.text('1080p'), findsWidgets);
        expect(
          tester.getTopLeft(button).dx,
          greaterThan(tester.getTopLeft(find.byType(KPlayPill)).dx + tester.getSize(find.byType(KPlayPill)).width - 1),
        );
        expect(tester.widget<KPlayPill>(find.byType(KPlayPill)).onTrailingTap, isNull);
        expect(find.byTooltip(t.kinoraDetail.qualityButton(label: '1080p')), findsOneWidget);

        await tester.tap(button);
        await settle(tester);
        expect(sheetTitle, findsOneWidget);
        expect(find.text(t.kinoraDetail.playInSubtitle), findsOneWidget);
        // One version: no VERSIÓN section; transcoding: CALIDAD.
        expect(find.text(t.kinoraDetail.versionSection), findsNothing);
        expect(find.text(t.kinoraDetail.qualitySection), findsOneWidget);

        await tester.tap(find.byKey(ValueKey('kplay-quality-${TranscodeQualityPreset.p720_2mbps.name}')));
        await settle(tester);
        expect(sheetTitle, findsNothing, reason: 'a quality pick closes the sheet');
        expect(find.byTooltip(t.kinoraDetail.qualityButton(label: '720p')), findsOneWidget);
        // Choosing does not start playback.
        expect(observer.pushedRouteNames, isNot(contains(kVideoPlayerRouteName)));

        await playAndRead(tester, observer, (player) {
          expect(player.selectedQualityPreset, TranscodeQualityPreset.p720_2mbps);
        });
        // The quality is never saved as a default.
        expect(SettingsService.instance.read(SettingsService.defaultQualityPreset), TranscodeQualityPreset.original);
      });

      testWidgets('untouched, Play passes the player no pick at all', (tester) async {
        final movie = movieWith(const [v1080]);
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
        final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);
        await pumpPhoneDetail(tester, client, movie, observer: observer);
        await toPhone(tester);
        tester.view.physicalSize = const Size(430, 932); // a wide phone: all four side buttons fit
        await tester.pump();

        await playAndRead(tester, observer, (player) {
          expect(player.selectedQualityPreset, isNull);
          expect(player.selectedMediaIndex, 0);
          expect(player.selectedMediaSourceId, isNull);
        });
      });

      testWidgets('a version tap keeps the sheet open, relabels, and Play saves and plays that version', (
        tester,
      ) async {
        final movie = movieWith(const [v1080, v4k]);
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
        final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);
        await pumpPhoneDetail(tester, client, movie, observer: observer);
        await toPhone(tester);
        tester.view.physicalSize = const Size(430, 932); // a wide phone: all four side buttons fit
        await tester.pump();

        expect(find.byTooltip(t.kinoraDetail.qualityButton(label: '1080p')), findsOneWidget);
        await tester.tap(button);
        await settle(tester);
        expect(find.text(t.kinoraDetail.versionSection), findsOneWidget);
        expect(find.byKey(const ValueKey('kplay-version-0')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('kplay-version-1')));
        await settle(tester);
        expect(sheetTitle, findsOneWidget, reason: 'a version pick keeps the sheet open');
        expect(find.byTooltip(t.kinoraDetail.qualityButton(label: '4K')), findsOneWidget);
        // Nothing saved until Play.
        expect(await savedMediaVersionPreferenceFor(movie), isNull);

        await tester.tap(find.byKey(ValueKey('kplay-quality-${TranscodeQualityPreset.original.name}')));
        await settle(tester);
        expect(sheetTitle, findsNothing);

        await playAndRead(tester, observer, (player) {
          expect(player.selectedMediaIndex, 1);
          expect(player.selectedMediaSourceId, 'v2');
          expect(player.selectedQualityPreset, TranscodeQualityPreset.original);
        });
        expect((await savedMediaVersionPreferenceFor(movie))?.index, 1);
      });

      testWidgets('a quality-only pick leaves the version to the saved preference', (tester) async {
        final movie = movieWith(const [v1080, v4k]);
        await saveMediaVersionPreferenceFor(movie, index: 1, versions: const [v1080, v4k]);
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
        final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);
        await pumpPhoneDetail(tester, client, movie, observer: observer);
        await toPhone(tester);
        tester.view.physicalSize = const Size(430, 932); // a wide phone: all four side buttons fit
        await tester.pump();

        await tester.tap(button);
        await settle(tester);
        await tester.tap(find.byKey(ValueKey('kplay-quality-${TranscodeQualityPreset.p720_2mbps.name}')));
        await settle(tester);

        await playAndRead(tester, observer, (player) {
          expect(player.selectedQualityPreset, TranscodeQualityPreset.p720_2mbps);
          // Resolved by the player from the saved preference, not forced by the page.
          expect(player.selectedMediaIndex, 1);
        });
      });

      testWidgets('a version saved elsewhere (player, Play version) is followed on return', (tester) async {
        final movie = movieWith(const [v1080, v4k]);
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
        final observer = _RecordingNavigatorObserver(popVideoPlayerImmediately: true);
        await pumpPhoneDetail(tester, client, movie, observer: observer);
        await toPhone(tester);
        tester.view.physicalSize = const Size(430, 932); // a wide phone: all four side buttons fit
        await tester.pump();
        expect(find.byTooltip(t.kinoraDetail.qualityButton(label: '1080p')), findsOneWidget);

        await saveMediaVersionPreferenceFor(movie, index: 1, versions: const [v1080, v4k]);
        await settle(tester);
        expect(find.byTooltip(t.kinoraDetail.qualityButton(label: '4K')), findsOneWidget);
      });

      testWidgets('hidden when the backend cannot transcode and there is one version', (tester) async {
        final movie = movieWith(const [v1080]);
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {})
          ..capabilitiesOverride = ServerCapabilities.jellyfin.copyWith(videoTranscoding: false);
        await pumpPhoneDetail(tester, client, movie);
        await toPhone(tester);
        tester.view.physicalSize = const Size(430, 932); // a wide phone: all four side buttons fit
        await tester.pump();

        expect(find.byType(KPlayPill), findsOneWidget);
        expect(button, findsNothing);
      });

      testWidgets('versions without transcoding: the sheet has VERSIÓN only', (tester) async {
        final movie = movieWith(const [v1080, v4k]);
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {})
          ..capabilitiesOverride = ServerCapabilities.jellyfin.copyWith(videoTranscoding: false);
        await pumpPhoneDetail(tester, client, movie);
        await toPhone(tester);
        tester.view.physicalSize = const Size(430, 932); // a wide phone: all four side buttons fit
        await tester.pump();

        await tester.tap(button);
        await settle(tester);
        expect(find.text(t.kinoraDetail.versionSection), findsOneWidget);
        expect(find.text(t.kinoraDetail.qualitySection), findsNothing);
      });
    });

    testWidgets('Kinora phone layout stays cheap while the card flight is in the air', (tester) async {
      final movie = testMediaItem(
        id: 'kinora_flight',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Norte',
        thumbPath: '/poster.jpg',
        summary: 'A mountain guide crosses the valley.',
        year: 2024,
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
      final art = MemoryImage(_transparentPixel);
      await pumpPhoneDetail(
        tester,
        client,
        movie,
        pushedFromCard: KHeroSnapshot(
          id: 'kinora_flight',
          rect: const Rect.fromLTWH(20, 300, 100, 150),
          borderRadius: BorderRadius.circular(10),
          image: art,
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      await tester.pump();

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      Finder inPage(Finder f) => find.descendant(of: find.byType(MediaDetailScreen), matching: f);
      Finder cardArtwork() => find.byWidgetPredicate((w) => w is Image && w.image == art);
      // Mid-flight: the hero shows its own artwork and nothing else (the
      // card's picture is never put in its place), and nothing below the hero
      // is built.
      expect(find.byType(KDetailHero), findsOneWidget);
      expect(inPage(find.byType(CyclingMediaBackdrop)), findsOneWidget);
      final backdropInFlight = tester.state(inPage(find.byType(CyclingMediaBackdrop)));
      expect(cardArtwork(), findsNothing, reason: 'the page never shows the card artwork: one picture, no swap');
      expect(inPage(find.byType(KLoader)), findsNothing, reason: 'nothing flashes by in flight');
      expect(inPage(find.byType(SliverList)), findsNothing);
      expect(
        find.ancestor(of: find.byType(MediaDetailScreen), matching: find.byType(Opacity)),
        findsNothing,
        reason: 'the page is never faded through an opacity layer',
      );

      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(cardArtwork(), findsNothing);
      }
      expect(find.byType(KDetailHero), findsOneWidget);
      expect(
        tester.state(inPage(find.byType(CyclingMediaBackdrop))),
        same(backdropInFlight),
        reason: 'landing keeps the hero artwork: the backdrop is not requested or faded in a second time',
      );
      expect(inPage(find.byType(SliverList)), findsOneWidget, reason: 'rows are built once the route has landed');
      expect(find.byType(KPlayPill), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Kinora phone hero plays the trailer only after the page has landed and sat idle; a close shows the '
        'backdrop at once', (tester) async {
      final movie = testMediaItem(
        id: 'kinora_trailer',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Norte',
        thumbPath: '/poster.jpg',
        summary: 'A mountain guide crosses the valley.',
        year: 2024,
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {})
        ..extras = [
          testMediaItem(
            id: 'trailer_1',
            backend: MediaBackend.jellyfin,
            kind: MediaKind.clip,
            title: 'Trailer',
            raw: const {'ExtraType': 'Trailer'},
          ),
        ];
      final players = <_FakeTrailerPlayer>[];
      MediaDetailScreen.debugTrailerPlayerFactory = (source) {
        final player = _FakeTrailerPlayer(source);
        players.add(player);
        return player;
      };
      KDetailTrailerController.sessionMuted = true;
      addTearDown(() => MediaDetailScreen.debugTrailerPlayerFactory = null);

      await pumpPhoneDetail(
        tester,
        client,
        movie,
        pushedFromCard: KHeroSnapshot(
          id: 'kinora_trailer',
          rect: const Rect.fromLTWH(20, 300, 100, 150),
          borderRadius: BorderRadius.circular(10),
          image: MemoryImage(_transparentPixel),
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pump();

      Finder video() => find.byKey(const ValueKey('trailer-video'));
      Finder muteButton() =>
          find.descendant(of: find.byType(KDetailTrailerMuteButton), matching: find.byType(KGlassIconButton));

      // The whole flight and the content reveal: nothing about the trailer.
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(client.playbackRequests, isEmpty);
        expect(players, isEmpty);
      }
      expect(find.byType(KPlayPill), findsOneWidget, reason: 'landed, content shown');
      await tester.pump(const Duration(milliseconds: 500));
      expect(client.playbackRequests, isEmpty, reason: 'still inside the idle delay');
      expect(players, isEmpty);

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();
      await tester.pump();
      expect(client.playbackRequests.single.metadata.id, 'trailer_1');
      expect(players, hasLength(1));
      expect(players.single.source.uri.path, '/Videos/trailer_1/stream.mp4');
      expect(players.single.calls, ['volume:0.0']);
      expect(video(), findsNothing, reason: 'hidden until it has drawn a frame');
      expect(muteButton(), findsNothing);

      players.single.advance(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      // In the hero's artwork: under its scrims and content, over the backdrop.
      expect(find.descendant(of: find.byType(KDetailHero), matching: video()), findsOneWidget);
      expect(tester.getSize(find.byType(KDetailHeroTrailer)), tester.getSize(find.byType(KDetailHero)));
      expect(
        find.descendant(of: find.byType(KDetailHero), matching: find.byType(CyclingMediaBackdrop)),
        findsOneWidget,
      );
      expect(find.descendant(of: find.byType(KDetailTopBar), matching: muteButton()), findsOneWidget);
      expect(tester.getSize(muteButton()), const Size(42, 42));

      await tester.tap(muteButton());
      await tester.pump();
      expect(players.single.calls.last, 'volume:1.0');

      // Leaving: the first frame of the close already has no video in it.
      Navigator.of(tester.element(find.byType(MediaDetailScreen))).pop();
      await tester.pump();
      expect(video(), findsNothing);
      // Silenced; the decoder is freed once the flight is over.
      expect(players.single.state.value.playing, isFalse);
      expect(players.single.disposed, isFalse);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(players.single.disposed, isTrue);
      expect(players, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Kinora phone flight holds the top bar glass until completion; supplemental fetches start with the page',
      (tester) async {
        final movie = testMediaItem(
          id: 'kinora_defer',
          backend: MediaBackend.plex,
          kind: MediaKind.movie,
          title: 'Norte',
          thumbPath: '/poster.jpg',
          summary: 'A mountain guide crosses the valley.',
          year: 2024,
          serverId: 'server_1',
          serverName: 'Server',
        );
        final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
        await pumpPhoneDetail(
          tester,
          client,
          movie,
          pushedFromCard: KHeroSnapshot(
            id: 'kinora_defer',
            rect: const Rect.fromLTWH(20, 300, 100, 150),
            borderRadius: BorderRadius.circular(10),
            image: MemoryImage(_transparentPixel),
          ),
        );
        tester.view.physicalSize = const Size(390, 844);
        debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
        await tester.pump();

        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 64));

        // Held, not flat: the filters stay in the tree (so the landing does not
        // rebuild them) but are disabled and draw nothing offscreen.
        final topBarFilters = find.descendant(of: find.byType(KDetailTopBar), matching: find.byType(BackdropFilter));
        bool topBarLive() => tester.widgetList<BackdropFilter>(topBarFilters).any((f) => f.enabled);
        expect(topBarLive(), isFalse, reason: 'no live BackdropFilter while the route is flying in');
        // What the flight's frames draw offscreen: nothing of the page (no
        // opacity, mask or filter layer over it), only the route's 2x2
        // backdrop filter that keeps the engine's backdrop target in use.
        const keepAlive = Rect.fromLTWH(0, 0, 2, 2);
        expect(offscreenPasses(tester).map((pass) => pass.bounds), [
          keepAlive,
        ], reason: 'mid-flight: ${offscreenPasses(tester)}');
        // Still mid-flight (the route lands at ~0.985, ~415 ms).
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          client.relatedHubReads,
          greaterThan(0),
          reason:
              'related hubs are asked for with the page, so the row is in hand when it lands (no row pops in later)',
        );
        expect(
          find.byType(KPlayPill),
          findsNothing,
          reason: 'results that arrive mid-flight do not build the page yet',
        );

        // Pump until the hero content lands (at ~0.985) before full spring completion.
        bool sawLandedWithoutBlur = false;
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(backdropPasses(tester).map((pass) => pass.bounds), [keepAlive], reason: 'flight frame $i');
          if (find.byType(KPlayPill).evaluate().isNotEmpty && !topBarLive()) {
            sawLandedWithoutBlur = true;
            break;
          }
          expect(offscreenPasses(tester), hasLength(1), reason: 'flight frame $i: ${offscreenPasses(tester)}');
        }
        expect(
          sawLandedWithoutBlur,
          isTrue,
          reason: 'hero content lands at 0.985 while KDetailTopBar stays flat until full completion',
        );

        // Let the spring finish completely so KDetailTopBar upgrades to real glass at rest.
        const screen = Size(390, 844);
        final revealValues = <double>[];
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          // From the landing to the page at rest every frame has a backdrop
          // filter (the keep-alive, then the top bar's own glass in the very
          // next frame), and whatever is drawn offscreen is a small part of
          // the screen: the glass circles, the synopsis' last-line mask.
          final passes = offscreenPasses(tester);
          expect(passes.where((pass) => pass.isBackdrop), isNotEmpty, reason: 'tail frame $i: $passes');
          // The hero content's 200 ms reveal is not one of them: its leaves
          // fade their own colours, so no opacity layer (an offscreen target
          // the size of the column) exists while it runs.
          expect(passes.where((pass) => pass.layer is OpacityLayer), isEmpty, reason: 'tail frame $i: $passes');
          final reveal = tester.widget<KRevealAlpha>(find.byType(KRevealAlpha)).notifier!.value;
          revealValues.add(reveal);
          final genre = tester.widget<Text>(
            find.descendant(of: find.byType(KRevealAlpha), matching: find.text('2024')),
          );
          expect(genre.style!.color!.a, moreOrLessEquals(0.9 * reveal, epsilon: 0.01), reason: 'tail frame $i');
          final slide = tester
              .widget<Transform>(find.ancestor(of: find.byType(KRevealAlpha), matching: find.byType(Transform)).first)
              .transform
              .getTranslation()
              .y;
          expect(slide, moreOrLessEquals(10 * (1 - reveal), epsilon: 0.01), reason: 'tail frame $i');
          for (final pass in passes) {
            expect(pass.bounds, isNotNull, reason: 'tail frame $i: $pass');
            expect(
              pass.bounds!.width * pass.bounds!.height,
              lessThan(0.35 * screen.width * screen.height),
              reason: 'tail frame $i: $pass',
            );
          }
        }
        expect(
          revealValues.where((value) => value > 0 && value < 1).length,
          greaterThan(5),
          reason: 'the content still fades in over several frames: $revealValues',
        );
        expect(revealValues.last, 1);
        expect(topBarLive(), isTrue, reason: 'KDetailTopBar regains real glass once the route is at rest');
        // At rest: the top bar's circles and nothing else. Each is clipped to
        // its 42pt circle, and they do not share a filter (see
        // GlassSurface.shareFilter).
        final atRest = offscreenPasses(tester);
        expect(atRest.every((pass) => pass.isBackdrop), isTrue, reason: '$atRest');
        expect(atRest.map((pass) => pass.bounds!.size).toSet(), {const Size(42, 42)});
        final filters = [for (final pass in atRest) (pass.layer as BackdropFilterLayer).filter];
        expect(filters.toSet(), hasLength(filters.length));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Kinora phone hero keeps one picture: pinned, no rotation', (tester) async {
      final movie = testMediaItem(
        id: 'kinora_hero',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Norte',
        thumbPath: '/poster.jpg',
        artPath: '/art-1.jpg',
        backdropPaths: const ['/art-1.jpg', '/art-2.jpg', '/art-3.jpg'],
        summary: 'A mountain guide crosses the valley.',
        year: 2024,
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});
      await pumpPhoneDetail(tester, client, movie);
      tester.view.physicalSize = const Size(390, 844);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      Finder backdrop() => find.byType(CyclingMediaBackdrop);
      final widget = tester.widget<CyclingMediaBackdrop>(backdrop());
      expect(widget.imagePaths, ['/art-1.jpg'], reason: 'one pinned backdrop: the hero does not rotate');
      expect(widget.fallbackImagePaths.first, '/art-1.jpg');

      // The full record arrives listing its backdrops in another order: the
      // hero keeps the picture it opened with.
      final state = tester.state(backdrop());
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(tester.state(backdrop()), same(state));
      expect(tester.widget<CyclingMediaBackdrop>(backdrop()).imagePaths, ['/art-1.jpg']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Kinora phone layout builds the page over several frames after landing', (tester) async {
      final show = buildShow(summary: 'A show.');
      final season1 = buildSeason(show, 1);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1],
          season1.id: [buildEpisode(show, season1, 1), buildEpisode(show, season1, 2)],
        },
      );
      await pumpPhoneDetail(
        tester,
        client,
        show,
        pushedFromCard: KHeroSnapshot(
          id: show.id,
          rect: const Rect.fromLTWH(20, 300, 100, 150),
          borderRadius: BorderRadius.circular(10),
          image: MemoryImage(_transparentPixel),
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      await tester.pump();
      // As over a network: the item arrives while the page is in the air.
      final metadataGate = client.metadataGate = Completer<void>();
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      expect(find.byType(KPlayPill), findsNothing);
      metadataGate.complete();

      // Fly until the route has landed, one frame at a time, and note the
      // frame in which each part of the page first exists.
      int? heroFrame;
      int? listFrame;
      int? rowFrame;
      for (var i = 0; i < 120 && rowFrame == null; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        if (find.byType(KPlayPill).evaluate().isNotEmpty) heroFrame ??= i;
        // Still empty, so not on stage for a finder yet.
        if (find.byType(KStagedSliverList, skipOffstage: false).evaluate().isNotEmpty) listFrame ??= i;
        if (find.byType(KEpisodeTile).evaluate().isNotEmpty) rowFrame ??= i;
      }
      expect(heroFrame, isNotNull);
      expect(rowFrame, isNotNull);
      expect(listFrame, heroFrame, reason: 'the list is mounted (empty) with the hero content');
      expect(rowFrame, greaterThan(heroFrame!), reason: 'the first row is not built in the hero content frame');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Kinora phone layout builds its content in a page that has stopped moving', (tester) async {
      final show = buildShow(summary: 'A show.');
      final season1 = buildSeason(show, 1);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1],
          season1.id: [buildEpisode(show, season1, 1), buildEpisode(show, season1, 2)],
        },
      );
      await pumpPhoneDetail(
        tester,
        client,
        show,
        pushedFromCard: KHeroSnapshot(
          id: show.id,
          rect: const Rect.fromLTWH(20, 300, 100, 150),
          borderRadius: BorderRadius.circular(10),
          image: MemoryImage(_transparentPixel),
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pump();

      // The route's own transform and clip around the page.
      Transform flight() => tester.widget<Transform>(
        find.ancestor(of: find.byType(MediaDetailScreen), matching: find.byType(Transform)).first,
      );
      ClipRRect frame() => tester.widget<ClipRRect>(
        find.ancestor(of: find.byType(MediaDetailScreen), matching: find.byType(ClipRRect)).first,
      );

      var sawFlight = false;
      var contentFrames = 0;
      for (var i = 0; i < 160; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        final hasContent =
            find.byType(KPlayPill).evaluate().isNotEmpty ||
            find.byType(KStagedSliverList, skipOffstage: false).evaluate().isNotEmpty;
        if (!hasContent) {
          sawFlight = sawFlight || flight().transform != Matrix4.identity();
          continue;
        }
        contentFrames++;
        // The hero content fades in and the rows are built over the next
        // frames: under a frame that is still growing by a percent, its text
        // would be drawn at a new scale on each of them, and a long build
        // frame would show as a jump of the page's edges.
        expect(flight().transform, Matrix4.identity(), reason: 'content frame $contentFrames: the page is not scaled');
        expect(frame().clipBehavior, Clip.none, reason: 'content frame $contentFrames: the page is not clipped');
      }
      expect(sawFlight, isTrue);
      expect(contentFrames, greaterThan(20));
      expect(find.byType(KEpisodeTile), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Kinora phone layout: changing season keeps the episode row in place', (tester) async {
      final show = buildShow(summary: 'A show.');
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final season2Episodes = Completer<List<MediaItem>>();
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [for (var i = 1; i <= 6; i++) buildEpisode(show, season1, i)],
          season2.id: [buildEpisode(show, season2, 1)],
        },
        childrenPageFutures: {season2.id: season2Episodes.future},
      );

      await pumpPhoneDetail(tester, client, show);
      await toPhone(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final slot = find.byType(KRowSwapSlot);
      expect(slot, findsOneWidget);
      final before = tester.getRect(slot);
      expect(tester.widget<KRowSwapSlot>(slot).busy, isFalse);

      // Scroll the first season's row away from its first episode.
      final row = find.descendant(of: slot, matching: find.byType(Scrollable));
      await tester.drag(row, const Offset(-300, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.state<ScrollableState>(row).position.pixels, greaterThan(100));

      await tester.tap(find.byType(KSeasonHeader));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Season 2').last);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getRect(slot), before, reason: 'frame $i while the new season loads');
      }

      // Loading: the previous season's cards hold the row, dimmed and inert.
      expect(find.byType(KSeasonHeader), findsOneWidget);
      expect(tester.widget<KRowSwapSlot>(slot).busy, isTrue);
      expect(find.text('Episode S1E2'), findsWidgets);
      expect(find.descendant(of: slot, matching: find.byType(KLoader)), findsNothing);

      season2Episodes.complete([buildEpisode(show, season2, 1)]);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getRect(slot), before, reason: 'frame $i after the new season arrived');
      }
      expect(tester.widget<KRowSwapSlot>(slot).busy, isFalse);
      expect(find.text('Episode S2E1'), findsWidgets);
      expect(find.text('Episode S1E2'), findsNothing);
      final newRow = find.descendant(of: slot, matching: find.byType(Scrollable));
      expect(
        tester.state<ScrollableState>(newRow).position.pixels,
        0,
        reason: 'the new season starts at its first episode',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Kinora phone layout: "MÁS" opens the full information sheet', (tester) async {
      const summary =
          'A deliberately long synopsis that keeps going well past two lines on a phone so the hero has to clamp it '
          'and fade its last line into the glass capsule, which then opens the complete sheet with every detail.';
      final movie = testMediaItem(
        id: 'kinora_more',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Clamp',
        summary: summary,
        year: 2024,
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      await pumpPhoneDetail(tester, client, movie);
      await toPhone(tester);

      expect(find.byType(KLastLineFade), findsOneWidget, reason: 'the overflowing synopsis fades its last line');
      await tester.tap(find.text(t.kinoraDetail.more).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(KDetailInfoSheet), findsOneWidget);
      expect(find.descendant(of: find.byType(KDetailInfoSheet), matching: find.text(summary)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Kinora phone layout shows episodes as horizontal cards under the season header', (tester) async {
      final show = buildShow(summary: 'A show.');
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [buildEpisode(show, season1, 1), buildEpisode(show, season1, 2)],
          season2.id: [buildEpisode(show, season2, 1)],
        },
      );

      await pumpPhoneDetail(tester, client, show);
      await toPhone(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(KSeasonHeader), findsOneWidget);
      expect(find.text('Season 1'), findsWidgets);
      expect(find.byType(KEpisodeTile), findsNWidgets(2));
      expect(find.byType(EpisodeCard), findsNothing);

      // The canvas's episode card: one rounded 264×234 card with everything
      // inside it ("EPISODIO 1", title, right-aligned •••), on the page inset;
      // no text hanging under a bare still, and no live blur.
      final tile = find.byType(KEpisodeTile).first;
      final card = find.descendant(of: tile, matching: find.byType(ClipRRect)).first;
      final cardRect = tester.getRect(card);
      expect(cardRect.size, const Size(264, 234));
      expect(cardRect.left, 20);
      expect(tester.widget<ClipRRect>(card).borderRadius, BorderRadius.circular(16));
      // One image widget at most (the still): the progressive blur is pre-baked
      // once, not stacked as multiple images.
      expect(find.descendant(of: tile, matching: find.byType(Image)).evaluate().length, lessThanOrEqualTo(1));
      expect(find.descendant(of: tile, matching: find.byType(ClipRect)), findsNothing);
      final number = find.descendant(
        of: tile,
        matching: find.text(t.kinoraDetail.episodeNumber(number: '1').toUpperCase()),
      );
      expect(number, findsOneWidget);
      expect(cardRect.contains(tester.getRect(number).topLeft), isTrue);
      expect(cardRect.contains(tester.getRect(number).bottomRight), isTrue);
      final more = find.descendant(of: tile, matching: find.bySemanticsLabel(t.common.options));
      expect(more, findsOneWidget);
      expect(cardRect.contains(tester.getCenter(more)), isTrue);
      expect(cardRect.right - tester.getRect(more).right, lessThanOrEqualTo(20));
      expect(find.descendant(of: tile, matching: find.byType(BackdropFilter)), findsNothing);
      expect(find.descendant(of: tile, matching: find.byType(ShaderMask)), findsNothing);
      final pill = tester.widget<KPlayPill>(find.byType(KPlayPill));
      expect(pill.label, t.kinoraDetail.playEpisode(season: '1', episode: '1'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('portrait phone hero shows square art instead of the cropped backdrop', (tester) async {
      final movie = testMediaItem(
        id: 'square_hero',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'Square hero',
        artPath: '/library/metadata/square_hero/art',
        backgroundSquarePath: '/library/metadata/square_hero/squareBg',
        serverId: 'server_1',
        serverName: 'Server',
      );
      final client = _FakeMediaServerClient(show: movie, childrenByParent: const {});

      await pumpPhoneDetail(tester, client, movie);

      final backdrop = find.byType(CyclingMediaBackdrop);
      expect(backdrop, findsOneWidget);
      // A fallback is reached only once every rotating path has failed, so the
      // square background has to be in the rotation set. Listed behind a
      // servable wide backdrop it would never be shown at all.
      final widget = tester.widget<CyclingMediaBackdrop>(backdrop);
      expect(widget.imagePaths, ['/library/metadata/square_hero/squareBg']);
      expect(widget.fallbackImagePaths, contains('/library/metadata/square_hero/art'));
      expect(client.thumbnailPaths.first, '/library/metadata/square_hero/squareBg');
    });

    FocusNode overviewFocusNode(WidgetTester tester) {
      final overviewFocus = find.byWidgetPredicate(
        (widget) => widget is Focus && widget.focusNode?.debugLabel == 'overview',
        description: 'overview focus widget',
      );
      expect(overviewFocus, findsOneWidget);
      return tester.widget<Focus>(overviewFocus).focusNode!;
    }

    testWidgets('overflowing overview DOWN reaches the first real section', (tester) async {
      const summary =
          'A deliberately extensive overview repeats enough concrete detail to exceed the collapsed line limit. '
          'It describes the setting, the characters, the central conflict, and the consequences in full. '
          'A second passage adds more background, more context, and more narrative detail for the viewer. '
          'A third passage ensures the overview remains overflowing even across a wide phone test viewport. '
          'Finally, another complete passage keeps the text beyond four generous lines without relying on font timing.';
      final show = buildShow(summary: summary);

      await pumpPhoneDetail(tester, singleSeasonClient(show), show);

      final overviewText = tester.widget<Text>(
        find.descendant(of: find.byType(CollapsibleText), matching: find.byType(Text)).first,
      );
      expect(overviewText.textSpan, isNotNull);
      expect(overviewText.textSpan!.toPlainText(), isNot(summary));

      final overviewNode = overviewFocusNode(tester);
      overviewNode.requestFocus();
      await tester.pump();
      expect(overviewNode.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      expect(FocusManager.instance.primaryFocus?.debugLabel, 'first_episode');
    });

    testWidgets('short overview accepts focus and preserves DOWN then episode UP navigation', (tester) async {
      const summary = 'A short overview.';
      final show = buildShow(summary: summary);

      await pumpPhoneDetail(tester, singleSeasonClient(show), show);

      expect(find.text(summary), findsOneWidget);
      final overviewNode = overviewFocusNode(tester);
      expect(overviewNode.context, isNotNull);
      overviewNode.requestFocus();
      await tester.pump();
      expect(overviewNode.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'first_episode');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'overview');
    });

    testWidgets('phone detail focuses requested season tab', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [buildEpisode(show, season1, 1)],
          season2.id: [buildEpisode(show, season2, 1)],
        },
      );

      await pumpPhoneDetail(tester, client, show, initialSeasonId: season2.id);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('1. Episode S2E1'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'season_tab_1');
    });

    testWidgets('phone detail focuses requested episode row', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final episode2 = buildEpisode(show, season2, 2);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [buildEpisode(show, season1, 1)],
          season2.id: [buildEpisode(show, season2, 1), episode2, buildEpisode(show, season2, 3)],
        },
      );

      await pumpPhoneDetail(
        tester,
        client,
        show,
        initialSeasonId: season2.id,
        initialSeasonIndex: season2.index,
        initialEpisodeId: episode2.id,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('2. Episode S2E2'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'initial_episode');
    });

    testWidgets('phone detail keeps the first-episode role node when it is the target', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final episode1 = buildEpisode(show, season2, 1);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [buildEpisode(show, season1, 1)],
          season2.id: [episode1, buildEpisode(show, season2, 2), buildEpisode(show, season2, 3)],
        },
      );

      await pumpPhoneDetail(
        tester,
        client,
        show,
        initialSeasonId: season2.id,
        initialSeasonIndex: season2.index,
        initialEpisodeId: episode1.id,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // The first row keeps _firstEpisodeFocusNode (so season-tab DOWN keeps
      // working) and the initial focus lands on that node instead.
      expect(find.text('1. Episode S2E1'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'first_episode');
    });

    testWidgets('container mark overrides an older per-episode patch', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final episode1 = buildEpisode(show, season1, 1);
      final episode2 = buildEpisode(show, season1, 2);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, buildSeason(show, 2)],
          season1.id: [episode1, episode2],
        },
      );

      await pumpPhoneDetail(tester, client, show);

      // Seed a session patch for one episode (e.g. user toggled it earlier).
      await emit(tester, () => WatchStateNotifier().notifyWatched(item: episode1, isNowWatched: false));
      expect(episodeRowWatched(tester, '1. Episode S1E1'), isFalse);

      await emit(tester, () => WatchStateNotifier().notifyWatched(item: show, isNowWatched: true));

      expect(episodeRowWatched(tester, '1. Episode S1E1'), isTrue);
      expect(episodeRowWatched(tester, '2. Episode S1E2'), isTrue);
    });

    testWidgets('marking a season watched flips its episode rows', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [buildEpisode(show, season1, 1), buildEpisode(show, season1, 2)],
          season2.id: [buildEpisode(show, season2, 1)],
        },
      );

      await pumpPhoneDetail(tester, client, show);

      await emit(tester, () => WatchStateNotifier().notifyWatched(item: season1, isNowWatched: true));

      expect(episodeRowWatched(tester, '1. Episode S1E1'), isTrue);
      expect(episodeRowWatched(tester, '2. Episode S1E2'), isTrue);
    });

    testWidgets('the season selector follows watched marks without reopening the page', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final episode1 = buildEpisode(show, season1, 1);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [episode1, buildEpisode(show, season1, 2)],
          season2.id: [buildEpisode(show, season2, 1)],
        },
      );

      await pumpPhoneDetail(tester, client, show);
      await toPhone(tester);
      await tester.pump(const Duration(milliseconds: 300));
      KSeasonProgress? progress() => tester.widget<KSeasonHeader>(find.byType(KSeasonHeader)).progress;
      expect(progress(), isNull, reason: 'not started: nothing');

      // One episode marked: the server's season row now counts it.
      client.childrenByParent[show.id] = [season1.copyWith(viewedLeafCount: 1), season2];
      await emit(tester, () => WatchStateNotifier().notifyWatched(item: episode1, isNowWatched: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(progress()!.isPartial, isTrue);
      expect(progress()!.fraction, 0.5);

      // The whole season marked: a check at once.
      client.childrenByParent[show.id] = [season1.copyWith(viewedLeafCount: 2), season2];
      await emit(tester, () => WatchStateNotifier().notifyWatched(item: season1, isNowWatched: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(progress()!.isDone, isTrue);

      // Marked unwatched again: nothing.
      client.childrenByParent[show.id] = [season1.copyWith(viewedLeafCount: 0), season2];
      await emit(tester, () => WatchStateNotifier().notifyWatched(item: season1, isNowWatched: false));
      await tester.pump(const Duration(milliseconds: 100));
      expect(progress(), isNull);
    });

    testWidgets('container mark clears progress, including after a season tab round-trip', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final episode1 = buildEpisode(show, season1, 1);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [episode1, buildEpisode(show, season1, 2)],
          season2.id: [buildEpisode(show, season2, 1)],
        },
      );

      await pumpPhoneDetail(tester, client, show);

      // Played partway earlier in the session.
      await emit(
        tester,
        () => WatchStateNotifier().notifyProgress(item: episode1, viewOffset: 600000, duration: 1800000),
      );
      expect(episodeRowHasProgress(tester, '1. Episode S1E1'), isTrue);

      await emit(tester, () => WatchStateNotifier().notifyWatched(item: show, isNowWatched: true));
      expect(episodeRowHasProgress(tester, '1. Episode S1E1'), isFalse);
      expect(episodeRowWatched(tester, '1. Episode S1E1'), isTrue);

      // Round-trip through another season tab; the cached page restore must not
      // resurrect the dead progress offset.
      await tester.tap(find.text('Season 2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Season 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(episodeRowHasProgress(tester, '1. Episode S1E1'), isFalse);
      expect(episodeRowWatched(tester, '1. Episode S1E1'), isTrue);
    });

    Future<void> tapSeason(WidgetTester tester, String title) async {
      await tester.tap(find.text(title));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a failed season switch shows its error, not the previous season episodes', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [buildEpisode(show, season1, 1)],
        },
        childrenPageErrors: {season2.id: StateError('offline')},
      );

      await pumpPhoneDetail(tester, client, show);
      expect(episodeCardFor('1. Episode S1E1'), findsOneWidget);

      await tapSeason(tester, 'Season 2');

      expect(episodeCardFor('1. Episode S1E1'), findsNothing);
      expect(find.text(t.messages.episodesLoadFailed), findsOneWidget);
    });

    testWidgets('returning to a season whose load is still running shows its episodes when it lands', (tester) async {
      final show = buildShow();
      final seasons = [for (var index = 1; index <= 3; index++) buildSeason(show, index)];
      final season2Page = Completer<List<MediaItem>>();
      final season3Page = Completer<List<MediaItem>>();
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: seasons,
          seasons[0].id: [buildEpisode(show, seasons[0], 1)],
        },
        childrenPageFutures: {seasons[1].id: season2Page.future, seasons[2].id: season3Page.future},
      );

      await pumpPhoneDetail(tester, client, show);
      // Season 2 starts loading, Season 3 starts another load, and the return
      // to Season 2 finds its first load still running.
      await tapSeason(tester, 'Season 2');
      await tapSeason(tester, 'Season 3');
      await tapSeason(tester, 'Season 2');

      season3Page.complete([buildEpisode(show, seasons[2], 1)]);
      season2Page.complete([buildEpisode(show, seasons[1], 1)]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(episodeCardFor('1. Episode S2E1'), findsOneWidget);
      expect(episodeCardFor('1. Episode S3E1'), findsNothing);
    });

    testWidgets('refreshing a season discards its older continuation page', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final episodes = [for (var index = 1; index <= 250; index++) buildEpisode(show, season1, index)];
      // The continuation requested before the refresh answers with the rows
      // the season had back then.
      final staleContinuation = Completer<List<MediaItem>>();
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: episodes,
        },
        childrenPageFuturesByStart: {'${season1.id}@200': staleContinuation.future},
      );

      await pumpPhoneDetail(tester, client, show);
      final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
      int continuationRequests() =>
          client.childrenPageCalls.where((call) => call.parentId == season1.id && call.start == 200).length;
      Future<void> scrollToEnd({required int untilRequests}) async {
        // Back off first: paging reacts to scrolling, and the list may already
        // rest at its end.
        await tester.drag(list, const Offset(0, 1000));
        await tester.pump();
        for (var i = 0; i < 40 && continuationRequests() < untilRequests; i++) {
          await tester.drag(list, const Offset(0, -4000));
          await tester.pump();
        }
      }

      await scrollToEnd(untilRequests: 1);
      expect(continuationRequests(), 1);

      // Refresh the season while its old continuation is still in flight.
      final refresh = tester.widget<EpisodeCard>(find.byType(EpisodeCard).first).onListRefresh!();
      await tester.pump();
      await refresh;
      await tester.pump();

      staleContinuation.complete([
        ...episodes.take(200),
        for (var index = 201; index <= 250; index++)
          buildEpisode(show, season1, index).copyWith(title: 'Stale S1E$index'),
      ]);
      await tester.pump();
      await tester.pump();

      // The refreshed first page asks for its own continuation.
      await scrollToEnd(untilRequests: 2);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.drag(list, const Offset(0, -100000));
      await tester.pump();

      expect(find.textContaining('Stale S1E'), findsNothing);
      expect(continuationRequests(), 2);
      expect(episodeCardFor('250. Episode S1E250'), findsOneWidget);
    });

    testWidgets('deleting the selected season moves the selection to its neighbour', (tester) async {
      final show = buildShow();
      final season1 = buildSeason(show, 1);
      final season2 = buildSeason(show, 2);
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          show.id: [season1, season2],
          season1.id: [buildEpisode(show, season1, 1)],
          season2.id: [buildEpisode(show, season2, 1)],
        },
      );

      await pumpPhoneDetail(tester, client, show);
      expect(episodeCardFor('1. Episode S1E1'), findsOneWidget);

      await emit(
        tester,
        () => DeletionNotifier().notify(
          DeletionEvent(
            itemId: season1.id,
            serverId: ServerId('server_1'),
            parentChain: const [],
            mediaType: 'season',
            isDownloadOnly: false,
            origin: DeletionOrigin.serverPush,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Season 1'), findsNothing);
      expect(episodeCardFor('1. Episode S1E1'), findsNothing);
      expect(episodeCardFor('1. Episode S2E1'), findsOneWidget);
      final season2Chip = tester.widget<FocusableTabChip>(
        find.ancestor(of: find.text('Season 2'), matching: find.byType(FocusableTabChip)),
      );
      expect(season2Chip.isSelected, isTrue);
    });

    group('tablet sizes', () {
      const summary =
          'A deliberately long synopsis that keeps going well past two lines on a tablet so the hero has to clamp it '
          'and fade its last line into the glass capsule, which then opens the complete sheet with every detail. '
          'It runs on a little longer so that no tablet width could show it on a single line.';
      MediaItem movie() => testMediaItem(
        id: 'tablet_movie',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: 'Glacier',
        summary: summary,
        year: 2024,
        durationMs: 7560000,
        serverId: 'server_1',
        serverName: 'Server',
      );

      Future<void> resizeTo(WidgetTester tester, Size size) async {
        tester.view.physicalSize = size;
        debugKinoraPhoneLayoutOverride = true;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }

      Future<void> open(WidgetTester tester, Size size) async {
        final item = movie();
        await pumpPhoneDetail(tester, _FakeMediaServerClient(show: item, childrenByParent: const {}), item);
        await resizeTo(tester, size);
      }

      double heroHeight(WidgetTester tester) => tester.getSize(find.byType(KDetailHero)).height;

      testWidgets('the hero is a lower band on a landscape tablet, tall on a portrait one, unchanged on a phone', (
        tester,
      ) async {
        await open(tester, const Size(1180, 820));
        expect(heroHeight(tester), 500, reason: '60% of 820 is below what the content needs');
        await resizeTo(tester, const Size(1366, 1024));
        expect(heroHeight(tester), closeTo(614.4, 0.01));
        await resizeTo(tester, const Size(820, 1180));
        expect(heroHeight(tester), 640);
        await resizeTo(tester, const Size(412, 915));
        expect(heroHeight(tester), 640);
        await resizeTo(tester, const Size(412, 700));
        expect(heroHeight(tester), 532, reason: 'phones keep 0.76 of the height');
        expect(tester.takeException(), isNull);
      });

      testWidgets('landscape tablets left-align the hero content, portrait ones centre it', (tester) async {
        await open(tester, const Size(1180, 820));
        expect(tester.getTopLeft(find.byType(KHeroCapsule)).dx, lessThan(60));
        expect(tester.getTopLeft(find.byType(KPlayPill)).dx, lessThan(60));
        await resizeTo(tester, const Size(820, 1180));
        expect(tester.getCenter(find.byType(KHeroCapsule)).dx, closeTo(410, 1));
      });

      testWidgets('the play row and the synopsis are capped on tablets, full width on a phone', (tester) async {
        await open(tester, const Size(1280, 800));
        final pill = find.byType(KPlayPill);
        final lastButton = find.byTooltip(t.common.options);
        final rowRight = tester.getTopRight(lastButton).dx;
        expect(rowRight - tester.getTopLeft(pill).dx, lessThanOrEqualTo(KTablet.actionRowMaxWidth));
        expect(tester.getSize(find.byType(KClampedSynopsis)).width, lessThanOrEqualTo(KTablet.contentMaxWidth));
        await resizeTo(tester, const Size(412, 915));
        expect(tester.getSize(find.byType(KClampedSynopsis)).width, 412 - 40);
        expect(tester.getTopRight(lastButton).dx - tester.getTopLeft(pill).dx, 412 - 40);
      });

      testWidgets('the information sheet is a capped sheet on a tablet', (tester) async {
        await open(tester, const Size(1180, 820));
        await tester.tap(find.text(t.kinoraDetail.more).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(KDetailInfoSheet), findsOneWidget);
        expect(tester.getSize(find.byType(KDetailInfoSheet)).width, lessThanOrEqualTo(KTablet.sheetMaxWidth));
        expect(tester.takeException(), isNull);
      });

      testWidgets('rotating the device on the page does not throw and re-lays the hero', (tester) async {
        await open(tester, const Size(1180, 820));
        for (final size in const [Size(820, 1180), Size(1180, 820), Size(412, 915), Size(1180, 820)]) {
          await resizeTo(tester, size);
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: '$size');
        }
        expect(heroHeight(tester), 500);
      });
    });
  });

  group('deletion leaves via the detail route', () {
    final show = testMediaItem(
      id: 'show_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.show,
      title: 'The Show',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final season = testMediaItem(
      id: 'season_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.season,
      title: 'Season 1',
      index: 1,
      leafCount: 1,
      parentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final episode = testMediaItem(
      id: 'episode_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.episode,
      title: 'Only Episode',
      index: 1,
      parentId: season.id,
      parentIndex: season.index,
      grandparentId: show.id,
      serverId: show.serverId,
      serverName: show.serverName,
    );
    final movie = testMediaItem(
      id: 'movie_1',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      title: 'The Movie',
      serverId: show.serverId,
      serverName: show.serverName,
    );

    /// Past the metadata/episode loads and the detail route's transition.
    Future<void> settleDetail(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    /// A profile navigator (the one the detail, dialogs, players and sheet
    /// fallbacks all share) whose initial route is [initialRoute].
    Future<GlobalKey<NavigatorState>> pumpProfileNavigator(
      WidgetTester tester,
      Route<dynamic> Function(RouteSettings settings) initialRoute, {
      _FakeMediaServerClient? client,
      DownloadProvider? downloads,
    }) async {
      await SettingsService.getInstance();
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      client ??= _FakeMediaServerClient(
        show: season,
        childrenByParent: {
          season.id: [episode],
        },
      );
      final provider = testMultiServer(clients: [client]).provider;
      final profileKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        TranslationProvider(
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<MultiServerProvider>.value(value: provider),
              if (downloads != null) ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
            ],
            child: MaterialApp(
              theme: monoTheme(MonoPalette.dark),
              home: ProfileNavigationScope(
                navigatorKey: profileKey,
                routeObserver: RouteObserver<PageRoute<dynamic>>(),
                mainScaffoldMessengerKey: GlobalKey<ScaffoldMessengerState>(),
                child: Navigator(key: profileKey, onGenerateRoute: initialRoute),
              ),
            ),
          ),
        ),
      );
      await settleDetail(tester);
      return profileKey;
    }

    Route<void> homeRoute(RouteSettings settings) => MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Center(child: Text('home'))),
    );

    Future<void> deleteOnlyEpisode(WidgetTester tester) async {
      DeletionNotifier().notify(
        DeletionEvent(
          itemId: episode.id,
          serverId: ServerId('server_1'),
          parentChain: [season.id, show.id],
          mediaType: 'episode',
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    void deleteExact(String id, {String serverId = 'server_1', bool downloadOnly = false}) {
      DeletionNotifier().notify(
        DeletionEvent(
          itemId: id,
          serverId: ServerId(serverId),
          parentChain: const [],
          mediaType: 'unknown',
          isDownloadOnly: downloadOnly,
          origin: DeletionOrigin.serverPush,
        ),
      );
    }

    void expectUnavailable() {
      expect(find.byType(MediaDetailScreen), findsOneWidget);
      expect(find.text(t.messages.mediaUnavailable), findsOneWidget);
      expect(find.byType(FocusableActionBar), findsNothing);
      expect(find.byType(TvBrowseRail), findsNothing);
      expect(find.byType(EpisodeCard), findsNothing);
      expect(find.byKey(const ValueKey('detail_playback_tracks')), findsNothing);
    }

    testWidgets('an exact episode push with no parent information closes its own detail', (tester) async {
      final profileKey = await pumpProfileNavigator(
        tester,
        homeRoute,
        client: _FakeMediaServerClient(show: episode, childrenByParent: {}),
      );
      unawaited(profileKey.currentState!.push(mediaDetailRoute(metadata: episode)));
      await settleDetail(tester);
      expect(find.byType(FocusableActionBar), findsOneWidget);

      deleteExact(episode.id);
      await settleDetail(tester);

      expect(find.byType(MediaDetailScreen), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('an exact movie deletion leaves the first route unavailable rather than playable', (tester) async {
      final profileKey = await pumpProfileNavigator(
        tester,
        (_) => mediaDetailRoute(metadata: movie),
        client: _FakeMediaServerClient(show: movie, childrenByParent: {}),
      );
      expect(find.byType(FocusableActionBar), findsOneWidget);
      unawaited(
        profileKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('cover')))),
      );
      await settleDetail(tester);

      deleteExact(movie.id);
      await settleDetail(tester);
      expect(find.text('cover'), findsOneWidget);
      expect(find.byType(MediaDetailScreen, skipOffstage: false), findsOneWidget);
      profileKey.currentState!.pop();
      await settleDetail(tester);

      expectUnavailable();
      expect(profileKey.currentState!.canPop(), isFalse);
      expect(find.text(movie.displayTitle), findsNothing);
      deleteExact(movie.id);
      LibraryContentNotifier().notifyChanged(
        LibraryChangeEvent(serverId: ServerId('server_1'), removedItemIds: {movie.id}),
      );
      await settleDetail(tester);
      expectUnavailable();
      expect(profileKey.currentState!.canPop(), isFalse);
    });

    testWidgets('known input ancestors remain deletion interests after a sparse metadata refresh', (tester) async {
      final client = _FakeMediaServerClient(
        show: episode.copyWith(parentId: null, grandparentId: null),
        childrenByParent: {},
      );
      await pumpProfileNavigator(tester, (_) => mediaDetailRoute(metadata: episode), client: client);
      expect(find.byType(FocusableActionBar), findsOneWidget);

      deleteExact(season.id);
      await settleDetail(tester);

      expectUnavailable();
    });

    testWidgets('an exact show deletion fences its pending seasons load', (tester) async {
      final seasons = Completer<List<MediaItem>>();
      final client = _FakeMediaServerClient(
        show: show,
        childrenByParent: {
          season.id: [episode],
        },
        childrenFutures: {show.id: seasons.future},
      );
      await pumpProfileNavigator(tester, (_) => mediaDetailRoute(metadata: show), client: client);

      deleteExact(show.id);
      await settleDetail(tester);
      expectUnavailable();

      seasons.complete([season]);
      await settleDetail(tester);
      expectUnavailable();
      expect(find.text('Only Episode'), findsNothing);
      expect(client.childrenPageCalls, isEmpty, reason: 'deleted shows must not start child loads');
    });

    testWidgets('an exact season deletion fences its pending episode page', (tester) async {
      final episodes = Completer<List<MediaItem>>();
      final client = _FakeMediaServerClient(
        show: season,
        childrenByParent: {},
        childrenPageFutures: {season.id: episodes.future},
      );
      await pumpProfileNavigator(tester, (_) => mediaDetailRoute(metadata: season), client: client);

      deleteExact(season.id);
      await settleDetail(tester);
      expectUnavailable();

      episodes.complete([episode]);
      await settleDetail(tester);
      expectUnavailable();
      expect(find.text('Only Episode'), findsNothing);
    });

    testWidgets('deleting a known show ancestor removes stacked season and episode details under a player', (
      tester,
    ) async {
      final profileKey = await pumpProfileNavigator(tester, homeRoute);
      final seasonClosed = profileKey.currentState!.push(mediaDetailRoute(metadata: season));
      await settleDetail(tester);
      final episodeClosed = profileKey.currentState!.push(mediaDetailRoute(metadata: episode));
      await settleDetail(tester);
      unawaited(
        profileKey.currentState!.push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: kVideoPlayerRouteName),
            builder: (_) => const Scaffold(body: Text('player')),
          ),
        ),
      );
      await settleDetail(tester);

      deleteExact(show.id);
      await settleDetail(tester);

      expect(find.text('player'), findsOneWidget);
      expect(find.byType(MediaDetailScreen, skipOffstage: false), findsNothing);
      expect(await seasonClosed, isNull);
      expect(await episodeClosed, isNull);
      profileKey.currentState!.pop();
      await settleDetail(tester);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('full bulk IDs close an episode through an ancestor learned by the metadata load', (tester) async {
      final profileKey = await pumpProfileNavigator(
        tester,
        homeRoute,
        client: _FakeMediaServerClient(show: episode, childrenByParent: {}),
      );
      unawaited(
        profileKey.currentState!.push(
          mediaDetailRoute(metadata: episode.copyWith(parentId: null, grandparentId: null)),
        ),
      );
      await settleDetail(tester);

      LibraryContentNotifier().notifyChanged(
        LibraryChangeEvent(
          serverId: ServerId('server_1'),
          itemsRemoved: true,
          removedItemIds: {for (var i = 0; i < 80; i++) 'other_$i', season.id},
        ),
      );
      await settleDetail(tester);

      expect(find.byType(MediaDetailScreen), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('bulk and per-item duplicate delivery leave a covering dialog and underlying home intact', (
      tester,
    ) async {
      final profileKey = await pumpProfileNavigator(
        tester,
        homeRoute,
        client: _FakeMediaServerClient(show: movie, childrenByParent: {}),
      );
      final detailClosed = profileKey.currentState!.push(mediaDetailRoute(metadata: movie));
      await settleDetail(tester);
      final dialogClosed = showDialog<void>(
        context: tester.element(find.byType(MediaDetailScreen)),
        useRootNavigator: false,
        builder: (_) => const AlertDialog(content: Text('dialog')),
      );
      await settleDetail(tester);
      final bulk = LibraryChangeEvent(
        serverId: ServerId('server_1'),
        removedItemIds: {for (var i = 0; i < 80; i++) 'other_$i', movie.id},
        itemsRemoved: true,
      );

      LibraryContentNotifier().notifyChanged(bulk);
      deleteExact(movie.id);
      LibraryContentNotifier().notifyChanged(bulk);
      await settleDetail(tester);

      expect(find.text('dialog'), findsOneWidget);
      expect(await detailClosed, isNull);
      expect(find.byType(MediaDetailScreen, skipOffstage: false), findsNothing);
      // Delivery after disposal must not affect the now-uncovered home.
      profileKey.currentState!.pop();
      await dialogClosed;
      LibraryContentNotifier().notifyChanged(bulk);
      deleteExact(movie.id);
      await settleDetail(tester);
      expect(find.text('home'), findsOneWidget);
      expect(profileKey.currentState!.canPop(), isFalse);
    });

    testWidgets('a back on a covered detail leaves the dialog above it in place', (tester) async {
      final profileKey = await pumpProfileNavigator(
        tester,
        homeRoute,
        client: _FakeMediaServerClient(show: movie, childrenByParent: {}),
      );
      final detailClosed = profileKey.currentState!.push(mediaDetailRoute(metadata: movie));
      await settleDetail(tester);
      final dialogClosed = showDialog<void>(
        context: tester.element(find.byType(MediaDetailScreen)),
        useRootNavigator: false,
        builder: (_) => const AlertDialog(content: Text('dialog')),
      );
      await settleDetail(tester);
      final info = FocusManager.instance.rootScope.descendants.singleWhere(
        (node) => node.debugLabel == 'tv_detail_info',
      );

      // Focus left in the covered detail, where a gamepad back landed (#2370):
      // a blind pop from there closed the dialog above instead.
      info.requestFocus();
      await tester.pump();
      expect(info.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await settleDetail(tester);

      expect(find.text('dialog'), findsOneWidget);
      expect(find.byType(MediaDetailScreen, skipOffstage: false), findsOneWidget);

      // Uncovered, the same back leaves the detail, and only the detail.
      profileKey.currentState!.pop();
      await dialogClosed;
      await settleDetail(tester);
      info.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await settleDetail(tester);

      expect(await detailClosed, isFalse);
      expect(find.text('home'), findsOneWidget);
      expect(profileKey.currentState!.canPop(), isFalse);
    });

    testWidgets('late early-paint metadata and settled on-deck results cannot revive a deleted first route', (
      tester,
    ) async {
      final client =
          _FakeMediaServerClient(
              show: show,
              childrenByParent: {
                show.id: [season],
              },
            )
            ..metadataGate = Completer<void>()
            ..onDeckGate = Completer<void>()
            ..onDeckEpisode = episode;
      await pumpProfileNavigator(tester, (_) => mediaDetailRoute(metadata: show), client: client);
      expect(find.byType(KLoader), findsOneWidget);

      deleteExact(show.id);
      await settleDetail(tester);
      expectUnavailable();
      client.metadataGate!.complete();
      await settleDetail(tester);
      expectUnavailable();
      client.onDeckGate!.complete();
      await settleDetail(tester);
      expectUnavailable();
      expect(find.text('Only Episode'), findsNothing);
    });

    testWidgets('a playback track probe completing after deletion cannot restore playback controls', (tester) async {
      final raw = _previewItem(movie.id);
      final client = _FakeMediaServerClient(show: movie, childrenByParent: {}, rawItems: {movie.id: raw})
        ..sourceGate = Completer<void>();
      await pumpProfileNavigator(tester, (_) => mediaDetailRoute(metadata: movie), client: client);
      await settleDetail(tester);
      expect(client.sourceReads, 1, reason: 'the track probe must actually be in flight');

      deleteExact(movie.id);
      await settleDetail(tester);
      client.sourceGate!.complete();
      await settleDetail(tester);

      expectUnavailable();
    });

    testWidgets('online detail ignores wrong-server IDs, download removals and ambiguous library flags', (
      tester,
    ) async {
      final client = _FakeMediaServerClient(show: episode, childrenByParent: {});
      await pumpProfileNavigator(tester, (_) => mediaDetailRoute(metadata: episode), client: client);
      final readsBefore = client.onDeckReads;
      client.onDeckError = StateError('server is unreachable');

      deleteExact(episode.id, serverId: 'other_server');
      deleteExact(season.id, downloadOnly: true);
      LibraryContentNotifier().notifyChanged(
        LibraryChangeEvent(serverId: ServerId('other_server'), removedItemIds: {episode.id, season.id}),
      );
      LibraryContentNotifier().notifyChanged(
        LibraryChangeEvent(serverId: ServerId('server_1'), itemsRemoved: true, itemsUpdated: true),
      );
      await settleDetail(tester);

      expect(find.text(t.messages.mediaUnavailable), findsNothing);
      expect(find.byType(FocusableActionBar), findsOneWidget);
      expect(client.onDeckReads, readsBefore, reason: 'ambiguous invalidation is not a reason to refetch');
      // A child removal is not proof that its ancestor was deleted.
      LibraryContentNotifier().notifyChanged(
        LibraryChangeEvent(serverId: ServerId('server_1'), removedItemIds: {'unrelated_episode'}),
      );
      await settleDetail(tester);
      expect(find.byType(FocusableActionBar), findsOneWidget);
    });

    testWidgets('offline detail ignores server removals but accepts a matching download ancestor deletion', (
      tester,
    ) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(database);
      JellyfinApiCache.initialize(database);
      final manager = DownloadManagerService(
        database: database,
        storageService: DownloadStorageService.instance,
        clientResolver: (serverId, {clientScopeId}) => null,
      )..recoveryFuture = Future<void>.value();
      final downloads = DownloadProvider.forTesting(downloadManager: manager, database: database);
      await tester.runAsync(downloads.ensureInitialized);
      downloads.debugSeedState(
        ownedDownloadKeys: {episode.globalKey},
        metadata: {episode.globalKey: episode},
        downloads: {
          episode.globalKey: DownloadProgress(globalKey: episode.globalKey, status: DownloadStatus.completed),
        },
      );
      addTearDown(() async {
        downloads.dispose();
        manager.dispose();
        await database.close();
      });
      await pumpProfileNavigator(
        tester,
        (_) => mediaDetailRoute(metadata: episode, isOffline: true),
        downloads: downloads,
      );

      deleteExact(episode.id);
      LibraryContentNotifier().notifyChanged(
        LibraryChangeEvent(serverId: ServerId('server_1'), removedItemIds: {episode.id, season.id, show.id}),
      );
      deleteExact(show.id, serverId: 'other_server', downloadOnly: true);
      await settleDetail(tester);
      expect(find.text(t.messages.mediaUnavailable), findsNothing);
      expect(find.byType(FocusableActionBar), findsOneWidget);

      deleteExact(show.id, downloadOnly: true);
      await settleDetail(tester);
      expectUnavailable();
    });

    testWidgets('removes a covered detail and keeps the route on top', (tester) async {
      final profileKey = await pumpProfileNavigator(tester, homeRoute);
      var pushSettled = false;
      bool? pushResult;
      unawaited(
        profileKey.currentState!.push(mediaDetailRoute(metadata: season)).then((value) {
          pushSettled = true;
          pushResult = value;
        }),
      );
      await settleDetail(tester);
      expect(find.text('Only Episode'), findsWidgets);

      // A download-progress dialog, player, sheet fallback or another detail.
      profileKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Center(child: Text('cover'))),
        ),
      );
      await settleDetail(tester);
      expect(find.text('cover'), findsOneWidget);

      await deleteOnlyEpisode(tester);

      expect(find.text('cover'), findsOneWidget);
      expect(find.byType(MediaDetailScreen), findsNothing);
      expect(pushSettled, isTrue);
      expect(pushResult, isNull);
    });

    testWidgets('pops a current detail', (tester) async {
      final profileKey = await pumpProfileNavigator(tester, homeRoute);
      var pushSettled = false;
      bool? pushResult;
      unawaited(
        profileKey.currentState!.push(mediaDetailRoute(metadata: season)).then((value) {
          pushSettled = true;
          pushResult = value;
        }),
      );
      await settleDetail(tester);
      expect(find.text('Only Episode'), findsWidgets);

      await deleteOnlyEpisode(tester);

      expect(find.byType(MediaDetailScreen), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(pushSettled, isTrue);
      expect(pushResult, isNull);
    });

    testWidgets('leaves a detail that is the navigator\'s only route in place', (tester) async {
      await pumpProfileNavigator(tester, (_) => mediaDetailRoute(metadata: season));
      expect(find.text('Only Episode'), findsWidgets);

      await deleteOnlyEpisode(tester);

      // Nothing to pop back to: the detail stays rather than stranding an
      // empty navigator.
      expect(find.byType(MediaDetailScreen), findsOneWidget);
      expectUnavailable();
    });
  });
}

Map<String, dynamic> _previewItem(
  String id, {
  bool episode = false,
  bool reverseVersions = false,
  bool alternateAccessible = true,
  bool firstPartAccessible = true,
  int sourceIdBase = 100,
}) {
  Map<String, dynamic> part(int partId, String language, {bool accessible = true}) => {
    'id': partId,
    'key': '/library/parts/$partId/file.mkv',
    'accessible': accessible,
    'Stream': [
      {'id': partId * 10, 'streamType': 2, 'index': 1, 'codec': 'aac', 'languageCode': language, 'selected': true},
    ],
  };
  final versions = [
    {
      'id': sourceIdBase,
      'videoResolution': '1080',
      'videoCodec': 'h264',
      'container': 'mkv',
      'Part': [if (!firstPartAccessible) part(9, 'fre', accessible: false), part(10, 'eng')],
    },
    {
      'id': sourceIdBase + 1,
      'videoResolution': '4k',
      'videoCodec': 'hevc',
      'container': 'mkv',
      'Part': [part(20, 'jpn', accessible: alternateAccessible)],
    },
  ];
  return {
    'ratingKey': id,
    'type': episode ? 'episode' : 'movie',
    'title': id,
    if (episode) ...{
      'grandparentRatingKey': 'show',
      'parentRatingKey': 'season',
      'parentIndex': 1,
      'index': id == 'ep1' ? 1 : 2,
    },
    'Media': reverseVersions ? versions.reversed.toList() : versions,
  };
}

/// An image that arrives when [gate] completes.
class _GatedImage extends ImageProvider<_GatedImage> {
  final gate = Completer<ImageInfo>();

  @override
  Future<_GatedImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_GatedImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(gate.future);
}

class _FakeMediaServerClient implements MediaServerClient {
  final MediaItem show;
  final Map<String, List<MediaItem>> childrenByParent;
  final Map<String, Future<List<MediaItem>>> childrenPageFutures;

  /// One-shot overrides keyed by `parentId@start`: the next page request at
  /// that offset is sliced from this future's list instead.
  final Map<String, Future<List<MediaItem>>> childrenPageFuturesByStart;
  final Map<String, Future<List<MediaItem>>> childrenFutures;
  final Map<String, Object> childrenPageErrors;
  final Future<List<MediaItem>>? pendingPlayableDescendants;
  final Map<String, MediaSourceInfo> mediaSourcesById;
  final Map<String, Map<String, dynamic>> rawItems;
  Completer<void>? sourceGate;
  int itemReads = 0;
  int sourceReads = 0;
  int relatedHubReads = 0;
  final childrenPageCalls = <({String parentId, int? start, int? size})>[];
  final thumbnailPaths = <String?>[];

  /// On-deck episode returned by the next [fetchItemWithOnDeck]; mutate between
  /// loads to model the series being finished.
  MediaItem? onDeckEpisode;

  /// Held open to keep the on-deck half of a load in flight while the item half
  /// has already been published.
  Completer<void>? onDeckGate;
  Completer<void>? metadataGate;
  int onDeckReads = 0;
  Object? onDeckError;

  /// Items handed to `onItemReady` — i.e. painted before on-deck settled.
  final earlyPaints = <MediaItem>[];

  _FakeMediaServerClient({
    required this.show,
    required this.childrenByParent,
    this.childrenPageFutures = const {},
    Map<String, Future<List<MediaItem>>>? childrenPageFuturesByStart,
    this.childrenFutures = const {},
    this.childrenPageErrors = const {},
    this.pendingPlayableDescendants,
    this.mediaSourcesById = const {},
    Map<String, Map<String, dynamic>>? rawItems,
  }) : rawItems = rawItems ?? {},
       childrenPageFuturesByStart = childrenPageFuturesByStart ?? {};

  @override
  ServerId get serverId => ServerId('server_1');

  @override
  String? get serverName => 'Server';

  @override
  MediaBackend get backend => MediaBackend.jellyfin;

  @override
  ServerCapabilities get capabilities => capabilitiesOverride ?? ServerCapabilities.jellyfin;

  /// Set to model a backend that cannot transcode.
  ServerCapabilities? capabilitiesOverride;

  @override
  Future<({MediaItem? item, MediaItem? onDeckEpisode})> fetchItemWithOnDeck(
    String id, {
    void Function(MediaItem item)? onItemReady,
  }) async {
    onDeckReads++;
    final error = onDeckError;
    if (error != null) throw error;
    final pendingMetadata = metadataGate;
    if (pendingMetadata != null) await pendingMetadata.future;
    // The same answer a plain read gives: a server's item read is one source
    // of truth, so a changed raw row shows in both.
    final raw = rawItems[id];
    final item = raw != null
        ? PlexMappers.mediaItemFromCacheJson(raw, serverId: serverId)
        : id == show.id
        ? show
        : childrenByParent.values.expand((items) => items).where((item) => item.id == id).firstOrNull ?? show;
    // Mirrors the Jellyfin shape: the item is known first, on-deck needs a
    // second round trip.
    if (onItemReady != null) {
      earlyPaints.add(item);
      onItemReady(item);
    }
    final gate = onDeckGate;
    if (gate != null) await gate.future;
    return (item: item, onDeckEpisode: onDeckEpisode);
  }

  @override
  Future<MediaItem?> fetchItem(String id) async {
    itemReads++;
    final raw = rawItems[id];
    if (raw != null) return PlexMappers.mediaItemFromCacheJson(raw, serverId: serverId);
    if (show.id == id) return show;
    for (final items in childrenByParent.values) {
      for (final item in items) {
        if (item.id == id) return item;
      }
    }
    return null;
  }

  @override
  Future<MediaSourceInfo?> fetchCachedMediaSourceInfo(
    String itemId, {
    int mediaIndex = 0,
    String? mediaSourceId,
    String? preferredVersionSignature,
  }) async {
    sourceReads++;
    final raw = rawItems[itemId];
    final source = raw == null
        ? mediaSourcesById[itemId]
        : plexMediaSourceInfoFromCacheJson(
            raw,
            mediaIndex: mediaIndex,
            mediaSourceId: mediaSourceId,
            preferredVersionSignature: preferredVersionSignature,
          );
    final gate = sourceGate;
    if (gate != null) await gate.future;
    return source;
  }

  @override
  Future<List<MediaItem>> fetchChildren(String parentId) async {
    return await (childrenFutures[parentId] ?? Future.value(childrenByParent[parentId] ?? const <MediaItem>[]));
  }

  @override
  Future<LibraryPage<MediaItem>> fetchChildrenPage(
    String parentId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    childrenPageCalls.add((parentId: parentId, start: start, size: size));
    final error = childrenPageErrors[parentId];
    if (error != null) throw error;
    final all =
        await (childrenPageFuturesByStart.remove('$parentId@$start') ??
            childrenPageFutures[parentId] ??
            Future.value(childrenByParent[parentId] ?? const <MediaItem>[]));
    return fakeLibraryPage(all, start: start, size: size);
  }

  @override
  Future<LibraryPage<MediaItem>> fetchPlayableDescendantsPage(
    String parentId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final items = await pendingPlayableDescendants!;
    return LibraryPage(items: items, totalCount: items.length, offset: start ?? 0);
  }

  @override
  Future<List<MediaHub>> fetchRelatedHubs(String id, {int count = 10}) async {
    relatedHubReads++;
    return const [];
  }

  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) {
    thumbnailPaths.add(path);
    return '';
  }

  /// The item's "Trailers & Extras"; null leaves the call unimplemented.
  List<MediaItem>? extras;
  final playbackRequests = <PlaybackInitializationOptions>[];

  @override
  Future<List<MediaItem>> fetchExtras(String id) async => extras ?? (throw UnimplementedError());

  @override
  Map<String, String> get streamHeaders => const {};

  @override
  Future<PlaybackInitializationResult> getPlaybackInitialization(PlaybackInitializationOptions options) async {
    playbackRequests.add(options);
    return PlaybackInitializationResult(
      availableVersions: const [MediaVersion(id: 'v', videoCodec: 'h264', container: 'mp4', height: 1080)],
      videoUrl: 'https://server.test/Videos/${options.metadata.id}/stream.mp4',
    );
  }

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTrailerPlayer implements KTrailerPlayer {
  _FakeTrailerPlayer(this.source);

  final KTrailerSource source;
  final ValueNotifier<KTrailerPlayback> state = ValueNotifier(const KTrailerPlayback());
  final calls = <String>[];
  bool disposed = false;

  void advance(Duration position) =>
      state.value = KTrailerPlayback(size: state.value.size, position: position, playing: state.value.playing);

  @override
  ValueListenable<KTrailerPlayback> get playback => state;

  @override
  Future<void> prepare() async => state.value = const KTrailerPlayback(size: Size(1920, 1080));

  @override
  Future<void> play() async =>
      state.value = KTrailerPlayback(size: state.value.size, position: state.value.position, playing: true);

  @override
  Future<void> pause() async => state.value = KTrailerPlayback(size: state.value.size, position: state.value.position);

  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Widget buildView() => const ColoredBox(key: ValueKey('trailer-video'), color: Color(0xFF112233));

  @override
  Future<void> dispose() async => disposed = true;
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  _RecordingNavigatorObserver({this.popVideoPlayerImmediately = false});

  final bool popVideoPlayerImmediately;
  final pushedRouteNames = <String?>[];
  final pushedRoutes = <Route<dynamic>>[];

  /// The player screen the last video route builds (its launch arguments).
  VideoPlayerScreen lastPlayer(BuildContext context) {
    final route = pushedRoutes.lastWhere((r) => r.settings.name == kVideoPlayerRouteName) as PageRouteBuilder<dynamic>;
    const done = AlwaysStoppedAnimation<double>(1);
    return route.pageBuilder(context, done, done) as VideoPlayerScreen;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    pushedRoutes.add(route);
    pushedRouteNames.add(route.settings.name);
    if (popVideoPlayerImmediately && route.settings.name == kVideoPlayerRouteName) {
      scheduleMicrotask(() => navigator?.pop());
    }
  }
}

// 1x1 transparent PNG.
final Uint8List _transparentPixel = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);
