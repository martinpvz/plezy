import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/widgets/scroll_reveal_title.dart';

void main() {
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  Future<ScrollController> pump(WidgetTester tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ScrollRevealTitle(controller: controller, start: 60, distance: 40, child: const Text('Name')),
              Expanded(
                child: ListView(
                  controller: controller,
                  children: [for (var i = 0; i < 40; i++) const SizedBox(height: 50)],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return controller;
  }

  double opacity(WidgetTester tester) => tester.widget<Opacity>(find.byType(Opacity)).opacity;

  testWidgets('Kinora layout: hidden at rest, visible once the header has scrolled away', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    final controller = await pump(tester);
    expect(opacity(tester), 0);

    controller.jumpTo(80);
    await tester.pump();
    expect(opacity(tester), closeTo(0.5, 0.01));

    controller.jumpTo(300);
    await tester.pump();
    expect(opacity(tester), 1);
  });

  testWidgets('Plezy layout: the plain title, always there', (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    await pump(tester);
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('Name'), findsOneWidget);
  });

  testWidgets('anchor: appears once the anchored header title scrolls under the bar', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final anchor = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              ListView(
                controller: controller,
                children: [
                  const SizedBox(height: 200),
                  Text('Title', key: anchor),
                  for (var i = 0; i < 40; i++) const SizedBox(height: 50),
                ],
              ),
              ScrollRevealTitle(controller: controller, anchor: anchor, child: const Text('Bar')),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(opacity(tester), 0);

    controller.jumpTo(400);
    await tester.pump();
    await tester.pump();
    expect(opacity(tester), 1);
  });
}
