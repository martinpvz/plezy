import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/kinora/livetv/live_widgets.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/theme/mono_theme.dart';

void main() {
  setUpAll(() async => initializeDateFormatting('en'));

  final channel = LiveTvChannel(key: '1', title: 'One');

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: Scaffold(body: Center(child: child)),
      ),
    );
  }

  final cases = <String, LiveTvProgram>{
    'no times': LiveTvProgram(title: 'Untimed'),
    'only a start': LiveTvProgram(title: 'Untimed', beginsAt: 1000),
    'only an end': LiveTvProgram(title: 'Untimed', endsAt: 5000),
  };

  for (final entry in cases.entries) {
    testWidgets('KLiveNowCard with ${entry.key} draws without a progress bar', (tester) async {
      await pump(
        tester,
        KLiveNowCard(
          channel: channel,
          program: entry.value,
          client: null,
          now: ValueNotifier<int>(2000),
          onTap: () {},
          onMore: () {},
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Untimed'), findsOneWidget);
      expect(find.byType(KProgressBar), findsNothing);
    });

    testWidgets('KLiveHero with ${entry.key} draws without times or progress', (tester) async {
      await pump(
        tester,
        KLiveHero(
          channel: channel,
          program: entry.value,
          client: null,
          now: ValueNotifier<int>(2000),
          height: 500,
          onWatch: () {},
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Untimed'), findsOneWidget);
      expect(find.byType(KProgressBar), findsNothing);
    });
  }

  testWidgets('KLiveNowCard keeps its progress bar when both times are known', (tester) async {
    await pump(
      tester,
      KLiveNowCard(
        channel: channel,
        program: LiveTvProgram(title: 'Timed', beginsAt: 1000, endsAt: 5000),
        client: null,
        now: ValueNotifier<int>(2000),
        onTap: () {},
        onMore: () {},
      ),
    );
    expect(find.byType(KProgressBar), findsOneWidget);
  });
}
