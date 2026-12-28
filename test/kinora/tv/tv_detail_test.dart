import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, debugOnProfilePaint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/kinora/detail/detail_traits.dart';
import 'package:plezy/kinora/detail/season_progress.dart';
import 'package:plezy/kinora/detail/playback_choice.dart';
import 'package:plezy/kinora/home/image_slot.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/kinora/tv/detail/tv_detail.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_episodes.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_info.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_parts.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_widgets.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/screens/video_player/player_intro.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/media_action_sheet.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

const _long =
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas.';

bool _onPlay() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvPrimaryPill>() != null;

Future<BuildContext> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext ctx;
  await tester.pumpWidget(
    TranslationProvider(
      child: InputModeTracker(
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (c) {
                ctx = c;
                return child;
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return ctx;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 400));
  }
}

List<MediaItem> _episodes({bool watchedFirst = false, bool withSummary = false}) => [
  for (var i = 0; i < 6; i++)
    testMediaItem(
      id: 'e$i',
      kind: MediaKind.episode,
      title: 'Ep $i',
      serverId: 's1',
      index: i + 1,
      parentIndex: 1,
      durationMs: 47 * 60000,
      summary: withSummary ? 'Resumen secreto $i' : null,
      viewCount: watchedFirst && i == 0 ? 1 : null,
    ),
];

/// A movie with everything the page can show.
Widget _movie({
  List<Object?>? opened,
  List<KTvCastEntry>? cast,
  KMediaTraits traits = const KMediaTraits(
    is4k: true,
    dolbyVision: true,
    atmos: true,
    videoLabels: ['4K', 'HEVC'],
    sizeLabel: '12 GB',
    audioTracks: ['Español (Dolby Atmos, 5.1)'],
    subtitleTracks: ['Inglés (SDH)'],
    sdh: true,
  ),
  List<MediaItem> extras = const [],
  double? progress,
  String title = 'Fjord',
  String synopsis = _long,
  List<String> metaParts = const ['Película', 'Drama', '2025', '2 h 8 min'],
}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', title: title, serverId: 's1'),
    client: null,
    playLabel: 'Reproducir',
    onPlay: () => opened?.add('play'),
    metaParts: metaParts,
    contentRating: 'PG-13',
    badges: kTvQualityBadges(traits: traits),
    traits: traits,
    progress: progress,
    synopsis: synopsis,
    directors: const ['Inés Calderón'],
    actions: [KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () => opened?.add('visto'))],
    extras: extras,
    onPlayExtra: (extra) => opened?.add(extra.id),
    cast: cast ?? [for (var i = 0; i < 14; i++) KTvCastEntry(name: 'Actor $i', role: 'Rol $i')],
  );
}

/// A show on its second episode, with two seasons.
Widget _show({
  List<Object?>? played,
  List<MediaItem>? episodes,
  bool hideSpoilers = false,
  ValueChanged<int>? onSelectSeason,
  String? nextEpisodeId = 'e2',
  bool loading = false,
  int selectedSeason = 0,
  List<KTvSeasonOption>? seasons,
}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'show', kind: MediaKind.show, title: 'Marea Alta', serverId: 's1', durationMs: 45 * 60000),
    client: null,
    playLabel: 'Continuar T1: E3',
    onPlay: () {},
    metaParts: const ['Serie', '2025', '2 temporadas'],
    synopsis: _long,
    progress: 0.5,
    seasons:
        seasons ??
        const [
          KTvSeasonOption(label: 'Temporada 1', count: '6 episodios', episodes: 6),
          KTvSeasonOption(label: 'Temporada 2', count: '10 episodios', episodes: 10),
        ],
    selectedSeason: selectedSeason,
    onSelectSeason: onSelectSeason,
    episodes: loading ? null : (episodes ?? _episodes()),
    episodesLoading: loading,
    nextEpisodeId: nextEpisodeId,
    hideSpoilers: hideSpoilers,
    onPlayEpisode: (episode) => played?.add(episode.id),
    actions: [KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () {})],
  );
}

/// A show with [seasons] seasons, season [selected] open (its episodes loaded).
Widget _manySeasons({int seasons = 14, int selected = 11, ValueChanged<int>? onSelectSeason}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'show', kind: MediaKind.show, title: 'Marea Alta', serverId: 's1'),
    client: null,
    playLabel: 'Continuar',
    onPlay: () {},
    seasons: [for (var i = 0; i < seasons; i++) KTvSeasonOption(label: 'Temporada ${i + 1}', episodes: 6)],
    selectedSeason: selected,
    onSelectSeason: onSelectSeason,
    episodes: _episodes(),
    nextEpisodeId: 'e2',
    onPlayEpisode: (_) {},
  );
}

/// A season of [count] episodes (the on-deck one is the first); [more] is told whenever the page asks for more.
Widget _longSeason(int count, {VoidCallback? more}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'show', kind: MediaKind.show, title: 'Marea Alta', serverId: 's1'),
    client: null,
    playLabel: 'Continuar',
    onPlay: () {},
    seasons: const [KTvSeasonOption(label: 'Temporada 1', episodes: 400)],
    episodes: [
      for (var i = 0; i < count; i++)
        testMediaItem(id: 'e$i', kind: MediaKind.episode, title: 'Ep $i', serverId: 's1', index: i + 1, parentIndex: 1),
    ],
    nextEpisodeId: 'e0',
    onPlayEpisode: (_) {},
    onLoadMoreEpisodes: more,
  );
}

