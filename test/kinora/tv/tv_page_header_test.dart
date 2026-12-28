import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/browse/tv_browse_kit.dart';
import 'package:plezy/kinora/tv/search/tv_search.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';

void main() {
  setUpAll(() => LocaleSettings.setLocale(AppLocale.es));
  setUp(() => debugKinoraTvLookOverride = true);
  tearDown(() => debugKinoraTvLookOverride = null);

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  }

  testWidgets('a page header puts the name on the margin and keeps its height with or without chips', (tester) async {
    for (final chips in [null, const SizedBox(height: KTv.pillHeight, key: ValueKey('chips'))]) {
      await pump(
        tester,
        Column(
          children: [KTvPageHeader(title: 'Descargas', chips: chips)],
        ),
      );
      expect(tester.getTopLeft(find.text('Descargas')), const Offset(KTv.padH, kTvPageTitleTop));
      expect(tester.getSize(find.byType(KTvPageHeader)).height, kTvPageHeaderHeight);
    }
  });

  testWidgets('no keyboard key covers another when it grows under focus', (tester) async {
    await pump(
      tester,
      Center(
        child: KTvKeyboard(onChar: (_) {}, onSpace: () {}, onDelete: () {}, onUp: () {}, onDown: () {}, onRight: () {}),
      ),
    );
    final keys = find.byType(KTvFocusable);
    final widgets = tester.widgetList<KTvFocusable>(keys).toList();
    final rects = [for (var i = 0; i < widgets.length; i++) tester.getRect(keys.at(i))];
    for (var i = 0; i < rects.length; i++) {
      final scale = widgets[i].scale;
      final grown = Rect.fromCenter(
        center: rects[i].center,
        width: rects[i].width * scale,
        height: rects[i].height * scale,
      );
      for (var j = 0; j < rects.length; j++) {
        if (i != j) expect(grown.overlaps(rects[j]), isFalse, reason: 'key $i over key $j');
      }
    }
  });
}
