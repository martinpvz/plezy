import 'package:flutter/material.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../utils/platform_detector.dart';

/// Navigation tab identifiers.
///
/// [movies] and [shows] exist only in the Kinora phone tab bar (see
/// [kinoraPhoneBarTabs]); TV, desktop and tablet navigation never show them.
enum NavigationTabId { discover, explore, libraries, liveTv, search, downloads, settings, movies, shows }

/// Represents a navigation tab with its configuration
class NavigationTab {
  final NavigationTabId id;
  final bool onlineOnly;
  final IconData icon;
  final String Function() getLabel;

  const NavigationTab({required this.id, required this.onlineOnly, required this.icon, required this.getLabel});

  /// Kinora phone-only library-type tab (Movies, Shows).
  bool get isKinoraLibraryTab => id == NavigationTabId.movies || id == NavigationTabId.shows;

  /// Label in the Kinora phone tab bar: Live TV reads just "TV" there.
  String getPhoneLabel() => id == NavigationTabId.liveTv ? t.navigation.tv : getLabel();

  /// A bottom-bar destination whose label is pinned to one line.
  ///
  /// [NavigationDestination] paints a bare [Text] that fills the destination's
  /// share of the bar with no horizontal padding, so a long localized label or
  /// an enlarged system font wraps and the wrapped destination's icon rides up
  /// out of line with its siblings (#2316, #2281). The clamp has to sit here,
  /// on the destination: [NavigationBar]'s own [Material] reinstalls the
  /// ambient text style, so a [DefaultTextStyle] wrapped around the whole bar
  /// never reaches the labels. [NavigationLabelScale] shrinks the text so the
  /// full word usually still fits before this ellipsis applies.
  Widget toDestination() {
    return DefaultTextStyle.merge(
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      child: NavigationDestination(
        icon: AppIcon(icon, fill: 1),
        selectedIcon: AppIcon(icon, fill: 1),
        label: getLabel(),
      ),
    );
  }

  /// Get tabs filtered by offline mode and feature availability.
  ///
  /// [hasMovies] / [hasShows] append the Kinora phone Movies / Shows tabs
  /// (online only) after Plezy's tabs; they default off so every other caller
  /// keeps Plezy's set.
  static List<NavigationTab> getVisibleTabs({
    required bool isOffline,
    bool hasLiveTv = false,
    bool hasExplore = false,
    bool hasMovies = false,
    bool hasShows = false,
  }) {
    return [
      ...allNavigationTabs.where((tab) {
        if (isOffline && tab.onlineOnly) return false;
        if (tab.id == NavigationTabId.liveTv && !hasLiveTv) return false;
        if (tab.id == NavigationTabId.explore && !hasExplore) return false;
        if (tab.id == NavigationTabId.downloads && PlatformDetector.isAppleTV()) return false;
        return true;
      }),
      if (!isOffline && hasMovies) moviesNavigationTab,
      if (!isOffline && hasShows) showsNavigationTab,
    ];
  }

  /// Resolve which tab the app should open to on launch.
  ///
  /// Offline mode prefers Downloads when available. Online, honours the user's
  /// [preferredStartup] section when it is currently visible, otherwise falls
  /// back to the first visible tab (Home).
  static NavigationTabId resolveDefaultTab({
    required bool isOffline,
    required bool hasLiveTv,
    bool hasExplore = false,
    bool hasMovies = false,
    bool hasShows = false,
    required NavigationTabId? preferredStartup,
  }) {
    final tabs = getVisibleTabs(
      isOffline: isOffline,
      hasLiveTv: hasLiveTv,
      hasExplore: hasExplore,
      hasMovies: hasMovies,
      hasShows: hasShows,
    );
    if (isOffline && tabs.any((t) => t.id == NavigationTabId.downloads)) {
      return NavigationTabId.downloads;
    }
    if (preferredStartup != null && tabs.any((t) => t.id == preferredStartup)) {
      return preferredStartup;
    }
    return tabs.first.id;
  }
}

/// Sections offered as a startup destination, in navigation order. Live TV and
/// Explore are listed even while unavailable: startup opens Home and switches
/// once a server or catalog source provides them.
const startupSectionTabs = [
  NavigationTabId.discover,
  NavigationTabId.libraries,
  NavigationTabId.liveTv,
  NavigationTabId.explore,
  NavigationTabId.search,
];

/// Sections offered as a startup destination on the Kinora phone, matching
/// its tab bar: Home, Movies, Shows, Live TV and Search. Movies, Shows and
/// Live TV are listed even while unavailable (startup opens Home and switches
/// once they appear).
const kinoraPhoneStartupSectionTabs = [
  NavigationTabId.discover,
  NavigationTabId.movies,
  NavigationTabId.shows,
  NavigationTabId.liveTv,
  NavigationTabId.search,
];

