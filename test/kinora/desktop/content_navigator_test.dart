import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/key_event_utils.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
import 'package:plezy/navigation/profile_navigation_scope.dart';
import 'package:plezy/kinora/phone_layout.dart';

class _Page extends StatelessWidget {
  const _Page(this.name, {this.onBuild});
  final String name;
  final void Function(BuildContext context)? onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild?.call(context);
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Center(child: Text(name)),
    );
  }
}

Widget _app({VoidCallback? onCovered, VoidCallback? onUncovered, void Function(BuildContext)? onHomeBuild}) {
  return MaterialApp(
    home: Scaffold(
      body: KinoraDesktopShell(
        sidebarBuilder: (_, collapsed, _) => const SizedBox(key: Key('sidebar'), width: 100, height: 100),
        body: KinoraContentNavigator(
          home: Builder(builder: (context) => _Page('home', onBuild: onHomeBuild)),
          onCovered: onCovered,
          onUncovered: onUncovered,
        ),
      ),
    ),
  );
}

BuildContext _ctx(WidgetTester tester, String text) => tester.element(find.text(text));

void main() {
  setUp(() => debugKinoraDesktopOverride = true);
  tearDown(() => debugKinoraDesktopOverride = null);

  testWidgets('a page pushed from the content keeps the sidebar and clears it', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var covered = 0;
    var uncovered = 0;
    await tester.pumpWidget(_app(onCovered: () => covered++, onUncovered: () => uncovered++));
    await tester.pumpAndSettle();

    unawaited(Navigator.of(_ctx(tester, 'home')).push(MaterialPageRoute<void>(builder: (_) => const _Page('detail'))));
    await tester.pumpAndSettle();

    expect(find.text('detail'), findsOneWidget);
    expect(find.byKey(const Key('sidebar')), findsOneWidget);
    expect(covered, 1);
    // The page sits in the shell's MediaQuery: it clears the sidebar.
    expect(MediaQuery.paddingOf(_ctx(tester, 'detail')).left, KDesktop.footprint(collapsed: false));
    expect(KinoraContentNavigator.hasPages, isTrue);

    expect(await KinoraContentNavigator.maybePopCurrent(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('detail'), findsNothing);
    expect(uncovered, 1);
    expect(await KinoraContentNavigator.maybePopCurrent(), isFalse);
  });

  testWidgets('the player route is pushed above the sidebar', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    unawaited(Navigator.of(_ctx(tester, 'home')).push(MaterialPageRoute<void>(builder: (_) => const _Page('detail'))));
    await tester.pumpAndSettle();

    final root = kinoraRootNavigator(_ctx(tester, 'detail'));
    expect(root, isNot(Navigator.of(_ctx(tester, 'detail'))));
    unawaited(root.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('player')))));
    await tester.pumpAndSettle();

    expect(find.text('player'), findsOneWidget);
    expect(find.byKey(const Key('sidebar')), findsNothing);
    expect(find.text('detail'), findsNothing);

    root.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sidebar')), findsOneWidget);
    expect(find.text('detail'), findsOneWidget);
  });

  testWidgets('Esc on a page pops the content navigator only', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    unawaited(Navigator.of(_ctx(tester, 'home')).push(MaterialPageRoute<void>(builder: (_) => const _Page('detail'))));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('detail'), findsNothing);
    expect(find.text('home'), findsOneWidget);
    expect(find.byKey(const Key('sidebar')), findsOneWidget);
  });

  testWidgets('choosing a sidebar item pops every page back to the tabs', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final nav = Navigator.of(_ctx(tester, 'home'));
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const _Page('one'))));
    await tester.pumpAndSettle();
    unawaited(Navigator.of(_ctx(tester, 'one')).push(MaterialPageRoute<void>(builder: (_) => const _Page('two'))));
    await tester.pumpAndSettle();

    KinoraContentNavigator.popToRoot();
    await tester.pumpAndSettle();

    expect(find.text('two'), findsNothing);
    expect(find.text('one'), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a page under the player is told it was covered and uncovered', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = <String>[];
    final rootObserver = RouteObserver<PageRoute<dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [rootObserver],
        home: Scaffold(
          body: ProfileNavigationScope(
            navigatorKey: GlobalKey<NavigatorState>(),
            routeObserver: rootObserver,
            mainScaffoldMessengerKey: GlobalKey<ScaffoldMessengerState>(),
            child: KinoraDesktopShell(
              sidebarBuilder: (_, _, _) => const SizedBox(key: Key('sidebar'), width: 100, height: 100),
              body: const KinoraContentNavigator(home: _Page('home')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(Navigator.of(_ctx(tester, 'home')).push(MaterialPageRoute<void>(builder: (_) => _Watcher(log))));
    await tester.pumpAndSettle();

    final root = kinoraRootNavigator(_ctx(tester, 'watcher'));
    unawaited(root.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('player')))));
    await tester.pumpAndSettle();
    root.pop();
    await tester.pumpAndSettle();

    expect(log, ['push', 'pushNext', 'popNext']);
  });

  testWidgets('a page is covered by a route on a navigator ABOVE the profile one (profile switcher)', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = <String>[];
    final rootKey = GlobalKey<NavigatorState>();
    final rootObserver = RouteObserver<PageRoute<dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: rootKey,
        // The profile session: a navigator of its own inside the app's route.
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: ProfileNavigationScope(
                navigatorKey: GlobalKey<NavigatorState>(),
                routeObserver: rootObserver,
                mainScaffoldMessengerKey: GlobalKey<ScaffoldMessengerState>(),
                child: KinoraDesktopShell(
                  sidebarBuilder: (_, _, _) => const SizedBox(key: Key('sidebar'), width: 100, height: 100),
                  body: const KinoraContentNavigator(home: _Page('home')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(Navigator.of(_ctx(tester, 'home')).push(MaterialPageRoute<void>(builder: (_) => _Watcher(log))));
    await tester.pumpAndSettle();

    unawaited(rootKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('who')))));
    await tester.pumpAndSettle();
    rootKey.currentState!.pop();
    await tester.pumpAndSettle();

    expect(log, ['push', 'pushNext', 'popNext']);
  });
}

class _Watcher extends StatefulWidget {
  const _Watcher(this.log);
  final List<String> log;

  @override
  State<_Watcher> createState() => _WatcherState();
}

class _WatcherState extends State<_Watcher> with RouteAware {
  RouteObserver<PageRoute<dynamic>>? _observer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Like the media detail page: the observer of the profile scope it sees.
    _observer?.unsubscribe(this);
    _observer = ProfileNavigationScope.of(context).routeObserver..subscribe(this, ModalRoute.of(context)! as PageRoute);
  }

  @override
  void dispose() {
    _observer?.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPush() => widget.log.add('push');
  @override
  void didPushNext() => widget.log.add('pushNext');
  @override
  void didPopNext() => widget.log.add('popNext');

  @override
  Widget build(BuildContext context) => const Text('watcher');
}
