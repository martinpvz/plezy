import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/page_transitions.dart';
import 'package:plezy/kinora/shell/kinora_shell.dart';
import 'package:plezy/kinora/tokens.dart';

import '../../test_helpers/frame_audit.dart';

// The phone bar: Inicio, Películas, Series, TV (+ the Search circle).
const _items = [
  KinoraTabItem(icon: Symbols.home_rounded, label: 'Home'),
  KinoraTabItem(icon: Symbols.movie_rounded, label: 'Movies'),
  KinoraTabItem(icon: Symbols.tv_gen_rounded, label: 'Shows'),
  KinoraTabItem(icon: Symbols.live_tv_rounded, label: 'TV'),
];

/// Minimal MainScreen stand-in: four list tabs plus Search, same wiring as the
/// app (selection state lives in the parent, the shell reports taps).
class _Harness extends StatefulWidget {
  const _Harness({this.initial = 0});
  final int initial;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late int tab = widget.initial; // 0..3 = _items, 4 = search
  final selections = <int>[];
  final controllers = [for (var i = 0; i < 5; i++) ScrollController()];

  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _list(int i) => ListView.builder(
    key: PageStorageKey('tab$i'),
    controller: controllers[i],
    itemCount: 60,
    itemBuilder: (context, row) => Container(
      height: 80,
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        gradient: LinearGradient(
          colors: [HSVColor.fromAHSV(1, (row * 37 + i * 90) % 360.0, .7, .9).toColor(), const Color(0xFF202024)],
        ),
      ),
      child: Text('Tab $i row $row'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return KinoraShell(
      body: KinoraFadeIndexedStack(index: tab, children: [for (var i = 0; i < 5; i++) _list(i)]),
      items: _items,
      selectedIndex: tab < 4 ? tab : -1,
      selectionKey: tab,
      onTabSelected: (i) {
        selections.add(i);
        setState(() => tab = i);
      },
      showSearch: true,
      searchSelected: tab == 4,
      onSearch: () => setState(() => tab = 4),
      onHome: () => setState(() => tab = 0),
    );
  }
}

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  final bytes = await file.readAsBytes();
  await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}

