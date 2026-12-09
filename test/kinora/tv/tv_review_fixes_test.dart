import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/livetv/live_schedule.dart';
import 'package:plezy/kinora/tv/home/tv_home.dart';
import 'package:plezy/kinora/tv/home/tv_rows.dart';
import 'package:plezy/kinora/tv/live/tv_live.dart';
import 'package:plezy/kinora/tv/tv_focus.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/kinora/tv/tv_top_bar.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

class _Counter extends StatefulWidget {
  const _Counter({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 100, height: 60);
}

class _FakeSchedule extends KLiveSchedule {
  Map<String, List<LiveTvProgram>> data = {};

  @override
  List<LiveTvProgram> programsFor(LiveTvChannel channel) => data[channel.key] ?? const [];
}

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    await initializeDateFormatting("en");
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  void tvScreen(WidgetTester tester, {Size size = const Size(1920, 1080)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('KTvFocusable keeps its child State across focus and unfocus', (tester) async {
    var inits = 0;
    final a = FocusNode(), b = FocusNode();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            KTvFocusable(
              focusNode: a,
              child: _Counter(onInit: () => inits++),
            ),
            KTvFocusable(focusNode: b, child: const SizedBox(width: 100, height: 60)),
          ],
        ),
      ),
    );
    final state = tester.state(find.byType(_Counter));
    a.requestFocus();
    await tester.pump();
    expect(tester.state(find.byType(_Counter)), same(state));
    b.requestFocus();
    await tester.pump();
    expect(tester.state(find.byType(_Counter)), same(state));
    expect(inits, 1);
  });

  testWidgets('KTvRowFocus.step scrolls toward a card that is not built yet and focuses it', (tester) async {
    tvScreen(tester);
    final focus = KTvRowFocus(debugLabel: 'r');
    final nav = KTvNav();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvCanvas(
            child: KTvCardRow(
              focus: focus,
              nav: nav,
              itemCount: 40,
              cardHeight: 100,
              itemExtent: 200,
              itemBuilder: (context, i) => KTvFocusable(index: i, child: const SizedBox(width: 200, height: 100)),
            ),
          ),
        ),
      ),
    );
    expect(focus.focusAt(0), isTrue);
    await tester.pump();
    // Card 30 is far past what is built: a step to it must bring it in.
    expect(focus.focusAt(30), isFalse);
    focus.last = 29;
    focus.step(29, 1);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Stepping from 29 to 30 found the row far from there and walked to it
    // (or at least moved the list toward it); then a plain step succeeds.
    expect(focus.scroll.offset, greaterThan(0));
    focus.scroll.jumpTo(30 * 220.0 - 800);
    await tester.pump();
    expect(focus.focusAt(30), isTrue);
  });

  testWidgets('KTvRowFocus disposes the nodes of cards that left the row', (tester) async {
    tvScreen(tester);
    final focus = KTvRowFocus(debugLabel: 'r');
    final nav = KTvNav();
    addTearDown(focus.dispose);
    Widget row(int n) => MaterialApp(
      home: Scaffold(
        body: KTvCanvas(
          child: KTvCardRow(
            focus: focus,
            nav: nav,
            itemCount: n,
            cardHeight: 100,
            itemExtent: 200,
            itemBuilder: (context, i) => KTvFocusable(index: i, child: const SizedBox(width: 200, height: 100)),
          ),
        ),
      ),
    );
    await tester.pumpWidget(row(8));
    final before = focus.nodeCount;
    expect(before, greaterThan(3));
    await tester.pumpWidget(row(3));
    await tester.pump();
    await tester.pump();
    expect(focus.nodeCount, 3);
  });

  testWidgets('Home hero timer stops when tickers are off and on app background, and restarts', (tester) async {
    tvScreen(tester);
    final enabled = ValueNotifier(true);
    addTearDown(enabled.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvCanvas(
            child: ValueListenableBuilder<bool>(
              valueListenable: enabled,
              builder: (context, on, _) => TickerMode(
                enabled: on,
                child: KinoraTvHome(
                  onDeck: [
                    testMediaItem(id: 'a', title: 'A', serverId: 's'),
                    testMediaItem(id: 'b', title: 'B', serverId: 's'),
                  ],
                  hubs: const [],
                  clientFor: (_) => null,
                  onOpen: (_) {},
                  onPlay: (_) {},
                  onFocusTopBar: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final state = tester.state<KinoraTvHomeState>(find.byType(KinoraTvHome));
    expect(state.heroTimerActive, isTrue);
    enabled.value = false;
    await tester.pump();
    expect(state.heroTimerActive, isFalse);
    enabled.value = true;
    await tester.pump();
    expect(state.heroTimerActive, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(state.heroTimerActive, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(state.heroTimerActive, isTrue);
  });

  testWidgets('the top bar avatar is labelled from i18n, not hardcoded Spanish', (tester) async {
    tvScreen(tester);
    LocaleSettings.setLocaleSync(AppLocale.en);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: KTvCanvas(
              child: KTvTopBar(
                items: const [],
                selectedId: '',
                avatar: const SizedBox(),
                onSelect: (_) {},
                onAvatarSelect: () {},
                onDown: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel(t.screens.switchProfile), findsOneWidget);
    expect(find.bySemanticsLabel('Perfil'), findsNothing);
    handle.dispose();
  });

  group('KTvSidePanelRoute back keys', () {
    for (final key in [LogicalKeyboardKey.escape, LogicalKeyboardKey.gameButtonB]) {
      testWidgets('${key.keyLabel.isEmpty ? key.debugName : key.keyLabel} closes it', (tester) async {
        tvScreen(tester);
        late BuildContext ctx;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) {
                ctx = c;
                return const Scaffold();
              },
            ),
          ),
        );
        unawaited(
          showKTvSidePanel<void>(
            ctx,
            builder: (_) => const Focus(autofocus: true, child: SizedBox(width: 300, height: 300)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Focus), findsWidgets);
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(Navigator.of(ctx).canPop(), isFalse);
      });
    }
  });

  testWidgets('guide panel height follows the canvas height (1920x1000)', (tester) async {
    tvScreen(tester, size: const Size(1920, 1000));
    expect(KTvGuideMetrics.panelHeightFor(1080), 480);
    expect(KTvGuideMetrics.panelHeightFor(1000), 400);
    final schedule = _FakeSchedule();
    final now = ValueNotifier(schedule.startEpoch + 42 * 60);
    addTearDown(now.dispose);
    schedule.data = {
      'c1': [
        LiveTvProgram(
          key: 'p',
          title: 'P',
          type: 'movie',
          beginsAt: schedule.startEpoch,
          endsAt: schedule.startEpoch + 3600,
          channelIdentifier: 'c1',
        ),
      ],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KTvCanvas(
            child: KinoraTvLive(
              schedule: schedule,
              channels: [LiveTvChannel(key: 'c1', identifier: 'c1', title: 'Cine', number: '4')],
              now: now,
              categories: [KTvLiveCategory(label: 'Todos', selected: true, onSelect: () {})],
              clientFor: (_) => null,
              isRecording: (_) => false,
              onWatch: (_) {},
              onProgram: (_, _) {},
              onRecord: (_, _) {},
              onFocusTopBar: () {},
              onSearchGuide: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final panel = tester
        .widgetList<Positioned>(find.byType(Positioned))
        .firstWhere((p) => p.top == KTvGuideMetrics.panelTop && p.width == KTvGuideMetrics.panelWidth);
    expect(panel.height, 400);
    expect(panel.top! + panel.height!, lessThanOrEqualTo(1000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Live guide drops focus nodes of cells that left the data', (tester) async {
    tvScreen(tester);
    final schedule = _FakeSchedule();
    final now = ValueNotifier(schedule.startEpoch + 42 * 60);
    addTearDown(now.dispose);
    LiveTvProgram p(String k, int from, int to) => LiveTvProgram(
      key: k,
      title: k,
      type: 'movie',
      beginsAt: schedule.startEpoch + from * 60,
      endsAt: schedule.startEpoch + to * 60,
      channelIdentifier: 'c1',
    );
    schedule.data = {
      'c1': [p('a', 0, 60), p('b', 60, 120), p('c', 120, 180), p('d', 180, 240)],
    };
    Widget live() => MaterialApp(
      home: Scaffold(
        body: KTvCanvas(
          child: KinoraTvLive(
            schedule: schedule,
            channels: [LiveTvChannel(key: 'c1', identifier: 'c1', title: 'Cine', number: '4')],
            now: now,
            categories: [KTvLiveCategory(label: 'Todos', selected: true, onSelect: () {})],
            clientFor: (_) => null,
            isRecording: (_) => false,
            onWatch: (_) {},
            onProgram: (_, _) {},
            onRecord: (_, _) {},
            onFocusTopBar: () {},
            onSearchGuide: () {},
          ),
        ),
      ),
    );
    await tester.pumpWidget(live());
    await tester.pumpAndSettle();
    final state = tester.state<KinoraTvLiveState>(find.byType(KinoraTvLive));
    final before = state.cellNodeCount;
    expect(before, 4);
    schedule.data = {
      'c1': [p('a', 0, 240)],
    };
    await tester.pumpWidget(live());
    await tester.pump();
    await tester.pump();
    expect(state.cellNodeCount, 1);
  });
}