/// A show whose load failed: with [seasons] tabs it is the open season's episodes, with none the seasons.
Widget _failedShow({int seasons = 0, VoidCallback? retry}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'show', kind: MediaKind.show, title: 'Marea Alta', serverId: 's1'),
    client: null,
    playLabel: 'Continuar',
    onPlay: () {},
    seasons: [for (var i = 0; i < seasons; i++) KTvSeasonOption(label: 'Temporada ${i + 1}', episodes: 6)],
    episodes: const [],
    episodesFailed: true,
    onRetryEpisodes: retry,
  );
}

/// Every season tab sits whole inside the safe area (80 px of margin, on both sides), give or take the little the
/// focused one grows.
void _expectFocusedTabInSafeArea(WidgetTester tester) {
  final focused = FocusManager.instance.primaryFocus!.context!;
  final rect = tester.getRect(
    find.descendant(of: find.byWidget(focused.widget), matching: find.byType(Container)).first,
  );
  final grown = rect.width * (KTv.buttonFocusScale - 1) / 2 + 0.5;
  expect(rect.left, greaterThanOrEqualTo(80 - grown), reason: 'tab ${_focusLabel()} left');
  expect(rect.right, lessThanOrEqualTo(1920 - 80 + grown), reason: 'tab ${_focusLabel()} right');
}

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

bool _onKey(String key) {
  final button = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvIconButton>();
  return button?.key == ValueKey(key);
}

Widget _autoDetail({
  required List<Object?> calls,
  bool ready = true,
  bool enabled = true,
  FutureOr<void> Function(PlayerIntro? intro)? onLaunch,
}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
    client: null,
    playLabel: 'Reproducir',
    onPlay: () {},
    synopsis: _long,
    actions: [KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () {})],
    cast: [for (var i = 0; i < 14; i++) KTvCastEntry(name: 'Actor $i', role: 'Rol')],
    autoPlayReady: ready,
    onAutoPlay: enabled
        ? (intro) async {
            calls.add(intro);
            await onLaunch?.call(intro);
            intro?.dispose();
          }
        : null,
  );
}

/// An artwork that loads only when the test says so.
class _GatedImage extends ImageProvider<_GatedImage> {
  final Completer<ImageInfo> gate = Completer<ImageInfo>();

  @override
  Future<_GatedImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_GatedImage>(this);

  @override
  ImageStreamCompleter loadImage(_GatedImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(gate.future);
}

/// Mounts the page not ready, hands it an artwork that has not loaded, then
/// marks it ready: the launch is now waiting for the artwork.
Future<_GatedImage> _holdArtwork(WidgetTester tester, Widget Function(bool ready) build) async {
  await _pump(tester, build(false));
  final gate = _GatedImage();
  tester.state<KinoraTvDetailState>(find.byType(KinoraTvDetail)).artworkSlot.current = gate;
  await _pump(tester, build(true));
  return gate;
}

Future<void> _loadArtwork(WidgetTester tester, _GatedImage gate) async {
  final image = await tester.runAsync(createTestImage);
  gate.gate.complete(ImageInfo(image: image!));
}

/// The timer fires, the stills are captured on the real clock, the launch runs.
Future<void> _settleAutoPlay(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pump();
}

Widget _choiceDetail(KPlaybackChoice choice, {List<Object?>? calls, bool ready = true}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
    client: null,
    playLabel: 'Reproducir',
    onPlay: () {},
    synopsis: _long,
    actions: [KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () {})],
    playbackChoice: choice,
    autoPlayReady: calls != null && ready,
    onAutoPlay: calls == null
        ? null
        : (intro) async {
            calls.add(intro);
            intro?.dispose();
          },
  );
}

KPlaybackChoice _choice() => KPlaybackChoice(
  itemKey: 'k',
  canTranscode: true,
  versions: const [
    MediaVersion(id: 'a', videoResolution: '1080'),
    MediaVersion(id: 'b', videoResolution: '4k'),
  ],
);

