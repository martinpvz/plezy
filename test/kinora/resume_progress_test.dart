import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/home/card_overlays.dart';
import 'package:plezy/kinora/resume_progress.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/media_progress_bar.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  const twoHours = 2 * 60 * 60000;

  test('seconds into a movie are not progress; 60 s, 1 % and mid-film are', () {
    expect(hasMeaningfulProgress(5000, twoHours), isFalse);
    expect(hasMeaningfulProgress(59000, twoHours), isFalse);
    expect(hasMeaningfulProgress(60000, twoHours), isTrue);
    expect(hasMeaningfulProgress(twoHours ~/ 2, twoHours), isTrue);
    expect(hasMeaningfulProgress(2000, 100000), isTrue); // 2 % of a short clip
    expect(hasMeaningfulProgress(0, twoHours), isFalse);
    expect(hasMeaningfulProgress(twoHours, twoHours), isFalse);
    expect(hasMeaningfulProgress(null, twoHours), isFalse);
    expect(hasMeaningfulProgress(5000, null), isFalse);
  });

  Widget continueHost(int offset, {int index = 2, int duration = 48 * 60000}) => MaterialApp(
    home: SizedBox(
      width: 244,
      height: 168,
      child: KContinueCardOverlay(
        item: testMediaItem(
          id: 'ep',
          kind: MediaKind.episode,
          title: 'Pilot',
          parentIndex: 1,
          index: index,
          durationMs: duration,
          viewOffsetMs: offset,
        ),
      ),
    ),
  );

  testWidgets('continue card: 5 s episode shows next-episode capsule, no bar', (tester) async {
    await tester.pumpWidget(continueHost(5000));
    expect(find.text(t.kinoraHome.nextEpisode), findsOneWidget);
    expect(find.byType(KProgressBar), findsNothing);
  });

  testWidgets('continue card: 29 min in still shows bar and time left', (tester) async {
    await tester.pumpWidget(continueHost(29 * 60000, index: 3, duration: 50 * 60000));
    expect(find.byType(KProgressBar), findsOneWidget);
    expect(find.text('S1 E3 · 21 min left'), findsOneWidget);
  });

  testWidgets('media card overlay: bar only past the threshold', (tester) async {
    Future<void> pump(int offset) => tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 120,
          height: 180,
          child: KCardWatchOverlay(
            item: testMediaItem(id: 'm', kind: MediaKind.movie, title: 'M', durationMs: twoHours, viewOffsetMs: offset),
          ),
        ),
      ),
    );
    await pump(5000);
    expect(find.byType(MediaProgressBar), findsNothing);
    await pump(10 * 60000);
    expect(find.byType(MediaProgressBar), findsOneWidget);
  });
}
