import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/player/player_metrics.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/widgets/video_controls/widgets/skip_marker_button.dart';

import '../../test_helpers/theme.dart';

Widget _pill() => MaterialApp(
  theme: ThemeData(extensions: const [testMonoTokens]),
  home: Scaffold(
    body: Center(
      child: SkipMarkerButton(
        marker: MediaMarker(id: 1, type: 'intro', startTimeOffset: 0, endTimeOffset: 60000),
        playerDuration: const Duration(minutes: 40),
        hasNextEpisode: false,
        isAutoSkipActive: false,
        shouldShowAutoSkip: false,
        autoSkipDelay: 5,
        autoSkipProgress: 0,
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
    final pill = find.descendant(of: find.byType(SkipMarkerButton), matching: find.byType(Container)).first;
    expect(tester.getSize(pill).height, KPlayerMetrics.desktopWindow.pillHeight);
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.style!.fontSize, KPlayerMetrics.desktopWindow.pillFont);
  });

  testWidgets('the phone skip pill keeps its 40 px size', (tester) async {
    debugKinoraDesktopOverride = false;
    await tester.pumpWidget(_pill());
    final pill = find.descendant(of: find.byType(SkipMarkerButton), matching: find.byType(Container)).first;
    expect(tester.getSize(pill).height, 40);
    expect(tester.widget<Text>(find.byType(Text)).style!.fontSize, 14);
  });
}
