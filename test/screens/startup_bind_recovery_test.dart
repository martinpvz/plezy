import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/main.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/screens/main_screen.dart';
import 'package:plezy/utils/media_server_timeouts.dart';

List<NavigationTabId> _ids(List<NavigationTab> tabs) => tabs.map((tab) => tab.id).toList();

void main() {
  group('startup bind recovery', () {
    test('enters offline mode only when initial bind failed with no online servers', () {
      expect(shouldEnterOfflineModeAfterStartupBind(bindingSucceeded: false, hasOnlineServers: false), isTrue);
      expect(shouldEnterOfflineModeAfterStartupBind(bindingSucceeded: true, hasOnlineServers: false), isFalse);
      expect(shouldEnterOfflineModeAfterStartupBind(bindingSucceeded: false, hasOnlineServers: true), isFalse);
    });

    test('without a network the splash waits for the bind only up to the cap', () {
      fakeAsync((async) {
        bool? capped;
        bool? uncapped;
        bool? settledEarly;
        unawaited(awaitStartupBindSettle(Completer<bool>().future, hasNetwork: false).then((v) => capped = v));
        unawaited(awaitStartupBindSettle(Completer<bool>().future, hasNetwork: true).then((v) => uncapped = v));
        unawaited(awaitStartupBindSettle(Future.value(true), hasNetwork: false).then((v) => settledEarly = v));

        async.flushMicrotasks();
        expect(settledEarly, isTrue, reason: 'a loopback server that binds fast is not held back');

        async.elapse(MediaServerTimeouts.noNetworkStartupBind - const Duration(milliseconds: 1));
        expect(capped, isNull);
        async.elapse(const Duration(milliseconds: 1));
        expect(capped, isFalse, reason: 'airplane mode reaches the offline shell after the cap');

        async.elapse(const Duration(minutes: 1));
        expect(uncapped, isNull, reason: 'with a network the splash waits for the real outcome');
      });
    });

    group('TV splash: Home once the first server is online', () {
      late StreamController<({String serverId, bool online})> progress;
      late StreamController<Map<String, bool>> status;
      late Set<String> online;

      setUp(() {
        progress = StreamController<({String serverId, bool online})>.broadcast(sync: true);
        status = StreamController<Map<String, bool>>.broadcast(sync: true);
        online = {};
      });

      tearDown(() async {
        await progress.close();
        await status.close();
      });

      Future<({bool succeeded, bool early})> wait(Future<bool> settle, {bool hasNetwork = true}) =>
          awaitStartupBindOrFirstServer(
            settle,
            hasNetwork: hasNetwork,
            hasOnlineServer: () => online.isNotEmpty,
            serverEvents: [progress.stream, status.stream],
          );

      test('two servers, one never answering: Home opens after the first one lands', () {
        fakeAsync((async) {
          ({bool succeeded, bool early})? outcome;
          unawaited(wait(Completer<bool>().future).then((v) => outcome = v));
          async.elapse(const Duration(seconds: 3));
          expect(outcome, isNull, reason: 'nothing online yet: keep waiting');

          progress.add((serverId: 'slow', online: false));
          expect(outcome, isNull, reason: 'a failure is not a server');

          online.add('fast');
          progress.add((serverId: 'fast', online: true));
          async.flushMicrotasks();
          expect(outcome, (succeeded: true, early: true));

          // The slow one answering later changes nothing here.
          online.add('slow');
          progress.add((serverId: 'slow', online: true));
          async.elapse(const Duration(seconds: 10));
          expect(outcome, (succeeded: true, early: true));
        });
      });

      test('a bind that settles first is still the answer, with its outcome', () {
        fakeAsync((async) {
          ({bool succeeded, bool early})? outcome;
          final settle = Completer<bool>();
          unawaited(wait(settle.future).then((v) => outcome = v));
          async.elapse(const Duration(seconds: 1));
          settle.complete(false);
          async.flushMicrotasks();
          expect(outcome, (succeeded: false, early: false));
        });
      });

      test('a server online before the first event, with the bind still running, opens Home', () {
        fakeAsync((async) {
          ({bool succeeded, bool early})? outcome;
          online.add('fast');
          unawaited(wait(Completer<bool>().future).then((v) => outcome = v));
          async.elapse(const Duration(milliseconds: 1));
          expect(outcome, (succeeded: true, early: true));
        });
      });

      test('already settled: the bind speaks first', () {
        fakeAsync((async) {
          ({bool succeeded, bool early})? outcome;
          online.add('fast');
          unawaited(wait(Future.value(true)).then((v) => outcome = v));
          async.elapse(const Duration(milliseconds: 1));
          expect(outcome, (succeeded: true, early: false));
        });
      });

      test('without a network the wait is still capped', () {
        fakeAsync((async) {
          ({bool succeeded, bool early})? outcome;
          unawaited(wait(Completer<bool>().future, hasNetwork: false).then((v) => outcome = v));
          async.elapse(MediaServerTimeouts.noNetworkStartupBind);
          expect(outcome, (succeeded: false, early: false));
        });
      });
    });

    test('retries active profile bind when reconnect has no visible servers', () {
      expect(
        shouldRetryActiveProfileBindAfterReconnect(
          hasActiveProfile: true,
          hasVisibleConnectedServers: false,
          hasManagerOnlineServers: true,
          hasKnownOfflineServers: false,
        ),
        isTrue,
      );
      expect(
        shouldRetryActiveProfileBindAfterReconnect(
          hasActiveProfile: true,
          hasVisibleConnectedServers: false,
          hasManagerOnlineServers: false,
          hasKnownOfflineServers: false,
        ),
        isTrue,
      );
      expect(
        shouldRetryActiveProfileBindAfterReconnect(
          hasActiveProfile: true,
          hasVisibleConnectedServers: true,
          hasManagerOnlineServers: true,
          hasKnownOfflineServers: false,
        ),
        isFalse,
      );
      expect(
        shouldRetryActiveProfileBindAfterReconnect(
          hasActiveProfile: false,
          hasVisibleConnectedServers: false,
          hasManagerOnlineServers: true,
          hasKnownOfflineServers: false,
        ),
        isFalse,
      );
      expect(
        shouldRetryActiveProfileBindAfterReconnect(
          hasActiveProfile: true,
          hasVisibleConnectedServers: false,
          hasManagerOnlineServers: false,
          hasKnownOfflineServers: true,
        ),
        isFalse,
      );
    });

    test('explicit offline startup stays offline until a visible server connects', () {
      expect(
        shouldRenderMainScreenOffline(
          providerOffline: false,
          startupOfflineUntilConnected: true,
          hasVisibleConnectedServers: false,
        ),
        isTrue,
      );
      expect(
        shouldRenderMainScreenOffline(
          providerOffline: false,
          startupOfflineUntilConnected: true,
          hasVisibleConnectedServers: true,
        ),
        isFalse,
      );
      expect(
        shouldRenderMainScreenOffline(
          providerOffline: true,
          startupOfflineUntilConnected: false,
          hasVisibleConnectedServers: true,
        ),
        isTrue,
      );
    });
  });

  group('main screen bottom navigation tabs', () {
    test('mobile online hides Settings when another tab is active', () {
      final tabs = mainScreenBottomNavigationTabs(
        visibleTabs: allNavigationTabs,
        isMobile: true,
        isOffline: false,
        currentTab: NavigationTabId.discover,
      );

      expect(_ids(tabs), isNot(contains(NavigationTabId.settings)));
    });

    test('mobile offline includes Downloads and Settings', () {
      final offlineTabs = allNavigationTabs
          .where((tab) => tab.id == NavigationTabId.downloads || tab.id == NavigationTabId.settings)
          .toList();
      final tabs = mainScreenBottomNavigationTabs(
        visibleTabs: offlineTabs,
        isMobile: true,
        isOffline: true,
        currentTab: NavigationTabId.downloads,
      );

      expect(_ids(tabs), [NavigationTabId.downloads, NavigationTabId.settings]);
    });

    test('mobile online keeps Settings visible when it is selected', () {
      final tabs = mainScreenBottomNavigationTabs(
        visibleTabs: allNavigationTabs,
        isMobile: true,
        isOffline: false,
        currentTab: NavigationTabId.settings,
      );

      expect(_ids(tabs), contains(NavigationTabId.settings));
    });

    test('non-mobile returns all visible tabs unchanged', () {
      final tabs = mainScreenBottomNavigationTabs(
        visibleTabs: allNavigationTabs,
        isMobile: false,
        isOffline: false,
        currentTab: NavigationTabId.discover,
      );

      expect(tabs, same(allNavigationTabs));
    });
  });
}
