import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/catalog/tv_catalog_data.dart';
import 'package:plezy/kinora/tv/catalog/tv_catalog_detail.dart';
import 'package:plezy/kinora/tv/catalog/tv_catalog_info.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_parts.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_widgets.dart';
import 'package:plezy/kinora/tv/tv_button.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart' show KTvCanvas;
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

const _item = CatalogItem(
  source: CatalogSourceId.trakt,
  kind: MediaKind.movie,
  title: 'El faro de Cabo Norte',
  ids: CatalogItemIds(tmdb: 13),
);

const _long =
    'Una sinopsis muy larga que no cabe en dos lineas. Una sinopsis muy larga que no cabe en dos lineas. '
    'Una sinopsis muy larga que no cabe en dos lineas. Una sinopsis muy larga que no cabe en dos lineas. '
    'Una sinopsis muy larga que no cabe en dos lineas. Una sinopsis muy larga que no cabe en dos lineas. '
    'Una sinopsis muy larga que no cabe en dos lineas. Una sinopsis muy larga que no cabe en dos lineas.';

const _related = CatalogItem(
  source: CatalogSourceId.trakt,
  kind: MediaKind.movie,
  title: 'El faro 2',
  year: 2027,
  ids: CatalogItemIds(tmdb: 300),
);

KTvCatalogData _data({
  List<Object?>? calls,
  bool trailer = true,
  bool request = true,
  bool watchlist = true,
  int copies = 0,
  String title = 'El faro de Cabo Norte',
  String? synopsis = 'Una tormenta aísla el faro.',
  bool rich = false,
}) {
  return KTvCatalogData(
    item: _item,
    title: title,
    metaParts: const ['Película', 'Drama', '2025', '2 h 8 min'],
    contentRating: 'PG-13',
    score: '7,8',
    synopsis: synopsis,
    note: copies > 0 ? t.tvCatalog.inLibrary : t.explore.notInLibrary,
    copies: [
      for (var i = 0; i < copies; i++)
        KTvCatalogCopy(title: 'Biblioteca $i', details: '4K', onOpen: () => calls?.add('copy$i')),
    ],
    copiesTitle: t.explore.inTheseLibraries,
    openCopyLabel: t.tvCatalog.openInLibrary,
    onTrailer: trailer ? () => calls?.add('trailer') : null,
    trailerLabel: t.explore.detail.watchTrailer,
    onRequest: request ? () => calls?.add('request') : null,
    requestLabel: t.tvCatalog.requestButton,
    watchlist: watchlist
        ? KTvDetailAction(
            icon: Symbols.bookmark_add_rounded,
            label: t.explore.addToWatchlist,
            onSelect: () => calls?.add('watchlist'),
          )
        : null,
    tagline: rich ? 'Hay luces que no deberían encenderse.' : null,
    background: rich ? 'Antecedentes del rodaje.' : null,
    facts: rich ? const [KTvCatalogFact('Estudios', 'Faro Films')] : const [],
    crew: rich ? const [KTvCatalogFact('Dirección', 'Lucía Aranda')] : const [],
    directors: rich ? const ['Lucía Aranda'] : const [],
    chips: rich ? const [KTvCatalogChip('Pendiente de aprobación')] : const [],
    ratings: rich ? const [KTvCatalogChip('7.8 (12 mil votos)', icon: Symbols.star_rounded)] : const [],
    recommenders: rich ? const [KTvCatalogRecommender('Recomendada por Ana', 'Para ver de noche.')] : const [],
    tags: rich ? const [KTvCatalogChip('Faro')] : const [],
    onRevealSpoilers: rich ? () => calls?.add('reveal') : null,
    links: rich ? const [KTvCatalogLink(label: 'Ver en Filmin', url: 'https://filmin.example')] : const [],
    onOpenLink: (url) => calls?.add(url),
    cast: rich ? const [KTvCastEntry(name: 'Inés Calderón', role: 'Marina')] : const [],
    castTitle: t.explore.cast,
    relations: rich ? const [KTvCatalogRelation(label: 'Secuela', item: _related)] : const [],
    related: rich ? const [_related] : const [],
    onOpenItem: (item) => calls?.add(item.title),
  );
}