Future<void> _pumpHarness(WidgetTester tester, {int initial = 0, TextDirection? direction}) async {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(bottom: 34 * 3, top: 47 * 3);
  tester.view.viewPadding = const FakeViewPadding(bottom: 34 * 3, top: 47 * 3);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {TargetPlatform.android: KinoraPageTransitionsBuilder()},
        ),
      ),
      home: RepaintBoundary(
        key: const ValueKey('shot'),
        child: direction == null
            ? _Harness(initial: initial)
            : Directionality(
                textDirection: direction,
                child: _Harness(initial: initial),
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Writes a PNG of the screen when KINORA_SHOT_DIR is set (manual visual
/// check; nothing is committed or compared).
Future<void> _shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['KINORA_SHOT_DIR'];
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Color? _labelColor(WidgetTester tester, String label) => tester.widget<Text>(find.text(label)).style?.color;

Rect _capsuleRect(WidgetTester tester) {
  // The capsule is the first PositionedDirectional of the bar's Stack.
  final positioned = find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(PositionedDirectional));
  return tester.getRect(positioned.first);
}

/// The path bounds, on screen, of each glass clip of the bar (the capsule, then
/// the search circle), as of the last paint.
List<Rect> _clipBounds(WidgetTester tester) => [
  for (final e
      in find
          .descendant(
            of: find.byType(KinoraTabBar),
            matching: find.byElementPredicate((e) => e.renderObject is RenderBackdropClip),
          )
          .evaluate())
    MatrixUtils.transformRect(
      (e.renderObject! as RenderBackdropClip).getTransformTo(null),
      (e.renderObject! as RenderBackdropClip).lastClip!.getBounds(),
    ),
];

void main() {
  setUpAll(() async {
    await _loadFont('Inter', 'assets/fonts/InterVariable.ttf');
    final home = Platform.environment['PUB_CACHE'] ?? '${Platform.environment['HOME']}/.pub-cache';
    final symbols = Directory('$home/hosted/pub.dev')
        .listSync()
        .whereType<Directory>()
        .where((d) => d.path.contains('material_symbols_icons-'))
        .map((d) => '${d.path}/lib/fonts/MaterialSymbolsRounded.ttf')
        .firstOrNull;
    if (symbols != null) await _loadFont('packages/material_symbols_icons/MaterialSymbolsRounded', symbols);
  });

  testWidgets('switches tabs: white highlight moves, icons keep one size, tab state survives', (tester) async {
    await _pumpHarness(tester);
    await _shot(tester, 'shell_home');

    expect(_labelColor(tester, 'Home'), KColors.tabActive);
    expect(_labelColor(tester, 'Movies'), KColors.tabIdle);

    // Scroll Home a bit (stays expanded: under the flip distance).
    final state = tester.state<_HarnessState>(find.byType(_Harness));
    state.controllers[0].jumpTo(20);
    await tester.pump();

    await tester.tap(find.text('Movies'));
    await tester.pump();
    expect(state.selections, [1]);
    // Mid-spring: the pill is between the two tabs.
    await tester.pump(const Duration(milliseconds: 60));
    await _shot(tester, 'shell_switching');
    await tester.pumpAndSettle();
    await _shot(tester, 'shell_movies');

    expect(_labelColor(tester, 'Movies'), KColors.tabActive);
    expect(_labelColor(tester, 'Home'), KColors.tabIdle);

    // Same size for selected and unselected icons.
    final iconSizes = tester
        .widgetList<Icon>(find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(Icon)))
        .where((i) => i.icon != Symbols.search_rounded)
        .map((i) => i.size)
        .toSet();
    expect(iconSizes, {26.0});
    final selectedIcon = tester.widget<Icon>(
      find.descendant(of: find.byType(KinoraTabBar), matching: find.byIcon(Symbols.movie_rounded)),
    );
    expect(selectedIcon.fill, 1);
    expect(selectedIcon.color, KColors.tabActive);
    final idleIcon = tester.widget<Icon>(
      find.descendant(of: find.byType(KinoraTabBar), matching: find.byIcon(Symbols.home_rounded)),
    );
    expect(idleIcon.fill, 0);
    expect(idleIcon.color, KColors.tabIdle);

    // Back to Home: its scroll offset was kept alive.
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(state.controllers[0].offset, 20);
  });

  testWidgets('content pads for the bar via MediaQuery and KinoraShellInsets', (tester) async {
    await _pumpHarness(tester);
    final ctx = tester.element(find.text('Tab 0 row 0'));
    final insets = KinoraShellInsets.of(ctx);
    expect(insets.barBottom, 34 + KShellGeometry.bottomGap);
    expect(insets.bottom, 34 + KShellGeometry.bottomGap + KShellGeometry.barHeight);
    // ListView consumed the padding; read it above the list.
    final above = tester.element(find.byType(KinoraFadeIndexedStack));
    expect(MediaQuery.paddingOf(above).bottom, insets.bottom);
    expect(MediaQuery.viewPaddingOf(above).bottom, 34);

    final bar = tester.getRect(find.byType(KinoraTabBar));
    expect(bar.bottom, 844 - 34 - KShellGeometry.bottomGap);
    expect(bar.height, KShellGeometry.barHeight);
  });

  testWidgets('scrolling down minimises the bar, scrolling up expands it', (tester) async {
    await _pumpHarness(tester);
    final expandedWidth = _capsuleRect(tester).width;

    await tester.drag(find.text('Tab 0 row 2'), const Offset(0, -400));
    await tester.pumpAndSettle();
    await _shot(tester, 'shell_collapsed');
    expect(_capsuleRect(tester).width, closeTo(KShellGeometry.circle, 0.5));
    // The circle shows the active tab's icon, white.
    final circleIcon = tester.widget<Icon>(
      find.descendant(of: find.byType(KinoraTabBar), matching: find.byIcon(Symbols.home_rounded)),
    );
    expect(circleIcon.color, KColors.tabActive);

    await tester.drag(find.text('Tab 0 row 5'), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(_capsuleRect(tester).width, closeTo(expandedWidth, 0.5));
  });

  testWidgets('tapping the active tab scrolls it to the top', (tester) async {
    await _pumpHarness(tester);
    final state = tester.state<_HarnessState>(find.byType(_Harness));
    state.controllers[0].jumpTo(1500);
    await tester.pumpAndSettle();
    // The jump collapsed the bar; tapping the circle expands it.
    await tester.tapAt(_capsuleRect(tester).center);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(state.controllers[0].offset, 0);
  });

  testWidgets('Search tab: the bar becomes the Home circle at the contract geometry', (tester) async {
    await _pumpHarness(tester);
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pumpAndSettle();
    await _shot(tester, 'shell_search');

    final circle = _capsuleRect(tester);
    expect(circle.left, KShellGeometry.side);
    expect(circle.width, KShellGeometry.circle);
    expect(circle.height, KShellGeometry.circle);
    expect(circle.bottom, 844 - 34 - KShellGeometry.bottomGap);

    // The home circle takes the user back to Home.
    await tester.tapAt(circle.center);
    await tester.pumpAndSettle();
    expect(tester.state<_HarnessState>(find.byType(_Harness)).tab, 0);
    expect(_labelColor(tester, 'Home'), KColors.tabActive);
  });

  testWidgets('the bar has no orange: active pure white, idle white at 55 %, white Home circle', (tester) async {
    expect(KColors.tabActive, const Color(0xFFFFFFFF));
    expect(KColors.tabIdle.toARGB32() & 0xFFFFFF, 0xFFFFFF);
    expect(KColors.tabIdle.a, closeTo(0.55, 0.01));

    await _pumpHarness(tester, initial: 2);
    for (final label in ['Home', 'Movies', 'TV']) {
      expect(_labelColor(tester, label), KColors.tabIdle);
    }
    expect(_labelColor(tester, 'Shows'), KColors.tabActive);

    // Search: the Home circle's house is white.
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pumpAndSettle();
    final colors = tester
        .widgetList<Icon>(find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(Icon)))
        .map((icon) => icon.color)
        .toSet();
    expect(colors, isNot(contains(const Color(0xFFD2602C))));
    final house = tester.widgetList<Icon>(
      find.descendant(of: find.byType(KinoraTabBar), matching: find.byIcon(Symbols.home_rounded)),
    );
    expect(house.map((icon) => icon.color), everyElement(KColors.tabActive));
  });

  testWidgets('Search tab with the keyboard up: the circle rides the gap above the keyboard, once', (tester) async {
    await _pumpHarness(tester, initial: 4);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    // Android zeroes padding under the keyboard; viewPadding keeps the system inset.
    tester.view.padding = const FakeViewPadding(top: 47 * 3);
    await tester.pumpAndSettle();

    // max(system inset, keyboard) + gap — not keyboard + system inset + gap.
    expect(_capsuleRect(tester).bottom, 844 - 300 - KShellGeometry.bottomGap);
  });

  testWidgets('the keyboard animating does not rebuild the bar', (tester) async {
    await _pumpHarness(tester, initial: 4);
    final before = tester.widget<KinoraTabBar>(find.byType(KinoraTabBar));
    // A few frames of the keyboard rising: the shell follows the inset, the
    // bar's own subtree is handed back as it was.
    for (final inset in [40.0, 120.0, 300.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset * 3);
      await tester.pump();
      expect(tester.widget<KinoraTabBar>(find.byType(KinoraTabBar)), same(before));
    }
    await tester.pumpAndSettle();
    expect(_capsuleRect(tester).bottom, 844 - 300 - KShellGeometry.bottomGap);
  });

  testWidgets('the tabs fade through their colours while the bar collapses: no opacity layer over them', (
    tester,
  ) async {
    await _pumpHarness(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    // Mid-collapse: the labels are still there, translucent.
    final colour = _labelColor(tester, 'Movies');
    expect(colour, isNotNull);
    expect(colour!.a, lessThan(KColors.tabIdle.a));
    expect(
      find.ancestor(
        of: find.text('Movies'),
        matching: find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(Opacity)),
      ),
      findsNothing,
    );
    await tester.pumpAndSettle();
  });

  for (final rtl in [false, true]) {
    testWidgets(
      'while the bar morphs, the clip bounds of its glass stay one size and the blur stays on${rtl ? ' (RTL)' : ''}',
      (tester) async {
        await _pumpHarness(tester, direction: rtl ? TextDirection.rtl : null);
        // Each glass clip's path bounds on screen.
        List<Rect> bounds() => _clipBounds(tester);
        bool filtersOn() => tester
            .widgetList<BackdropFilter>(
              find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(BackdropFilter)),
            )
            .every((f) => f.enabled);

        Future<List<List<Rect>>> morph() async {
          final frames = <List<Rect>>[];
          await tester.pump();
          while (tester.binding.hasScheduledFrame && frames.length < 200) {
            expect(filtersOn(), isTrue);
            frames.add(bounds());
            await tester.pump(const Duration(milliseconds: 8));
          }
          expect(filtersOn(), isTrue);
          return frames;
        }

        void expectStable(List<List<Rect>> frames, {int glasses = 2}) {
          expect(frames.length, greaterThan(15));
          expect(frames.first.length, greaterThanOrEqualTo(glasses)); // the capsule, and the search circle
          // The last frame is the bar at rest (the clip is the shape again).
          for (final f in frames.take(frames.length - 1)) {
            for (var i = 0; i < f.length && i < glasses; i++) {
              expect(f[i].left, closeTo(frames.first[i].left, 0.001));
              expect(f[i].top, closeTo(frames.first[i].top, 0.001));
              expect(f[i].right, closeTo(frames.first[i].right, 0.001));
              expect(f[i].bottom, closeTo(frames.first[i].bottom, 0.001));
            }
          }
        }

        // Collapse.
        await tester.drag(find.byType(ListView).first, const Offset(0, -300));
        expectStable(await morph());
        expect(_capsuleRect(tester).width, closeTo(KShellGeometry.circle, 0.5));

        // Expand again.
        await tester.tapAt(_capsuleRect(tester).center);
        expectStable(await morph());
        expect(_capsuleRect(tester).width, greaterThan(KShellGeometry.circle * 2));
        await tester.pumpAndSettle();

        if (rtl) return;

        // Search selected: the capsule shrinks to the Home circle while the Search
        // circle shrinks, fades and scales away.
        // (The Search circle itself is also scaled by its press feedback right
        // after the tap, which the bar cannot compensate: check the capsule.)
        await tester.tap(find.bySemanticsLabel('Search'));
        expectStable(await morph(), glasses: 1);
        await tester.pumpAndSettle();

        // And back home.
        await tester.tapAt(_capsuleRect(tester).center);
        expectStable(await morph(), glasses: 1);
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets('while a page slides the shell sideways, the clip bounds of the bar\'s glass stay one rect on screen', (
    tester,
  ) async {
    await _pumpHarness(tester);
    final screen = Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    bool filtersOn() => tester
        .widgetList<BackdropFilter>(
          find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(BackdropFilter)),
        )
        .every((f) => f.enabled);

    final restBounds = _clipBounds(tester);
    expect(restBounds, hasLength(2));
    final restLeft = _capsuleRect(tester).left;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    var slid = false;

    // The bounds that are on screen, per glass, on each frame.
    Future<List<List<Rect>>> frames() async {
      final out = <List<Rect>>[];
      await tester.pump();
      while (tester.binding.hasScheduledFrame && out.length < 200) {
        expect(filtersOn(), isTrue);
        slid |= _capsuleRect(tester).left < restLeft - 50;
        out.add([for (final r in _clipBounds(tester)) r.intersect(screen)]);
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(filtersOn(), isTrue);
      return out;
    }

    void expectOneRect(List<List<Rect>> fs, {required bool push}) {
      expect(fs.length, greaterThan(15));
      // The first frame of a push and the last of a pop are where the bounds
      // switch (one allocation); every frame in between is the same rect.
      final inner = (push ? fs.skip(1) : fs.take(fs.length - 1)).toList();
      final first = inner.first;
      for (final f in inner) {
        expect(f, hasLength(2));
        for (var i = 0; i < 2; i++) {
          expect(f[i].left, closeTo(first[i].left, 0.001));
          expect(f[i].top, closeTo(first[i].top, 0.001));
          expect(f[i].right, closeTo(first[i].right, 0.001));
          expect(f[i].bottom, closeTo(first[i].bottom, 0.001));
        }
      }
      // Shape and bounds cover the same rows as at rest.
      for (var i = 0; i < 2; i++) {
        expect(first[i].top, lessThanOrEqualTo(restBounds[i].top));
        expect(first[i].bottom, greaterThanOrEqualTo(restBounds[i].bottom));
      }
    }

    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Settings')))));
    final pushed = await frames();
    expectOneRect(pushed, push: true);
    expect(slid, isTrue); // the bar did move
    await tester.pumpAndSettle();

    navigator.pop();
    final popped = await frames();
    expectOneRect(popped, push: false);
    // The same rect going in and out.
    expect(popped.first[0], pushed[2][0]);
    expect(popped.first[1], pushed[2][1]);
    await tester.pumpAndSettle();
    expect(_capsuleRect(tester).left, closeTo(restLeft, 0.01));
  });

  testWidgets('a morph frame builds little: the tabs are not rebuilt on every tick', (tester) async {
    await _pumpHarness(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    final frames = <FrameCost>[];
    await tester.pump();
    while (tester.binding.hasScheduledFrame && frames.length < 200) {
      frames.add(await auditFrame(tester));
    }
    expect(frames.length, greaterThan(15));
    final builds = [for (final f in frames) f.buildCount]..sort();
    // The tabs (four labels and icons, and the Pressables around them) were
    // rebuilt on every frame of the fade (~48 builds a frame, ~25 frames).
    // Now only when its colours step.
    final withTabs = frames.where((f) => f.built(Text) > 0).length;
    expect(withTabs, lessThanOrEqualTo(8), reason: 'frames that rebuilt the tab labels');
    expect(frames.fold<int>(0, (sum, f) => sum + f.built(Text)), lessThanOrEqualTo(4 * 8));
    expect(builds[builds.length ~/ 2], lessThanOrEqualTo(14), reason: 'median builds of a morph frame');
    expect(builds.fold<int>(0, (a, b) => a + b) / builds.length, lessThanOrEqualTo(20), reason: 'mean builds');
  });

  testWidgets('the bar keeps its glass while it changes size, and the change ends in about half a second', (
    tester,
  ) async {
    await _pumpHarness(tester);
    Iterable<BackdropFilter> barFilters() => tester.widgetList<BackdropFilter>(
      find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(BackdropFilter)),
    );
    expect(barFilters(), isNotEmpty);

    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pump();
    var frames = 0;
    while (tester.binding.hasScheduledFrame && frames < 200) {
      // Mid-collapse the capsule is still real glass: never see-through.
      expect(barFilters().every((f) => f.enabled), isTrue);
      await tester.pump(const Duration(milliseconds: 8));
      frames++;
    }
    expect(_capsuleRect(tester).width, closeTo(KShellGeometry.circle, 0.5));
    // ~520 ms of spring at 120 Hz (plus the drag's own settling), not ~810.
    expect(frames * 8, lessThan(700));
  });

  testWidgets('a slow scroll drifting back a little does not expand the bar again', (tester) async {
    await _pumpHarness(tester);
    await tester.drag(find.text('Tab 0 row 2'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(_capsuleRect(tester).width, closeTo(KShellGeometry.circle, 0.5));

    // 40 px back up: past the way down's threshold, short of the way up's.
    await tester.dragFrom(const Offset(200, 400), const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(_capsuleRect(tester).width, closeTo(KShellGeometry.circle, 0.5));
  });

  group('a page over the shell', () {
    Future<(ScrollController, NavigatorState)> pumpShell(WidgetTester tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: KinoraShell(
            body: ListView.builder(
              controller: controller,
              itemCount: 60,
              itemBuilder: (context, row) => SizedBox(height: 80, child: Text('row $row')),
            ),
            items: _items,
            selectedIndex: 0,
            selectionKey: 0,
            onTabSelected: (_) {},
            showSearch: true,
            searchSelected: false,
            onSearch: () {},
            onHome: () {},
          ),
        ),
      );
      return (controller, Navigator.of(tester.element(find.byType(KinoraShell))));
    }

    bool barCollapsed(WidgetTester tester) =>
        tester.widget<KinoraTabBar>(find.byType(KinoraTabBar, skipOffstage: false)).collapsed;

    testWidgets('while it slides in, covers the shell and slides out, the list under it leaves the bar alone', (
      tester,
    ) async {
      final (controller, navigator) = await pumpShell(tester);
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('page')))));
      await tester.pump();
      // Mid-slide, and then at rest: the list moves (corrected, restored),
      // far past the distance that collapses the bar.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        controller.jumpTo(300.0 + i * 200);
        await tester.pump();
        expect(barCollapsed(tester), isFalse, reason: 'the page is on top (frame $i)');
      }
      await tester.pumpAndSettle();
      controller.jumpTo(100);
      await tester.pump();
      expect(barCollapsed(tester), isFalse);

      navigator.pop();
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        controller.jumpTo(600.0 + i * 100);
        await tester.pump();
        expect(barCollapsed(tester), isFalse, reason: 'the page is leaving (frame $i)');
      }
      await tester.pumpAndSettle();

      // Uncovered again, the user scrolling collapses it as before.
      controller.jumpTo(0);
      await tester.pump();
      controller.jumpTo(40);
      await tester.pump();
      controller.jumpTo(120);
      await tester.pump();
      expect(barCollapsed(tester), isTrue);
    });
  });
}