void main() {
  setUp(() async {
    KTvKeyRepeat.reset();
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  group('the one-screen page', () {
    testWidgets('is one screen: title, meta line, badges, synopsis and the buttons, no rows and no scrolling', (
      tester,
    ) async {
      await _pump(
        tester,
        _movie(
          extras: [
            testMediaItem(id: 'x0', title: 'Extra 0'),
            testMediaItem(id: 'x1'),
          ],
        ),
      );
      expect(find.text('Fjord'), findsWidgets);
      expect(find.textContaining('Drama'), findsOneWidget);
      expect(find.textContaining('PG-13'), findsOneWidget);
      expect(find.text('4K'), findsOneWidget);
      expect(find.text('ATMOS'), findsOneWidget);
      expect(find.text('Reproducir'), findsOneWidget);
      // The synopsis is clamped to three lines.
      final synopsis = tester.widget<Text>(find.text(_long));
      expect(synopsis.maxLines, 3);
      // No rows, no scrolling surface, no blur.
      expect(find.byType(Scrollable), findsNothing);
      expect(find.byType(KTvCastCard), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      // Everything sits inside the 1080 canvas.
      final bottom = tester.getRect(find.byType(KTvPrimaryPill)).bottom;
      expect(bottom, lessThanOrEqualTo(1080));
      expect(tester.takeException(), isNull);
    });

    testWidgets('one left edge, the badges beside the meta line and 24 between the buttons', (tester) async {
      // Short parts: the test font is far wider than Inter.
      await _pump(tester, _movie(metaParts: const ['Drama', '2025']));
      await tester.pumpAndSettle();
      final title = tester.getRect(find.text('Fjord'));
      expect(title.left, KTv.padH);
      final meta = tester.getRect(find.textContaining('Drama'));
      expect(meta.left, KTv.padH);
      final badge = tester.getRect(find.widgetWithText(KTvOutlineBadge, 'PG-13'));
      expect(badge.center.dy, closeTo(meta.center.dy, 1));
      expect(badge.left, greaterThan(meta.right));
      final buttons = find.byType(KTvIconButton);
      expect(tester.getRect(buttons.at(1)).left - tester.getRect(buttons.at(0)).right, KTv.buttonGap);
    });

    testWidgets('moving between the buttons repaints neither the title nor the synopsis', (tester) async {
      await _pump(tester, _movie());
      await tester.pumpAndSettle();
      final paints = <String, int>{};
      debugOnProfilePaint = (object) {
        if (object is RenderParagraph) {
          final text = object.text.toPlainText();
          paints[text] = (paints[text] ?? 0) + 1;
        }
      };
      addTearDown(() => debugOnProfilePaint = null);
      // One focus move: the pill's and the button's focus animations run for several frames.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnProfilePaint = null;
      expect(paints, isNotEmpty, reason: 'the focused button did repaint');
      expect(paints[_long] ?? 0, 0, reason: 'synopsis painted ${paints[_long]} times during one focus move');
      expect(paints['Fjord'] ?? 0, 0, reason: 'title painted ${paints['Fjord']} times during one focus move');
    });

    testWidgets('a long text title steps its size down and is never clipped', (tester) async {
      await _pump(tester, _movie(title: 'Niebla en Puerto Hondo y otras historias del faro'));
      final title = tester.widget<Text>(find.text('Niebla en Puerto Hondo y otras historias del faro'));
      expect(title.style!.fontSize, lessThan(104));
      final box = tester.getRect(find.text('Niebla en Puerto Hondo y otras historias del faro'));
      // The box is as tall as its lines: nothing cut, and it ends above the meta line.
      expect(box.height, greaterThanOrEqualTo(title.style!.fontSize!));
      expect(box.bottom, lessThanOrEqualTo(tester.getRect(find.textContaining('PG-13')).top));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a short title keeps the big size', (tester) async {
      await _pump(tester, _movie());
      expect(tester.widget<Text>(find.text('Fjord')).style!.fontSize, 104);
    });

    testWidgets('the focused icon tooltip floats in the gap, clear of the synopsis', (tester) async {
      await _pump(tester, _movie());
      await _key(tester, LogicalKeyboardKey.arrowRight);
      final tooltip = tester.getRect(find.byType(KTvTooltip));
      final synopsis = tester.getRect(find.text(_long));
      expect(tooltip.top, greaterThanOrEqualTo(synopsis.bottom));
    });

    testWidgets('starts on the play pill; Up and Down go nowhere', (tester) async {
      await _pump(tester, _movie());
      expect(_onPlay(), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowDown, 2);
      await _key(tester, LogicalKeyboardKey.arrowUp, 2);
      expect(_onPlay(), isTrue);
    });

    testWidgets('the pill carries a thin progress bar only when in progress', (tester) async {
      await _pump(tester, _movie());
      expect(
        find.descendant(of: find.byType(KTvPrimaryPill), matching: find.byType(FractionallySizedBox)),
        findsNothing,
      );
      await _pump(tester, _movie(progress: 0.4));
      final bar = tester.widget<FractionallySizedBox>(
        find.descendant(of: find.byType(KTvPrimaryPill), matching: find.byType(FractionallySizedBox)),
      );
      expect(bar.widthFactor, 0.4);
    });

    testWidgets('a button only shows when its data exists (extras, quality)', (tester) async {
      await _pump(tester, _movie());
      expect(find.byKey(const ValueKey('ktv-extras-button')), findsNothing);
      expect(find.byKey(const ValueKey('ktv-quality-button')), findsNothing);
      expect(find.byKey(const ValueKey('ktv-episodes-button')), findsNothing);
      expect(find.byKey(const ValueKey('ktv-info-button')), findsOneWidget);
      await _pump(
        tester,
        _movie(
          extras: [testMediaItem(id: 'x0', title: 'Extra 0')],
        ),
      );
      expect(find.byKey(const ValueKey('ktv-extras-button')), findsOneWidget);
      await _pump(tester, _show());
      expect(find.byKey(const ValueKey('ktv-episodes-button')), findsOneWidget);
    });

    testWidgets('a focused icon button turns into a white circle with its name above it', (tester) async {
      await _pump(tester, _movie());
      expect(find.byType(KTvTooltip), findsNothing);
      await _key(tester, LogicalKeyboardKey.arrowRight); // Visto
      expect(find.byType(KTvTooltip), findsOneWidget);
      final tooltip = find.byType(KTvTooltip);
      expect(find.descendant(of: tooltip, matching: find.text('Visto')), findsOneWidget);
      // Above the button, centred on it.
      final button = tester.getRect(find.byType(KTvIconButton).first);
      final pill = tester.getRect(find.descendant(of: tooltip, matching: find.text('Visto')));
      expect(pill.bottom, lessThan(button.top));
      expect((pill.center.dx - button.center.dx).abs(), lessThan(1));
      // The circle is solid white while focused.
      final circle = tester.widget<DecoratedBox>(
        find
            .descendant(of: find.byType(KTvIconButton).first, matching: find.byType(DecoratedBox))
            .evaluate()
            .map((e) => find.byWidget(e.widget))
            .first,
      );
      expect((circle.decoration as BoxDecoration).color, const Color(0xFFFFFFFF));
      // Moving on takes the tooltip with it.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.descendant(of: find.byType(KTvTooltip), matching: find.text('Visto')), findsNothing);
      expect(find.text(t.tvDetail.moreInfoButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the show row opens with the episodes button first, its tooltip on focus', (tester) async {
      await _pump(tester, _show());
      expect(find.text('Continuar T1: E3'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_onKey('ktv-episodes-button'), isTrue);
      expect(find.text(t.tvDetail.episodesButton), findsOneWidget);
    });

    testWidgets('OK on a round button runs its action', (tester) async {
      final opened = <Object?>[];
      await _pump(tester, _movie(opened: opened));
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      expect(opened, ['visto']);
    });

    testWidgets('trailers and extras: one plays at once, several open a list', (tester) async {
      final opened = <Object?>[];
      await _pump(
        tester,
        _movie(
          opened: opened,
          extras: [testMediaItem(id: 'x0', title: 'Tráiler')],
        ),
      );
      await _key(tester, LogicalKeyboardKey.arrowRight, 2); // Visto, extras
      expect(_onKey('ktv-extras-button'), isTrue);
      await _key(tester, LogicalKeyboardKey.select);
      expect(opened, ['x0']);

      opened.clear();
      await _pump(tester, const SizedBox.shrink());
      await _pump(
        tester,
        _movie(
          opened: opened,
          extras: [
            testMediaItem(id: 'x0', title: 'Tráiler'),
            testMediaItem(id: 'x1', title: 'Detrás de cámaras'),
          ],
        ),
      );
      await _key(tester, LogicalKeyboardKey.arrowRight, 2);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      expect(find.text('Detrás de cámaras'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(opened, ['x1']);
    });

    testWidgets('mounts heroTrailerBuilder when provided', (tester) async {
      await _pump(
        tester,
        KinoraTvDetail(
          item: testMediaItem(id: 'm', kind: MediaKind.movie, title: 'Fjord', serverId: 's1'),
          client: null,
          playLabel: 'Reproducir',
          onPlay: () {},
          heroTrailerBuilder: (_, _, _) => const DecoratedBox(
            key: ValueKey('tv-hero-trailer-stub'),
            decoration: BoxDecoration(color: Colors.red),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('tv-hero-trailer-stub')), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    });

    testWidgets('badges, scores and ratings keep their own width in the Wrap', (tester) async {
      await _pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 900,
            child: Wrap(
              spacing: 12,
              children: kTvQualityBadges(
                traits: const KMediaTraits(is4k: true, hdr: true, cc: true),
                contentRating: 'PG-13',
              ),
            ),
          ),
        ),
      );
      for (final type in [KTvOutlineBadge, KTvSolidBadge]) {
        for (final element in find.byType(type).evaluate()) {
          expect(element.size!.width, lessThan(140), reason: '$type stretched');
        }
      }
    });
  });

  group('Más información screen', () {
    Future<void> openInfo(WidgetTester tester, Widget page) async {
      await _pump(tester, page);
      await _key(tester, LogicalKeyboardKey.arrowRight, 2); // Visto, info
      expect(_onKey('ktv-info-button'), isTrue);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    testWidgets('a failed seasons load still offers Temporadas y episodios', (tester) async {
      await _pump(tester, _failedShow());
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_onKey('ktv-episodes-button'), isTrue);
    });

    testWidgets('has the three tabs; Más info shows the synopsis, direction, cast and rating', (tester) async {
      await openInfo(tester, _movie());
      expect(find.byType(KTvInfoScreen), findsOneWidget);
      expect(find.byType(KinoraTvDetail), findsNothing, reason: 'an opaque screen: the page is not painted');
      expect(find.text(t.tvDetail.tabInfo), findsOneWidget);
      expect(find.text(t.tvDetail.tabCast), findsOneWidget);
      expect(find.text(t.tvDetail.tabFile), findsOneWidget);
      expect(find.text(_long), findsOneWidget, reason: 'the whole synopsis');
      expect(find.text('Inés Calderón'), findsOneWidget);
      expect(find.text('Actor 0, Actor 1, Actor 2, Actor 3'), findsOneWidget);
      expect(find.text('PG-13'), findsWidgets);
      expect(find.byType(BackdropFilter), findsNothing);
      // Focus rests on the first tab.
      expect(_focusLabel(), 'info-tabs[0]');
    });

    testWidgets('a cut synopsis is read in full from OK; Up / Down scroll it and Back returns', (tester) async {
      await openInfo(tester, _movie());
      expect(tester.widget<Text>(find.text(_long)).maxLines, 7);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'info-synopsis[0]');
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      final full = find.descendant(of: find.byType(KTvPanelScaffold), matching: find.text(_long));
      expect(tester.widget<Text>(full).maxLines, isNull, reason: 'the whole text, no clamp');
      final scroll = find.descendant(of: find.byType(KTvPanelScaffold), matching: find.byType(Scrollable));
      expect(tester.state<ScrollableState>(scroll).position.pixels, 0);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroll).position.pixels, greaterThan(0), reason: 'D-pad scrolls the text');
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsNothing);
      expect(_focusLabel(), 'info-synopsis[0]');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'info-tabs[0]');
    });

    testWidgets('a synopsis that fits is not a stop for the D-pad', (tester) async {
      await openInfo(tester, _movie(synopsis: 'Corta.'));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'info-tabs[0]');
      expect(find.text('Corta.'), findsOneWidget);
    });

    testWidgets('Left / Right switch the tab: cast photos, then file and tracks', (tester) async {
      await openInfo(tester, _movie());
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Actor 0'), findsOneWidget);
      expect(find.text('Rol 0'), findsOneWidget);
      expect(find.text(_long), findsNothing);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Español (Dolby Atmos, 5.1)'), findsOneWidget);
      expect(find.text('Inglés (SDH)'), findsOneWidget);
      expect(find.text('HEVC'), findsOneWidget);
      expect(find.text('12 GB'), findsOneWidget);
      expect(find.text(t.tvDetail.video), findsOneWidget);
      expect(find.text(t.tvDetail.audio), findsOneWidget);
      expect(find.text(t.tvDetail.subtitles), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowLeft, 2);
      expect(find.text(_long), findsOneWidget);
    });

    testWidgets('a tab whose data is missing is not offered', (tester) async {
      await _pump(
        tester,
        KinoraTvDetail(
          item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
          client: null,
          playLabel: 'Reproducir',
          onPlay: () {},
          synopsis: 'Corta',
        ),
      );
      await _key(tester, LogicalKeyboardKey.arrowRight); // info
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text(t.tvDetail.tabInfo), findsOneWidget);
      expect(find.text(t.tvDetail.tabCast), findsNothing);
      expect(find.text(t.tvDetail.tabFile), findsNothing);
      expect(find.text(t.tvDetail.director), findsNothing, reason: 'no data, no label');
      expect(find.text(t.tvDetail.rating), findsNothing);
    });

    testWidgets('Down from the cast tab reaches the photos and OK opens the person', (tester) async {
      final opened = <int>[];
      await _pump(
        tester,
        KinoraTvDetail(
          item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
          client: null,
          playLabel: 'Reproducir',
          onPlay: () {},
          cast: const [
            KTvCastEntry(name: 'Ana', role: 'Rol'),
            KTvCastEntry(name: 'Beto'),
          ],
          onCast: opened.add,
        ),
      );
      await _key(tester, LogicalKeyboardKey.arrowRight); // info
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.arrowRight); // cast tab
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'info-cast[0]');
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      expect(opened, [1]);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'info-tabs[1]');
    });

    testWidgets('Back returns to the page with focus on the info button', (tester) async {
      await openInfo(tester, _movie());
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvInfoScreen), findsNothing);
      expect(find.byType(KinoraTvDetail), findsOneWidget);
      expect(_onKey('ktv-info-button'), isTrue);
    });
  });

  group('Temporadas y episodios screen', () {
    Future<void> openEpisodes(WidgetTester tester, Widget page) async {
      await _pump(tester, page);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_onKey('ktv-episodes-button'), isTrue);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    testWidgets('opens on the on-deck episode; the details below follow the focus', (tester) async {
      await openEpisodes(tester, _show(episodes: _episodes(withSummary: true)));
      expect(find.byType(KTvEpisodesScreen), findsOneWidget);
      expect(_focusLabel(), 'episodes[2]');
      expect(find.text('Marea Alta'), findsOneWidget);
      // 2 seasons • 16 episodes • 45 min average.
      expect(find.textContaining(t.tvDetail.seasonCount(n: 2)), findsOneWidget);
      expect(find.textContaining(t.tvDetail.episodeCount(n: 16)), findsOneWidget);
      // The focused episode's words below the row.
      expect(find.text('Ep 2'), findsOneWidget);
      expect(find.text('Resumen secreto 2'), findsOneWidget);
      expect(find.text(t.tvDetail.duration), findsOneWidget);
      // The selected season says how many episodes it has; the other does not.
      expect(find.text('6 episodios'), findsOneWidget);
      expect(find.text('10 episodios'), findsNothing);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      // The old words leave before the new ones come in.
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'episodes[3]');
      expect(find.text('Ep 3'), findsOneWidget);
      expect(find.text('Resumen secreto 3'), findsOneWidget);
      expect(find.text('Ep 2'), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the episodes row starts at the page padding and only scrolls when a card passes the right side', (
      tester,
    ) async {
      await openEpisodes(tester, _show());
      expect(_focusLabel(), 'episodes[2]');
      final row = tester.widget<ListView>(
        find.descendant(of: find.byType(KTvEpisodesScreen), matching: find.byType(ListView)),
      );
      // Episode 3 is on screen with the first one still at the start.
      expect(row.controller!.offset, 0);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(row.controller!.offset, 0);
      for (var i = 0; i < 4; i++) {
        await _key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(_focusLabel(), 'episodes[4]');
      await tester.pumpAndSettle();
      expect(row.controller!.offset, greaterThan(0));
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(row.controller!.offset, 0);
    });

    testWidgets('with no episode on deck it opens on the first', (tester) async {
      await openEpisodes(tester, _show(nextEpisodeId: null));
      expect(_focusLabel(), 'episodes[0]');
    });

    testWidgets('OK plays the focused episode', (tester) async {
      final played = <Object?>[];
      await openEpisodes(tester, _show(played: played));
      await _key(tester, LogicalKeyboardKey.select);
      expect(played, ['e2']);
    });

    testWidgets('Back returns to the page with focus on the episodes button', (tester) async {
      await openEpisodes(tester, _show());
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvEpisodesScreen), findsNothing);
      expect(_onKey('ktv-episodes-button'), isTrue);
    });

    testWidgets('season tabs mark what is watched: a check when done, a ring while partial, nothing otherwise', (
      tester,
    ) async {
      await openEpisodes(
        tester,
        _show(
          selectedSeason: 1,
          seasons: const [
            KTvSeasonOption(label: 'Temporada 1', count: '6 episodios', episodes: 6, viewed: 6),
            KTvSeasonOption(label: 'Temporada 2', count: '3 de 8 episodios', episodes: 8, viewed: 3),
            KTvSeasonOption(label: 'Temporada 3', count: '4 episodios', episodes: 4),
            KTvSeasonOption(label: 'Temporada 4', episodes: null, viewed: 2),
          ],
        ),
      );
      Finder mark(int tab) =>
          find.descendant(of: find.byKey(ValueKey('ktv-season-tab-$tab')), matching: find.byType(KSeasonProgressMark));
      expect(mark(0), findsOneWidget);
      expect(tester.widget<KSeasonProgressMark>(mark(0)).progress.isDone, isTrue);
      expect(tester.widget<KSeasonProgressMark>(mark(1)).progress.fraction, 3 / 8);
      expect(mark(2), findsNothing, reason: 'not started');
      expect(mark(3), findsNothing, reason: 'no total: nothing');
      expect(find.text('3 de 8 episodios'), findsOneWidget, reason: 'the open tab says how far');
      // Focus on a tab turns it white: the mark turns dark with it.
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'episodes-tabs[1]');
      expect(tester.widget<KSeasonProgressMark>(mark(1)).onLight, isTrue);
      expect(tester.widget<KSeasonProgressMark>(mark(0)).onLight, isFalse);
    });

    testWidgets('a season tab picks its season once the focus rests on it', (tester) async {
      final picked = <int>[];
      await openEpisodes(tester, _show(onSelectSeason: picked.add));
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'episodes-tabs[0]');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 60));
      expect(_focusLabel(), 'episodes-tabs[1]');
      expect(picked, isEmpty, reason: 'a pass over the tab loads nothing');
      await tester.pump(const Duration(milliseconds: 400));
      expect(picked, [1]);
    });

    testWidgets('Up from the episodes lands on the open season, not the first, and loads nothing', (tester) async {
      final picked = <int>[];
      await openEpisodes(tester, _manySeasons(selected: 2, onSelectSeason: picked.add));
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'episodes-tabs[2]');
      await tester.pump(const Duration(seconds: 1));
      expect(picked, isEmpty, reason: 'the season on screen stays');
    });

    testWidgets('with many seasons the open tab is in view on arrival and the focused tab stays inside the safe area', (
      tester,
    ) async {
      await openEpisodes(tester, _manySeasons());
      await tester.pumpAndSettle();
      final open = tester.getRect(find.byKey(const ValueKey('ktv-season-tab-11')));
      expect(open.right, lessThanOrEqualTo(1920 - 80 + 0.5), reason: 'the open season is not off screen');
      expect(open.left, greaterThanOrEqualTo(0));
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'episodes-tabs[11]');
      await tester.pumpAndSettle();
      _expectFocusedTabInSafeArea(tester);
      await _key(tester, LogicalKeyboardKey.arrowRight, 2);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'episodes-tabs[13]');
      _expectFocusedTabInSafeArea(tester);
      await _key(tester, LogicalKeyboardKey.arrowLeft, 13);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'episodes-tabs[0]');
      _expectFocusedTabInSafeArea(tester);
    });

    testWidgets('near the end of the row it asks for the next page and keeps focus and scroll when it arrives', (
      tester,
    ) async {
      var asked = 0;
      await openEpisodes(tester, _longSeason(60, more: () => asked++));
      expect(asked, 0, reason: 'the first episode is far from the end');
      for (var k = 0; k < 39; k++) {
        await _key(tester, LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      expect(_focusLabel(), 'episodes[39]');
      expect(asked, 0);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'episodes[40]');
      expect(asked, 1, reason: 'within $kTvEpisodesPrefetch of the end');
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).last).position.pixels;
      // The next page lands.
      await _pump(tester, _longSeason(120, more: () => asked++));
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'episodes[40]');
      expect(tester.state<ScrollableState>(find.byType(Scrollable).last).position.pixels, scroll);
      await _key(tester, LogicalKeyboardKey.arrowRight, 3);
      expect(_focusLabel(), 'episodes[43]');
      expect(asked, 1, reason: 'now 80 episodes from the end');
    });

    testWidgets('failed seasons: the button stays, the screen says so and Reintentar retries', (tester) async {
      var retried = 0;
      await openEpisodes(tester, _failedShow(retry: () => retried++));
      expect(find.byType(KTvEpisodesScreen), findsOneWidget);
      expect(find.text(t.tvDetail.noEpisodes), findsNothing);
      expect(find.text(t.messages.seasonsLoadFailed), findsOneWidget);
      expect(find.text(t.common.retry), findsOneWidget);
      expect(_focusLabel(), 'episodes-retry[0]');
      await _key(tester, LogicalKeyboardKey.select);
      expect(retried, 1);
    });

    testWidgets('a failed season keeps its tabs; Down reaches Reintentar and OK on the open tab retries too', (
      tester,
    ) async {
      var retried = 0;
      await openEpisodes(tester, _failedShow(seasons: 3, retry: () => retried++));
      expect(find.text(t.messages.episodesLoadFailed), findsOneWidget);
      expect(find.text(t.tvDetail.noEpisodes), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(_focusLabel(), 'episodes-retry[0]');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'episodes-tabs[0]');
      await _key(tester, LogicalKeyboardKey.select);
      expect(retried, 1, reason: 'OK on the open season whose load failed');
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'episodes-retry[0]');
      await _key(tester, LogicalKeyboardKey.select);
      expect(retried, 2);
    });

    testWidgets('hide spoilers keeps the synopsis of an unwatched episode back', (tester) async {
      await openEpisodes(tester, _show(episodes: _episodes(withSummary: true), hideSpoilers: true));
      expect(find.text('Ep 2'), findsOneWidget);
      expect(find.text('Resumen secreto 2'), findsNothing);
    });

    testWidgets('a watched episode wears its check', (tester) async {
      await openEpisodes(tester, _show(episodes: _episodes(watchedFirst: true)));
      expect(find.byIcon(Symbols.check_rounded), findsOneWidget);
    });

    testWidgets('Down before a season tab settles: focus lands on the new season once it loads', (tester) async {
      final state = ValueNotifier<(int, bool)>((0, false));
      addTearDown(state.dispose);
      await openEpisodes(
        tester,
        ValueListenableBuilder<(int, bool)>(
          valueListenable: state,
          builder: (context, s, _) =>
              _show(selectedSeason: s.$1, loading: s.$2, onSelectSeason: (i) => state.value = (i, true)),
        ),
      );
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'episodes-tabs[0]');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 60));
      // Down lands on the old season's row, which picks season 2 and loads it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 60));
      expect(state.value, (1, true));
      await tester.pump(const Duration(milliseconds: 500));
      state.value = (1, false);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_focusLabel(), 'episodes[0]');
      expect(tester.takeException(), isNull);
    });

    testWidgets('episodes that arrive late still take the focus', (tester) async {
      final loading = ValueNotifier<bool>(true);
      addTearDown(loading.dispose);
      await openEpisodes(
        tester,
        ValueListenableBuilder<bool>(
          valueListenable: loading,
          builder: (context, l, _) => _show(loading: l),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      loading.value = false;
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // The tab took focus while loading; the arrival does not pull it away.
      expect(_focusLabel(), 'episodes-tabs[0]');
    });

    testWidgets('while the season loads, a placeholder; focus is on its tab', (tester) async {
      await openEpisodes(tester, _show(loading: true));
      await tester.pump(const Duration(seconds: 1));
      expect(_focusLabel(), 'episodes-tabs[0]');
    });
  });

  group('side panel', () {
    testWidgets('a settings choice is the right-hand panel on TV', (tester) async {
      final ctx = await _pump(tester, const SizedBox.shrink());
      unawaited(
        showKChoiceSheet(
          ctx,
          title: 'Calidad',
          options: const [KChoiceOption(title: 'Auto')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(KTvSidePanelSurface), findsOneWidget);
      expect(find.text('Auto'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvSidePanelSurface), findsNothing);
    });

    testWidgets('the same choice is a bottom sheet on a phone', (tester) async {
      debugKinoraTvLookOverride = false;
      final ctx = await _pump(tester, const SizedBox.shrink());
      unawaited(
        showKChoiceSheet(
          ctx,
          title: 'Calidad',
          options: const [KChoiceOption(title: 'Auto')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(KTvSidePanelSurface), findsNothing);
      expect(find.text('Auto'), findsOneWidget);
    });

    testWidgets('the actions sheet takes focus on TV', (tester) async {
      await _pump(
        tester,
        MediaActionSheet(
          title: 'Fjord',
          actions: const [MediaSheetAction(value: 'watch', label: 'Visto', icon: Icons.check)],
          onSelected: (_) {},
        ),
      );
      expect(FocusManager.instance.primaryFocus, isNotNull);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('content autoplay', () {
    testWidgets('starts right after the page settles (no idle wait), once per visit', (tester) async {
      final calls = <Object?>[];
      await _pump(tester, _autoDetail(calls: calls));
      await _settleAutoPlay(tester);
      expect(calls, hasLength(1));
      expect(calls.single, isNotNull, reason: 'the stills were captured');
      await tester.pump(const Duration(seconds: 20));
      await _settleAutoPlay(tester);
      expect(calls, hasLength(1));
    });

    testWidgets('waits for the hero artwork, then starts once it has loaded', (tester) async {
      final calls = <Object?>[];
      final gate = await _holdArtwork(tester, (ready) => _autoDetail(calls: calls, ready: ready));
      await tester.pump(const Duration(milliseconds: 1000));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);

      await _loadArtwork(tester, gate);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300)); // its fade-in
      await _settleAutoPlay(tester);
      expect(calls, hasLength(1));
    });

    testWidgets('waits for logoSlot before capturing intro stills', (tester) async {
      final calls = <Object?>[];
      final logoSlot = KImageSlot();
      final logoGate = _GatedImage();
      logoSlot.current = logoGate;
      Widget build(bool ready) => KinoraTvDetail(
        item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
        client: null,
        logoSlot: logoSlot,
        playLabel: 'Reproducir',
        onPlay: () {},
        synopsis: _long,
        actions: [KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () {})],
        autoPlayReady: ready,
        onAutoPlay: (intro) async {
          calls.add(intro);
          intro?.dispose();
        },
      );
      await _pump(tester, build(false));
      await _pump(tester, build(true));
      await tester.pump(const Duration(milliseconds: 1000));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty, reason: 'autoplay waits until logo finishes loading');

      await _loadArtwork(tester, logoGate);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      await _settleAutoPlay(tester);
      expect(calls, hasLength(1));
    });

    testWidgets('an artwork that never loads delays it by the cap, no more', (tester) async {
      final calls = <Object?>[];
      await _holdArtwork(tester, (ready) => _autoDetail(calls: calls, ready: ready));
      await tester.pump(const Duration(milliseconds: 1300));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await _settleAutoPlay(tester);
      expect(calls, hasLength(1));
    });

    testWidgets('a key press while it waits for the artwork cancels it', (tester) async {
      final calls = <Object?>[];
      await _holdArtwork(tester, (ready) => _autoDetail(calls: calls, ready: ready));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });

    testWidgets('opening Más información cancels it', (tester) async {
      final calls = <Object?>[];
      await _holdArtwork(tester, (ready) => _autoDetail(calls: calls, ready: ready));
      await _key(tester, LogicalKeyboardKey.arrowRight, 2); // Visto, info
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvInfoScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
      // ... and for the way back.
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });

    testWidgets('opening Temporadas y episodios cancels it', (tester) async {
      final calls = <Object?>[];
      Widget build(bool ready) => KinoraTvDetail(
        item: testMediaItem(id: 'show', kind: MediaKind.show, title: 'Marea Alta', serverId: 's1'),
        client: null,
        playLabel: 'Continuar T1: E3',
        onPlay: () {},
        seasons: const [KTvSeasonOption(label: 'Temporada 1')],
        episodes: _episodes(),
        nextEpisodeId: 'e2',
        autoPlayReady: ready,
        onAutoPlay: (intro) async {
          calls.add(intro);
          intro?.dispose();
        },
      );
      await _holdArtwork(tester, build);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvEpisodesScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });

    testWidgets('choosing a button on the page (Play, an action) cancels it', (tester) async {
      final calls = <Object?>[];
      Widget build(bool ready) => _autoDetail(calls: calls, ready: ready);
      await _holdArtwork(tester, build);
      await _key(tester, LogicalKeyboardKey.select); // Play
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);

      await _pump(tester, const SizedBox.shrink());
      await _holdArtwork(tester, build);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select); // Visto
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });

    testWidgets('a route above the page cancels it for the way back', (tester) async {
      final calls = <Object?>[];
      await _holdArtwork(tester, (ready) => _autoDetail(calls: calls, ready: ready));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(
        navigator.push(
          PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Focus(autofocus: true, child: SizedBox.expand())),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });

    testWidgets('never fires when not enabled or not ready, and starts once ready', (tester) async {
      final calls = <Object?>[];
      await _pump(tester, _autoDetail(calls: calls, enabled: false));
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);

      await _pump(tester, _autoDetail(calls: calls, ready: false));
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);

      await _pump(tester, _autoDetail(calls: calls));
      await _settleAutoPlay(tester);
      expect(calls, hasLength(1));
    });

    testWidgets('leaving the player during the intro puts focus back on Play', (tester) async {
      final calls = <Object?>[];
      await _pump(
        tester,
        _autoDetail(
          calls: calls,
          onLaunch: (intro) {
            intro!.leftEarly = true;
            FocusManager.instance.primaryFocus?.unfocus();
          },
        ),
      );
      await _settleAutoPlay(tester);
      await tester.pump();
      await tester.pump();
      expect(calls, hasLength(1));
      expect(_onPlay(), isTrue);
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, hasLength(1), reason: 'cancelled for the rest of the visit');
    });

    for (final (key, name, cancels) in [
      (LogicalKeyboardKey.escape, 'Back', true),
      (LogicalKeyboardKey.arrowRight, 'the D-pad', true),
      (LogicalKeyboardKey.select, 'OK on Play', false),
    ]) {
      testWidgets('$name while the player is being opened ${cancels ? 'calls it off' : 'lets it open'}', (
        tester,
      ) async {
        final calls = <Object?>[];
        final opening = Completer<void>();
        var cancelled = false;
        await _pump(
          tester,
          _autoDetail(
            calls: calls,
            onLaunch: (intro) async {
              await opening.future;
              cancelled = intro!.cancelled;
            },
          ),
        );
        await _settleAutoPlay(tester);
        expect(calls, hasLength(1));
        await tester.sendKeyEvent(key);
        await tester.pump();
        opening.complete();
        await tester.pump();
        expect(cancelled, cancels);
      });
    }
  });

  group('quality button', () {
    final button = find.byKey(const ValueKey('ktv-quality-button'));

    testWidgets('Right from Play focuses it; OK opens the panel; a quality pick closes it and relabels', (
      tester,
    ) async {
      final choice = _choice();
      await _pump(tester, _choiceDetail(choice));
      expect(button, findsOneWidget);
      expect(find.text('1080p'), findsOneWidget);
      expect(_onPlay(), isTrue);

      await _key(tester, LogicalKeyboardKey.arrowRight, 2); // Visto, quality
      expect(_onPlay(), isFalse);
      expect(_onKey('ktv-quality-button'), isTrue);

      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text(t.kinoraDetail.playInTitle), findsOneWidget);
      expect(find.text(t.kinoraDetail.versionSection), findsOneWidget);
      expect(find.text(t.kinoraDetail.qualitySection), findsOneWidget);

      // A version pick keeps the panel open.
      choice.selectVersion(1);
      await tester.pumpAndSettle();
      expect(find.text(t.kinoraDetail.playInTitle), findsOneWidget);

      final row = find.byKey(ValueKey('kplay-quality-${TranscodeQualityPreset.p720_2mbps.name}'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(t.kinoraDetail.playInTitle), findsNothing);
      expect(choice.preset, TranscodeQualityPreset.p720_2mbps);
      expect(find.text('720p'), findsOneWidget);
    });

    testWidgets('hidden when there is nothing to choose', (tester) async {
      await _pump(tester, _choiceDetail(KPlaybackChoice(itemKey: 'k', canTranscode: false)));
      expect(button, findsNothing);
    });

    testWidgets('opening the panel cancels the autoplay', (tester) async {
      final calls = <Object?>[];
      await _holdArtwork(tester, (ready) => _choiceDetail(_choice(), calls: calls, ready: ready));
      await _key(tester, LogicalKeyboardKey.arrowRight, 2);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });
  });
}
