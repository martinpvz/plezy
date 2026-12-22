import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../navigation/navigation_tabs.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile_avatar.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/libraries_provider.dart';
import '../tokens.dart';
import 'content_navigator.dart';
import 'desktop_search.dart';
import 'desktop_shell.dart';
import 'geometry.dart';
import 'sidebar.dart';

/// Tabs the desktop sidebar lists as destinations, in order: the Kinora bar's
/// four, then Explore and Downloads (the phone keeps those in the profile
/// menu; there is room for them here).
const kinoraDesktopNavTabIds = [
  NavigationTabId.discover,
  NavigationTabId.movies,
  NavigationTabId.shows,
  NavigationTabId.liveTv,
  NavigationTabId.explore,
  NavigationTabId.downloads,
];

/// The desktop sidebar's destinations out of the tabs that are [visibleTabs].
/// Offline only Plezy's offline tabs exist (Downloads, Settings): Downloads
/// is the one destination then.
List<NavigationTab> kinoraDesktopNavTabs(List<NavigationTab> visibleTabs) => [
  for (final id in kinoraDesktopNavTabIds) ...visibleTabs.where((tab) => tab.id == id),
];

IconData _libraryIcon(MediaKind kind) => switch (kind) {
  MediaKind.movie => Symbols.movie_rounded,
  MediaKind.show => Symbols.tv_gen_rounded,
  MediaKind.artist || MediaKind.album || MediaKind.track => Symbols.music_note_rounded,
  MediaKind.photo => Symbols.photo_library_rounded,
  _ => Symbols.video_library_rounded,
};

/// MainScreen's Kinora desktop shell: [body] (the tab stack) under the glass
/// [KinoraSidebar], fed by the app's providers (libraries, active profile).
///
/// Selecting a destination calls [onSelectTab]; selecting a library calls
/// [onSelectLibrary] with its global key (the Libraries tab opens on it).
class KinoraDesktopMainShell extends StatelessWidget {
  const KinoraDesktopMainShell({
    super.key,
    required this.body,
    required this.visibleTabs,
    required this.currentTab,
    required this.selectedLibraryKey,
    required this.onSelectTab,
    required this.onSelectLibrary,
    this.onProfile,
    this.search,
    this.accessory,
    this.onContentCovered,
    this.onContentUncovered,
  });

  final Widget body;
  final List<NavigationTab> visibleTabs;
  final NavigationTabId currentTab;
  final String? selectedLibraryKey;
  final ValueChanged<NavigationTabId> onSelectTab;
  final ValueChanged<String> onSelectLibrary;

  /// The profile block at the bottom of the sidebar (switch profile).
  final VoidCallback? onProfile;

  /// Makes the sidebar's search a text field (see [KinoraSidebar.search]).
  final KinoraDesktopSearch? search;

  /// Pill floating at the bottom centre of the content (offline reconnect).
  final Widget? accessory;

  /// A page opened over the tab stack inside the shell / the last one left
  /// (see [KinoraContentNavigator]).
  final VoidCallback? onContentCovered;
  final VoidCallback? onContentUncovered;

  /// "⌘K" on macOS, "Ctrl K" elsewhere.
  static String get searchHint => Platform.isMacOS ? '⌘K' : 'Ctrl K';

  @override
  Widget build(BuildContext context) {
    final libraries = context.watch<LibrariesProvider>();
    final hidden = context.watch<HiddenLibrariesProvider>();
    final profiles = context.watch<ActiveProfileProvider>();
    final profile = profiles.active;
    final visibleLibraries = [
      for (final lib in libraries.libraries)
        if (!hidden.hiddenLibraryKeys.contains(lib.globalKey)) lib,
    ];
    final navTabs = kinoraDesktopNavTabs(visibleTabs);
    final hasSearch = visibleTabs.any((tab) => tab.id == NavigationTabId.search);
    final hasSettings = visibleTabs.any((tab) => tab.id == NavigationTabId.settings);
    final server = visibleLibraries.map((lib) => lib.serverName).whereType<String>().firstOrNull;
    final inLibraries = currentTab == NavigationTabId.libraries;

    final content = KinoraContentNavigator(home: body, onCovered: onContentCovered, onUncovered: onContentUncovered);
    final shell = KinoraDesktopShell(
      body: accessory == null
          ? content
          : Stack(
              fit: StackFit.expand,
              children: [
                content,
                // Inside the shell body: clears the sidebar through the padding
                // the shell injects (the outer context's is 0).
                Builder(
                  builder: (context) => PositionedDirectional(
                    start: kinoraSidebarInset(context),
                    end: 0,
                    bottom: 24,
                    child: Center(child: accessory),
                  ),
                ),
              ],
            ),
      sidebarBuilder: (context, collapsed, toggle) => KinoraSidebar(
        collapsed: collapsed,
        onToggleCollapsed: toggle,
        reserveLightsRow: Platform.isMacOS,
        items: [for (final tab in navTabs) KinoraSidebarItem(id: tab.id.name, icon: tab.icon, label: tab.getLabel())],
        selectedItemId: currentTab.name,
        onSelectItem: (id) {
          final tab = NavigationTabId.values.where((value) => value.name == id).firstOrNull;
          KinoraContentNavigator.popToRoot();
          if (tab != null) onSelectTab(tab);
        },
        libraries: [
          for (final lib in visibleLibraries)
            KinoraSidebarLibrary(id: lib.globalKey, title: lib.title, icon: _libraryIcon(lib.kind)),
        ],
        selectedLibraryId: inLibraries ? selectedLibraryKey : null,
        onSelectLibrary: (id) {
          KinoraContentNavigator.popToRoot();
          onSelectLibrary(id);
        },
        onSearch: hasSearch
            ? () {
                KinoraContentNavigator.popToRoot();
                onSelectTab(NavigationTabId.search);
              }
            : null,
        searchSelected: currentTab == NavigationTabId.search,
        search: hasSearch ? search : null,
        clearLabel: t.common.clear,
        searchHint: searchHint,
        onSettings: hasSettings
            ? () {
                KinoraContentNavigator.popToRoot();
                onSelectTab(NavigationTabId.settings);
              }
            : null,
        onProfile: onProfile,
        settingsSelected: currentTab == NavigationTabId.settings,
        avatar: profile == null
            ? const ColoredBox(
                color: Color(0x33FFFFFF),
                child: Center(child: Icon(Symbols.person_rounded, size: 20, color: KColors.text)),
              )
            : ProfileAvatar(
                profile: profile,
                size: 34,
                showLockBadge: false,
                avatarUrl: profiles.avatarUrlFor(profile.id),
              ),
        profileName: profile?.displayName ?? '',
        profileSubtitle: server,
        searchLabel: t.common.search,
        librariesLabel: t.navigation.libraries,
        settingsLabel: t.common.settings,
        collapseLabel: t.navigation.hideSidebar,
        expandLabel: t.navigation.showSidebar,
      ),
    );
    // The Search page, inside the shell's body, reads the field's controller.
    final fieldSearch = search;
    return fieldSearch == null ? shell : KinoraDesktopSearchScope(search: fieldSearch, child: shell);
  }
}
