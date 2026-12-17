import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/detail/detail_info.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/kinora/detail/detail_traits.dart';
import 'package:plezy/kinora/detail/playback_choice.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/kinora/tv/detail/tv_detail.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_parts.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/media/media_hub.dart';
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
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas.';

bool _onPlay() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvPlayCapsule>() != null;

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

Widget _detail({bool show = false, VoidCallback? onBack}) {
  final episodes = [
    for (var i = 0; i < 4; i++)
      testMediaItem(id: 'e$i', kind: MediaKind.episode, title: 'Ep $i', serverId: 's1', index: i + 1),
  ];
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', kind: show ? MediaKind.show : MediaKind.movie, title: 'Fjord', serverId: 's1'),
    client: null,
    kindLabel: show ? 'SERIE' : 'PELICULA',
    playLabel: 'Reproducir',
    onPlay: () {},
    onBack: onBack ?? () {},
    metaLine: '2025 · Drama',
    synopsis: _long,
    seasons: show ? const [KTvSeasonOption(label: 'Temporada 1'), KTvSeasonOption(label: 'Temporada 2')] : const [],
    episodes: show ? episodes : null,
    cast: const [KTvCastEntry(name: 'Ana', role: 'Rol')],
  );
}

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

double _pageOffset(WidgetTester tester) {
  final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
  return scrollable.position.pixels;
}

/// A movie with every lower row: extras, cast (more than fit on screen) and a
/// related hub.
Widget _fullMovie({int hubs = 1}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
    client: null,
    kindLabel: 'PELICULA',
    playLabel: 'Reproducir',
    onPlay: () {},
    onBack: () {},
    metaLine: '2025 · Drama',
    synopsis: _long,
    actions: [
      KTvDetailAction(icon: Icons.movie, label: 'Trailer', onSelect: () {}),
      KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () {}),
    ],
    extras: [for (var i = 0; i < 6; i++) testMediaItem(id: 'x$i', title: 'Extra $i', durationMs: 90000)],
    cast: [for (var i = 0; i < 14; i++) KTvCastEntry(name: 'Actor $i', role: 'Rol')],
    related: [
      for (var h = 0; h < hubs; h++)
        MediaHub(
          id: 'h$h',
          title: 'Mas como esto $h',
          type: 'movie',
          items: [for (var i = 0; i < 16; i++) testMediaItem(id: 'r$h-$i', title: 'Rel $i')],
        ),
    ],
  );
}

Widget _fullShow() {
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', kind: MediaKind.show, title: 'Fjord', serverId: 's1'),
    client: null,
    kindLabel: 'SERIE',
    playLabel: 'Reproducir',
    onPlay: () {},
    onBack: () {},
    metaLine: '2025 · Drama',
    synopsis: _long,
    actions: [KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () {})],
    seasons: const [
      KTvSeasonOption(label: 'Temporada 1'),
      KTvSeasonOption(label: 'Temporada 2'),
    ],
    episodes: [
      for (var i = 0; i < 12; i++)
        testMediaItem(id: 'e$i', kind: MediaKind.episode, title: 'Ep $i', serverId: 's1', index: i + 1),
    ],
    cast: [for (var i = 0; i < 14; i++) KTvCastEntry(name: 'Actor $i', role: 'Rol')],
  );
}

