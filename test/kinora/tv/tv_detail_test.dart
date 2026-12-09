import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/kinora/tv/detail/tv_detail.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_parts.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/media_action_sheet.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

const _long =
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas. '
    'Una sinopsis muy larga que no cabe en tres lineas. Una sinopsis muy larga que no cabe en tres lineas.';

bool _onPlay() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvPlayCapsule>() != null;

Future<BuildContext> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext ctx;
  await tester.pumpWidget(
    TranslationProvider(
      child: InputModeTracker(
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (c) {
                ctx = c;
                return child;
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return ctx;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump(const Duration(milliseconds: 400));
}

Widget _detail({bool show = false, VoidCallback? onBack}) {
  final episodes = [
    for (var i = 0; i < 4; i++)
      testMediaItem(id: 'e$i', kind: MediaKind.episode, title: 'Ep $i', serverId: 's1', index: i + 1),
  ];
  return KinoraTvDetail(
    item: testMediaItem(id: 'm', kind: show ? MediaKind.show : MediaKind.movie, title: 'Fjord', serverId: 's1'),
    client: null,
    kindLabel: show ? 'SERIE' : 'PELICULA',
    playLabel: 'Reproducir',
    onPlay: () {},
    onBack: onBack ?? () {},
    metaLine: '2025 · Drama',
    synopsis: _long,
    seasons: show ? const [KTvSeasonOption(label: 'Temporada 1'), KTvSeasonOption(label: 'Temporada 2')] : const [],
    episodes: show ? episodes : null,
    cast: const [KTvCastEntry(name: 'Ana', role: 'Rol')],
  );
}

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

  group('KinoraTvDetail', () {
    testWidgets('renders the hero, starts on play and has no BackdropFilter', (tester) async {
      await _pump(tester, _detail());
      expect(find.text('Fjord'), findsWidgets);
      expect(find.text('Reproducir'), findsOneWidget);
      expect(_onPlay(), isTrue);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('D-pad Down leaves the hero for the rows', (tester) async {
      await _pump(tester, _detail(show: true));
      expect(_onPlay(), isTrue);
      for (var i = 0; i < 3; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_onPlay(), isFalse);
      expect(FocusManager.instance.primaryFocus, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MAS opens the synopsis panel and Back closes only the panel', (tester) async {
      var backed = 0;
      await _pump(tester, _detail(onBack: () => backed++));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvPanelScaffold), findsNothing);
      expect(backed, 0);
      expect(find.byType(KinoraTvDetail), findsOneWidget);
    });

    testWidgets('the season capsule opens the seasons panel; Back closes it', (tester) async {
      await _pump(tester, _detail(show: true));
      // play -> MAS -> season capsule
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ktv-season-1')), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ktv-season-1')), findsNothing);
    });
  });

  group('side panel', () {
    testWidgets('a settings choice is the right-hand panel on TV', (tester) async {
      final ctx = await _pump(tester, const SizedBox.shrink());
      unawaited(
        showKChoiceSheet(
          ctx,
          title: 'Calidad',
          options: const [KChoiceOption(title: 'Auto')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(KTvSidePanelSurface), findsOneWidget);
      expect(find.text('Auto'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KTvSidePanelSurface), findsNothing);
    });

    testWidgets('the same choice is a bottom sheet on a phone', (tester) async {
      debugKinoraTvLookOverride = false;
      final ctx = await _pump(tester, const SizedBox.shrink());
      unawaited(
        showKChoiceSheet(
          ctx,
          title: 'Calidad',
          options: const [KChoiceOption(title: 'Auto')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(KTvSidePanelSurface), findsNothing);
      expect(find.text('Auto'), findsOneWidget);
    });

    testWidgets('the actions sheet takes focus on TV', (tester) async {
      await _pump(
        tester,
        MediaActionSheet(
          title: 'Fjord',
          actions: const [MediaSheetAction(value: 'watch', label: 'Visto', icon: Icons.check)],
          onSelected: (_) {},
        ),
      );
      expect(FocusManager.instance.primaryFocus, isNotNull);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });
}
