import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/kinora/channels/channel_catalog.dart';
import 'package:plezy/kinora/channels/channel_screen.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/kinora/channels/channel_widgets.dart';
import 'package:plezy/kinora/detail/detail_cards.dart';
import 'package:plezy/kinora/home/featured_collection.dart';
import 'package:plezy/kinora/home/home_header.dart';
import 'package:plezy/kinora/home/home_hero.dart';
import 'package:plezy/kinora/livetv/live_widgets.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/search/genre_browse_screen.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/screens/search_screen.dart' show kinoraExploreGridDelegate;
import 'package:plezy/theme/mono_theme.dart';

import '../test_helpers/media_items.dart';

void _size(WidgetTester tester, Size size, {double top = 0}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = FakeViewPadding(top: top);
  tester.view.viewPadding = FakeViewPadding(top: top);
  addTearDown(tester.view.reset);
}

/// Reads [read] with a context at [size].
Future<T> _probe<T>(WidgetTester tester, Size size, T Function(BuildContext) read) async {
  _size(tester, size);
  late T out;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          out = read(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return out;
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  setUp(() => debugKinoraPhoneLayoutOverride = true);
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  const phone = Size(412, 915);
  const tablet = Size(1280, 800);

  group('Home hero on short landscape tablets', () {
    for (final size in const [Size(1024, 600), Size(1280, 640)]) {
      testWidgets('$size: the title sits below the header', (tester) async {
        const statusBar = 24.0;
        _size(tester, size, top: statusBar);
        late double height;
        await tester.pumpWidget(
          MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: Builder(
              builder: (context) {
                height = kinoraHeroHeightFor(context);
                return Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    height: height,
                    child: KinoraHeroPage(
                      item: testMediaItem(id: 'a', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Glacier'),
                      client: null,
                      onPlay: () {},
                      onOpen: () {},
                    ),
                  ),
                );
              },
            ),
          ),
        );
        expect(height, greaterThanOrEqualTo(420));
        final headerBottom = statusBar + KinoraHomeHeader.contentHeight;
        expect(tester.getTopLeft(find.text('Glacier')).dy, greaterThanOrEqualTo(headerBottom));
      });
    }

    testWidgets('RTL: the landscape block is anchored at the right edge', (tester) async {
      _size(tester, tablet);
      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
          home: Scaffold(
            body: KinoraHeroPage(
              item: testMediaItem(id: 'a', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Glacier'),
              client: null,
              onPlay: () {},
              onOpen: () {},
            ),
          ),
        ),
      );
      final title = tester.getRect(find.text('Glacier'));
      expect(title.right, greaterThan(tablet.width * 0.5));
      expect(title.right, lessThanOrEqualTo(tablet.width - kKinoraTabletHeroInset + 0.01));
    });
  });

  group('sizes follow cardScale on tablets only', () {
    testWidgets('featured collection posters', (tester) async {
      final p = await _probe(tester, phone, KFeaturedCollection.posterSizeOf);
      expect(p, const Size(132, 198));
      final t = await _probe(tester, tablet, KFeaturedCollection.posterSizeOf);
      expect(t, const Size(132 * KTablet.cardScale, 198 * KTablet.cardScale));
    });

    testWidgets('episode tiles and extras cards', (tester) async {
      expect(await _probe(tester, phone, kEpisodeTileWidthOf), kEpisodeTileWidth);
      expect(await _probe(tester, tablet, kEpisodeTileWidthOf), kEpisodeTileWidth * KTablet.cardScale);
      final phoneRow = await _probe(tester, phone, kEpisodeRowHeight);
      expect(await _probe(tester, tablet, kEpisodeRowHeight), greaterThan(phoneRow));
      expect(await _probe(tester, phone, KExtraCard.widthOf), 300);
      expect(await _probe(tester, tablet, KExtraCard.widthOf), 300 * KTablet.cardScale);
      expect(KExtraCard.heightFor(300), 300 * 0.62);
    });
  });

  group('Search explore grid', () {
    testWidgets('phones keep 3 fixed columns, tablets cap the tile at the phone tile x cardScale', (tester) async {
      final p = await _probe(tester, phone, kinoraExploreGridDelegate);
      expect(p, isA<SliverGridDelegateWithFixedCrossAxisCount>());
      expect((p as SliverGridDelegateWithFixedCrossAxisCount).crossAxisCount, 3);
      final t = await _probe(tester, tablet, kinoraExploreGridDelegate);
      expect(t, isA<SliverGridDelegateWithMaxCrossAxisExtent>());
      expect((t as SliverGridDelegateWithMaxCrossAxisExtent).maxCrossAxisExtent, 118 * KTablet.cardScale);
    });
  });

  group('genre browse columns', () {
    testWidgets('phones keep 3, tablets follow the width', (tester) async {
      expect(await _probe(tester, phone, (c) => kinoraGenreBrowseColumns(c, 378, 8)), 3);
      expect(await _probe(tester, const Size(1280, 800), (c) => kinoraGenreBrowseColumns(c, 1240, 8)), greaterThan(5));
      expect(await _probe(tester, const Size(820, 1180), (c) => kinoraGenreBrowseColumns(c, 780, 8)), greaterThan(3));
    });
  });

  group('Live TV hero', () {
    LiveTvProgram program() => LiveTvProgram(title: 'Evening News', beginsAt: 1000, endsAt: 5000);

    Future<void> pumpHero(WidgetTester tester, Size size, {TextDirection dir = TextDirection.ltr}) async {
      _size(tester, size);
      late double height;
      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          builder: (context, child) => Directionality(textDirection: dir, child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                height = kinoraLiveHeroHeightFor(context);
                return KLiveHero(
                  channel: LiveTvChannel(key: '1', title: 'One'),
                  program: program(),
                  client: null,
                  now: ValueNotifier<int>(2000),
                  height: height,
                  onWatch: () {},
                );
              },
            ),
          ),
        ),
      );
    }

    testWidgets('phone is centred and keeps min(560, h * 0.66)', (tester) async {
      await pumpHero(tester, phone);
      expect(tester.getCenter(find.text('Evening News')).dx, closeTo(206, 1));
      expect(await _probe(tester, phone, kinoraLiveHeroHeightFor), 560);
      expect(await _probe(tester, const Size(360, 640), kinoraLiveHeroHeightFor), 640 * 0.66);
    });

    testWidgets('tablet landscape is start-aligned, scaled, and never below 440', (tester) async {
      await pumpHero(tester, const Size(1024, 600));
      expect(tester.getTopLeft(find.text('Evening News')).dx, kKinoraTabletHeroInset);
      expect(tester.getSize(find.text('Evening News')).height, greaterThan(36 * 1.05));
      expect(await _probe(tester, const Size(1024, 600), kinoraLiveHeroHeightFor), 440);
    });

    testWidgets('RTL tablet landscape is right-aligned', (tester) async {
      await pumpHero(tester, tablet, dir: TextDirection.rtl);
      expect(tester.getTopRight(find.text('Evening News')).dx, closeTo(tablet.width - kKinoraTabletHeroInset, 0.01));
    });
  });

  group('channel header', () {
    Future<Size> logoBox(WidgetTester tester, Size size) async {
      _size(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: KChannelHeader(
              summary: KChannelSummary(
                channel: KChannelCatalog.channels.first,
                count: 3,
                legs: const [],
                art: const [],
              ),
              clientFor: (_) => null,
              height: 320,
              topInset: 0,
            ),
          ),
        ),
      );
      final logo = tester.widget<KChannelLogo>(find.byType(KChannelLogo));
      return Size(logo.maxWidth, logo.maxHeight);
    }

    testWidgets('logo box scales on tablets only', (tester) async {
      expect(await logoBox(tester, phone), const Size(160, 60));
      expect(await logoBox(tester, tablet), const Size(160 * KTablet.cardScale, 60 * KTablet.cardScale));
    });
  });
}