Future<void> _pump(
  WidgetTester tester,
  KTvCatalogData data, {
  double textScale = 1,
  Size size = const Size(1920, 1080),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TranslationProvider(
      child: InputModeTracker(
        child: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: Scaffold(
              body: KTvCanvas(child: KTvCatalogDetail(data: data)),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// The key of the page button that has focus (its widget's key), or null.
Key? _focusedButton() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  final label = context.findAncestorWidgetOfExactType<KTvButton>();
  if (label != null) return label.key;
  return context.findAncestorWidgetOfExactType<KTvIconButton>()?.key;
}

const _trailerKey = ValueKey('ktv-catalog-trailer-button');
const _requestKey = ValueKey('ktv-catalog-request-button');
const _watchlistKey = ValueKey('ktv-catalog-watchlist-button');
const _infoKey = ValueKey('ktv-catalog-info-button');
const _libraryKey = ValueKey('ktv-catalog-library-button');

void main() {
  setUp(() async {
    KTvKeyRepeat.reset();
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    await LocaleSettings.setLocale(AppLocale.es);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() async {
    await LocaleSettings.setLocale(AppLocale.en);
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  group('the page', () {
    testWidgets('is one screen with the title, meta line, synopsis, note and buttons, and no scrolling', (
      tester,
    ) async {
      await _pump(tester, _data());
      expect(find.text('El faro de Cabo Norte'), findsOneWidget);
      expect(find.text('Una tormenta aísla el faro.'), findsOneWidget);
      expect(find.text('No está en tu biblioteca'), findsOneWidget);
      expect(find.byIcon(Symbols.star_rounded), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(Opacity), findsNothing);
      // The meta line: type, genre, year, duration and the certificate, bullets between.
      final meta = tester.widget<Text>(find.textContaining('Película'));
      expect(meta.textSpan!.toPlainText(), contains('Película'));
      expect(meta.textSpan!.toPlainText(), contains('PG-13'));
      expect(meta.textSpan!.toPlainText(), endsWith('7,8'), reason: 'decimal comma in Spanish');
      expect(tester.takeException(), isNull);
    });

    testWidgets('focus starts on "Ver tráiler" and walks trailer, request, watchlist, info', (tester) async {
      await _pump(tester, _data());
      expect(_focusedButton(), _trailerKey);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedButton(), _requestKey);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedButton(), _watchlistKey);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedButton(), _infoKey);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedButton(), _infoKey, reason: 'the row ends at Más información');
      await _key(tester, LogicalKeyboardKey.arrowLeft, 3);
      expect(_focusedButton(), _trailerKey);
    });

    testWidgets('each button runs its action', (tester) async {
      final calls = <Object?>[];
      await _pump(tester, _data(calls: calls));
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      expect(calls, ['trailer', 'request', 'watchlist']);
    });

    testWidgets('without a trailer the first button is Pedir', (tester) async {
      await _pump(tester, _data(trailer: false));
      expect(find.byKey(_trailerKey), findsNothing);
      expect(_focusedButton(), _requestKey);
    });

    testWidgets('without permission to request there is no Pedir', (tester) async {
      await _pump(tester, _data(request: false));
      expect(find.byKey(_requestKey), findsNothing);
      expect(find.text(t.tvCatalog.requestButton), findsNothing);
      expect(_focusedButton(), _trailerKey);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedButton(), _watchlistKey);
    });

    testWidgets('with neither, the watchlist is first and Más información is always there', (tester) async {
      await _pump(tester, _data(trailer: false, request: false));
      expect(_focusedButton(), _watchlistKey);
      await _pump(tester, _data(trailer: false, request: false, watchlist: false));
      await tester.pump();
      expect(find.byKey(_infoKey), findsOneWidget);
      expect(find.byKey(_watchlistKey), findsNothing);
    });

    testWidgets('only the focused control is solid white', (tester) async {
      await _pump(tester, _data());
      Color? fillOf(Key key) {
        final decorated = find.descendant(of: find.byKey(key), matching: find.byType(Container));
        for (final container in tester.widgetList<Container>(decorated)) {
          final decoration = container.decoration;
          if (decoration is BoxDecoration && decoration.color != null) return decoration.color;
        }
        return null;
      }

      expect(fillOf(_trailerKey), const Color(0xFFFFFFFF), reason: 'focused');
      expect(fillOf(_requestKey), const Color(0x33FFFFFF), reason: '20 % white at rest');
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(fillOf(_trailerKey), const Color(0x33FFFFFF));
      expect(fillOf(_requestKey), const Color(0xFFFFFFFF));
    });

    testWidgets('a library copy is the first button; one copy opens at once', (tester) async {
      final calls = <Object?>[];
      await _pump(tester, _data(calls: calls, copies: 1));
      expect(_focusedButton(), _libraryKey);
      expect(find.text('Está en tu biblioteca'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.select);
      expect(calls, ['copy0']);
    });

    testWidgets('several copies open a side panel with a row each', (tester) async {
      final calls = <Object?>[];
      await _pump(tester, _data(calls: calls, copies: 2));
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      expect(find.text('Biblioteca 0'), findsOneWidget);
      expect(find.text('Biblioteca 1'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(calls, ['copy1']);
      expect(find.byType(KTvPanelScaffold), findsNothing);
      expect(_focusedButton(), _libraryKey, reason: 'focus comes back to the button');
    });

    testWidgets('a button that arrives in front of the focus takes it while the viewer has not moved', (tester) async {
      await _pump(tester, _data(trailer: false, request: false));
      expect(_focusedButton(), _watchlistKey);
      await tester.pumpWidget(
        TranslationProvider(
          child: InputModeTracker(
            child: MaterialApp(
              theme: ThemeData(brightness: Brightness.dark),
              home: Scaffold(
                body: KTvCanvas(child: KTvCatalogDetail(data: _data(request: false))),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(_focusedButton(), _trailerKey);
    });

    for (final (name, size) in [('1920x1080', const Size(1920, 1080)), ('1280x720', const Size(1280, 720))]) {
      testWidgets('a long title and synopsis at text scale 1.3 on $name fit without overflow', (tester) async {
        await _pump(
          tester,
          _data(
            title:
                'El extraordinario y larguísimo caso de la guardiana del faro de Cabo Norte y los barcos que nunca existieron',
            synopsis: _long,
            copies: 2,
          ),
          textScale: 1.3,
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(tester.widget<Text>(find.text(_long)).maxLines, 2);
        // Everything sits on the screen.
        final bottom = tester.getBottomLeft(find.byKey(_infoKey)).dy;
        expect(bottom, lessThanOrEqualTo(size.height));
      });
    }
  });

  group('Más información', () {
    Future<void> openInfo(WidgetTester tester, KTvCatalogData data) async {
      await _pump(tester, data);
      await _key(tester, LogicalKeyboardKey.arrowRight, 3);
      expect(_focusedButton(), _infoKey);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    testWidgets('opens the info screen with the synopsis; Back returns to the button', (tester) async {
      await openInfo(tester, _data(synopsis: _long));
      expect(find.byType(KTvCatalogInfoScreen), findsOneWidget);
      expect(find.byType(KTvCatalogDetail), findsNothing, reason: 'an opaque screen: the page is not painted');
      expect(find.text(_long), findsOneWidget, reason: 'the whole synopsis');
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvCatalogInfoScreen), findsNothing);
      expect(_focusedButton(), _infoKey);
    });

    testWidgets('a title with nothing more offers only Más info', (tester) async {
      await openInfo(tester, _data());
      expect(find.text(t.tvDetail.tabInfo), findsOneWidget);
      expect(find.text(t.tvCatalog.tabDetails), findsNothing);
      expect(find.text(t.tvCatalog.tabLinks), findsNothing);
      expect(find.text(t.explore.cast), findsNothing);
    });

    testWidgets('every tab is there when the page has the data, with its contents', (tester) async {
      await openInfo(tester, _data(rich: true));
      // Más info: tagline, synopsis, director, cast names and certificate.
      expect(find.text('Hay luces que no deberían encenderse.'), findsOneWidget);
      expect(find.text('Una tormenta aísla el faro.'), findsOneWidget);
      expect(find.text('Lucía Aranda'), findsOneWidget);
      expect(find.text('PG-13'), findsWidgets);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Estudios'), findsOneWidget);
      expect(find.text('Faro Films'), findsOneWidget);
      expect(find.text('Dirección'), findsOneWidget);
      expect(find.text('Antecedentes del rodaje.'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('7.8 (12 mil votos)'), findsOneWidget);
      expect(find.text('Pendiente de aprobación'), findsOneWidget);
      expect(find.text('Recomendada por Ana'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Faro'), findsOneWidget);
      expect(find.text('Ver en Filmin'), findsOneWidget);
      expect(find.text(t.explore.detail.revealSpoilerTags), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Inés Calderón'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Secuela'), findsOneWidget);
      expect(find.textContaining('El faro 2'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.textContaining('El faro 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the links tab: the spoiler button and the links run their actions', (tester) async {
      final calls = <Object?>[];
      await openInfo(tester, _data(rich: true, calls: calls));
      await _key(tester, LogicalKeyboardKey.arrowRight, 3);
      expect(find.text('Ver en Filmin'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      expect(calls, ['reveal', 'https://filmin.example']);
    });

    testWidgets('a related title opens from the poster row', (tester) async {
      final calls = <Object?>[];
      await openInfo(tester, _data(rich: true, calls: calls));
      await _key(tester, LogicalKeyboardKey.arrowRight, 5);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      expect(calls, ['El faro 2']);
    });

    testWidgets('a cut background opens whole in a side panel', (tester) async {
      final long = 'Antecedentes. ' * 80;
      final data = _data(rich: true);
      await _pump(
        tester,
        KTvCatalogData(
          item: _item,
          title: 'T',
          background: long,
          facts: const [KTvCatalogFact('Estudios', 'Faro Films')],
          castTitle: 'Reparto',
        ),
      );
      expect(data.title, isNotEmpty);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
    });
  });
}
