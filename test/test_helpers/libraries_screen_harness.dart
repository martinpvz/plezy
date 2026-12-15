import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/libraries/libraries_screen.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/desktop_window_padding.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:provider/provider.dart';

import 'download_fixtures.dart';
import 'multi_server_fixtures.dart';

/// The real [LibrariesScreen] over fake providers and clients, so the phone
/// and the TV view of the same screen can be driven by the same data.
final class LibrariesScreenHarness {
  LibrariesScreenHarness._(this.libraries, this.hiddenLibraries, this.multiServer, this.manager);

  final LibrariesProvider libraries;
  final HiddenLibrariesProvider hiddenLibraries;
  final MultiServerProvider multiServer;
  final MultiServerManager manager;

  static Future<LibrariesScreenHarness> create({
    required List<MediaServerClient> clients,
    required List<MediaLibrary> libraryOrder,
  }) async {
    await SettingsService.getInstance();
    await StorageService.getInstance();
    final libraries = LibrariesProvider();
    await libraries.updateLibraryOrder(libraryOrder);
    final hidden = HiddenLibrariesProvider();
    await hidden.ensureInitialized();
    final manager = MultiServerManager();
    for (final client in clients) {
      manager.debugRegisterClientForTesting(client);
    }
    final harness = LibrariesScreenHarness._(libraries, hidden, testMultiServerProvider(manager), manager);
    addTearDown(harness.dispose);
    return harness;
  }

  /// Pumps the screen at [size] logical pixels (device pixel ratio [dpr]).
  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    double dpr = 1,
    MediaKind? libraryKind = MediaKind.movie,
    Key? screenKey,
    ThemeData? theme,
  }) async {
    final downloads = NoSyncRulesDownloadProvider();
    addTearDown(downloads.dispose);
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = size * dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibrariesProvider>.value(value: libraries),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibraries),
          ChangeNotifierProvider<MultiServerProvider>.value(value: multiServer),
          ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
        ],
        child: InputModeTracker(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme ?? monoTheme(MonoPalette.dark),
            home: SideNavigationScope(
              child: OverlaySheetHost(
                child: FocusScope(
                  child: LibrariesScreen(key: screenKey, libraryKind: libraryKind),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void dispose() {
    libraries.dispose();
    hiddenLibraries.dispose();
    multiServer.dispose();
    manager.dispose();
  }
}
