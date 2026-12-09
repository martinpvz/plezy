import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/featured_collection_picker.dart';
import 'package:plezy/models/featured_collection_choice.dart';
import 'package:plezy/widgets/app_icon.dart';

void main() {
  testWidgets('picker list is lazy: only visible rows are built for 100 collections', (tester) async {
    final options = <KFeaturedCollectionOption>[
      for (var i = 0; i < 100; i++)
        (
          choice: FeaturedCollectionChoice(serverId: 's', collectionId: 'c$i', title: 'Collection $i'),
          subtitle: 'Server',
        ),
    ];
    FeaturedCollectionChoice? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 600,
            child: KFeaturedCollectionList(options: options, current: null, onPick: (c) => picked = c),
          ),
        ),
      ),
    );
    expect(find.text('Collection 99'), findsNothing);
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.itemExtent, kFeaturedPickerRowExtent);
    expect(find.textContaining('Collection ').evaluate().length, lessThan(20));

    await tester.tap(find.text('Collection 2'));
    expect(picked?.collectionId, 'c2');
  });

  testWidgets('with nothing to list the none row fits its box whole', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(bottom: 34)),
            child: SizedBox(
              height: kFeaturedPickerRowExtent,
              child: KFeaturedCollectionList(options: const [], current: null, onPick: (_) {}),
            ),
          ),
        ),
      ),
    );
    final row = tester.getRect(find.byKey(const ValueKey('none')));
    expect(row.height, kFeaturedPickerRowExtent);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the selected row shows a check, the others none', (tester) async {
    const a = FeaturedCollectionChoice(serverId: 's', collectionId: 'a', title: 'A');
    final options = <KFeaturedCollectionOption>[
      (choice: a, subtitle: 'Server'),
      (choice: const FeaturedCollectionChoice(serverId: 's', collectionId: 'b', title: 'B'), subtitle: 'Server'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KFeaturedCollectionList(options: options, current: a, onPick: (_) {}),
        ),
      ),
    );
    expect(find.descendant(of: find.byKey(ValueKey(a.key)), matching: find.byType(AppIcon)), findsOneWidget);
    expect(find.byType(AppIcon), findsOneWidget);
  });

  test('cached options last five minutes', () {
    KFeaturedOptionsCache.clear();
    final t0 = DateTime(2026, 1, 1, 12);
    KFeaturedOptionsCache.write('s|l', const [], now: t0);
    expect(KFeaturedOptionsCache.read('s|l', now: t0.add(const Duration(minutes: 4))), isNotNull);
    expect(KFeaturedOptionsCache.read('s|l', now: t0.add(const Duration(minutes: 5))), isNull);
    KFeaturedOptionsCache.clear();
  });

  test('cached options are per profile: another profile never reads them', () {
    KFeaturedOptionsCache.clear();
    final kids = KFeaturedOptionsCache.keyFor(profileId: 'kids', serverId: 's', libraryId: 'l');
    final adult = KFeaturedOptionsCache.keyFor(profileId: 'adult', serverId: 's', libraryId: 'l');
    expect(kids, isNot(adult));
    KFeaturedOptionsCache.write(adult, const []);
    expect(KFeaturedOptionsCache.read(adult), isNotNull);
    expect(KFeaturedOptionsCache.read(kids), isNull);
    expect(KFeaturedOptionsCache.keyFor(profileId: null, serverId: 's', libraryId: 'l'), isNot(adult));
    KFeaturedOptionsCache.clear();
  });
}
