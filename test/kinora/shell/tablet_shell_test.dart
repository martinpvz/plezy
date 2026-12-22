import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/shell/geometry.dart';
import 'package:plezy/kinora/shell/kinora_shell.dart';
import 'package:plezy/kinora/shell/tab_bar.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/utils/platform_detector.dart';

const _items = [
  KinoraTabItem(icon: Symbols.home_rounded, label: 'Home'),
  KinoraTabItem(icon: Symbols.movie_rounded, label: 'Movies'),
  KinoraTabItem(icon: Symbols.tv_gen_rounded, label: 'Shows'),
  KinoraTabItem(icon: Symbols.live_tv_rounded, label: 'TV'),
];

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

class _Gate extends StatelessWidget {
  const _Gate(this.out);
  final List<bool> out;

  @override
  Widget build(BuildContext context) {
    out
      ..clear()
      ..addAll([
        kinoraPhoneLayout(context),
        kinoraTablet(context),
        kinoraTabletLandscape(context),
        PlatformDetector.shouldUseLandscapeNavigationRail(context) && !kinoraPhoneLayout(context),
      ]);
    return const SizedBox();
  }
}

Future<List<bool>> _gate(WidgetTester tester, Size size, {TargetPlatform platform = TargetPlatform.android}) async {
  _size(tester, size);
  final out = <bool>[];
  await tester.pumpWidget(const SizedBox()); // a fresh tree: the theme would animate between platforms
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: platform),
      home: _Gate(out),
    ),
  );
  return out.toList();
}

Future<Rect> _bar(WidgetTester tester, Size size, {bool search = true}) async {
  _size(tester, size);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: KinoraShell(
        body: const SizedBox.expand(),
        items: _items,
        selectedIndex: 0,
        selectionKey: 0,
        onTabSelected: (_) {},
        showSearch: search,
        searchSelected: false,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.getRect(
    find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(PositionedDirectional)).first,
  );
}

Rect _searchRect(WidgetTester tester) =>
    tester.getRect(find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(PositionedDirectional)).last);

