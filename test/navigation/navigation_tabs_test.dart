import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/navigation/navigation_tabs.dart';

void main() {
  group('NavigationTab.resolveDefaultTab', () {
    test('offline prefers Downloads when available', () {
      expect(
        NavigationTab.resolveDefaultTab(isOffline: true, hasLiveTv: false, preferredStartup: null),
        NavigationTabId.downloads,
      );
    });

    test('offline ignores an online-only preferred section', () {
      expect(
        NavigationTab.resolveDefaultTab(isOffline: true, hasLiveTv: true, preferredStartup: NavigationTabId.liveTv),
        NavigationTabId.downloads,
      );
    });

    test('online honours the preferred section when it is visible', () {
      expect(
        NavigationTab.resolveDefaultTab(isOffline: false, hasLiveTv: true, preferredStartup: NavigationTabId.liveTv),
        NavigationTabId.liveTv,
      );
      expect(
        NavigationTab.resolveDefaultTab(isOffline: false, hasLiveTv: false, preferredStartup: NavigationTabId.search),
        NavigationTabId.search,
      );
    });

    test('online falls back to Home when preferred Live TV is unavailable', () {
      expect(
        NavigationTab.resolveDefaultTab(isOffline: false, hasLiveTv: false, preferredStartup: NavigationTabId.liveTv),
        NavigationTabId.discover,
      );
    });

    test('online defaults to Home when no preference is set', () {
      expect(
        NavigationTab.resolveDefaultTab(isOffline: false, hasLiveTv: true, preferredStartup: null),
        NavigationTabId.discover,
      );
    });

    test('online falls back to Home when preferred Explore is unavailable', () {
      expect(
        NavigationTab.resolveDefaultTab(isOffline: false, hasLiveTv: false, preferredStartup: NavigationTabId.explore),
        NavigationTabId.discover,
      );
      expect(
        NavigationTab.resolveDefaultTab(
          isOffline: false,
          hasLiveTv: false,
          hasExplore: true,
          preferredStartup: NavigationTabId.explore,
        ),
        NavigationTabId.explore,
      );
    });

    test('Kinora phone: Movies and Shows resolve when their libraries exist, else Home', () {
      expect(
        NavigationTab.resolveDefaultTab(
          isOffline: false,
          hasLiveTv: false,
          hasMovies: true,
          hasShows: true,
          preferredStartup: NavigationTabId.shows,
        ),
        NavigationTabId.shows,
      );
      expect(
        NavigationTab.resolveDefaultTab(
          isOffline: false,
          hasLiveTv: false,
          hasMovies: true,
          preferredStartup: NavigationTabId.movies,
        ),
        NavigationTabId.movies,
      );
      expect(
        NavigationTab.resolveDefaultTab(
          isOffline: false,
          hasLiveTv: false,
          hasMovies: true,
          preferredStartup: NavigationTabId.shows,
        ),
        NavigationTabId.discover,
      );
      // Not on the Plezy navigation at all.
      expect(
        NavigationTab.resolveDefaultTab(isOffline: false, hasLiveTv: false, preferredStartup: NavigationTabId.movies),
        NavigationTabId.discover,
      );
    });

    test('the phone startup choices are the Kinora tab bar plus Search', () {
      expect(kinoraPhoneStartupSectionTabs, [
        NavigationTabId.discover,
        NavigationTabId.movies,
        NavigationTabId.shows,
        NavigationTabId.liveTv,
        NavigationTabId.search,
      ]);
    });
  });

  group('NavigationTab.getVisibleTabs', () {
    test('hides Explore until a catalog source is connected', () {
      final without = NavigationTab.getVisibleTabs(isOffline: false);
      expect(without.map((tab) => tab.id), isNot(contains(NavigationTabId.explore)));

      final with_ = NavigationTab.getVisibleTabs(isOffline: false, hasExplore: true, hasLiveTv: true);
      final ids = with_.map((tab) => tab.id).toList();
      expect(ids, contains(NavigationTabId.explore));
      // Explore sits after Live TV, directly before Search.
      expect(ids.indexOf(NavigationTabId.explore), ids.indexOf(NavigationTabId.liveTv) + 1);
      expect(ids.indexOf(NavigationTabId.explore), ids.indexOf(NavigationTabId.search) - 1);
    });

    test('Explore is online-only', () {
      final offline = NavigationTab.getVisibleTabs(isOffline: true, hasExplore: true);
      expect(offline.map((tab) => tab.id), isNot(contains(NavigationTabId.explore)));
    });
  });

  group('Kinora phone bar', () {
    List<NavigationTabId> barIds({
      bool isOffline = false,
      bool hasLiveTv = true,
      bool hasExplore = true,
      bool hasMovies = true,
      bool hasShows = true,
      NavigationTabId currentTab = NavigationTabId.discover,
    }) {
      final visible = NavigationTab.getVisibleTabs(
        isOffline: isOffline,
        hasLiveTv: hasLiveTv,
        hasExplore: hasExplore,
        hasMovies: hasMovies,
        hasShows: hasShows,
      );
      return kinoraPhoneBarTabs(
        visibleTabs: visible,
        isOffline: isOffline,
        currentTab: currentTab,
      ).map((tab) => tab.id).toList();
    }

    test('is exactly Home, Movies, Shows, TV (Search is its own circle)', () {
      expect(barIds(), [
        NavigationTabId.discover,
        NavigationTabId.movies,
        NavigationTabId.shows,
        NavigationTabId.liveTv,
      ]);
    });

    test('hides Movies / Shows without a library of that type, and TV without Live TV', () {
      expect(barIds(hasMovies: false), [NavigationTabId.discover, NavigationTabId.shows, NavigationTabId.liveTv]);
      expect(barIds(hasShows: false), [NavigationTabId.discover, NavigationTabId.movies, NavigationTabId.liveTv]);
      expect(barIds(hasLiveTv: false), [NavigationTabId.discover, NavigationTabId.movies, NavigationTabId.shows]);
      expect(barIds(hasMovies: false, hasShows: false, hasLiveTv: false), [NavigationTabId.discover]);
    });

    test('Libraries, Explore and Downloads are not in the bar', () {
      expect(
        barIds(),
        isNot(
          anyOf(
            contains(NavigationTabId.libraries),
            contains(NavigationTabId.explore),
            contains(NavigationTabId.downloads),
          ),
        ),
      );
    });

    test('a menu destination that is open rides at the end until left', () {
      expect(barIds(currentTab: NavigationTabId.downloads).last, NavigationTabId.downloads);
      expect(barIds(currentTab: NavigationTabId.libraries).last, NavigationTabId.libraries);
      expect(barIds(currentTab: NavigationTabId.explore).last, NavigationTabId.explore);
      // Search is not a bar item even while open.
      expect(barIds(currentTab: NavigationTabId.search), hasLength(4));
      // An unavailable tab is never added.
      expect(barIds(currentTab: NavigationTabId.explore, hasExplore: false), hasLength(4));
    });

    test('offline keeps Downloads (and Settings) in the bar as Plezy does', () {
      expect(barIds(isOffline: true, currentTab: NavigationTabId.downloads), [
        NavigationTabId.downloads,
        NavigationTabId.settings,
      ]);
    });

    test('Movies / Shows are online-only and stay out of Plezy navigation by default', () {
      final offline = NavigationTab.getVisibleTabs(isOffline: true, hasMovies: true, hasShows: true);
      expect(offline.where((tab) => tab.isKinoraLibraryTab), isEmpty);
      final plezy = NavigationTab.getVisibleTabs(isOffline: false, hasLiveTv: true, hasExplore: true);
      expect(plezy.where((tab) => tab.isKinoraLibraryTab), isEmpty);
      expect(allNavigationTabs.where((tab) => tab.isKinoraLibraryTab), isEmpty);
      // Home stays the first (back-to-home) tab.
      expect(NavigationTab.getVisibleTabs(isOffline: false, hasMovies: true).first.id, NavigationTabId.discover);
    });

    test('labels: Home, Movies, Shows, TV', () {
      expect(moviesNavigationTab.getPhoneLabel(), 'Movies');
      expect(showsNavigationTab.getPhoneLabel(), 'Shows');
      final liveTv = allNavigationTabs.firstWhere((tab) => tab.id == NavigationTabId.liveTv);
      expect(liveTv.getPhoneLabel(), 'TV');
      expect(liveTv.getLabel(), 'Live TV', reason: 'TV / desktop keep Plezy\'s label');
      expect(allNavigationTabs.first.getPhoneLabel(), 'Home');
    });
  });
}
