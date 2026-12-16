import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:provider/provider.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/player/player_metrics.dart';
import 'package:plezy/kinora/settings/settings_style.dart';

Widget _sidebar({
  bool collapsed = false,
  bool reserveLightsRow = false,
  bool search = true,
  bool profile = true,
  List<String>? log,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.centerLeft,
        child: KinoraSidebar(
          collapsed: collapsed,
          reserveLightsRow: reserveLightsRow,
          onToggleCollapsed: () => log?.add('toggle'),
          items: const [KinoraSidebarItem(id: 'discover', icon: Symbols.home_rounded, label: 'Inicio')],
          onSelectItem: (id) => log?.add('item:$id'),
          onSearch: search ? () => log?.add('search') : null,
          onSettings: () => log?.add('settings'),
          onProfile: profile ? () => log?.add('profile') : null,
          avatar: const SizedBox.shrink(),
          profileName: 'Ana',
          searchLabel: 'Buscar',
          librariesLabel: 'Bibliotecas',
          settingsLabel: 'Ajustes',
          collapseLabel: 'Ocultar',
          expandLabel: 'Mostrar',
        ),
      ),
    ),
  );
}

void _desktopView(WidgetTester tester, [Size size = const Size(1440, 900)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  tearDown(() => debugKinoraDesktopOverride = null);

  group('sidebar controls', () {
    testWidgets('without the macOS lights row the collapse button sits in the brand row', (tester) async {
      _desktopView(tester);
      final log = <String>[];
      await tester.pumpWidget(_sidebar(log: log));
      await tester.pumpAndSettle();
      expect(find.byIcon(Symbols.left_panel_close_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Symbols.left_panel_close_rounded));
      expect(log, ['toggle']);
    });

    testWidgets('with the lights row (macOS) the collapse button is there too, once', (tester) async {
      _desktopView(tester);
      await tester.pumpWidget(_sidebar(reserveLightsRow: true));
      await tester.pumpAndSettle();
      expect(find.byIcon(Symbols.left_panel_close_rounded), findsOneWidget);
    });

    testWidgets('on the rail the K expands, settings stays reachable and the avatar opens the profile', (tester) async {
      _desktopView(tester);
      final log = <String>[];
      await tester.pumpWidget(_sidebar(collapsed: true, log: log));
      await tester.pumpAndSettle();
      // No collapse button on the rail; the K (with its tooltip) unfolds it.
      expect(find.byTooltip('Mostrar'), findsOneWidget);
      // The row is laid out at the open width and clipped: tap the K itself.
      await tester.tapAt(tester.getTopLeft(find.byTooltip('Mostrar')) + const Offset(12, 13));
      expect(log, ['toggle']);
      // Settings: a rail row.
      // (the profile row's own, invisible and inert, is the other match)
      await tester.tap(find.byIcon(Symbols.settings_rounded).first);
      expect(log, ['toggle', 'settings']);
      // Profile block.
      await tester.tap(find.bySemanticsLabel('Ana'));
      expect(log.last, 'profile');
    });

    testWidgets('expanded: one settings button, not duplicated by the rail row', (tester) async {
      _desktopView(tester);
      await tester.pumpWidget(_sidebar());
      await tester.pumpAndSettle();
      expect(find.byIcon(Symbols.settings_rounded), findsOneWidget);
    });

    testWidgets('no onSearch (offline) hides the search field', (tester) async {
      _desktopView(tester);
      await tester.pumpWidget(_sidebar(search: false));
      await tester.pumpAndSettle();
      expect(find.text('Buscar'), findsNothing);
      expect(find.byIcon(Symbols.search_rounded), findsNothing);
    });
  });

  group('settings gutters', () {
    EdgeInsets? gutters;
    Future<void> pump(WidgetTester tester, Size size, {double inset = 0, bool desktop = true}) async {
      debugKinoraDesktopOverride = desktop;
      _desktopView(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(padding: mq.padding.copyWith(left: inset)),
                child: Builder(
                  builder: (context) {
                    gutters = kinoraSettingsGutters(context);
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      );
    }

    testWidgets('wide window: centred in the width the sidebar leaves free', (tester) async {
      await pump(tester, const Size(1600, 900), inset: 256);
      const free = 1600 - 256;
      final centred = (free - KTablet.contentMaxWidth) / 2;
      expect(gutters!.left, 256 + centred);
      expect(gutters!.right, centred);
    });

    testWidgets('medium window: the column fills the free width, no symmetric waste', (tester) async {
      await pump(tester, const Size(1000, 800), inset: 88);
      expect(gutters!.left, 88 + (1000 - 88 - KTablet.contentMaxWidth) / 2);
      expect(gutters!.right, (1000 - 88 - KTablet.contentMaxWidth) / 2);
      expect(gutters!.left - gutters!.right, 88);
    });

    testWidgets('a desktop window under the tablet breakpoint still clears the sidebar', (tester) async {
      await pump(tester, const Size(900, 500), inset: 88);
      expect(gutters!.left, 88);
      expect(gutters!.right, 0);
    });

    testWidgets('phones and tablets unchanged: symmetric kinoraSettingsGutter', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      addTearDown(() => debugKinoraPhoneLayoutOverride = null);
      await pump(tester, const Size(1000, 800), desktop: false);
      expect(gutters!.left, gutters!.right);
      expect(gutters!.left, (1000 - KTablet.contentMaxWidth) / 2);
    });
  });

  test('player top-left group clears the macOS traffic lights only when windowed on macOS', () {
    expect(KPlayerMetrics.lightsInset(macOS: true, fullscreen: false), greaterThan(0));
    expect(KPlayerMetrics.lightsInset(macOS: true, fullscreen: true), 0);
    expect(KPlayerMetrics.lightsInset(macOS: false, fullscreen: false), 0);
    // The close button (at desktopSide + inset) starts past the lights' right edge (74).
    expect(KPlayerMetrics.desktopSide + KPlayerMetrics.lightsInset(macOS: true, fullscreen: false), greaterThan(74));
  });

  group('main shell', () {
    Future<void> pumpShell(
      WidgetTester tester, {
      required List<NavigationTab> tabs,
      Widget? accessory,
      VoidCallback? onProfile,
    }) async {
      debugKinoraDesktopOverride = true;
      _desktopView(tester);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>(create: (_) => LibrariesProvider()),
            ChangeNotifierProvider<HiddenLibrariesProvider>(create: (_) => HiddenLibrariesProvider()),
            ChangeNotifierProvider<ActiveProfileProvider>(create: (_) => _NoProfile()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: KinoraDesktopMainShell(
                body: const SizedBox.expand(),
                visibleTabs: tabs,
                currentTab: NavigationTabId.discover,
                selectedLibraryKey: null,
                onSelectTab: (_) {},
                onSelectLibrary: (_) {},
                onProfile: onProfile,
                accessory: accessory,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    NavigationTab tab(NavigationTabId id) =>
        NavigationTab(id: id, onlineOnly: false, icon: Symbols.home_rounded, getLabel: () => id.name);

    testWidgets('the offline pill starts after the sidebar', (tester) async {
      await pumpShell(
        tester,
        tabs: [tab(NavigationTabId.discover)],
        accessory: const SizedBox(key: Key('pill'), width: 100, height: 30),
      );
      final centre = tester.getCenter(find.byKey(const Key('pill'))).dx;
      final footprint = KDesktop.footprint(collapsed: false);
      expect(centre, closeTo(footprint + (1440 - footprint) / 2, 0.5));
    });

    testWidgets('the profile block is wired, and without a Search tab the field is gone', (tester) async {
      var profile = 0;
      await pumpShell(tester, tabs: [tab(NavigationTabId.discover)], onProfile: () => profile++);
      expect(find.byIcon(Symbols.search_rounded), findsNothing);
      await tester.tap(find.byIcon(Symbols.person_rounded));
      expect(profile, 1);
    });

    testWidgets('with a Search tab the field is there', (tester) async {
      await pumpShell(tester, tabs: [tab(NavigationTabId.discover), tab(NavigationTabId.search)]);
      expect(find.byIcon(Symbols.search_rounded), findsOneWidget);
    });
  });
}

class _NoProfile extends ChangeNotifier implements ActiveProfileProvider {
  @override
  Profile? get active => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
