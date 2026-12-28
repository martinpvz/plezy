import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/livetv/live_schedule.dart';
import 'package:plezy/kinora/tv/live/tv_live.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

class _FakeSchedule extends KLiveSchedule {
  Map<String, List<LiveTvProgram>> data = {};

  void changed() => notifyListeners();

  @override
  List<LiveTvProgram> programsFor(LiveTvChannel channel) => data[channel.key] ?? const [];
}

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  late _FakeSchedule schedule;
  late ValueNotifier<int> now;

  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    await initializeDateFormatting('en');
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    schedule = _FakeSchedule();
    now = ValueNotifier(schedule.startEpoch + 42 * 60);
  });

  tearDown(() {
    now.dispose();
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  LiveTvChannel channel(String key) => LiveTvChannel(key: key, identifier: key, title: 'Ch $key', number: '4');

  LiveTvProgram program(String channelKey, String title, int fromMin, int toMin) => LiveTvProgram(
    key: '$channelKey-$title',
    title: title,
    type: 'movie',
    beginsAt: schedule.startEpoch + fromMin * 60,
    endsAt: schedule.startEpoch + toMin * 60,
    channelIdentifier: channelKey,
  );

  final watched = <String>[];

  var guideFailed = false;
  var retried = 0;

  Future<void> pumpLive(WidgetTester tester, List<LiveTvChannel> channels) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: KTvCanvas(
            child: KinoraTvLive(
              schedule: schedule,
              channels: channels,
              now: now,
              categories: [KTvLiveCategory(label: 'Todos', selected: true, onSelect: () {})],
              clientFor: (_) => null,
              isRecording: (_) => false,
              onWatch: (c) => watched.add(c.key),
              onProgram: (_, _) {},
              onRecord: (_, _) {},
              onFocusTopBar: () {},
              onSearchGuide: () {},
              guideFailed: guideFailed,
              onRetryGuide: () => retried++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // The preview and the guide cell both draw a title.
  int titles(String title) => find.text(title).evaluate().length;

  group('KinoraTvLive preview follows the data', () {
    testWidgets('moves to the next program when the clock crosses a boundary', (tester) async {
      schedule.data = {
        'c1': [program('c1', 'First', 0, 60), program('c1', 'Second', 60, 120)],
      };
      await pumpLive(tester, [channel('c1')]);
      expect(titles('First'), 2, reason: 'cell + preview');
      expect(titles('Second'), 1);

      now.value = schedule.startEpoch + 70 * 60;
      await tester.pumpAndSettle();
      expect(titles('First'), 1, reason: 'the preview left the finished program');
      expect(titles('Second'), 2);
    });

    testWidgets('fills in the program when the data arrives after the first frame', (tester) async {
      await pumpLive(tester, [channel('c1')]);
      expect(find.text('Late show'), findsNothing);

      schedule.data = {
        'c1': [program('c1', 'Late show', 0, 120)],
      };
      schedule.changed();
      await tester.pumpAndSettle();
      expect(titles('Late show'), 2, reason: 'cell + preview, not only the channel name');
    });

    testWidgets('a focused program stays on screen across a clock tick', (tester) async {
      schedule.data = {
        'c1': [program('c1', 'First', 0, 60), program('c1', 'Second', 60, 120)],
      };
      await pumpLive(tester, [channel('c1')]);
      tester
          .state<KinoraTvLiveState>(find.byType(KinoraTvLive))
          .jumpTo(channel('c1'), program: schedule.data['c1']![1]);
      await tester.pumpAndSettle();
      expect(titles('Second'), 2);

      now.value = schedule.startEpoch + 43 * 60;
      await tester.pumpAndSettle();
      expect(titles('Second'), 2);
      expect(titles('First'), 1);
    });
  });

  group('KinoraTvLive D-pad into the guide', () {
    testWidgets('Down from the chips enters the guide when the first channel has no programs', (tester) async {
      schedule.data = {
        'c2': [program('c2', 'Only here', 0, 120)],
      };
      await pumpLive(tester, [channel('c1'), channel('c2')]);
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).focusInitial();
      await tester.pump();
      // Watch button -> Down -> chips -> Down -> guide.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_focusLabel(), startsWith('ktv-live-chip'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'ktv-live-cell-0-0', reason: 'a channel without data is a cell too');
    });
  });

  group('channels without guide data', () {
    testWidgets('every channel can be reached and tuned with the D-pad', (tester) async {
      watched.clear();
      await pumpLive(tester, [channel('c1'), channel('c2'), channel('c3')]);
      expect(find.text(t.liveTv.noPrograms), findsNWidgets(3));
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).focusInitial();
      await tester.pump();
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // Ver en vivo, chips, guide
        await tester.pumpAndSettle();
      }
      expect(_focusLabel(), 'ktv-live-cell-0-0');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'ktv-live-cell-1-0');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(watched, ['c2']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'ktv-live-cell-0-0');
    });

    testWidgets('a row with data between two without is walked through both ways', (tester) async {
      schedule.data = {
        'c2': [program('c2', 'Only here', 0, 120)],
      };
      await pumpLive(tester, [channel('c1'), channel('c2'), channel('c3')]);
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).jumpTo(channel('c2'));
      await tester.pumpAndSettle();
      for (final (key, expected) in [
        (LogicalKeyboardKey.arrowDown, 'ktv-live-cell-2-0'),
        (LogicalKeyboardKey.arrowUp, 'ktv-live-cell-1-0'),
        (LogicalKeyboardKey.arrowUp, 'ktv-live-cell-0-0'),
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(_focusLabel(), expected);
      }
    });
  });

  group('a failed guide', () {
    testWidgets('channels stay tunable, the chips end with Reintentar, and focus stays on the chips', (tester) async {
      guideFailed = true;
      retried = 0;
      watched.clear();
      addTearDown(() => guideFailed = false);
      await pumpLive(tester, [channel('c1'), channel('c2')]);
      expect(find.text(t.liveTv.guideReloadFailed), findsNWidgets(2));
      expect(find.text(t.common.retry), findsOneWidget);
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).focusInitial();
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // button, chips, guide row 0, row 1
        await tester.pumpAndSettle();
      }
      expect(_focusLabel(), 'ktv-live-cell-1-0');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(watched, ['c2']);
      await tester.tap(find.text(t.common.retry));
      await tester.pumpAndSettle();
      expect(retried, 1);
      expect(_focusLabel(), startsWith('ktv-live-chip'));
    });
  });

  group('Up / Down keep one time anchor', () {
    testWidgets('a long film does not drag the D-pad away from what is on air', (tester) async {
      schedule.data = {
        'c1': [program('c1', 'Film', 0, 180)],
        'c2': [for (var i = 0; i < 6; i++) program('c2', 'P$i', i * 30, i * 30 + 30)],
        'c3': [for (var i = 0; i < 6; i++) program('c3', 'Q$i', i * 30, i * 30 + 30)],
      };
      await pumpLive(tester, [channel('c1'), channel('c2'), channel('c3')]);
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).focusInitial();
      await tester.pump();
      Future<void> press(LogicalKeyboardKey k, String expected) async {
        await tester.sendKeyEvent(k);
        await tester.pumpAndSettle();
        expect(_focusLabel(), expected);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // Ver en vivo -> chips
      await tester.pumpAndSettle();
      expect(_focusLabel(), startsWith('ktv-live-chip'));
      await press(LogicalKeyboardKey.arrowDown, 'ktv-live-cell-0-0');
      // Minute 42 is in the 30-60 slot of the next channels, whatever the film's middle is.
      await press(LogicalKeyboardKey.arrowDown, 'ktv-live-cell-1-1');
      await press(LogicalKeyboardKey.arrowDown, 'ktv-live-cell-2-1');
      await press(LogicalKeyboardKey.arrowUp, 'ktv-live-cell-1-1');
      await press(LogicalKeyboardKey.arrowUp, 'ktv-live-cell-0-0');
      // Left / Right move the anchor: 60-90 now.
      await press(LogicalKeyboardKey.arrowDown, 'ktv-live-cell-1-1');
      await press(LogicalKeyboardKey.arrowRight, 'ktv-live-cell-1-2');
      await press(LogicalKeyboardKey.arrowDown, 'ktv-live-cell-2-2');
      await press(LogicalKeyboardKey.arrowUp, 'ktv-live-cell-1-2');
      await press(LogicalKeyboardKey.arrowUp, 'ktv-live-cell-0-0');
    });
  });

  group('programs without times', () {
    testWidgets('the TV preview draws a channel whose programs lack start and end', (tester) async {
      schedule.data = {
        'c1': [LiveTvProgram(key: 'x', title: 'Untimed', type: 'movie', channelIdentifier: 'c1')],
        'c2': [program('c2', 'Timed', 0, 120)],
      };
      await pumpLive(tester, [channel('c1'), channel('c2')]);
      expect(tester.takeException(), isNull);
      expect(find.text(t.liveTv.live), findsNothing, reason: 'no EN VIVO badge without times');
      now.value = schedule.startEpoch + 50 * 60;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a program with only an end time shows no progress in the preview', (tester) async {
      schedule.data = {
        'c1': [
          LiveTvProgram(
            key: 'x',
            title: 'No start',
            type: 'movie',
            endsAt: schedule.startEpoch + 3600,
            channelIdentifier: 'c1',
          ),
        ],
      };
      await pumpLive(tester, [channel('c1')]);
      expect(tester.takeException(), isNull);
    });
  });

  group('the TV guide look and reach', () {
    Color? cellFill(WidgetTester tester, String title) {
      final box = tester.widget<DecoratedBox>(
        find.ancestor(of: find.text(title).last, matching: find.byType(DecoratedBox)).first,
      );
      return (box.decoration as BoxDecoration).color;
    }

    testWidgets('only the focused cell is solid white, and it goes back when focus leaves', (tester) async {
      schedule.data = {
        'c1': [program('c1', 'First', 0, 60), program('c1', 'Second', 60, 120)],
      };
      await pumpLive(tester, [channel('c1')]);
      expect(cellFill(tester, 'First'), isNot(KTv.focusFill));
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).jumpTo(channel('c1'));
      await tester.pumpAndSettle();
      expect(cellFill(tester, 'First'), KTv.focusFill);
      expect(cellFill(tester, 'Second'), isNot(KTv.focusFill));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(_focusLabel(), startsWith('ktv-live-chip'));
      expect(cellFill(tester, 'First'), isNot(KTv.focusFill));
    });

    testWidgets('the first button says whether the previewed program is on now', (tester) async {
      schedule.data = {
        'c1': [program('c1', 'First', 0, 60), program('c1', 'Second', 60, 120)],
      };
      await pumpLive(tester, [channel('c1')]);
      expect(find.text(t.liveTv.watchLive), findsOneWidget);
      tester
          .state<KinoraTvLiveState>(find.byType(KinoraTvLive))
          .jumpTo(channel('c1'), program: schedule.data['c1']![1]);
      await tester.pumpAndSettle();
      expect(find.text(t.liveTv.watchChannel), findsOneWidget);
      now.value = schedule.startEpoch + 61 * 60;
      await tester.pumpAndSettle();
      expect(find.text(t.liveTv.watchLive), findsOneWidget);
    });

    testWidgets('a short airing drops the second line instead of cutting it', (tester) async {
      schedule.data = {
        'c1': [program('c1', 'Short', 0, 15), program('c1', 'Long', 15, 180)],
      };
      await pumpLive(tester, [channel('c1')]);
      expect(find.text('${t.common.mediaKind.movie} · 2 h 45 min'), findsOneWidget);
      expect(find.text('${t.common.mediaKind.movie} · 15 min'), findsNothing);
    });

    testWidgets('walking down scrolls the focused channel into view, and back up', (tester) async {
      final channels = [for (var i = 0; i < 12; i++) channel('c$i')];
      await pumpLive(tester, channels);
      tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive)).jumpTo(channels.first);
      await tester.pumpAndSettle();
      final guide = tester.getRect(find.byType(ListView));
      Rect focused() => FocusManager.instance.primaryFocus!.rect;
      for (var i = 1; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(_focusLabel(), 'ktv-live-cell-$i-0');
        expect(focused().bottom, lessThanOrEqualTo(guide.bottom), reason: 'row $i');
        expect(focused().top, greaterThanOrEqualTo(guide.top), reason: 'row $i');
      }
      for (var i = 10; i >= 0; i--) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(focused().top, greaterThanOrEqualTo(guide.top), reason: 'row $i');
      }
    });
  });
}
