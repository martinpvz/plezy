import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/search_screen.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/desktop_window_padding.dart';
import 'package:provider/provider.dart';

import 'multi_server_fixtures.dart';

/// The real [SearchScreen] over fake providers and clients, so the phone and
/// the TV view of the same screen can be driven by the same data.
final class SearchScreenHarness {
  SearchScreenHarness._(this.libraries, this.hiddenLibraries, this.multiServer, this.manager);

  final LibrariesProvider libraries;
  final HiddenLibrariesProvider hiddenLibraries;
  final MultiServerProvider multiServer;
  final MultiServerManager manager;

  static Future<SearchScreenHarness> create({
    required List<MediaServerClient> clients,
    required List<MediaLibrary> libraryOrder,
  }) async {
    LocaleSettings.setLocaleSync(AppLocale.en);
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
    final harness = SearchScreenHarness._(libraries, hidden, testMultiServerProvider(manager), manager);
    addTearDown(harness.dispose);
    return harness;
  }

  /// Pumps the screen at [size] logical pixels (device pixel ratio [dpr]).
  Future<void> pump(WidgetTester tester, {required Size size, double dpr = 1, Key? screenKey, ThemeData? theme}) async {
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = size * dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: libraries),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibraries),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServer),
          ],
          child: InputModeTracker(
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme ?? monoTheme(MonoPalette.dark),
              // MainScreen's Scaffold, which the snack bars the screen raises need.
              home: SideNavigationScope(
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: FocusScope(child: SearchScreen(key: screenKey)),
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
