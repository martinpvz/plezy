import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/tv/player/tv_settings_panel.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/widgets/rasterized_gradient.dart';

void main() {
  void screen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget panel(Widget body) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: KTvPanel.width,
        height: 600,
        child: KTvPanelScaffold(title: 'Título', body: body),
      ),
    ),
  );

  testWidgets('the panel is 720 px wide and its title 36 / 800', (tester) async {
    screen(tester);
    expect(KTvPanel.width, 720);
    await tester.pumpWidget(panel(const SizedBox(height: 40)));
    final style = tester.widget<Text>(find.text('Título')).style!;
    expect(style.fontSize, 36);
    expect(style.fontWeight, FontWeight.w800);
  });

  testWidgets('a short fade over the bottom only while the list goes on', (tester) async {
    screen(tester);
    await tester.pumpWidget(panel(const SizedBox(height: 2000)));
    await tester.pump();
    await tester.pump();
    expect(find.byType(RasterizedGradient), findsOneWidget);
    expect(tester.getSize(find.byType(RasterizedGradient)).height, 48);

    // Scrolled to the end: no fade left.
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    expect(find.byType(RasterizedGradient), findsNothing);

    await tester.pumpWidget(panel(const SizedBox(height: 40)));
    await tester.pump();
    await tester.pump();
    expect(find.byType(RasterizedGradient), findsNothing);
  });

  testWidgets('a stacked setting row puts the value under the label at 23 / 500', (tester) async {
    screen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            child: KTvSettingRow(label: 'Versión y calidad', value: '4K HEVC MKV (38 Mbps) / Original', stacked: true),
          ),
        ),
      ),
    );
    final label = tester.getRect(find.text('Versión y calidad'));
    final value = tester.getRect(find.text('4K HEVC MKV (38 Mbps) / Original'));
    expect(value.top, greaterThanOrEqualTo(label.bottom));
    expect(value.left, label.left);
    expect(tester.widget<Text>(find.text('4K HEVC MKV (38 Mbps) / Original')).style!.fontSize, KTv.textSmall);
  });
}