// Label getters (must be top-level for const constructor)
String _getHomeLabel() => t.common.home;
String _getExploreLabel() => t.navigation.explore;
String _getLibrariesLabel() => t.navigation.libraries;
String _getLiveTvLabel() => t.navigation.liveTv;
String _getSearchLabel() => t.common.search;
String _getDownloadsLabel() => t.navigation.downloads;
String _getSettingsLabel() => t.common.settings;
String _getMoviesLabel() => t.navigation.movies;
String _getShowsLabel() => t.navigation.shows;

/// Kinora phone: the user's movie libraries (Plex `movie`, Jellyfin `movies`).
const moviesNavigationTab = NavigationTab(
  id: NavigationTabId.movies,
  onlineOnly: true,
  icon: Symbols.movie_rounded,
  getLabel: _getMoviesLabel,
);

/// Kinora phone: the user's TV show libraries (Plex `show`, Jellyfin `tvshows`).
const showsNavigationTab = NavigationTab(
  id: NavigationTabId.shows,
  onlineOnly: true,
  icon: Symbols.tv_gen_rounded,
  getLabel: _getShowsLabel,
);

/// Tabs of the Kinora phone bar, in order (Search is its own circle).
const kinoraPhoneBarTabIds = [
  NavigationTabId.discover,
  NavigationTabId.movies,
  NavigationTabId.shows,
  NavigationTabId.liveTv,
];

/// Tabs of the Kinora TV top bar, in order: Inicio, Películas, Series, TV,
/// Biblioteca and Buscar (the last as an icon).
const kinoraTvBarTabIds = [
  NavigationTabId.discover,
  NavigationTabId.movies,
  NavigationTabId.shows,
  NavigationTabId.liveTv,
  NavigationTabId.libraries,
  NavigationTabId.search,
];

/// The Kinora TV top bar's pills: those of [kinoraTvBarTabIds] that are in
/// [visibleTabs] (Movies / Shows need a library of that type, TV a server with
/// Live TV). Explore, Downloads and Settings are reached from the avatar's
/// menu. Offline only Plezy's offline tabs exist and the bar shows them.
List<NavigationTab> kinoraTvBarTabs({required List<NavigationTab> visibleTabs, required bool isOffline}) {
  // Settings is a full-screen page on the TV, never a pill (offline too).
  if (isOffline) {
    return [
      for (final tab in visibleTabs)
        if (tab.id != NavigationTabId.settings) tab,
    ];
  }
  return [for (final id in kinoraTvBarTabIds) ...visibleTabs.where((tab) => tab.id == id)];
}

/// Destinations that left the Kinora phone bar for Home's profile menu, in
/// menu order.
const kinoraPhoneMenuTabIds = [NavigationTabId.libraries, NavigationTabId.explore, NavigationTabId.downloads];

/// The Kinora phone tab bar: Inicio, Películas, Series, TV — each only when
/// it is in [visibleTabs] (Movies/Shows need a library of that type, TV a
/// server with Live TV). Search is not included: it is the separate circle.
///
/// Offline only Plezy's offline tabs exist (Downloads, Settings) and the bar
/// shows them, as Plezy's mobile bar does.
///
/// A tab outside the bar that is open (Libraries, Explore or Downloads from
/// the profile menu) is never added: the bar keeps its four tabs with no
/// pill, and Inicio or system back returns Home.
List<NavigationTab> kinoraPhoneBarTabs({
  required List<NavigationTab> visibleTabs,
  required bool isOffline,
  required NavigationTabId currentTab,
}) {
  if (isOffline) {
    return [
      for (final tab in visibleTabs)
        if (tab.id != NavigationTabId.search) tab,
    ];
  }
  return [for (final id in kinoraPhoneBarTabIds) ...visibleTabs.where((tab) => tab.id == id)];
}

/// All navigation tabs in display order
const allNavigationTabs = [
  NavigationTab(id: NavigationTabId.discover, onlineOnly: true, icon: Symbols.home_rounded, getLabel: _getHomeLabel),
  NavigationTab(
    id: NavigationTabId.libraries,
    onlineOnly: true,
    icon: Symbols.video_library_rounded,
    getLabel: _getLibrariesLabel,
  ),
  NavigationTab(id: NavigationTabId.liveTv, onlineOnly: true, icon: Symbols.live_tv_rounded, getLabel: _getLiveTvLabel),
  NavigationTab(
    id: NavigationTabId.explore,
    onlineOnly: true,
    icon: Symbols.explore_rounded,
    getLabel: _getExploreLabel,
  ),
  NavigationTab(id: NavigationTabId.search, onlineOnly: true, icon: Symbols.search_rounded, getLabel: _getSearchLabel),
  NavigationTab(
    id: NavigationTabId.downloads,
    onlineOnly: false,
    icon: Symbols.download_rounded,
    getLabel: _getDownloadsLabel,
  ),
  NavigationTab(
    id: NavigationTabId.settings,
    onlineOnly: false,
    icon: Symbols.settings_rounded,
    getLabel: _getSettingsLabel,
  ),
];
