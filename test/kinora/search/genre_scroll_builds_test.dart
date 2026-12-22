import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/shell/kinora_shell.dart';
import 'package:plezy/media/library_genre.dart';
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
import 'package:plezy/widgets/media_card.dart';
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

void main() {
  testWidgets('scrolling a genre page does not rebuild its cards on every frame', (tester) async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    debugKinoraPhoneLayoutOverride = true;
    debugKinoraPhoneLookOverride = true;
    addTearDown(() {
      debugKinoraPhoneLayoutOverride = null;
      debugKinoraPhoneLookOverride = null;
    });
    final a = FakeSearchClient(serverId: 'a', name: 'Alfa');
    a.genres['1'] = [for (var i = 0; i < 15; i++) LibraryGenre(title: 'G$i', filterValue: 'g$i', artPath: '/g/$i')];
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
    a.genreTitleCount['1/g1'] = 200;
    final app = tester.state<_AppState>(find.byType(_App));
    // ignore: invalid_use_of_protected_member
    app.setState(() => app.tab = 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('G1'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final g = await tester.startGesture(const Offset(200, 650));
    var total = 0;
    for (var i = 0; i < 60; i++) {
      await g.moveBy(const Offset(0, -9));
      final c = await auditFrame(tester);
      total += c.buildCount;
    }
    expect(find.byType(MediaCard), findsWidgets);
    // Without SliverCrossAxisLayoutBuilder every scroll frame rebuilt every
    // card (723 builds a frame on average); now only rows entering the view.
    expect(total / 60, lessThan(60), reason: 'avg builds per scroll frame ${total / 60}');
    await g.up();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
  });
}
