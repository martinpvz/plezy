import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/home/card_overlays.dart';
import 'package:plezy/widgets/media_progress_bar.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';

import '../../test_helpers/media_items.dart';

Widget _host(MediaItem item) => MaterialApp(
  home: SizedBox(width: 244, height: 168, child: KContinueCardOverlay(item: item)),
);

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  testWidgets('an unstarted episode shows the "Next episode" capsule and no progress bar', (tester) async {
    final item = testMediaItem(
      id: 'ep',
      kind: MediaKind.episode,
      title: 'Pilot',
      parentIndex: 1,
      index: 5,
      durationMs: 48 * 60000,
    );
    await tester.pumpWidget(_host(item));

    expect(find.text(t.kinoraHome.nextEpisode), findsOneWidget);
    expect(find.text('S1 E5 · 48 min'), findsOneWidget);
    expect(find.byType(KProgressBar), findsNothing);

    final capsule = find.ancestor(of: find.text(t.kinoraHome.nextEpisode), matching: find.byType(DecoratedBox)).first;
    final deco = tester.widget<DecoratedBox>(capsule).decoration as BoxDecoration;
    expect(deco.color, const Color(0xFFFFFFFF));
    expect(tester.getSize(capsule).height, 20);
    expect(tester.widget<Text>(find.text(t.kinoraHome.nextEpisode)).style!.color, const Color(0xFF000000));
  });

  testWidgets('a started episode keeps the progress bar and time left', (tester) async {
    final item = testMediaItem(
      id: 'ep',
      kind: MediaKind.episode,
      title: 'Pilot',
      parentIndex: 1,
      index: 3,
      durationMs: 50 * 60000,
      viewOffsetMs: 29 * 60000,
    );
    await tester.pumpWidget(_host(item));

    expect(find.text(t.kinoraHome.nextEpisode), findsNothing);
    expect(find.byType(KProgressBar), findsOneWidget);
    expect(find.text('S1 E3 · 21 min left'), findsOneWidget);
  });

  testWidgets('a movie is unchanged', (tester) async {
    final item = testMediaItem(id: 'm', kind: MediaKind.movie, title: 'Movie', durationMs: 100 * 60000);
    await tester.pumpWidget(_host(item));

    expect(find.text(t.kinoraHome.nextEpisode), findsNothing);
    expect(find.byType(KProgressBar), findsNothing);
  });
}
