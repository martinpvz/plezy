import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' show RequireWiFi;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/kinora/desktop/settings_two_pane.dart';
import 'package:plezy/screens/settings/appearance_settings_screen.dart';
import 'package:plezy/screens/settings/general_settings_screen.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/scroll.dart';
import 'package:plezy/kinora/page_transitions.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/kinora/staged.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/kinora/tv/tv_page_route.dart';
import 'package:plezy/kinora/tv/tv_top_bar.dart';
import 'package:plezy/navigation/settings_shortcut.dart';
import 'package:plezy/kinora/settings/tv_settings.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/providers/account_preferences_controller.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/providers/trackers_provider.dart';
import 'package:plezy/screens/settings/settings_screen.dart';
import 'package:plezy/services/background_work_diagnostics_service.dart';
import 'package:plezy/services/donation_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/file_picker_service.dart';
import 'package:plezy/services/settings_export_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/services/supporter/supporter_mode.dart';
import 'package:plezy/services/supporter/supporter_service.dart';
import 'package:plezy/services/update_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/widgets/dialog_action_button.dart';
import 'package:plezy/widgets/focusable_list_tile.dart';
import 'package:plezy/widgets/loading_indicator_box.dart';
import 'package:plezy/widgets/setting_tile.dart';
import 'package:plezy/widgets/settings_section.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/frame_audit.dart';
import '../../test_helpers/io_fakes.dart';
import '../../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PathProviderPlatform originalPathProvider;
  late _FakeDirectoryPicker directoryPicker;
  late Directory temporaryDirectory;

  setUpAll(() {
    originalPathProvider = PathProviderPlatform.instance;
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  setUp(() async {
    // Tablet-sized windows get the Kinora phone layout too; these tests pin Plezy's.
    debugKinoraPhoneLayoutOverride = false;
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    DownloadStorageService.resetForTesting();
    temporaryDirectory = await Directory.systemTemp.createTemp('plezy_settings_screen_test_');
    PathProviderPlatform.instance = FakePathProvider(temporaryDirectory);
    TvDetectionService.debugSetAppleTVOverride(false);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    directoryPicker = _FakeDirectoryPicker();
    FilePickerService.setDelegateForTesting(directoryPicker);
    await SettingsService.getInstance();
  });

  tearDown(() async {
    debugKinoraPhoneLayoutOverride = null;
    TvDetectionService.debugSetAppleTVOverride(null);
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    DownloadStorageService.resetForTesting();
    FilePickerService.setDelegateForTesting(null);
    SettingsService.resetForTesting();
    PathProviderPlatform.instance = originalPathProvider;
    if (temporaryDirectory.existsSync()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  group('Kinora phone Settings: the frames of the transition', () {
    // The frame that pushes a page builds and lays out all of it before the
    // page can move. Counted for 390x844 at 3x (a phone, Kinora transitions)
    // with the sections all built at once: 515 builds and 378 layouts in that
    // frame. The sections now follow one a frame, and their rows two a frame
    // (KStageQueue), while the page is still sliding in from the edge.
    Future<_SettingsHarness> pumpPhone(
      WidgetTester tester, {
      bool bouncing = false,
      Size size = const Size(390, 844),
    }) async {
      final harness = await _pumpSettingsScreen(
        tester,
        bouncingScroll: bouncing,
        pushSettingsRoute: true,
        openLauncher: false,
        size: size,
        dpr: 3,
        kinoraPageTransitions: true,
      );
      addTearDown(() => harness.dispose(tester));
      return harness;
    }

    testWidgets('the push frame builds the page, not its sections; they follow over the next frames', (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.text('Settings launcher'));
      final first = await auditFrame(tester, const Duration(milliseconds: 8));
      expect(find.byType(SettingsScreen, skipOffstage: false), findsOneWidget);
      expect(first.buildCount, lessThan(330), reason: '$first');
      expect(first.layoutCount, lessThan(200), reason: '$first');
      expect(first.built(SliverSettingsGroup), 0, reason: 'no section in the push frame: $first');
      expect(first.built(SettingNavigationTile), 0, reason: '$first');

      var groups = 0;
      var tiles = 0;
      for (var i = 1; i < 12; i++) {
        final frame = await auditFrame(tester);
        groups += frame.built(SliverSettingsGroup);
        tiles += frame.built(SettingNavigationTile);
        expect(frame.buildCount, lessThan(260), reason: 'frame $i: $frame');
        expect(frame.layoutCount, lessThan(200), reason: 'frame $i: $frame');
      }
      expect(groups, greaterThanOrEqualTo(2), reason: 'the sections arrive');
      expect(tiles, greaterThan(5));

      // Once the slide is over nothing of the list is built again, and the
      // page has what it had.
      await tester.pumpAndSettle();
      expect(find.text(t.settings.general), findsOneWidget);
      expect(find.text(t.settings.services), findsOneWidget);
      for (var i = 0; i < 20; i++) {
        final frame = await auditFrame(tester);
        expect(frame.built(SliverSettingsGroup), 0, reason: 'frame $i: $frame');
        expect(frame.built(KSettingsRow), 0, reason: 'frame $i: $frame');
      }
    });

    testWidgets('after landing, sections the list makes again while scrolling come at once (no jump)', (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.text('Settings launcher'));
      await tester.pumpAndSettle();

      // A section waiting for its stage holds no height: one of those while
      // the list scrolls made it jump.
      void expectNoneWaiting(String when) {
        for (final e in [
          ...find.byType(KStaged, skipOffstage: false).evaluate(),
          ...find.byType(KStagedRow, skipOffstage: false).evaluate(),
        ]) {
          Widget? child;
          e.visitChildElements((c) => child = c.widget);
          final waiting = child is SizedBox && (child! as SizedBox).height == 0 && (child! as SizedBox).width == 0;
          expect(waiting, isFalse, reason: 'a section or row is waiting for its stage $when');
        }
      }

      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, -500));
        await tester.pump();
        expectNoneWaiting('going down, step $i');
      }
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, 500));
        await tester.pump();
        expectNoneWaiting('going up, step $i');
      }
      await tester.pumpAndSettle();
    });

    testWidgets('the bounce back from an overscroll at the bottom is smooth (no section re-made at another height)', (
      tester,
    ) async {
      // A tall page, so that the Downloads section sits at the edge of the
      // cache extent as the list settles. A real device's download path runs to two lines, the '...' it starts
      // with to one.
      await SettingsService.instance.write(
        SettingsService.customDownloadPath,
        '/storage/emulated/0/Android/data/com.kinora.app/files/Downloads/Kinora/Movies and Series',
      );
      await SettingsService.instance.write(SettingsService.customDownloadPathType, 'file');
      await pumpPhone(tester, bouncing: true, size: const Size(390, 1150));
      await tester.tap(find.text('Settings launcher'));
      await tester.pumpAndSettle();

      final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      // To the bottom, then a hard pull past it, as a fast flick does.
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(const Offset(200, 500));
      for (var i = 0; i < 40; i++) {
        await gesture.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(position.pixels, greaterThan(position.maxScrollExtent), reason: 'overscrolled');
      await gesture.up();

      // Where the content is on screen, not the scroll offset: a list that
      // corrects its offset for a child that changed height jumps in one
      // and not the other. The last group is always built at the bottom.
      double onScreen() {
        final last = find.byType(KSettingsRow, skipOffstage: false).evaluate().last;
        return -(last.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
      }

      final samples = <double>[onScreen()];
      for (var i = 0; i < 300 && (position.pixels - position.maxScrollExtent).abs() > 0.01; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        samples.add(onScreen());
      }
      expect(samples.length, greaterThan(20), reason: 'the list bounced back over several frames');
      // The spring takes a few frames to pick up speed after the release.
      samples.removeRange(0, 4);
      var previous = (samples[1] - samples[0]).abs();
      for (var i = 2; i < samples.length; i++) {
        final delta = (samples[i] - samples[i - 1]).abs();
        expect(
          delta,
          lessThanOrEqualTo(previous * 2 + 0.5),
          reason: 'frame $i moved $delta after $previous: the content jumped (samples $samples)',
        );
        previous = delta;
      }
    });

    testWidgets('no frame of the push, the slide or a fast scroll builds more than a few rows', (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.text('Settings launcher'));
      var most = 0;
      var total = 0;
      for (var i = 0; i < 60; i++) {
        final frame = await auditFrame(tester);
        most = most > frame.built(KSettingsRow) ? most : frame.built(KSettingsRow);
        total += frame.built(KSettingsRow);
      }
      await tester.pumpAndSettle();
      // Was 4 a frame in the slide and 9 in a scroll when a section was one child.
      expect(most, lessThanOrEqualTo(3), reason: 'rows built in one frame of the slide');
      expect(total, greaterThan(8), reason: 'the rows of the first screen arrive');

      var scrollMost = 0;
      var farthest = 0.0;
      final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      // Fast flicks down the page and back, a frame audited at every step of
      // the drag and of the glide that follows.
      for (var pass = 0; pass < 3; pass++) {
        for (final dy in [-400.0, 400.0]) {
          for (var i = 0; i < 6; i++) {
            final gesture = await tester.startGesture(const Offset(200, 500));
            for (var m = 0; m < 2; m++) {
              final frame = await auditFrames(() async {
                await gesture.moveBy(Offset(0, dy / 2));
                await tester.pump(const Duration(milliseconds: 8));
              });
              scrollMost = scrollMost > frame.built(KSettingsRow) ? scrollMost : frame.built(KSettingsRow);
            }
            await gesture.up();
            for (var f = 0; f < 12; f++) {
              final frame = await auditFrame(tester);
              scrollMost = scrollMost > frame.built(KSettingsRow) ? scrollMost : frame.built(KSettingsRow);
              farthest = farthest > position.pixels ? farthest : position.pixels;
            }
          }
        }
      }
      expect(farthest, greaterThan(1000), reason: 'the list went down the page');
      expect(scrollMost, lessThanOrEqualTo(3), reason: 'rows built in one frame of a fast scroll');
    });

    testWidgets('leaving settings builds none of it', (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.text('Settings launcher'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
      for (var i = 0; i < 70; i++) {
        final frame = await auditFrame(tester);
        expect(frame.built(SettingsScreen), 0, reason: 'pop frame $i: $frame');
        expect(frame.built(SliverSettingsGroup), 0, reason: 'pop frame $i: $frame');
        expect(frame.built(KSettingsRow), 0, reason: 'pop frame $i: $frame');
        expect(frame.buildCount, lessThan(130), reason: 'pop frame $i: $frame');
      }
    });
  });

  group('tablet two columns', () {
    Future<void> rotate(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size * 2;
      await tester.pumpAndSettle();
    }

    Future<void> pumpTablet(WidgetTester tester, Size size) async {
      debugKinoraPhoneLayoutOverride = true;
      final harness = await _pumpSettingsScreen(
        tester,
        size: size,
        dpr: 2,
        pushSettingsRoute: true,
        kinoraPageTransitions: true,
      );
      addTearDown(() => harness.dispose(tester));
      await tester.pumpAndSettle();
    }

    testWidgets('portrait keeps the single column, landscape shows two', (tester) async {
      await pumpTablet(tester, const Size(834, 1194));
      expect(find.byType(KinoraDesktopSettings), findsNothing);
      await rotate(tester, const Size(1194, 834));
      expect(find.byType(KinoraDesktopSettings), findsOneWidget);
      // First category on show.
      expect(find.byType(GeneralSettingsScreen), findsOneWidget);
      await rotate(tester, const Size(834, 1194));
      expect(find.byType(KinoraDesktopSettings), findsNothing);
      // Nothing was opened by the user: still the list.
      expect(find.byType(GeneralSettingsScreen), findsNothing);
    });

    testWidgets('a page open in the single column moves into the right pane and back', (tester) async {
      await pumpTablet(tester, const Size(834, 1194));
      await tester.tap(find.text(t.settings.appearance));
      await tester.pumpAndSettle();
      expect(find.byType(AppearanceSettingsScreen), findsOneWidget);

      await rotate(tester, const Size(1194, 834));
      expect(find.byType(KinoraDesktopSettings), findsOneWidget);
      expect(find.byType(AppearanceSettingsScreen), findsOneWidget);
      expect(find.byType(GeneralSettingsScreen), findsNothing);

      await rotate(tester, const Size(834, 1194));
      expect(find.byType(KinoraDesktopSettings), findsNothing);
      expect(find.byType(AppearanceSettingsScreen), findsOneWidget);
      // One step back reaches the list, then the launcher.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AppearanceSettingsScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('a split-screen width in landscape keeps the single column', (tester) async {
      await pumpTablet(tester, const Size(780, 640));
      expect(find.byType(KinoraDesktopSettings), findsNothing);
    });
  });

  testWidgets('system back closes Manage Libraries without popping pushed settings', (tester) async {
    final harness = await _pumpSettingsScreen(
      tester,
      pushSettingsRoute: true,
      initialLibraries: const [
        MediaLibrary(
          id: 'maestro-movies',
          backend: MediaBackend.jellyfin,
          title: 'Maestro Movies',
          kind: MediaKind.movie,
        ),
      ],
    );
    addTearDown(() => harness.dispose(tester));

    // The rows of a page that just arrived follow a few a frame.
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.libraries.manageLibraries));
    await _pumpUi(tester);
    expect(find.text('Maestro Movies'), findsOneWidget);

    // Android can dispatch one physical Back through both the focused key
    // path and Navigator.popRoute. The old modal fallback consumed one path
    // and let the other pop Settings itself.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await _pumpUi(tester);

    expect(find.text('Maestro Movies'), findsNothing, reason: 'system back dismisses the sheet');
    expect(find.text(t.settings.services), findsOneWidget, reason: 'the settings route remains current');
    expect(find.text('Settings launcher'), findsNothing, reason: 'system back must not pop the settings route');
  });

  testWidgets('migrated rows retain the shared compact row geometry and activation', (tester) async {
    // The compact M3E row is the TV/desktop layout; phones render the iOS
    // inset-group rows (see setting_tile_test.dart).
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);
    addTearDown(() => harness.dispose(tester));

    final rows = <_MigratedRow>[
      _MigratedRow(
        title: t.settings.supportDeveloper,
        focusLabel: 'settings_donate',
        isVisible: DonationService.isEnabled,
      ),
      _MigratedRow(title: t.settings.watchTogetherRelay, focusLabel: 'settings_watch_together_relay'),
      _MigratedRow(title: t.settings.clearImageCache, focusLabel: 'settings_clear_image_cache'),
      _MigratedRow(title: t.settings.resetSettings, focusLabel: 'settings_reset_settings'),
      const _MigratedRow(title: 'Test Sentry', isVisible: kDebugMode),
      const _MigratedRow(title: 'Test ANR', isVisible: kDebugMode),
      _MigratedRow(title: t.settings.exportSettings, focusLabel: 'settings_export_settings'),
      _MigratedRow(title: t.settings.importSettings, focusLabel: 'settings_import_settings'),
      _MigratedRow(
        title: t.settings.checkForUpdates,
        focusLabel: 'settings_check_for_updates',
        isVisible: UpdateService.isUpdateCheckAvailable && UpdateService.useNativeUpdater,
        hasSubtitle: false,
      ),
    ];

    final referenceHeight = tester.getSize(_focusableTileFor(t.settings.viewLogs)).height;

    for (final row in rows) {
      final navigationTile = _navigationTileFor(row.title);
      if (!row.isVisible) {
        expect(navigationTile, findsNothing, reason: '${row.title} must honor its production gate');
        continue;
      }

      expect(navigationTile, findsOneWidget, reason: '${row.title} must use SettingNavigationTile');
      final focusableFinder = _focusableTileWithin(navigationTile);
      final focusable = tester.widget<FocusableListTile>(focusableFinder);
      final materialTile = tester.widget<ListTile>(
        find.descendant(of: focusableFinder, matching: find.byType(ListTile)),
      );

      expect(focusable.dense, isTrue, reason: '${row.title} must use the shared compact row density');
      expect(focusable.visualDensity, const VisualDensity(vertical: -3));
      expect(materialTile.dense, isTrue);
      expect(materialTile.visualDensity, const VisualDensity(vertical: -3));
      expect(focusable.onTap, isNotNull, reason: '${row.title} must remain pointer activatable');
      expect(materialTile.onTap, isNotNull);
      expect(materialTile.focusNode, isNotNull, reason: '${row.title} must remain D-pad focusable');
      expect(materialTile.focusNode!.canRequestFocus, isTrue);
      final pointerRegions = tester.widgetList<MouseRegion>(
        find.descendant(of: focusableFinder, matching: find.byType(MouseRegion)),
      );
      expect(pointerRegions.any((region) => region.cursor == SystemMouseCursors.click), isTrue);

      if (row.focusLabel != null) {
        expect(focusable.focusNode?.debugLabel, row.focusLabel);
        expect(materialTile.focusNode, same(focusable.focusNode));
      } else {
        expect(focusable.focusNode, isNull, reason: '${row.title} intentionally uses the tile-owned focus node');
      }

      if (row.hasSubtitle) {
        // Subtitle rows occupy the same vertical space as an existing standard
        // SettingNavigationTile in this screen.
        expect(tester.getSize(focusableFinder).height, referenceHeight);
      }
    }

    // Exercise both input paths against real callbacks rather than merely
    // checking that callbacks are non-null.
    final relayMaterialTile = tester.widget<ListTile>(
      find.descendant(of: _focusableTileFor(t.settings.watchTogetherRelay), matching: find.byType(ListTile)),
    );
    relayMaterialTile.focusNode!.requestFocus();
    await tester.pump();
    expect(relayMaterialTile.focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _pumpUi(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(t.settings.watchTogetherRelay), findsWidgets);
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await _pumpUi(tester);

    await tester.tap(find.text(t.settings.clearImageCache));
    await _pumpUi(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(t.settings.clearImageCache), findsWidgets);
  });

  testWidgets('special download and generic update rows keep rich content on the shared compact row', (tester) async {
    // The compact M3E row is the TV/desktop layout; phones render the iOS
    // inset-group rows (see setting_tile_test.dart).
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);
    addTearDown(() => harness.dispose(tester));

    if (Platform.isIOS) {
      expect(find.text(t.settings.downloadLocationDefault), findsNothing);
    } else {
      final downloadTileFinder = _focusableTileFor(t.settings.downloadLocationDefault);
      final materialDownloadTile = tester.widget<ListTile>(
        find.descendant(of: downloadTileFinder, matching: find.byType(ListTile)),
      );
      final downloadTile = tester.widget<FocusableListTile>(downloadTileFinder);
      final subtitle = downloadTile.subtitle! as Text;

      expect(_navigationTileFor(t.settings.downloadLocationDefault), findsNothing);
      expect(materialDownloadTile.dense, isTrue);
      expect(materialDownloadTile.visualDensity, const VisualDensity(vertical: -3));
      expect(downloadTile.dense, isTrue);
      expect(downloadTile.visualDensity, const VisualDensity(vertical: -3));
      expect(downloadTile.leading, isA<AppIcon>());
      expect(downloadTile.trailing, isA<AppIcon>());
      expect(subtitle.maxLines, 2);
      expect(subtitle.overflow, TextOverflow.ellipsis);
      expect(downloadTile.onTap, isNotNull);

      await tester.tap(find.text(t.settings.downloadLocationDefault));
      await _pumpUi(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text(t.settings.downloadLocationDescription), findsOneWidget);
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      await _pumpUi(tester);
    }

    if (!UpdateService.isUpdateCheckAvailable) {
      expect(find.text(t.settings.checkForUpdates), findsNothing);
      return;
    }

    if (UpdateService.useNativeUpdater) {
      expect(_navigationTileFor(t.settings.checkForUpdates), findsOneWidget);
      return;
    }

    final updateTileFinder = _focusableTileFor(t.settings.checkForUpdates);
    final materialUpdateTile = tester.widget<ListTile>(
      find.descendant(of: updateTileFinder, matching: find.byType(ListTile)),
    );
    final updateTile = tester.widget<FocusableListTile>(updateTileFinder);

    expect(_navigationTileFor(t.settings.checkForUpdates), findsNothing);
    expect(updateTile.dense, isTrue);
    expect(materialUpdateTile.dense, isTrue);
    expect(materialUpdateTile.visualDensity, const VisualDensity(vertical: -3));
    expect(updateTile.visualDensity, const VisualDensity(vertical: -3));
    expect(updateTile.trailing, isA<AppIcon>());
    expect(updateTile.onTap, isNotNull);
    expect(find.descendant(of: updateTileFinder, matching: find.byType(LoadingIndicatorBox)), findsNothing);

    // The generic updater deliberately remains a FocusableListTile: unlike a
    // SettingNavigationTile, its trailing slot can be replaced by the progress
    // indicator and its callback disabled while a request is in flight.
    expect(materialUpdateTile.focusNode, isNotNull);
  });

  testWidgets('background downloads tile renders and opens the injected blocked status', (tester) async {
    const channel = MethodChannel('com.plezy/device.settings-background-test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'getBackgroundWorkSignals' => {
          'verdict': 'blocked',
          'reasons': ['background_restricted'],
        },
        'openBackgroundSettings' => true,
        _ => null,
      };
    });
    final diagnostics = BackgroundWorkDiagnosticsService.forTesting(channel: channel);
    await diagnostics.refresh();
    final harness = await _pumpSettingsScreen(tester, backgroundWorkDiagnosticsService: diagnostics);
    addTearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      await harness.dispose(tester);
      diagnostics.dispose();
    });

    expect(find.text(t.downloads.backgroundWarning.statusTile), findsOneWidget);
    expect(find.text(t.downloads.backgroundWarning.statusBlocked), findsOneWidget);

    await tester.tap(find.text(t.downloads.backgroundWarning.statusTile));
    await _pumpUi(tester);

    expect(find.text(t.downloads.backgroundWarning.sheetTitle), findsOneWidget);
  });

  testWidgets('unprobed background diagnostics stay unknown instead of claiming success', (tester) async {
    final diagnostics = BackgroundWorkDiagnosticsService.forTesting();
    final harness = await _pumpSettingsScreen(tester, backgroundWorkDiagnosticsService: diagnostics);
    addTearDown(() async {
      await harness.dispose(tester);
      diagnostics.dispose();
    });

    expect(find.text(t.downloads.backgroundWarning.statusUnknown), findsOneWidget);
    expect(find.text(t.downloads.backgroundWarning.statusOk), findsNothing);
  });

  testWidgets('background downloads tile is absent when diagnostics are unsupported', (tester) async {
    final diagnostics = BackgroundWorkDiagnosticsService.forTesting(supported: false);
    final harness = await _pumpSettingsScreen(tester, backgroundWorkDiagnosticsService: diagnostics);
    addTearDown(() async {
      await harness.dispose(tester);
      diagnostics.dispose();
    });

    expect(find.text(t.downloads.backgroundWarning.statusTile), findsNothing);
  });

  testWidgets('relay dialog rejects invalid bases without persisting them', (tester) async {
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.watchTogetherRelay));
    await _pumpUi(tester);
    await tester.enterText(find.byType(TextField), 'ws://opaque-user@relay.example.test/path?wrong=route');
    await tester.tap(find.text(t.common.save));
    await _pumpUi(tester);

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(t.settings.watchTogetherRelayInvalid), findsOneWidget);
    expect(SettingsService.instance.read(SettingsService.watchPartyRelayUrl), isNull);
  });

  testWidgets('relay dialog saves and reopens the canonical base', (tester) async {
    final harness = await _pumpSettingsScreen(tester);
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.watchTogetherRelay));
    await _pumpUi(tester);
    await tester.enterText(find.byType(TextField), '  HTTP://Relay.Example.Test:8080/prefix///  ');
    await tester.tap(find.text(t.common.save));
    await _pumpUi(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(SettingsService.instance.read(SettingsService.watchPartyRelayUrl), 'http://relay.example.test:8080/prefix');

    await tester.tap(find.text(t.settings.watchTogetherRelay));
    await _pumpUi(tester);
    expect(find.widgetWithText(TextField, 'http://relay.example.test:8080/prefix'), findsOneWidget);
  });

  testWidgets('selected download folder becomes the persisted location', (tester) async {
    final selectedDirectory = Directory('${temporaryDirectory.path}/selected-downloads');
    directoryPicker.directoryPath = selectedDirectory.path;
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.downloadLocationDefault));
    await _pumpUi(tester);
    await tester.tap(find.text(t.settings.selectFolder));
    await _pumpUi(tester);

    expect(SettingsService.instance.read(SettingsService.customDownloadPath), selectedDirectory.path);
  });

  testWidgets('toggling Wi-Fi only re-evaluates downloads that are already queued', (tester) async {
    final requirements = <RequireWiFi>[];
    final harness = await _pumpSettingsScreen(
      tester,
      requireWiFiOverride: (requirement) async {
        requirements.add(requirement);
        return true;
      },
    );
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.downloadOnWifiOnly));
    await _pumpUi(tester);
    expect(SettingsService.instance.read(SettingsService.downloadOnWifiOnly), isTrue);

    await tester.tap(find.text(t.settings.downloadOnWifiOnly));
    await _pumpUi(tester);

    expect(requirements, [RequireWiFi.forAllTasks, RequireWiFi.forNoTasks]);
  });

  testWidgets('importing Wi-Fi only applies it to downloads that are already queued', (tester) async {
    final requirements = <RequireWiFi>[];
    final harness = await _pumpSettingsScreen(
      platform: TargetPlatform.linux,
      tester,
      requireWiFiOverride: (requirement) async {
        requirements.add(requirement);
        return true;
      },
      settingsImporter: () async {
        await SettingsService.instance.write(SettingsService.downloadOnWifiOnly, true);
        return const ImportResult(keysImported: 1, keysSkipped: 0);
      },
    );
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.importSettings));
    await _pumpUi(tester);
    await tester.tap(find.widgetWithText(DialogActionButton, t.settings.importSettings));
    await _pumpUi(tester);

    expect(SettingsService.instance.read(SettingsService.downloadOnWifiOnly), isTrue);
    expect(requirements, [RequireWiFi.forAllTasks]);
  });

  testWidgets('download location reset uses the provider coordinator', (tester) async {
    await SettingsService.instance.write(
      SettingsService.customDownloadPath,
      '${temporaryDirectory.path}/old-downloads',
    );
    await SettingsService.instance.write(SettingsService.customDownloadPathType, 'file');
    final harness = await _pumpSettingsScreen(tester);
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.downloadLocationCustom));
    await _pumpUi(tester);
    await tester.tap(find.text(t.settings.resetToDefault));
    await _pumpUi(tester);

    expect(harness.locationEvents, ['path:null', 'type:null', 'refresh']);
    expect(SettingsService.instance.read(SettingsService.customDownloadPath), isNull);
  });

  testWidgets('Reset All resets download location through the provider first', (tester) async {
    await SettingsService.instance.write(
      SettingsService.customDownloadPath,
      '${temporaryDirectory.path}/old-downloads',
    );
    await SettingsService.instance.write(SettingsService.customDownloadPathType, 'file');
    final harness = await _pumpSettingsScreen(tester);
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.resetSettings));
    await _pumpUi(tester);
    await tester.tap(find.text(t.common.reset));
    await _pumpUi(tester);

    expect(harness.locationEvents.take(3), ['path:null', 'type:null', 'refresh']);
    expect(SettingsService.instance.read(SettingsService.customDownloadPath), isNull);
    expect(find.text(t.settings.resetSettingsSuccess), findsOneWidget);
  });

  testWidgets('cancelled directory picker remains silent and leaves the dialog retryable', (tester) async {
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.downloadLocationDefault));
    await _pumpUi(tester);
    await tester.tap(find.text(t.settings.selectFolder));
    await _pumpUi(tester);

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(t.settings.saveFailed), findsNothing);
    expect(find.text(t.settings.downloadLocationChanged), findsNothing);
    expect(harness.locationEvents, isEmpty);
  });

  testWidgets('directory picker platform failure uses shared settings feedback', (tester) async {
    directoryPicker.directoryError = PlatformException(code: 'picker_failed');
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.downloadLocationDefault));
    await _pumpUi(tester);
    await tester.tap(find.text(t.settings.selectFolder));
    await _pumpUi(tester);

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(t.settings.saveFailed), findsOneWidget);
    expect(harness.locationEvents, isEmpty);
  });

  testWidgets('directory filesystem failure uses shared settings feedback', (tester) async {
    directoryPicker.directoryPath = '${temporaryDirectory.path}/selected-downloads';
    final harness = await _pumpSettingsScreen(
      platform: TargetPlatform.linux,
      tester,
      writableChecker: (_) async => throw const FileSystemException('writable check failed'),
    );
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.downloadLocationDefault));
    await _pumpUi(tester);
    await tester.tap(find.text(t.settings.selectFolder));
    await _pumpUi(tester);

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(t.settings.saveFailed), findsOneWidget);
    expect(harness.locationEvents, isEmpty);
  });

  testWidgets('late directory picker completion does not use a disposed context', (tester) async {
    directoryPicker.directoryGate = Completer<String?>();
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);

    await tester.tap(find.text(t.settings.downloadLocationDefault));
    await _pumpUi(tester);
    await tester.tap(find.text(t.settings.selectFolder));
    await tester.pump();
    await harness.dispose(tester);

    directoryPicker.directoryGate!.complete('${temporaryDirectory.path}/late-downloads');
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(harness.locationEvents, isEmpty);
  });

  testWidgets('late directory picker failure does not use a disposed context', (tester) async {
    directoryPicker.directoryGate = Completer<String?>();
    final harness = await _pumpSettingsScreen(tester, platform: TargetPlatform.linux);

    await tester.tap(find.text(t.settings.downloadLocationDefault));
    await _pumpUi(tester);
    await tester.tap(find.text(t.settings.selectFolder));
    await tester.pump();
    await harness.dispose(tester);

    directoryPicker.directoryGate!.completeError(PlatformException(code: 'late_picker_failure'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(harness.locationEvents, isEmpty);
  });

  testWidgets('late settings export failure does not use a disposed context', (tester) async {
    final exportGate = Completer<String?>();
    final harness = await _pumpSettingsScreen(tester, settingsExporter: () => exportGate.future);

    await tester.tap(find.text(t.settings.exportSettings));
    await tester.pump();
    await harness.dispose(tester);

    exportGate.completeError(PlatformException(code: 'late_export_failure'));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('late settings import failure does not use a disposed context', (tester) async {
    final importGate = Completer<ImportResult?>();
    final harness = await _pumpSettingsScreen(
      tester,
      platform: TargetPlatform.linux,
      settingsImporter: () => importGate.future,
    );

    await tester.tap(find.text(t.settings.importSettings));
    await _pumpUi(tester);
    await tester.tap(find.widgetWithText(DialogActionButton, t.settings.importSettings));
    await tester.pump();
    await harness.dispose(tester);

    importGate.completeError(PlatformException(code: 'late_import_failure'));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('settings export platform failure uses shared settings feedback', (tester) async {
    final harness = await _pumpSettingsScreen(
      tester,
      settingsExporter: () async => throw PlatformException(code: 'save_failed'),
    );
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.exportSettings));
    await _pumpUi(tester);

    expect(find.text(t.settings.saveFailed), findsOneWidget);
    expect(find.text(t.settings.exportSettingsSuccess), findsNothing);
  });

  testWidgets('settings import platform failure uses shared settings feedback', (tester) async {
    final harness = await _pumpSettingsScreen(
      platform: TargetPlatform.linux,
      tester,
      settingsImporter: () async => throw PlatformException(code: 'pick_failed'),
    );
    addTearDown(() => harness.dispose(tester));

    await tester.tap(find.text(t.settings.importSettings));
    await _pumpUi(tester);
    await tester.tap(find.widgetWithText(DialogActionButton, t.settings.importSettings));
    await _pumpUi(tester);

    expect(find.text(t.settings.saveFailed), findsOneWidget);
    expect(find.text(t.settings.importSettingsSuccess), findsNothing);
  });

  group('Kinora phone cleanup', () {
    Future<void> pumpAt(WidgetTester tester, Size size) async {
      final harness = await _pumpSettingsScreen(tester, size: size);
      addTearDown(() => harness.dispose(tester));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('phone: no performance overlay row, no crash-report row, Appearance subtitle skips Theme', (
      tester,
    ) async {
      await pumpAt(tester, const Size(390, 6000));
      expect(find.text(t.settings.autoHidePerformanceOverlay, skipOffstage: false), findsNothing);
      // This test build has no Sentry compiled in, so the opt-in is hidden everywhere.
      expect(find.text(t.settings.crashReporting, skipOffstage: false), findsNothing);
      expect(find.text(t.settings.supportDeveloper, skipOffstage: false), findsNothing);
      final density = '${t.settings.libraryDensity} 3 · ${t.settings.homeScreen}';
      expect(find.text(density, skipOffstage: false), findsOneWidget);
    });

    testWidgets('wide layout keeps the performance overlay row and the Theme summary', (tester) async {
      await pumpAt(tester, const Size(1800, 3200));
      expect(find.text(t.settings.autoHidePerformanceOverlay, skipOffstage: false), findsOneWidget);
      expect(find.textContaining('${t.settings.libraryDensity} 3', skipOffstage: false), findsOneWidget);
      expect(find.text('${t.settings.libraryDensity} 3 · ${t.settings.homeScreen}', skipOffstage: false), findsNothing);
    });
  });

  group('Kinora TV Settings: two columns', () {
    setUp(() {
      debugKinoraTvLookOverride = true;
      TvDetectionService.debugSetAppleTVOverride(true);
    });
    tearDown(() => debugKinoraTvLookOverride = null);

    Future<void> pumpTv(WidgetTester tester) async {
      final harness = await _pumpSettingsScreen(tester, size: const Size(1920, 1080));
      addTearDown(() => harness.dispose(tester));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> key(WidgetTester tester, LogicalKeyboardKey k, {int ms = 400}) async {
      await tester.sendKeyEvent(k);
      await tester.pump(Duration(milliseconds: ms));
    }

    String? navLabel() => FocusManager.instance.primaryFocus?.debugLabel;
    bool inPane() =>
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KTvSettingsPaneScope>() != null;

    testWidgets('renders the title, the section list and the first section, with no blur', (tester) async {
      await pumpTv(tester);
      expect(find.text(t.settings.title), findsOneWidget);
      // List entry + pane title.
      expect(find.text(t.settings.general), findsNWidgets(2));
      expect(find.text(t.settings.appearance), findsOneWidget);
      expect(find.text(t.settings.videoPlayback), findsOneWidget);
      expect(find.text(t.settings.about), findsOneWidget);
      expect(find.text(t.settings.language), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(navLabel(), 'ktv-settings-nav[0]');
    });

    testWidgets('Down in the list changes the right pane after a rest, not per key', (tester) async {
      await pumpTv(tester);
      await key(tester, LogicalKeyboardKey.arrowDown, ms: 20);
      expect(navLabel(), 'ktv-settings-nav[1]');
      // Still resting: the first pane is shown.
      expect(find.text(t.settings.language), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(t.settings.language), findsNothing);
      expect(find.text(t.settings.libraryAndCards.toUpperCase()), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('a quick run of Down builds only the section it rests on', (tester) async {
      await pumpTv(tester);
      await key(tester, LogicalKeyboardKey.arrowDown, ms: 30);
      await key(tester, LogicalKeyboardKey.arrowDown, ms: 30);
      expect(find.text(t.settings.libraryAndCards.toUpperCase()), findsNothing, reason: 'Appearance was passed over');
      await tester.pump(const Duration(milliseconds: 400));
      expect(navLabel(), 'ktv-settings-nav[2]');
      expect(find.text(t.settings.libraryAndCards.toUpperCase()), findsNothing);
    });

    testWidgets('Right enters the rows, Left returns to the list', (tester) async {
      await pumpTv(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inPane(), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(navLabel(), 'ktv-settings-nav[0]');
      expect(inPane(), isFalse);
    });

    testWidgets('Right straight after Down shows the new section and focuses its rows', (tester) async {
      await pumpTv(tester);
      await key(tester, LogicalKeyboardKey.arrowDown, ms: 20);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text(t.settings.libraryAndCards.toUpperCase()), findsOneWidget);
      expect(inPane(), isTrue);
    });

    testWidgets('Back: rows, then list, then out of settings', (tester) async {
      final harness = await _pumpSettingsScreen(tester, size: const Size(1920, 1080), pushSettingsRoute: true);
      addTearDown(() => harness.dispose(tester));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SettingsScreen), findsOneWidget);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inPane(), isTrue);
      await key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(navLabel(), 'ktv-settings-nav[0]');
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('settings opens as a full-screen Kinora TV route, focus on the first section', (tester) async {
      expect(buildSettingsRoute(), isA<KTvPageRoute<void>>());
      final harness = await _pumpSettingsScreen(tester, size: const Size(1920, 1080), pushSettingsRoute: true);
      addTearDown(() => harness.dispose(tester));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(KTvTopBar), findsNothing);
      expect(navLabel(), 'ktv-settings-nav[0]');
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(navLabel(), 'ktv-settings-nav[1]');
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inPane(), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('a choice row opens the right side panel', (tester) async {
      await pumpTv(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      // First row is Language; the next is the startup section choice.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(KTvSidePanelLayer), findsWidgets);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });
}

Finder _navigationTileFor(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(SettingNavigationTile));

Finder _focusableTileFor(String title) => find.ancestor(of: find.text(title), matching: find.byType(FocusableListTile));
Future<void> _pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Finder _focusableTileWithin(Finder navigationTile) =>
    find.descendant(of: navigationTile, matching: find.byType(FocusableListTile));

class _MigratedRow {
  const _MigratedRow({required this.title, this.focusLabel, this.isVisible = true, this.hasSubtitle = true});

  final String title;
  final String? focusLabel;
  final bool isVisible;
  final bool hasSubtitle;
}

class _SettingsHarness {
  _SettingsHarness({
    required this.database,
    required this.plexHome,
    required this.activeProfile,
    required this.libraries,
    required this.hiddenLibraries,
    required this.theme,
    required this.trackers,
    required this.trackerHttpClients,
    required this.seerr,
    required this.downloadManager,
    required this.downloadProvider,
    required this.locationEvents,
    required this.accountPreferences,
  });

  final AppDatabase database;
  final PlexHomeService plexHome;
  final ActiveProfileProvider activeProfile;
  final LibrariesProvider libraries;
  final HiddenLibrariesProvider hiddenLibraries;
  final ThemeProvider theme;
  final TrackersProvider trackers;
  final List<FakeHttpClient> trackerHttpClients;
  final SeerrAccountProvider seerr;
  final DownloadManagerService downloadManager;
  final DownloadProvider downloadProvider;
  final List<String> locationEvents;
  final AccountPreferencesController accountPreferences;

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    downloadProvider.dispose();
    downloadManager.dispose();
    hiddenLibraries.dispose();
    libraries.dispose();
    theme.dispose();
    trackers.dispose();
    seerr.dispose();
    activeProfile.dispose();
    accountPreferences.dispose();
    await plexHome.dispose();
    await database.close();
    expect(trackerHttpClients, hasLength(6));
    expect(trackerHttpClients.toSet(), hasLength(6));
    for (final client in trackerHttpClients) {
      expect(client.closeCount, 1);
    }
  }
}

Future<_SettingsHarness> _pumpSettingsScreen(
  WidgetTester tester, {
  Future<bool> Function(Directory directory)? writableChecker,
  Future<String?> Function()? settingsExporter,
  Future<ImportResult?> Function()? settingsImporter,
  BackgroundWorkDiagnosticsService? backgroundWorkDiagnosticsService,
  bool pushSettingsRoute = false,
  List<MediaLibrary> initialLibraries = const [],
  Future<bool> Function(RequireWiFi requirement)? requireWiFiOverride,
  TargetPlatform platform = TargetPlatform.android,
  bool kinoraPageTransitions = false,
  bool bouncingScroll = false,
  bool openLauncher = true,
  Size size = const Size(1800, 3200),
  double dpr = 1,
}) async {
  tester.view.physicalSize = size * dpr;
  debugKinoraPhoneLayoutOverride = size.shortestSide < 600 ? null : (debugKinoraPhoneLayoutOverride ?? false);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final database = AppDatabase.forTesting(NativeDatabase.memory());
  final connections = ConnectionRegistry(database);
  final profileConnections = ProfileConnectionRegistry(database);
  final profiles = ProfileRegistry(database);
  final plexHome = PlexHomeService(
    connections: connections,
    profileConnections: profileConnections,
    plexHomeUserFetcher: (_) async => const [],
  );
  final activeProfile = ActiveProfileProvider(
    registry: profiles,
    plexHome: plexHome,
    connections: connections,
    profileConnections: profileConnections,
  );
  final libraries = _FixtureLibrariesProvider(initialLibraries);
  final hiddenLibraries = HiddenLibrariesProvider(storageService: _FakeHiddenLibrariesStorage());
  await hiddenLibraries.ensureInitialized();
  final supporter = SupporterService.forTesting(availability: SupporterAvailability.hidden);
  addTearDown(supporter.dispose);
  final theme = ThemeProvider(supporter: supporter);
  final trackerHttpClients = <FakeHttpClient>[];
  FakeHttpClient trackerHttpClientFactory() {
    final client = FakeHttpClient(HttpStatus.ok, const <int>[]);
    trackerHttpClients.add(client);
    return client;
  }

  final trackers = TrackersProvider(httpClientFactory: trackerHttpClientFactory);
  final seerr = SeerrAccountProvider();
  // Left unattached: with no registries wired it resolves no accounts, so the
  // Account preferences row stays hidden and these tests keep their existing
  // section list.
  final accountPreferences = AccountPreferencesController();
  final settingsService = SettingsService.instance;
  final storageService = DownloadStorageService.instance;
  await tester.runAsync(() => storageService.initialize(settingsService));
  final locationEvents = <String>[];
  final downloadManager = DownloadManagerService(
    database: database,
    storageService: _WritableDownloadStorage(),
    clientResolver: (_, {clientScopeId}) => null,
    downloadsSupportedOverride: requireWiFiOverride != null,
    requireWiFiOverride: requireWiFiOverride,
    downloadLocationReader: () => (
      path: settingsService.read(SettingsService.customDownloadPath),
      type: settingsService.read(SettingsService.customDownloadPathType),
    ),
    downloadPathWriter: (value) async {
      locationEvents.add('path:$value');
      await settingsService.write(SettingsService.customDownloadPath, value);
    },
    downloadPathTypeWriter: (value) async {
      locationEvents.add('type:$value');
      await settingsService.write(SettingsService.customDownloadPathType, value);
    },
    downloadStorageRefresher: () async {
      locationEvents.add('refresh');
    },
  )..recoveryFuture = Future<void>.value();
  final downloadProvider = DownloadProvider.forTesting(downloadManager: downloadManager, database: database);
  final harness = _SettingsHarness(
    database: database,
    plexHome: plexHome,
    activeProfile: activeProfile,
    libraries: libraries,
    hiddenLibraries: hiddenLibraries,
    theme: theme,
    trackers: trackers,
    trackerHttpClients: trackerHttpClients,
    seerr: seerr,
    downloadManager: downloadManager,
    downloadProvider: downloadProvider,
    locationEvents: locationEvents,
    accountPreferences: accountPreferences,
  );

  await tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfile),
          ChangeNotifierProvider<LibrariesProvider>.value(value: libraries),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibraries),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
          ChangeNotifierProvider<TrackersProvider>.value(value: trackers),
          ChangeNotifierProvider<SeerrAccountProvider>.value(value: seerr),
          ChangeNotifierProvider<DownloadProvider>.value(value: downloadProvider),
          ChangeNotifierProvider<AccountPreferencesController>.value(value: accountPreferences),
        ],
        child: MaterialApp(
          scrollBehavior: bouncingScroll ? const KinoraScrollBehavior() : null,
          theme: monoTheme(MonoPalette.dark).copyWith(
            platform: platform,
            pageTransitionsTheme: kinoraPageTransitions
                ? PageTransitionsTheme(builders: {platform: const KinoraPageTransitionsBuilder()})
                : null,
          ),
          home: pushSettingsRoute
              ? Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SettingsScreen(
                              downloadDirectoryWritableChecker: writableChecker ?? (_) async => true,
                              settingsExporter: settingsExporter,
                              settingsImporter: settingsImporter,
                              backgroundWorkDiagnosticsService: backgroundWorkDiagnosticsService,
                            ),
                          ),
                        ),
                        child: const Text('Settings launcher'),
                      ),
                    ),
                  ),
                )
              : SettingsScreen(
                  downloadDirectoryWritableChecker: writableChecker ?? (_) async => true,
                  settingsExporter: settingsExporter,
                  settingsImporter: settingsImporter,
                  backgroundWorkDiagnosticsService: backgroundWorkDiagnosticsService,
                ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  if (pushSettingsRoute && openLauncher) {
    await tester.tap(find.text('Settings launcher'));
    await _pumpUi(tester);
  }
  return harness;
}

class _FixtureLibrariesProvider extends LibrariesProvider {
  _FixtureLibrariesProvider(this.libraries);

  @override
  final List<MediaLibrary> libraries;

  @override
  bool get hasLibraries => libraries.isNotEmpty;
}

class _WritableDownloadStorage extends Fake implements DownloadStorageService {
  @override
  Future<bool> isDirectoryWritable(Directory dir) async => true;
}

class _FakeHiddenLibrariesStorage implements StorageService {
  @override
  Set<String> getHiddenLibraries() => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDirectoryPicker implements FilePickerDelegate {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  String? directoryPath;
  Object? directoryError;
  Completer<String?>? directoryGate;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    String? initialDirectory,
    bool lockParentWindow = false,
  }) async {
    final gate = directoryGate;
    if (gate != null) return gate.future;
    final error = directoryError;
    if (error != null) throw error;
    return directoryPath;
  }
}
