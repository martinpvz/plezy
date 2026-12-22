import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/search/tv_search.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_person.dart';
import 'package:plezy/media/search_hit.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

String? _label() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });
  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  Future<void> pump(WidgetTester tester, {required KTvSearchState state, List<SearchHit> hits = const []}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvCanvas(
            child: KinoraTvSearch(
              controller: controller,
              state: state,
              hits: hits,
              recents: const ['a', 'b', 'c'],
              genres: [
                for (var i = 0; i < 15; i++)
                  KTvSearchGenre(title: 'G$i', colors: (Colors.orange, Colors.red), onSelect: () {}),
              ],
              recentItems: [for (var i = 0; i < 10; i++) testMediaItem(id: 'r$i', title: 'R$i', serverId: 's1')],
              clientForServer: (_) => null,
              onOpenItem: (_) {},
              onOpenPerson: (_) {},
              onRunRecent: (_) {},
              onFocusTopBar: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.state<KinoraTvSearchState>(find.byType(KinoraTvSearch)).focusInitial();
    await tester.pump();
  }

  testWidgets('Down from the keyboard re-enters a shortcut list that was left scrolled down', (tester) async {
    await pump(tester, state: KTvSearchState.empty);
    await press(tester, LogicalKeyboardKey.arrowDown, 6);
    expect(_label(), 'ktv-key-7-0');
    await press(tester, LogicalKeyboardKey.arrowDown, 15);
    expect(_label(), 'ktv-search-list[14]');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(_label(), 'ktv-grid[0]');
    await press(tester, LogicalKeyboardKey.arrowLeft); // back to the keys
    expect(_label(), startsWith('ktv-key-7'));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(_label(), startsWith('ktv-search-list'), reason: 'the list is on screen and must be reachable');
  });

  testWidgets('Up from the first grid row returns to a people shelf that was scrolled right', (tester) async {
    await pump(
      tester,
      state: KTvSearchState.results,
      hits: [
        for (var i = 0; i < 14; i++)
          PersonSearchHit(MediaPerson(id: 'p$i', name: 'P$i', serverId: ServerId('s1'), backend: MediaBackend.plex)),
        for (var i = 0; i < 10; i++) MediaSearchHit(testMediaItem(id: 'm$i', title: 'M$i', serverId: 's1')),
      ],
    );
    await press(tester, LogicalKeyboardKey.arrowRight, 6);
    expect(_label(), 'ktv-grid[0]');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(_label(), 'ktv-search-person[0]');
    await press(tester, LogicalKeyboardKey.arrowRight, 12);
    expect(_label(), 'ktv-search-person[12]');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(_label(), 'ktv-grid[0]');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(_label(), startsWith('ktv-search-person'), reason: 'the shelf is right above and must be reachable');
  });

  testWidgets('Down from the keyboard still lands when the list was scrolled by hand and never focused', (
    tester,
  ) async {
    await pump(tester, state: KTvSearchState.empty);
    await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowDown, 6);
    expect(_label(), 'ktv-key-7-0');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(_label(), 'ktv-search-list[0]', reason: 'the list goes back to its start and takes the focus');
  });
}
