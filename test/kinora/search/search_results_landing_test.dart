import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/search/search_result_sections.dart';
import 'package:plezy/kinora/shell/kinora_shell.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/search_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/mixins/debounced_media_search.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/skeleton_media_card.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/frame_audit.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/search_fake_client.dart';
import '../../test_helpers/search_screen_harness.dart';

const _size = Size(384, 832); // S25 Ultra logical at default zoom
const _items = [
  KinoraTabItem(icon: Symbols.home_rounded, label: 'Home'),
  KinoraTabItem(icon: Symbols.movie_rounded, label: 'Movies'),
  KinoraTabItem(icon: Symbols.tv_gen_rounded, label: 'Shows'),
  KinoraTabItem(icon: Symbols.live_tv_rounded, label: 'TV'),
];

class _App extends StatefulWidget {
  const _App();
  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  int tab = 0;
  final screens = const [ColoredBox(color: Colors.black), SearchScreen()];
  @override
  Widget build(BuildContext context) => KinoraShell(
    body: KinoraFadeIndexedStack(index: tab, children: screens),
    items: _items,
    selectedIndex: tab == 0 ? 0 : -1,
    selectionKey: tab,
    onTabSelected: (_) {},
    showSearch: true,
    searchSelected: tab == 1,
    onSearch: () => setState(() => tab = 1),
    onHome: () => setState(() => tab = 0),
  );
}

/// Mounts the phone Search tab on a 384x832 @3.75 screen (a Galaxy S25 Ultra)
/// against a fake server that answers every query with 20 hits of five kinds.
Future<TextEditingController> _mount(WidgetTester tester) async {
  resetSharedPreferencesForTest();
  SettingsService.resetForTesting();
  debugKinoraPhoneLayoutOverride = true;
  debugKinoraPhoneLookOverride = true;
  addTearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
  });
  final a = FakeSearchClient(serverId: 'a', name: 'Alfa');
  a.searchResult = (q) => [
    for (var i = 0; i < 20; i++) a.item('m$i', '$q movie $i'),
    for (var i = 0; i < 20; i++) a.item('s$i', '$q show $i', kind: MediaKind.show),
    for (var i = 0; i < 20; i++) a.item('ar$i', '$q artist $i', kind: MediaKind.artist),
    for (var i = 0; i < 20; i++) a.item('al$i', '$q album $i', kind: MediaKind.album),
    for (var i = 0; i < 20; i++) a.item('tr$i', '$q track $i', kind: MediaKind.track),
  ];
  final h = await SearchScreenHarness.create(
    clients: [a],
    libraryOrder: [
      MediaLibrary(id: '1', backend: MediaBackend.plex, title: 'Cine', kind: MediaKind.movie, serverId: 'a'),
    ],
  );
  const dpr = 3.75;
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = _size * dpr;
  addTearDown(tester.view.reset);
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
            theme: monoTheme(MonoPalette.dark),
            home: BackdropGroup(child: Scaffold(body: _App())),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  final app = tester.state<_AppState>(find.byType(_App));
  // ignore: invalid_use_of_protected_member
  app.setState(() => app.tab = 1);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  final field = (tester.state(find.byType(SearchScreen)) as dynamic).searchController as TextEditingController;
  return field;
}

/// Types [text], lets the debounce fire and the answer land, and returns the
/// widgets built in each frame from there until the screen is at rest.
Future<List<int>> _landing(WidgetTester tester, TextEditingController field, String text) async {
  field.text = text;
  // The frame the debounce fires in is the one the answer lands in.
  final builds = <int>[(await auditFrames(() => tester.pump(DebouncedMediaSearch.searchDebounceDuration))).buildCount];
  for (var i = 0; i < 40; i++) {
    builds.add((await auditFrame(tester)).buildCount);
  }
  return builds;
}

int _cards(WidgetTester tester) => find.byType(MediaCard).evaluate().length;
int _skeletons(WidgetTester tester) => find.byType(SkeletonMediaCard).evaluate().length;

void main() {
  testWidgets('results land over several frames, not in one', (tester) async {
    final field = await _mount(tester);
    final builds = await _landing(tester, field, 'al');
    final peak = builds.reduce(math.max);
    // One frame used to build every shelf (625 builds, 555 layouts).
    expect(peak, lessThan(300), reason: 'builds per frame: $builds');
    expect(builds.where((n) => n > 0).length, greaterThan(2), reason: 'spread over frames: $builds');
    // Everything that is on screen ends up a real card.
    expect(_skeletons(tester), 0);
    expect(find.byType(KSearchSectionShelf), findsWidgets);
    expect(_cards(tester), greaterThan(6));
    expect(find.text('al movie 0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refined query swaps the cards over several frames, without gaps', (tester) async {
    final field = await _mount(tester);
    await _landing(tester, field, 'al');
    final shelves = find.byType(KSearchSectionShelf).evaluate().length;
    final cardsBefore = _cards(tester);

    field.text = 'alb';
    final builds = <int>[
      (await auditFrames(() => tester.pump(DebouncedMediaSearch.searchDebounceDuration))).buildCount,
    ];
    for (var i = 0; i < 40; i++) {
      builds.add((await auditFrame(tester)).buildCount);
      // The shelves never lose their cards in between (no blank row).
      expect(_cards(tester) + _skeletons(tester), greaterThanOrEqualTo(cardsBefore), reason: 'frame $i');
    }
    expect(builds.reduce(math.max), lessThan(300), reason: 'builds per frame: $builds');
    expect(_skeletons(tester), 0);
    expect(find.byType(KSearchSectionShelf).evaluate().length, shelves);
    expect(find.text('alb movie 0'), findsOneWidget);
    expect(find.text('al movie 0'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the page rebuilding (keyboard moving) does not rebuild the cards', (tester) async {
    final field = await _mount(tester);
    await _landing(tester, field, 'al');
    final builds = <int>[];
    for (final inset in [80.0, 160.0, 240.0, 300.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset * 3.75);
      builds.add((await auditFrame(tester)).built(MediaCard));
    }
    expect(builds, everyElement(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the first and the last key do not rebuild the whole page', (tester) async {
    final field = await _mount(tester);
    field.text = 'a';
    final first = await auditFrame(tester);
    // The page used to rebuild for the clear button: 275 builds.
    expect(first.buildCount, lessThan(60), reason: '$first');
    // The dock field still shows its clear button on its own.
    expect(find.byKey(const ValueKey('clear')), findsOneWidget);
    field.text = 'al';
    expect((await auditFrame(tester)).buildCount, lessThan(60));
    field.clear();
    final cleared = await auditFrame(tester);
    expect(cleared.buildCount, lessThan(400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clear')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
