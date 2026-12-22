import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/home_hero.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';

import '../../test_helpers/media_items.dart';

void main() {
  Future<void> pump(WidgetTester tester, {required bool focused}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KinoraHeroPage(
            item: testMediaItem(id: 'a', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Glacier'),
            client: null,
            desktopFocused: focused,
            onPlay: () {},
            onOpen: () {},
          ),
        ),
      ),
    );
  }

  testWidgets('the main button wears a ring while the hero has the keyboard focus', (tester) async {
    await pump(tester, focused: true);
    expect(find.byKey(const ValueKey('hero-focus-ring')), findsOneWidget);
    await pump(tester, focused: false);
    expect(find.byKey(const ValueKey('hero-focus-ring')), findsNothing);
  });
}
