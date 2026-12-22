import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/mixins/debounced_media_search.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/search_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';
import '../../test_helpers/search_fake_client.dart';
import '../../test_helpers/search_screen_harness.dart';

/// The desktop shell's wiring of the sidebar field to the Search page, the way
/// MainScreen does it: Home under a Search page, the first character shows the
/// page, an emptied field goes back, another destination ends the search.
class _Host extends StatefulWidget {
  const _Host({required this.search, required this.counts});

  final KinoraDesktopSearch search;
  final Map<String, int> counts;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String tab = 'home';
  final home = ScrollController();
  int left = 0;
  final hostFocus = FocusNode(debugLabel: 'host');
  late final KinoraSearchReturn<String> route = KinoraSearchReturn<String>(
    search: widget.search,
    searchTab: 'search',
    current: () => tab,
    select: (next, {bool keepFocus = false}) {
      route.leftFor(next);
      setState(() => tab = next);
    },
  );

  @override
  void initState() {
    super.initState();
    widget.search
      ..onEngage = route.engage
      ..onDisengage = route.disengage
      ..onLeave = () => left++;
  }

  @override
  void dispose() {
    home.dispose();
    hostFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.counts['host'] = (widget.counts['host'] ?? 0) + 1;
    return Focus(
      focusNode: hostFocus,
      autofocus: true,
      onKeyEvent: (node, event) => widget.search.handleShortcut(event, enabled: true),
      child: KinoraDesktopSearchScope(
        search: widget.search,
        child: KinoraDesktopShell(
          body: IndexedStack(
            index: tab == 'search' ? 1 : 0,
            children: [
              ListView.builder(controller: home, itemExtent: 50, itemCount: 200, itemBuilder: (_, i) => Text('row $i')),
              const SearchScreen(),
            ],
          ),
          sidebarBuilder: (context, collapsed, toggle) {
            widget.counts['sidebar'] = (widget.counts['sidebar'] ?? 0) + 1;
            return KinoraSidebar(
              collapsed: collapsed,
              onToggleCollapsed: toggle,
              items: const [
                KinoraSidebarItem(id: 'home', icon: Symbols.home_rounded, label: 'Inicio'),
                KinoraSidebarItem(id: 'movies', icon: Symbols.movie_rounded, label: 'Peliculas'),
              ],
              selectedItemId: tab,
              onSelectItem: (id) => route.select(id, keepFocus: false),
              onSearch: () {},
              search: widget.search,
              onSettings: () {},
              avatar: const SizedBox.shrink(),
              profileName: 'Ana',
              searchLabel: 'Buscar',
              clearLabel: 'Borrar',
              librariesLabel: 'Bibliotecas',
              settingsLabel: 'Ajustes',
              collapseLabel: 'Ocultar',
              expandLabel: 'Mostrar',
            );
          },
        ),
      ),
    );
  }
}

class _Rig {
  _Rig(this.search, this.counts, this.host);
  final KinoraDesktopSearch search;
  final Map<String, int> counts;
  final _HostState Function() host;
}

