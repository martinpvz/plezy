import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/home/top10.dart';
import 'package:plezy/kinora/tv/home/tv_hero.dart';
import 'package:plezy/kinora/tv/home/tv_home.dart';
import 'package:plezy/kinora/tv/home/tv_home_follow.dart';
import 'package:plezy/kinora/tv/home/tv_home_info.dart';
import 'package:plezy/kinora/tv/home/tv_rows.dart';
import 'package:plezy/kinora/tv/tv_chrome.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/tv/tv_top_bar.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

final DateTime _now = DateTime(2026, 6, 20, 12);
int _secondsAgo(Duration d) => _now.subtract(d).millisecondsSinceEpoch ~/ 1000;

MediaItem _item(String id, {int? addedAt, String? summary, MediaKind kind = MediaKind.movie, int? durationMs}) =>
    testMediaItem(
      id: id,
      title: id,
      serverId: 's1',
      kind: kind,
      year: 2024,
      addedAt: addedAt,
      summary: summary,
      durationMs: durationMs,
    );

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    KTvChrome.reset();
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    KTvChrome.reset();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('KTvHomeInfo', () {
    test('recently added means the last 14 days, from addedAt in seconds', () {
      expect(KTvHomeInfo.isRecentlyAdded(_item('a', addedAt: _secondsAgo(const Duration(days: 3))), now: _now), isTrue);
      expect(
        KTvHomeInfo.isRecentlyAdded(_item('a', addedAt: _secondsAgo(const Duration(days: 20))), now: _now),
        isFalse,
      );
      expect(KTvHomeInfo.isRecentlyAdded(_item('a'), now: _now), isFalse, reason: 'no date, no claim');
    });

    test('rank: a Top 10 title, or the series of an episode in it; else none', () {
      final top = [_item('x'), _item('y')];
      expect(KTvHomeInfo.rankIn(_item('y'), top), 2);
      expect(KTvHomeInfo.rankIn(_item('z'), top), isNull);
      final episode = testMediaItem(id: 'e1', kind: MediaKind.episode, serverId: 's1', grandparentId: 'x');
      expect(KTvHomeInfo.rankIn(episode, top), 1);
    });

    test('tags are only what is true: new, then the rank', () {
      final fresh = _item('a', addedAt: _secondsAgo(const Duration(days: 1)));
      expect(KTvHomeInfo.tagsFor(fresh, rank: 2, now: _now).map((tag) => tag.label), [
        t.tvHome.tagNew,
        t.tvHome.tagRank(rank: '2'),
      ]);
      expect(KTvHomeInfo.tagsFor(_item('b'), now: _now), isEmpty);
      expect(KTvHomeInfo.highlightFor(fresh, now: _now), t.tvHome.tagNew);
      final started = fresh.copyWith(durationMs: 100 * 60000, viewOffsetMs: 55 * 60000);
      expect(KTvHomeInfo.highlightFor(started, now: _now), t.tvHome.timeLeft(time: t.tvHome.minutes(minutes: '45')));
      expect(KTvHomeInfo.highlightFor(_item('b'), now: _now), isNull);
    });

    test('continue caption: episode line with what is left, movie with what is left', () {
      final episode = testMediaItem(
        id: 'e',
        kind: MediaKind.episode,
        title: 'Piloto',
        grandparentTitle: 'Marea Alta',
        parentIndex: 1,
        index: 3,
        durationMs: 45 * 60000,
        viewOffsetMs: 24 * 60000,
      );
      expect(
        KTvHomeInfo.continueCaption(episode),
        '${t.tvHome.episodeShort(season: '1', episode: '3')} · ${t.tvHome.timeLeft(time: t.tvHome.minutes(minutes: '21'))}',
      );

      final movie = _item('m', durationMs: 108 * 60000).copyWith(viewOffsetMs: 60 * 60000);
      expect(KTvHomeInfo.continueCaption(movie), t.tvHome.timeLeft(time: t.tvHome.minutes(minutes: '48')));

      final long = _item('l', durationMs: 200 * 60000).copyWith(viewOffsetMs: 135 * 60000);
      expect(
        KTvHomeInfo.continueCaption(long),
        t.tvHome.timeLeft(
          time: t.tvHome.hoursMinutes(hours: '1', minutes: '5'),
        ),
      );
    });
  });

  group('card labels and captions', () {
    test('one label at most, and none on what already carries a bar, a check or a count', () {
      final added = _secondsAgo(const Duration(days: 2));
      final movie = _item('m', addedAt: added, durationMs: 100 * 60000);
      final episode = testMediaItem(id: 'e', kind: MediaKind.episode, serverId: 's1').copyWith(addedAt: added);
      final show = testMediaItem(id: 's', kind: MediaKind.show, serverId: 's1').copyWith(addedAt: added);
      expect(KTvHomeInfo.cardLabelFor(movie, now: _now), t.tvHome.tagNew);
      expect(KTvHomeInfo.cardLabelFor(movie, short: true, now: _now), t.tvHome.tagNewShort);
      expect(KTvHomeInfo.cardLabelFor(episode, now: _now), t.tvHome.tagNewEpisode);
      expect(KTvHomeInfo.cardLabelFor(show, now: _now), isNull);
      expect(KTvHomeInfo.cardLabelFor(movie.copyWith(viewOffsetMs: 20 * 60000), now: _now), isNull);
      expect(KTvHomeInfo.cardLabelFor(movie.copyWith(viewCount: 1), now: _now), isNull);
      expect(KTvHomeInfo.cardLabelFor(_item('old'), now: _now), isNull);
    });

    test('a wide card of any other row says which episode it is', () {
      final episode = testMediaItem(
        id: 'e',
        kind: MediaKind.episode,
        title: 'El dique',
        grandparentTitle: 'Marea Alta',
        parentIndex: 2,
        index: 5,
      );
      expect(KTvHomeInfo.wideCaption(episode), '${t.tvHome.episodeShort(season: '2', episode: '5')} · El dique');
      expect(KTvHomeInfo.wideCaption(_item('m')), isNull);
    });

    test('a row of recent additions needs no "new" on its cards', () {
      MediaHub hub(String id) => MediaHub(id: id, identifier: id, title: 'x', type: 'movie', items: const [], size: 0);
      expect(KTvHomeInfo.isRecentHub(hub('movie.recentlyadded.1')), isTrue);
      expect(KTvHomeInfo.isRecentHub(hub('home.movies.recent')), isTrue);
      expect(KTvHomeInfo.isRecentHub(hub('movie.genre.4')), isFalse);
    });
  });

  group('KTvTopBar growth', () {
    Future<void> pumpBar(WidgetTester tester) async {
      tvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvCanvas(
              child: Align(
                alignment: Alignment.topCenter,
                child: KTvTopBar(
                  items: const [
                    KTvBarItem(id: 'discover', label: 'Inicio'),
                    KTvBarItem(id: 'movies', label: 'Películas'),
                  ],
                  selectedId: 'discover',
                  onSelect: (_) {},
                  avatar: const ColoredBox(color: Colors.blueGrey),
                  onAvatarSelect: () {},
                  onDown: () {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    double scale(WidgetTester tester) =>
        tester.widget<AnimatedScale>(find.byKey(const ValueKey('ktv-bar-capsule'))).scale;

    testWidgets('grows about 15 % with focus on the bar and returns when focus leaves', (tester) async {
      await pumpBar(tester);
      final state = tester.state<KTvTopBarState>(find.byType(KTvTopBar));
      expect(scale(tester), 1);
      expect(KTvChrome.barFocused.value, isFalse);

      state.focusSelected();
      await tester.pumpAndSettle();
      expect(state.grown, isTrue);
      expect(scale(tester), closeTo(1.15, 1e-9));
      expect(KTvChrome.barFocused.value, isTrue);
      expect(find.byType(BackdropFilter), findsNothing);

      // The focused pill is solid white with black text.
      final text = tester.widget<Text>(find.text('Inicio'));
      expect(text.style!.color, const Color(0xFF000000));
      final pill = tester.widget<DecoratedBox>(
        find.ancestor(of: find.text('Inicio'), matching: find.byType(DecoratedBox)).first,
      );
      expect((pill.decoration as BoxDecoration).color, const Color(0xFFFFFFFF));

      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(scale(tester), 1);
      expect(KTvChrome.barFocused.value, isFalse);
    });

    testWidgets('slides away (all but the logo) while the rows have focus', (tester) async {
      await pumpBar(tester);
      KTvChrome.barAway.value = true;
      await tester.pumpAndSettle();
      final away = tester.widget<AnimatedOpacity>(
        find.ancestor(of: find.byKey(const ValueKey('ktv-bar-capsule')), matching: find.byType(AnimatedOpacity)).first,
      );
      expect(away.opacity, 0);
      KTvChrome.barAway.value = false;
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AnimatedOpacity>(
              find
                  .ancestor(of: find.byKey(const ValueKey('ktv-bar-capsule')), matching: find.byType(AnimatedOpacity))
                  .first,
            )
            .opacity,
        1,
      );
    });
  });

  group('KinoraTvHome redesign', () {
    late KTop10Controller top10;

    Future<void> pumpHome(WidgetTester tester, {required List<MediaItem> onDeck, List<MediaHub>? hubs}) async {
      tvScreen(tester);
      top10 = KTop10Controller(fetch: () async => (items: [for (var i = 0; i < 5; i++) _item('Top$i')], recent: true));
      addTearDown(top10.dispose);
      await top10.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: KTvCanvas(
              child: KinoraTvHome(
                onDeck: onDeck,
                hubs:
                    hubs ??
                    [
                      MediaHub(id: 'h1', title: 'Recientes', type: 'movie', items: [_item('Rec0')], size: 1),
                    ],
                top10: top10,
                clientFor: (_) => null,
                onOpen: (_) {},
                onPlay: (_) {},
                onFocusTopBar: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    KinoraTvHomeState home(WidgetTester tester) => tester.state<KinoraTvHomeState>(find.byType(KinoraTvHome));

    Finder inHeader(String text) => find.descendant(of: find.byType(KTvFollowHeader), matching: find.text(text));

    double opacityOf(WidgetTester tester, Finder child) =>
        tester.widget<AnimatedOpacity>(find.ancestor(of: child, matching: find.byType(AnimatedOpacity)).first).opacity;

    testWidgets('the hero is left-aligned with a 2-line synopsis, what is new, meta and the Play and info buttons', (
      tester,
    ) async {
      final fresh = _item(
        'Top1',
        addedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 86400,
        summary: 'Una sinopsis larga que no cabe en dos renglones. ' * 8,
        durationMs: 128 * 60000,
      );
      await pumpHome(tester, onDeck: [fresh, _item('Hero1')]);
      // Under the title, and on the card of the row below.
      expect(find.descendant(of: find.byType(KTvHeroPage), matching: find.text(t.tvHome.tagNew)), findsOneWidget);
      expect(find.text('Top1'), findsWidgets);
      expect(find.text(t.common.play), findsOneWidget);
      expect(find.text(t.tvHome.moreInfo), findsOneWidget);
      // Left-aligned: the title starts at the page padding, not the middle.
      expect(tester.getTopLeft(find.text(t.common.play)).dx, lessThan(KTv.designWidth / 2));
      final synopsis = tester.widget<Text>(find.textContaining('Una sinopsis'));
      expect(synopsis.maxLines, 2);
      // No watchlist action in the app for library items: no "+" button.
      expect(find.byTooltip('Mi lista'), findsNothing);
    });

    testWidgets('with the bar focused the buttons fade out and tags from real data come in', (tester) async {
      final fresh = _item('Top1', addedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 86400);
      await pumpHome(tester, onDeck: [fresh, _item('Hero1')]);
      final rank = find.text(t.tvHome.tagRank(rank: '2'));
      expect(opacityOf(tester, find.text(t.common.play)), 1);
      expect(opacityOf(tester, rank), 0);

      KTvChrome.barFocused.value = true;
      await tester.pumpAndSettle();
      expect(opacityOf(tester, find.text(t.common.play)), 0);
      expect(opacityOf(tester, rank), 1);
      // What the line under the title says is not repeated as a tag.
      expect(find.descendant(of: find.byType(KTvHeroPage), matching: find.text(t.tvHome.tagNew)), findsOneWidget);

      KTvChrome.barFocused.value = false;
      await tester.pumpAndSettle();
      expect(opacityOf(tester, find.text(t.common.play)), 1);
    });

    testWidgets('a title that is neither new nor ranked gets no tags', (tester) async {
      await pumpHome(tester, onDeck: [_item('Hero0')]);
      KTvChrome.barFocused.value = true;
      await tester.pumpAndSettle();
      expect(find.text(t.tvHome.tagNew), findsNothing);
      expect(find.textContaining('Hero0'), findsWidgets);
      expect(
        opacityOf(tester, find.text(t.common.play)),
        1,
        reason: 'nothing to show in their place: the buttons stay',
      );
    });

    testWidgets('rows state: the header follows the focused card (debounced), the bar slides away', (tester) async {
      await pumpHome(
        tester,
        onDeck: [
          _item('Hero0', summary: 'Resumen cero'),
          _item('Hero1', summary: 'Resumen uno'),
        ],
      );
      home(tester).focusInitial();
      await tester.pump();
      expect(home(tester).followed, isNull);
      expect(KTvChrome.barAway.value, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'continue_watching[0]');
      expect(KTvChrome.barAway.value, isTrue);
      expect(home(tester).followed?.id, 'Hero0');
      expect(inHeader('Resumen cero'), findsOneWidget);

      // Next card: the header waits for focus to rest.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      expect(home(tester).followed?.id, 'Hero0');
      await tester.pump(KinoraTvHomeState.followDebounce);
      await tester.pumpAndSettle();
      expect(home(tester).followed?.id, 'Hero1');
      expect(inHeader('Resumen uno'), findsOneWidget);
      expect(inHeader('Resumen cero'), findsNothing);

      // Down to the Top 10 follows its cards.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(KinoraTvHomeState.followDebounce);
      await tester.pumpAndSettle();
      expect(home(tester).followed?.id, 'Top0');

      // Back to the hero: bar back, nothing followed.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'ktv-home-hero');
      expect(KTvChrome.barAway.value, isFalse);
      expect(home(tester).followed, isNull);
    });

    testWidgets('holding the D-pad does not follow every card: only the one focus rests on', (tester) async {
      await pumpHome(tester, onDeck: [for (var i = 0; i < 6; i++) _item('Hero$i')]);
      home(tester).focusInitial();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final seen = <String?>[];
      home(tester); // state is stable
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 60));
        seen.add(home(tester).followed?.id);
      }
      expect(seen.toSet(), {'Hero0'}, reason: 'rapid moves never reached the debounce');
      await tester.pump(KinoraTvHomeState.followDebounce);
      expect(home(tester).followed?.id, 'Hero4');
    });

    testWidgets(
      'Continue Watching cards: progress inside, title and what is left under, nothing drawn over the others',
      (tester) async {
        final started = _item('Hero0', durationMs: 108 * 60000).copyWith(viewOffsetMs: 60 * 60000);
        await pumpHome(tester, onDeck: [started, _item('Hero1')]);
        expect(find.text('Hero0'), findsWidgets);
        final left = find.text(t.tvHome.timeLeft(time: t.tvHome.minutes(minutes: '48')));
        expect(find.descendant(of: find.byType(KTvHeroPage), matching: left), findsOneWidget);
        expect(find.descendant(of: find.byType(KTvCardRow), matching: left), findsOneWidget);

        Finder dim() => find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == const Color(0x40000000),
        );
        home(tester).focusInitial();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(dim(), findsNothing, reason: 'the row titles tell the active row, no card is dimmed');
      },
    );

    testWidgets('follow backdrop is one baked bitmap: no masks, blurs or fades', (tester) async {
      await pumpHome(tester, onDeck: [_item('Hero0', summary: 'Resumen')]);
      home(tester).focusInitial();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(KinoraTvHomeState.followDebounce);
      for (var i = 0; i < 3; i++) {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      }
      await tester.pump();
      final inside = find.descendant(of: find.byType(KTvFollowBackdrop), matching: find.byType(RawImage));
      expect(inside, findsOneWidget, reason: 'once baked the backdrop paints a single RawImage');
      for (final type in [ShaderMask, BackdropFilter, ImageFiltered, FadeTransition]) {
        expect(find.descendant(of: find.byType(KTvFollowBackdrop), matching: find.byType(type)), findsNothing);
      }
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      expect(find.byType(ImageFiltered, skipOffstage: false), findsNothing);
    });

    testWidgets('seasonal collection participates in follow-focus and keeps top bar hidden', (tester) async {
      final seasonal = MediaHub(
        id: 'xmas',
        title: 'Especial de Navidad',
        type: 'movie',
        items: [
          _item('Xmas0', summary: 'Navidad cero'),
          _item('Xmas1', summary: 'Navidad uno'),
        ],
        size: 12,
      );
      await pumpHome(tester, onDeck: [_item('Hero0')], hubs: [seasonal]);
      home(tester).focusInitial();
      await tester.pump();

      // Arrow down: Continue Watching -> Top 10 -> Seasonal Featured Collection.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(KinoraTvHomeState.followDebounce);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(KinoraTvHomeState.followDebounce);
      await tester.pumpAndSettle();

      expect(find.text(t.kinoraHome.featuredCollection.toUpperCase()), findsOneWidget);
      expect(home(tester).followed?.id, 'Xmas0');
      expect(inHeader('Navidad cero'), findsOneWidget);
      expect(KTvChrome.barAway.value, isTrue);
    });
  });
}