void main() {
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    debugKinoraPhoneLookOverride = null;
    TvDetectionService.debugReset();
  });

  group('gate', () {
    testWidgets('phone (portrait and landscape): phone layout, not a tablet', (tester) async {
      expect(await _gate(tester, const Size(412, 915)), [true, false, false, false]);
      expect(await _gate(tester, const Size(915, 412)), [true, false, false, false]);
    });

    testWidgets('tablet portrait and landscape: phone layout, tablet, no rail', (tester) async {
      expect(await _gate(tester, const Size(820, 1180)), [true, true, false, false]);
      expect(await _gate(tester, const Size(1180, 820)), [true, true, true, false]);
      expect(await _gate(tester, const Size(800, 1280), platform: TargetPlatform.iOS), [true, true, false, false]);
      expect(await _gate(tester, const Size(1280, 800)), [true, true, true, false]);
    });

    testWidgets('rotating a tablet does not change the phone/tablet answer', (tester) async {
      final out = <bool>[];
      _size(tester, const Size(820, 1180));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: _Gate(out),
        ),
      );
      expect(out.take(2), [true, true]);
      _size(tester, const Size(1180, 820));
      await tester.pump();
      expect(out.take(2), [true, true]);
      expect(out[2], isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TV, automotive and desktop never get the phone layout', (tester) async {
      TvDetectionService.debugSetAppleTVOverride(true);
      expect((await _gate(tester, const Size(1280, 800)))[0], isFalse);
      TvDetectionService.debugReset();
      TvDetectionService.debugSetAutomotiveOverride(true);
      expect((await _gate(tester, const Size(1280, 800)))[0], isFalse);
      TvDetectionService.debugReset();
      expect(await _gate(tester, const Size(1280, 800), platform: TargetPlatform.linux), [false, false, false, false]);
      expect((await _gate(tester, const Size(412, 915), platform: TargetPlatform.macOS))[0], isFalse);
    });

    testWidgets('the override forces the layout at any size', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      expect(await _gate(tester, const Size(1280, 800), platform: TargetPlatform.linux), [true, true, true, false]);
      debugKinoraPhoneLayoutOverride = false;
      expect((await _gate(tester, const Size(412, 915)))[0], isFalse);
    });

    test('isKinoraPhoneDevice follows the look on tablets too', () {
      debugKinoraPhoneLookOverride = true;
      expect(isKinoraPhoneDevice, isTrue);
      debugKinoraPhoneLookOverride = false;
      expect(isKinoraPhoneDevice, isFalse);
      debugKinoraPhoneLookOverride = true;
      TvDetectionService.debugSetAutomotiveOverride(true);
      expect(isKinoraPhoneDevice, isFalse);
    });
  });

  group('capsule', () {
    testWidgets('phone 412x915: unchanged, full width minus the side inset', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      final capsule = await _bar(tester, const Size(412, 915));
      // Old formula: inner = 412 - 32, capsule = inner - 12 - 62.
      expect(capsule.left, 16);
      expect(capsule.width, 380 - 12 - 62);
      expect(capsule.height, 62);
      expect(_searchRect(tester).right, 412 - 16);
      expect(_searchRect(tester).width, 62);
    });

    testWidgets('phone without Search keeps the full inner width', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      final capsule = await _bar(tester, const Size(412, 915), search: false);
      expect(capsule.left, 16);
      expect(capsule.width, 380);
    });

    for (final size in const [Size(820, 1180), Size(1180, 820), Size(800, 1280), Size(1280, 800)]) {
      testWidgets('tablet $size: capsule capped at 520, pair centred', (tester) async {
        debugKinoraPhoneLayoutOverride = true;
        final capsule = await _bar(tester, size);
        expect(capsule.width, KTablet.tabBarMaxWidth);
        final search = _searchRect(tester);
        expect(search.left - capsule.right, 12);
        final pair = Rect.fromLTRB(capsule.left, capsule.top, search.right, capsule.bottom);
        expect(pair.center.dx, closeTo(size.width / 2, 0.01));
      });
    }

    testWidgets('tablet rotation keeps the capsule capped and centred, no exceptions', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      await _bar(tester, const Size(820, 1180));
      _size(tester, const Size(1180, 820));
      await tester.pumpAndSettle();
      final capsule = tester.getRect(
        find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(PositionedDirectional)).first,
      );
      expect(capsule.width, KTablet.tabBarMaxWidth);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow tablet-gated window (600) never overflows the capsule', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      final capsule = await _bar(tester, const Size(600, 900));
      expect(capsule.width, lessThanOrEqualTo(520));
      expect(capsule.left, greaterThanOrEqualTo(16));
      expect(_searchRect(tester).right, lessThanOrEqualTo(600 - 16 + 0.01));
    });
  });

  group('collapsed bar (scrolled)', () {
    Future<void> pumpBar(WidgetTester tester, Size size, {required bool collapsed}) async {
      _size(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: KinoraTabBar(items: _items, selectedIndex: 0, onSelect: (_) {}, collapsed: collapsed),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Rect home(WidgetTester t) =>
        t.getRect(find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(PositionedDirectional)).first);
    Rect search(WidgetTester t) =>
        t.getRect(find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(PositionedDirectional)).last);

    for (final width in const [412.0, 390.0, 360.0]) {
      testWidgets('phone $width: the numbers are as before (circles at the side insets)', (tester) async {
        debugKinoraPhoneLayoutOverride = true;
        await pumpBar(tester, Size(width, 915), collapsed: true);
        expect(home(tester).left, KShellGeometry.side);
        expect(home(tester).width, KShellGeometry.circle);
        expect(search(tester).right, width - KShellGeometry.side);
        expect(search(tester).width, KShellGeometry.circle);
      });
    }

    for (final size in const [Size(1194, 834), Size(1366, 1024), Size(834, 1194)]) {
      testWidgets('tablet $size: circles 12 px apart, centred; expanding returns with no jump', (tester) async {
        debugKinoraPhoneLayoutOverride = true;
        await pumpBar(tester, size, collapsed: false);
        final expandedHome = home(tester);
        final expandedSearch = search(tester);

        await pumpBar(tester, size, collapsed: true);
        final h = home(tester);
        final s = search(tester);
        expect(s.left - h.right, KShellGeometry.gap);
        expect(Rect.fromLTRB(h.left, h.top, s.right, h.bottom).center.dx, closeTo(size.width / 2, 0.01));
        expect(h.width, KShellGeometry.circle);

        await pumpBar(tester, size, collapsed: false);
        expect(home(tester), expandedHome);
        expect(search(tester), expandedSearch);
      });
    }

    testWidgets('tablet: the circles travel on the same spring, monotonically, without leaving the bar', (
      tester,
    ) async {
      debugKinoraPhoneLayoutOverride = true;
      _size(tester, const Size(1194, 834));
      Widget bar(bool collapsed) => MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: KinoraTabBar(items: _items, selectedIndex: 0, onSelect: (_) {}, collapsed: collapsed),
          ),
        ),
      );
      await tester.pumpWidget(bar(false));
      await tester.pumpAndSettle();
      await tester.pumpWidget(bar(true));
      final lefts = <double>[];
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        lefts.add(
          tester
              .getRect(
                find.descendant(of: find.byType(KinoraTabBar), matching: find.byType(PositionedDirectional)).first,
              )
              .left,
        );
      }
      expect(lefts.last, greaterThan(lefts.first)); // moving towards the centre
      expect(lefts.every((l) => l >= KShellGeometry.side), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
