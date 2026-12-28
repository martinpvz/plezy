import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/motion/bitmap_scale.dart';
import 'package:plezy/kinora/tv/home/tv_home_info.dart';
import 'package:plezy/kinora/tv/home/tv_rows.dart';
import 'package:plezy/kinora/tv/tv_button.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_text_swap.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/media_kind.dart';

import '../../test_helpers/media_items.dart';

void main() {
  tearDown(KTvKeyRepeat.reset);

  Color? fillOf(WidgetTester tester, String label) =>
      (tester.widget<Container>(find.ancestor(of: find.text(label), matching: find.byType(Container)).first).decoration!
              as BoxDecoration)
          .color;

  testWidgets('a button is grey glass at rest and solid white with black text once focused, main action included', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            KTvButton(label: 'Reproducir', focusNode: node, onSelect: () {}),
            KTvButton(label: 'Guardar', primary: true, onSelect: () {}),
            KTvButton(label: 'Filtro', size: KTvButtonSize.compact, onSelect: () {}),
          ],
        ),
      ),
    );
    expect(fillOf(tester, 'Reproducir'), KTv.glass);
    expect(fillOf(tester, 'Guardar'), KTv.glassPrimary);
    expect(tester.getSize(find.byType(KTvButton).at(0)).height, 68);
    expect(tester.getSize(find.byType(KTvButton).at(2)).height, 56);

    node.requestFocus();
    await tester.pumpAndSettle();
    expect(fillOf(tester, 'Reproducir'), KTv.focusFill);
    expect(tester.widget<Text>(find.text('Reproducir')).style?.color, KTv.onFocus);
    expect(fillOf(tester, 'Guardar'), KTv.glassPrimary);
  });

  testWidgets('a button built on a node that already has the focus is white; one that loses its node is not', (
    tester,
  ) async {
    final a = FocusNode();
    final b = FocusNode();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    final changes = <String>[];
    Future<void> show({required Key key, required FocusNode first, required FocusNode second}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              KTvButton(
                key: key,
                label: 'Uno',
                focusNode: first,
                onSelect: () {},
                onFocusChange: (focused) => changes.add('Uno $focused'),
              ),
              KTvButton(label: 'Dos', focusNode: second, onSelect: () {}),
            ],
          ),
        ),
      );
      await tester.pump();
    }

    await show(key: const ValueKey(1), first: a, second: b);
    a.requestFocus();
    await tester.pumpAndSettle();
    expect(fillOf(tester, 'Uno'), KTv.focusFill);
    changes.clear();

    // A new button takes over the node: the focus stays, and nobody announces it.
    await show(key: const ValueKey(2), first: a, second: b);
    expect(a.hasFocus, isTrue);
    expect(fillOf(tester, 'Uno'), KTv.focusFill);
    expect(changes, ['Uno true']);
    await tester.pumpAndSettle();
    expect(changes, ['Uno true']);

    // The same button on another node, one without the focus.
    final c = FocusNode();
    addTearDown(c.dispose);
    await show(key: const ValueKey(2), first: c, second: b);
    expect(c.hasFocus, isFalse);
    expect(fillOf(tester, 'Uno'), KTv.glass);
    expect(changes, ['Uno true', 'Uno false']);
  });

  testWidgets('expanded buttons share the width of their panel and hug their label otherwise', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 600,
            child: Column(
              children: [
                KTvButton(label: 'A', expand: true, onSelect: () {}),
                KTvButton(label: 'Un texto más largo', expand: true, onSelect: () {}),
                KTvButton(label: 'B', onSelect: () {}),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(KTvButton).at(0)).width, 600);
    expect(tester.getSize(find.byType(KTvButton).at(1)).width, 600);
    expect(tester.getSize(find.byType(KTvButton).at(2)).width, lessThan(120));
  });

  testWidgets('OK acts at once and sinks the element for a moment', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: KTvButton(label: 'Reproducir', focusNode: node, onSelect: () => selected++),
        ),
      ),
    );
    KBitmapScale scale() => tester.widget<KBitmapScale>(find.byType(KBitmapScale).first);
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(scale().scale, KTv.buttonFocusScale);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    expect(selected, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(scale().scale, lessThan(KTv.buttonFocusScale - 0.02));
    expect(scale().bitmap, isTrue);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(scale().scale, KTv.buttonFocusScale);
    expect(scale().bitmap, isFalse);
    expect(selected, 1);
  });

  testWidgets('reduced motion: OK acts without moving anything', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
        home: Center(
          child: KTvButton(label: 'Reproducir', focusNode: node, onSelect: () => selected++),
        ),
      ),
    );
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(selected, 1);
    expect(tester.widget<KBitmapScale>(find.byType(KBitmapScale).first).scale, KTv.buttonFocusScale);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a text swap never shows both texts', (tester) async {
    Future<void> show(String text) => tester.pumpWidget(
      MaterialApp(
        home: KTvTextSwap(child: Text(text, key: ValueKey(text))),
      ),
    );
    double opacity() => tester
        .widget<FadeTransition>(find.descendant(of: find.byType(KTvTextSwap), matching: find.byType(FadeTransition)))
        .opacity
        .value;
    await show('Uno');
    expect(opacity(), 1);
    await show('Dos');
    await tester.pump(const Duration(milliseconds: 45));
    expect(find.text('Uno'), findsOneWidget);
    expect(find.text('Dos'), findsNothing);
    expect(opacity(), lessThan(1));

    // A third text while the first is leaving: the second is never shown.
    await show('Tres');
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('Uno'), findsNothing);
    expect(find.text('Dos'), findsNothing);
    expect(find.text('Tres'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(opacity(), 1);

    // Back to the text that was leaving.
    await show('Cuatro');
    await tester.pump(const Duration(milliseconds: 30));
    await show('Tres');
    await tester.pumpAndSettle();
    expect(find.text('Tres'), findsOneWidget);
    expect(opacity(), 1);
  });

  testWidgets('the titles of the other rows step back while one row has the D-pad', (tester) async {
    final a = KTvRowFocus();
    final b = KTvRowFocus();
    final above = FocusNode();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    addTearDown(above.dispose);
    final nav = KTvNav()..targets = [a, b];
    Widget row(KTvRowFocus focus, String title) => KTvCardRow(
      focus: focus,
      nav: nav,
      title: title,
      itemCount: 2,
      cardHeight: 100,
      itemExtent: 100,
      itemBuilder: (_, i) => KTvFocusable(index: i, child: const SizedBox(width: 100, height: 100)),
    );
    Future<void> show({bool first = true}) => tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: [
              Focus(focusNode: above, child: const SizedBox(height: 10)),
              if (first) row(a, 'Una'),
              row(b, 'Otra'),
            ],
          ),
        ),
      ),
    );
    await show();
    double opacity(String title) => tester
        .widget<AnimatedOpacity>(find.ancestor(of: find.text(title), matching: find.byType(AnimatedOpacity)))
        .opacity;
    expect(opacity('Una'), 1);
    expect(opacity('Otra'), 1);
    a.requestFocus();
    await tester.pumpAndSettle();
    expect(opacity('Una'), 1);
    expect(opacity('Otra'), KTvRowTitleDim.dimmed);
    nav.move(a, up: false);
    await tester.pumpAndSettle();
    expect(opacity('Una'), KTvRowTitleDim.dimmed);
    expect(opacity('Otra'), 1);
    above.requestFocus();
    await tester.pumpAndSettle();
    expect(opacity('Una'), 1);
    expect(opacity('Otra'), 1);

    // The active row can leave from behind a page (its last title was finished there): the others light up again.
    a.requestFocus();
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        PageRouteBuilder<void>(
          opaque: false,
          pageBuilder: (_, _, _) => const Focus(autofocus: true, child: SizedBox()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(opacity('Otra'), KTvRowTitleDim.dimmed, reason: 'covered, the page behind stays as it was');
    await show(first: false);
    await tester.pumpAndSettle();
    expect(find.text('Una'), findsNothing);
    expect(opacity('Otra'), 1);
  });

  testWidgets('a wide card with nothing to say under it keeps its height in a row that leaves room for captions', (
    tester,
  ) async {
    final focus = KTvRowFocus();
    addTearDown(focus.dispose);
    final item = testMediaItem(id: 'm', title: 'Marea', kind: MediaKind.movie, serverId: 's1');
    expect(KTvHomeInfo.continueCaption(item), isNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: KTvCardRow(
            focus: focus,
            nav: KTvNav()..targets = [focus],
            itemCount: 1,
            cardHeight: KTv.wideCardH,
            captionHeight: KTv.captionHeight,
            itemExtent: KTv.wideCardW,
            itemBuilder: (_, i) => KTvMediaCard(
              item: item,
              client: null,
              index: i,
              onSelect: () {},
              wide: true,
              titled: true,
              continueCaption: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.getSize(find.descendant(of: find.byType(KTvMediaCard), matching: find.byType(ClipRRect)).first).height,
      KTv.wideCardH,
    );
  });
}
