import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/player/player_metrics.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/widgets/video_controls/widgets/skip_marker_button.dart';

import '../../test_helpers/theme.dart';

Widget _pill({bool autoSkip = false, double progress = 0}) => MaterialApp(
  theme: ThemeData(extensions: const [testMonoTokens]),
  home: Scaffold(
    body: Center(
      child: SkipMarkerButton(
        marker: MediaMarker(id: 1, type: 'intro', startTimeOffset: 0, endTimeOffset: 60000),
        playerDuration: const Duration(minutes: 40),
        hasNextEpisode: false,
        isAutoSkipActive: autoSkip,
        shouldShowAutoSkip: autoSkip,
        autoSkipDelay: 5,
        autoSkipProgress: progress,
        focusNode: FocusNode(),
        onActivate: () {},
        onFocusDown: () {},
        touchStyle: true,
      ),
    ),
  ),
);

void main() {
  tearDown(() => debugKinoraDesktopOverride = null);

  testWidgets('the desktop skip pill uses the window chrome pill metrics', (tester) async {
    debugKinoraDesktopOverride = true;
    await tester.pumpWidget(_pill());
    final pill = find.descendant(of: find.byType(SkipMarkerButton), matching: find.byType(GlassSurface)).first;
    expect(tester.getSize(pill).height, KPlayerMetrics.desktopWindow.pillHeight);
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.style!.fontSize, KPlayerMetrics.desktopWindow.pillFont);
  });

  testWidgets('the phone skip pill is glass, 44 px, with white text', (tester) async {
    debugKinoraDesktopOverride = false;
    await tester.pumpWidget(_pill());
    final pill = find.descendant(of: find.byType(SkipMarkerButton), matching: find.byType(GlassSurface)).first;
    expect(tester.getSize(pill).height, 44);
    expect(tester.widget<GlassSurface>(pill).tint, kSkipPillTint);
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.style!.fontSize, 15);
    expect(text.style!.color, Colors.white);
  });

  testWidgets('the label is centred vertically in the pill', (tester) async {
    debugKinoraDesktopOverride = false;
    await tester.pumpWidget(_pill());
    final pill = tester.getRect(
      find.descendant(of: find.byType(SkipMarkerButton), matching: find.byType(GlassSurface)).first,
    );
    final label = tester.getRect(find.byType(Text));
    expect((label.center.dy - pill.center.dy).abs(), lessThan(1));
  });

  testWidgets('auto-skip shows a growing fill and no seconds in the label', (tester) async {
    debugKinoraDesktopOverride = false;
    await tester.pumpWidget(_pill(autoSkip: true, progress: 0.4));
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.data, isNot(contains('(')));
    final fill = find.byWidgetPredicate((w) => w is ColoredBox && w.color == kSkipPillCountdownFill);
    expect(fill, findsOneWidget);
    final pill = tester.getRect(
      find.descendant(of: find.byType(SkipMarkerButton), matching: find.byType(GlassSurface)).first,
    );
    expect(tester.getSize(fill).width, closeTo(pill.width * 0.4, 1));
    // The seconds still reach assistive tech.
    expect(find.bySemanticsLabel(RegExp(r'\(3\)')), findsOneWidget);
  });
}