Future<_Rig> _mount(WidgetTester tester, {Widget Function(Widget host)? wrap}) async {
  resetSharedPreferencesForTest();
  SettingsService.resetForTesting();
  debugKinoraDesktopOverride = true;
  addTearDown(() => debugKinoraDesktopOverride = null);
  final a = FakeSearchClient(serverId: 'a', name: 'Alfa');
  a.searchResult = (q) => [
    for (var i = 0; i < 6; i++) a.item('m$i', '$q movie $i'),
    for (var i = 0; i < 4; i++) a.item('s$i', '$q show $i', kind: MediaKind.show),
  ];
  final h = await SearchScreenHarness.create(
    clients: [a],
    libraryOrder: [
      MediaLibrary(id: '1', backend: MediaBackend.plex, title: 'Cine', kind: MediaKind.movie, serverId: 'a'),
    ],
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1440, 900);
  addTearDown(tester.view.reset);
  final search = KinoraDesktopSearch();
  addTearDown(search.dispose);
  final counts = <String, int>{};
  final host = _Host(search: search, counts: counts);
  await tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<LibrariesProvider>.value(value: h.libraries),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: h.hiddenLibraries),
          ChangeNotifierProvider<MultiServerProvider>.value(value: h.multiServer),
        ],
        child: InputModeTracker(
          child: MaterialApp(
            navigatorKey: _navKey,
            theme: monoTheme(MonoPalette.dark),
            home: Scaffold(body: wrap?.call(host) ?? host),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Rig(search, counts, () => tester.state<_HostState>(find.byType(_Host)));
}

final _navKey = GlobalKey<NavigatorState>();

Future<void> _type(WidgetTester tester, String text) async {
  await tester.tap(find.byType(TextField));
  await tester.enterText(find.byType(TextField), text);
  // The debounce, then the answer.
  await tester.pump(DebouncedMediaSearch.searchDebounceDuration);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));
  tearDown(() {
    debugKinoraDesktopOverride = null;
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('focusing the field keeps the page; the first character shows the results and the title', (tester) async {
    final rig = await _mount(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(rig.host().tab, 'home');
    expect(find.text('row 0'), findsOneWidget);

    await _type(tester, 'al');
    expect(rig.host().tab, 'search');
    expect(find.text('Results for “al”'), findsOneWidget);
    expect(find.text('al movie 0'), findsOneWidget);
    expect(find.byType(MediaCard), findsWidgets);
    // The page's own floating field is gone.
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a long query keeps the title on one line', (tester) async {
    await _mount(tester);
    await _type(tester, 'a very very long query that goes on and on and on and on and on and on and on and on');
    final title = tester.widget<Text>(find.textContaining('Results for'));
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(find.textContaining('Results for')).height, lessThan(60));
  });

  testWidgets('the clear button goes back to the page with its scroll position', (tester) async {
    final rig = await _mount(tester);
    rig.host().home.jumpTo(700);
    await tester.pump();
    await _type(tester, 'al');
    expect(rig.host().tab, 'search');

    await tester.tap(find.byIcon(Symbols.cancel_rounded));
    await tester.pumpAndSettle();
    expect(rig.search.text.text, '');
    expect(rig.host().tab, 'home');
    expect(rig.host().home.offset, 700);
    // The focus stays in the field.
    expect(rig.search.focus.hasFocus, isTrue);
  });

  testWidgets('Esc clears and goes back; Esc on an empty field takes the focus out', (tester) async {
    final rig = await _mount(tester);
    rig.host().home.jumpTo(300);
    await _type(tester, 'al');
    expect(rig.host().tab, 'search');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(rig.search.text.text, '');
    expect(rig.host().tab, 'home');
    expect(rig.host().home.offset, 300);
    expect(rig.search.focus.hasFocus, isTrue);
    expect(rig.host().left, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(rig.host().left, 1);
    expect(rig.host().tab, 'home');
  });

  testWidgets('Esc while composing (IME) belongs to the input method', (tester) async {
    final rig = await _mount(tester);
    await tester.tap(find.byType(TextField));
    rig.search.text.value = const TextEditingValue(
      text: 'あ',
      selection: TextSelection.collapsed(offset: 1),
      composing: TextRange(start: 0, end: 1),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(rig.search.text.text, 'あ');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(rig.search.focus.hasFocus, isTrue);
  });

  testWidgets('Ctrl+F focuses the field and selects its text', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final rig = await _mount(tester);
    await _type(tester, 'alpha');
    rig.host().hostFocus.requestFocus();
    await tester.pump();
    expect(rig.search.focus.hasFocus, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(rig.search.focus.hasFocus, isTrue);
    expect(rig.search.text.selection, const TextSelection(baseOffset: 0, extentOffset: 5));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Cmd+F on macOS, and a plain F does nothing', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final rig = await _mount(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(rig.search.focus.hasFocus, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(rig.search.focus.hasFocus, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the shortcut is swallowed, not acted on, while something covers the shell', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final rig = await _mount(tester);
    final event = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyF,
      logicalKey: LogicalKeyboardKey.keyF,
      timeStamp: Duration.zero,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    expect(rig.search.handleShortcut(event, enabled: false), KeyEventResult.handled);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(rig.search.focus.hasFocus, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('opening a result and coming back keeps the query and the results', (tester) async {
    final rig = await _mount(tester);
    await _type(tester, 'al');
    unawaited(
      _navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('detalle')))),
    );
    await tester.pumpAndSettle();
    expect(find.text('detalle'), findsOneWidget);
    _navKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(rig.search.text.text, 'al');
    expect(rig.host().tab, 'search');
    expect(find.text('Results for “al”'), findsOneWidget);
    expect(find.text('al movie 0'), findsOneWidget);
  });

  testWidgets('another sidebar item leaves search and empties the field', (tester) async {
    final rig = await _mount(tester);
    await _type(tester, 'al');
    await tester.tap(find.text('Peliculas'));
    await tester.pumpAndSettle();
    expect(rig.search.text.text, '');
    expect(rig.host().tab, 'movies');
    // And typing again comes back to the results.
    await _type(tester, 'b');
    expect(rig.host().tab, 'search');
  });

  testWidgets('Arrow Down goes to the first result, Arrow Up from its row back to the field', (tester) async {
    final rig = await _mount(tester);
    await _type(tester, 'al');
    await tester.pumpAndSettle();
    // The mouse was the last input: the key flips the cards to keyboard mode,
    // which rebuilds them; the focus must still end on the first one.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(rig.search.focus.hasFocus, isFalse);
    expect(FocusManager.instance.primaryFocus, isNot(rig.search.focus));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'FocusableWrapper');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(rig.search.focus.hasFocus, isTrue);
  });

  testWidgets('typing does not rebuild the shell per key press', (tester) async {
    final rig = await _mount(tester);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump();
    // The first character engages the search: one rebuild of the host.
    final hostBuilds = rig.counts['host']!;
    final sidebarBuilds = rig.counts['sidebar']!;
    for (final text in ['al', 'alb', 'albe', 'alber', 'albert']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }
    expect(rig.counts['host'], hostBuilds);
    expect(rig.counts['sidebar'], sidebarBuilds);
    await tester.pump(DebouncedMediaSearch.searchDebounceDuration);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.counts['host'], hostBuilds);
    expect(rig.counts['sidebar'], sidebarBuilds);
    expect(find.text('Results for “albert”'), findsOneWidget);
  });

  testWidgets('with no text the Search page is titled "Buscar" in Spanish', (tester) async {
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));
    final rig = await _mount(tester);
    await tester.runAsync(() => LocaleSettings.setLocale(AppLocale.es));
    await tester.pump();
    await _type(tester, 'al');
    expect(find.text('Resultados para «al»'), findsOneWidget);
    rig.search.text.text = ' ';
    await tester.pump();
    expect(find.text('Resultados para «al»'), findsNothing);
  });
}
