import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/onboarding/plex_link_code.dart';
import 'package:plezy/kinora/splash/kinora_launch_reveal.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/tv/tv_button.dart';
import 'package:plezy/kinora/tv/onboarding/tv_connect_view.dart';
import 'package:plezy/kinora/tv/onboarding/tv_jellyfin_panel.dart';
import 'package:plezy/kinora/tv/onboarding/tv_profile_picker.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/services/jellyfin_auth_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

class _Profiles extends ChangeNotifier implements ActiveProfileProvider {
  _Profiles(this.profiles);

  @override
  final List<Profile> profiles;

  @override
  String? get activeId => profiles.first.id;

  @override
  Map<String, Connection> get connectionsById => const {};

  @override
  String? avatarUrlFor(String profileId) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // The real font: whether two labels fit side by side depends on its widths.
  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/InterVariable.ttf').readAsBytesSync())));
    await inter.load();
  });

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    KinoraLaunchReveal.debugReset();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('Conectar renders the pitch, the switch and the Plex link card', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: KTvConnectView(
          background: const SizedBox.expand(),
          plexBuilder: (context, node, onUp) => KPlexLinkCode(
            tv: true,
            tvFocusNode: node,
            onTvUp: onUp,
            onTokenReceived: (_) async {},
            initializeService: false,
          ),
          onJellyfin: () {},
          onEmby: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KPlexLinkCode), findsOneWidget);
    expect(find.textContaining('plex.tv/link', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Jellyfin panel', () {
    final authRequests = <String>[];
    final authBodies = <Map<String, dynamic>>[];

    var qcApproved = true;

    JellyfinConnectionAuthService fakeAuth({bool quickConnect = false}) {
      http.Response json(Object body) =>
          http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
      return JellyfinConnectionAuthService(
        clientName: 'Kinora',
        clientVersion: 'test',
        deviceName: 'TV',
        testHttpClientFactory: () => MockClient((request) async {
          authRequests.add(request.url.path);
          switch (request.url.path) {
            case '/System/Info/Public':
              return json({'Id': 'srv-1', 'ServerName': 'Home', 'Version': '10.9.0'});
            case '/QuickConnect/Enabled':
              return json(quickConnect);
            case '/QuickConnect/Initiate':
              return json({'Code': '654321', 'Secret': 'sec'});
            case '/QuickConnect/Connect':
              return json({'Authenticated': qcApproved});
            case '/Users/AuthenticateByName':
            case '/Users/AuthenticateWithQuickConnect':
              authBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
              return json({
                'AccessToken': 'tok',
                'User': {
                  'Id': 'u1',
                  'Name': 'mateo',
                  'Policy': {'IsAdministrator': false},
                },
              });
          }
          return http.Response('', 404);
        }),
      );
    }

    final saved = <JellyfinConnection>[];
    var connected = 0;
    var ups = 0;
    var lefts = 0;
    final first = FocusNode(debugLabel: 'test.first');

    Future<void> pumpPanel(WidgetTester tester, {bool quickConnect = false}) async {
      tvScreen(tester);
      resetSharedPreferencesForTest();
      saved.clear();
      authRequests.clear();
      authBodies.clear();
      connected = 0;
      ups = 0;
      lefts = 0;
      qcApproved = true;
      final auth = fakeAuth(quickConnect: quickConnect);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: KTvJellyfinPanel(
                firstField: first,
                onUp: () => ups++,
                onLeft: () => lefts++,
                onConnected: () => connected++,
                authServiceFactory: (_) => auth,
                persist: (context, connection) async {
                  saved.add(connection);
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    /// Lets the panel's async sign-in run: real time for the storage and HTTP
    /// mocks, fake time for the polling delays.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    Finder fieldIn(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));

    /// Types into a field the way a remote does: D-pad onto it, Select (opens
    /// the system keyboard), then the keyboard's text.
    Future<void> typeInto(WidgetTester tester, String key, String text) async {
      tester.widget<TextField>(fieldIn(key)).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.enterText(fieldIn(key), text);
      await tester.pump();
    }

    testWidgets('renders the three fields, the connect buttons and the keyboard hint', (tester) async {
      await pumpPanel(tester);
      expect(find.byKey(const ValueKey('ktv-jelly-server')), findsOneWidget);
      expect(find.byKey(const ValueKey('ktv-jelly-user')), findsOneWidget);
      expect(find.byKey(const ValueKey('ktv-jelly-password')), findsOneWidget);
      expect(find.text(t.welcome.keyboardHint), findsOneWidget);
      expect(find.text(t.auth.connectToMediaBrowser(product: 'Jellyfin')), findsOneWidget);
      expect(find.text(t.auth.connectToMediaBrowser(product: 'Emby')), findsOneWidget);
      expect(find.text(t.auth.useQuickConnect), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('Emby and Quick Connect share a line, or stack where their labels would be cut', (tester) async {
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));
      Future<(Rect, Rect)> rects(AppLocale locale) async {
        // The languages other than English load on demand.
        await tester.runAsync(() => LocaleSettings.setLocale(locale));
        await pumpPanel(tester);
        Rect of(String label) => tester.getRect(find.ancestor(of: find.text(label), matching: find.byType(KTvButton)));
        return (of(t.auth.connectToMediaBrowser(product: 'Emby')), of(t.auth.useQuickConnect));
      }

      Future<String?> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pump();
        return FocusManager.instance.primaryFocus?.debugLabel;
      }

      var (emby, quick) = await rects(AppLocale.en);
      expect(quick.top, emby.top);
      expect(quick.width, emby.width);

      await tester.pumpWidget(const SizedBox());
      (emby, quick) = await rects(AppLocale.hu);
      expect(quick.top, emby.bottom + KTv.buttonGap);
      expect(quick.width, emby.width);
      first.requestFocus();
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await press(LogicalKeyboardKey.arrowDown);
      }
      final onEmby = FocusManager.instance.primaryFocus?.debugLabel;
      final onQuick = await press(LogicalKeyboardKey.arrowDown);
      expect(onQuick, isNot(onEmby));
      expect(await press(LogicalKeyboardKey.arrowUp), onEmby);
      expect(await press(LogicalKeyboardKey.arrowUp), 'KTvJelly.connect');

      // The tallest card: stacked buttons under an error.
      await typeInto(tester, 'ktv-jelly-server', 'http://192.168.1.20:8096');
      await tester.tap(find.text(t.auth.useQuickConnect));
      await settle(tester);
      expect(find.text(t.auth.quickConnectUnavailable), findsOneWidget);
      expect(tester.getRect(find.byType(KTvJellyfinPanel)).height, lessThan(1000));
    });

    testWidgets('D-pad: Down walks the fields and Up from the server leaves the card', (tester) async {
      await pumpPanel(tester);
      first.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvJelly.user');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvJelly.password');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvJelly.connect');
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
      }
      expect(ups, 1);
    });

    testWidgets('Connect probes the server, signs in with the typed credentials and finishes', (tester) async {
      await pumpPanel(tester);
      await typeInto(tester, 'ktv-jelly-server', 'http://192.168.1.20:8096');
      await typeInto(tester, 'ktv-jelly-user', 'mateo');
      await typeInto(tester, 'ktv-jelly-password', 'hunter2');
      await tester.tap(find.text(t.auth.connectToMediaBrowser(product: 'Jellyfin')));
      await settle(tester);
      expect(authRequests, contains('/Users/AuthenticateByName'));
      expect(authBodies.single['Username'], 'mateo');
      expect(authBodies.single['Pw'], 'hunter2');
      expect(saved, hasLength(1));
      expect(connected, 1);
    });

    testWidgets('an empty server address asks for it instead of connecting', (tester) async {
      await pumpPanel(tester);
      await tester.tap(find.text(t.auth.connectToMediaBrowser(product: 'Jellyfin')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(t.addServer.enterMediaBrowserUrlError(product: 'Jellyfin')), findsOneWidget);
      expect(authRequests, isEmpty);
      expect(connected, 0);
    });

    testWidgets('Quick Connect shows the code, then finishes once approved', (tester) async {
      await pumpPanel(tester, quickConnect: true);
      await typeInto(tester, 'ktv-jelly-server', 'http://192.168.1.20:8096');
      await tester.tap(find.text(t.auth.useQuickConnect));
      await settle(tester);
      expect(authRequests, contains('/QuickConnect/Initiate'));
      expect(saved, hasLength(1));
      expect(connected, 1);
    });

    testWidgets('Quick Connect disabled on the server says so (not "expired")', (tester) async {
      await pumpPanel(tester, quickConnect: false);
      await typeInto(tester, 'ktv-jelly-server', 'http://192.168.1.20:8096');
      await tester.tap(find.text(t.auth.useQuickConnect));
      await settle(tester);
      expect(find.text(t.auth.quickConnectUnavailable), findsOneWidget);
      expect(find.text(t.auth.quickConnectExpired), findsNothing);
      expect(authRequests, isNot(contains('/QuickConnect/Initiate')));
    });

    testWidgets('Left on the code view cancels the poll and leaves the card; a new run is not cut short', (
      tester,
    ) async {
      await pumpPanel(tester, quickConnect: true);
      qcApproved = false;
      await typeInto(tester, 'ktv-jelly-server', 'http://192.168.1.20:8096');
      await tester.tap(find.text(t.auth.useQuickConnect));
      await settle(tester);
      expect(find.byKey(const ValueKey('ktv-jelly-code')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'KTvJelly.cancelQuickConnect');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(lefts, 1);
      expect(find.byKey(const ValueKey('ktv-jelly-code')), findsNothing);

      // Connect again: the cancelled run's late finish must not touch the new one.
      await tester.tap(find.text(t.auth.useQuickConnect));
      await settle(tester);
      expect(find.byKey(const ValueKey('ktv-jelly-code')), findsOneWidget);
      expect(saved, isEmpty);

      // Stop the poll so no timer outlives the test.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester);
      expect(lefts, 2);
    });
  });

  testWidgets('the Jellyfin tab shows the panel when the screen supplies it', (tester) async {
    tvScreen(tester);
    resetSharedPreferencesForTest();
    await tester.pumpWidget(
      MaterialApp(
        home: KTvConnectView(
          background: const SizedBox.expand(),
          plexBuilder: (context, node, onUp) => const SizedBox(),
          onJellyfin: () {},
          onEmby: () {},
          jellyfinBuilder: (context, first, onUp, onLeft) =>
              KTvJellyfinPanel(firstField: first, onUp: onUp, onLeft: onLeft, onConnected: () {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Jellyfin').first);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(KTvJellyfinPanel), findsOneWidget);
  });

  testWidgets('Perfiles renders a ring tile per profile', (tester) async {
    tvScreen(tester);
    final owner = Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026));
    final kid = Profile.local(id: 'local-kid', displayName: 'Kid', createdAt: DateTime(2026));
    await tester.pumpWidget(
      MaterialApp(
        home: KTvProfilePicker(
          provider: _Profiles([owner, kid]),
          loading: false,
          switchingId: null,
          canGoBack: false,
          onBack: () {},
          onSelect: (_) {},
          onAdd: () {},
          actionsFor: (_) => const [],
          emptyState: const SizedBox(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('Kid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the launch reveal plays on TV', (tester) async {
    late bool will;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            will = KinoraLaunchReveal.willPlay(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(will, isTrue);
  });
}
