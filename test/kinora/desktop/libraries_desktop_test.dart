import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/desktop_app_bar.dart';

import '../../test_helpers/libraries_screen_harness.dart';
import '../../test_helpers/library_fake_client.dart';
import '../../test_helpers/prefs.dart';

/// The sidebar opens a library on the Libraries tab (no library kind): on the
/// desktop that tab wears the Kinora toolbar, not Plezy's app bar and chips.
void main() {
  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
  });
  tearDown(() => debugKinoraDesktopOverride = null);

  testWidgets('the Libraries tab on the desktop uses the Kinora library toolbar', (tester) async {
    debugKinoraDesktopOverride = true;
    final client = FakeLibraryClient();
    final harness = await LibrariesScreenHarness.create(
      clients: [client],
      libraryOrder: [
        MediaLibrary(
          id: '1',
          backend: MediaBackend.plex,
          title: 'Cine',
          kind: MediaKind.movie,
          serverId: client.serverId.value,
        ),
      ],
    );
    await harness.pump(tester, size: const Size(1440, 900), libraryKind: null);
    await tester.pumpAndSettle();
    expect(find.byType(KDesktopLibraryToolbar), findsOneWidget);
    expect(find.byType(DesktopSliverAppBar), findsNothing);
    // Named after the library on screen.
    expect(find.text('Cine'), findsWidgets);
  });
}
