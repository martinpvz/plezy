import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/home/featured_collection_picker.dart';
import 'package:plezy/models/featured_collection_choice.dart';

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
}