Widget _autoDetail({
  required List<Object?> calls,
  bool ready = true,
  bool enabled = true,
  void Function(PlayerIntro? intro)? onLaunch,
}) {
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', title: 'Fjord', serverId: 's1'),
    client: null,
    kindLabel: 'PELICULA',
    playLabel: 'Reproducir',
    onPlay: () {},
    onBack: () {},
    synopsis: _long,
    actions: [KTvDetailAction(icon: Icons.check, label: 'Visto', onSelect: () {})],
    cast: [for (var i = 0; i < 14; i++) KTvCastEntry(name: 'Actor $i', role: 'Rol')],
    autoPlayReady: ready,
    onAutoPlay: enabled
        ? (intro) async {
            calls.add(intro);
            onLaunch?.call(intro);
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
    kindLabel: 'PELICULA',
    playLabel: 'Reproducir',
    onPlay: () {},
    onBack: () {},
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

  group('KinoraTvDetail', () {
    testWidgets('renders the hero, starts on play and has no BackdropFilter', (tester) async {
      await _pump(tester, _detail());
      expect(find.text('Fjord'), findsWidgets);
      expect(find.text('Reproducir'), findsOneWidget);
      expect(_onPlay(), isTrue);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('D-pad Down leaves the hero for the rows', (tester) async {
      await _pump(tester, _detail(show: true));
      expect(_onPlay(), isTrue);
      for (var i = 0; i < 3; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_onPlay(), isFalse);
      expect(FocusManager.instance.primaryFocus, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MAS opens the synopsis panel and Back closes only the panel', (tester) async {
      var backed = 0;
      await _pump(tester, _detail(onBack: () => backed++));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsNothing);
      expect(backed, 0);
      expect(find.byType(KinoraTvDetail), findsOneWidget);
    });

    testWidgets('the season capsule opens the seasons panel; Back closes it', (tester) async {
      await _pump(tester, _detail(show: true));
      // play -> MAS -> season capsule
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ktv-season-1')), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ktv-season-1')), findsNothing);
    });

    testWidgets('renders bottom infoCards row, opens detail info panel on Select, and stays flat', (tester) async {
      await _pump(
        tester,
        KinoraTvDetail(
          item: testMediaItem(id: 'm', kind: MediaKind.movie, title: 'Fjord', serverId: 's1'),
          client: null,
          kindLabel: 'PELICULA',
          playLabel: 'Reproducir',
          onPlay: () {},
          onBack: () {},
          metaLine: '2025 · Drama',
          synopsis: 'Sinopsis corta',
          infoCards: const [
            KInfoCardData(title: 'Audio', caption: 'ESPAÑOL · INGLÉS', body: 'Dolby Atmos'),
            KInfoCardData(title: 'Subtítulos', caption: 'ESPAÑOL', body: 'SDH'),
          ],
        ),
      );
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'info[0]');
      expect(find.text('Dolby Atmos', skipOffstage: false), findsOneWidget);
      expect(find.text('SDH', skipOffstage: false), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsNothing);
    });

    testWidgets('mounts heroTrailerBuilder when provided', (tester) async {
      await _pump(
        tester,
        KinoraTvDetail(
          item: testMediaItem(id: 'm', kind: MediaKind.movie, title: 'Fjord', serverId: 's1'),
          client: null,
          kindLabel: 'PELICULA',
          playLabel: 'Reproducir',
          onPlay: () {},
          onBack: () {},
          heroTrailerBuilder: (_, _, _) => const DecoratedBox(
            key: ValueKey('tv-hero-trailer-stub'),
            decoration: BoxDecoration(color: Colors.red),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('tv-hero-trailer-stub')), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    });
  });

  group('hero pieces', () {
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

    testWidgets('extras and episodes carry their words inside the card, like the phone', (tester) async {
      await _pump(tester, _fullMovie());
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(seconds: 1));
      final card = find.ancestor(of: find.text('Extra 0'), matching: find.byType(KTvExtraCard));
      expect(card, findsOneWidget);
      final cardBox = tester.getRect(card);
      final title = tester.getRect(find.text('Extra 0'));
      expect(cardBox.contains(title.center), isTrue);
    });
  });

  group('D-pad up / down', () {
    // Walks Down through every row (after moving along each one, so the rows
    // remember a far card), then Up back to Play. Each step must land on the
    // neighbouring row, never skip one and never lose focus.
    Future<void> walk(WidgetTester tester, List<String> rows) async {
      expect(_onPlay(), isTrue);
      final seen = <String>[];
      // Down.
      for (var i = 0; i < rows.length; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
        final label = _focusLabel() ?? 'none';
        seen.add(label);
        expect(label, startsWith(rows[i]), reason: 'down step ${i + 1}: $seen');
        for (var r = 0; r < 7; r++) {
          await _key(tester, LogicalKeyboardKey.arrowRight);
        }
        expect(_focusLabel(), startsWith(rows[i]), reason: 'right in ${rows[i]}');
      }
      // Up: the same rows in reverse, the card each row remembered.
      for (var i = rows.length - 2; i >= 0; i--) {
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(_focusLabel(), startsWith(rows[i]), reason: 'up to ${rows[i]}');
      }
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_onPlay() || _focusLabel()!.startsWith('actions'), isTrue, reason: 'up to the actions: ${_focusLabel()}');
      await tester.pumpAndSettle();
      expect(_pageOffset(tester), 0, reason: 'the hero is fully visible again');
      expect(tester.takeException(), isNull);
    }

    testWidgets('movie: Play -> every row -> back up to Play', (tester) async {
      await _pump(tester, _fullMovie());
      await walk(tester, ['more', 'extras', 'cast', 'hub:']);
    });

    testWidgets('movie with many rows: quick Up presses climb back to Play', (tester) async {
      await _pump(tester, _fullMovie(hubs: 6));
      for (var i = 0; i < 9; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), startsWith('hub:'));
      // Fast presses: a frame or two between them.
      for (var i = 0; i < 9; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
      expect(_onPlay(), isTrue, reason: 'at ${_focusLabel()}');
      expect(_pageOffset(tester), 0);
    });

    testWidgets('reduced motion (low-memory TVs): Up climbs back to Play and the page returns to the top', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _pump(tester, _fullMovie(hubs: 6));
      for (var i = 0; i < 9; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_pageOffset(tester), greaterThan(0));
      for (var i = 0; i < 9; i++) {
        await _key(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(_onPlay(), isTrue, reason: 'at ${_focusLabel()}');
      expect(_pageOffset(tester), 0);
    });

    testWidgets('movie: holding Up (key repeat) climbs back to the actions', (tester) async {
      await _pump(tester, _fullMovie(hubs: 6));
      for (var i = 0; i < 9; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(_onPlay(), isTrue, reason: 'at ${_focusLabel()}');
      expect(_pageOffset(tester), 0);
    });

    testWidgets('one press from Play reaches Back, and Down returns', (tester) async {
      await _pump(tester, _fullMovie());
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_onPlay(), isTrue);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), startsWith('back'));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_onPlay(), isTrue);
    });

    testWidgets('Up from the first lower row is never the Back button', (tester) async {
      await _pump(tester, _fullMovie());
      for (var i = 0; i < 3; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusLabel(), startsWith('cast'));
      for (var i = 0; i < 3; i++) {
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(_focusLabel(), isNot(startsWith('back')));
      }
      expect(_focusLabel(), startsWith('actions'));
    });

    testWidgets('a row remembers a far card across a round trip', (tester) async {
      await _pump(tester, _fullMovie());
      await _key(tester, LogicalKeyboardKey.arrowDown, 3); // cast
      for (var i = 0; i < 12; i++) {
        await _key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(_focusLabel(), 'cast[12]');
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'cast[12]');
    });

    testWidgets('series: Play -> season -> episodes -> cast -> back up to Play', (tester) async {
      await _pump(tester, _fullShow());
      await walk(tester, ['more', 'season', 'episodes', 'cast']);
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

  group('audit follow-ups', () {
    testWidgets('leaving the page mid-step does not touch its disposed controllers', (tester) async {
      await _pump(tester, _fullMovie(hubs: 6));
      for (var i = 0; i < 9; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      // An Up that has to bring the hero back (several frames), then the page goes away.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);
    });

    for (final scale in [1.0, 1.2, 1.5]) {
      testWidgets('cast and related captions fit their card at ${scale}x system text', (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: const Size(1920, 1080), textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KTvCastCard(
                      entry: const KTvCastEntry(name: 'Nombre Muy Largo De Actor', role: 'Comandante Aranda'),
                      client: null,
                      index: 0,
                      onSelect: () {},
                    ),
                    KTvRelatedCard(
                      item: testMediaItem(id: 'r1', title: 'Película', year: 2024),
                      client: null,
                      index: 0,
                      onSelect: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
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

    testWidgets('scrolling down into the rows cancels it', (tester) async {
      final calls = <Object?>[];
      await _holdArtwork(tester, (ready) => _autoDetail(calls: calls, ready: ready));
      await _key(tester, LogicalKeyboardKey.arrowDown, 3);
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });

    testWidgets('opening the synopsis panel cancels it', (tester) async {
      final calls = <Object?>[];
      await _holdArtwork(tester, (ready) => _autoDetail(calls: calls, ready: ready));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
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

      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_onPlay(), isFalse);
      expect(
        FocusManager.instance.primaryFocus!.context!.findAncestorWidgetOfExactType<KTvCircleButton>()!.key,
        const ValueKey('ktv-quality-button'),
      );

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
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      await _settleAutoPlay(tester);
      expect(calls, isEmpty);
    });
  });
}
