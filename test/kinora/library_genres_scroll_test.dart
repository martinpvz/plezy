import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/media/library_genre.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';

import '../test_helpers/frame_audit.dart';
import '../test_helpers/libraries_screen_harness.dart';
import '../test_helpers/library_fake_client.dart';
import '../test_helpers/prefs.dart';

class _GenresClient extends FakeLibraryClient {
  @override
  Future<List<LibraryGenre>> fetchLibraryGenres(String libraryId, {required MediaKind libraryKind}) async => [
    for (var i = 0; i < 60; i++) LibraryGenre(title: 'Genre $i', filterValue: 'g$i', artPath: '/g/$i'),
  ];
}

void main() {
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
  });

  testWidgets('scrolling the library Genres tab does not rebuild its tiles on every frame', (tester) async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    debugKinoraPhoneLayoutOverride = true;
    debugKinoraPhoneLookOverride = true;
    debugKinoraPhoneDeviceOverride = true;
    final client = _GenresClient();
    final harness = await LibrariesScreenHarness.create(
      clients: [client],
      libraryOrder: [
        MediaLibrary(id: '1', backend: MediaBackend.plex, title: 'Cine', kind: MediaKind.movie, serverId: 'srv'),
      ],
    );
    await harness.pump(tester, size: const Size(412, 915), dpr: 2);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(t.libraries.tabs.genres));
    await tester.pump();
    await tester.tap(find.text(t.libraries.tabs.genres));
    await tester.pumpAndSettle();
    expect(find.text('Genre 0'), findsOneWidget);

    final gesture = await tester.startGesture(const Offset(200, 700));
    var total = 0;
    for (var i = 0; i < 60; i++) {
      await gesture.moveBy(const Offset(0, -9));
      total += (await auditFrame(tester)).buildCount;
    }
    await gesture.up();
    await tester.pumpAndSettle();
    // A plain SliverLayoutBuilder rebuilt every tile on each scroll frame
    // (786 builds a frame on average); now only tiles entering the view.
    expect(total / 60, lessThan(80), reason: 'avg builds per scroll frame ${total / 60}');
    await tester.pumpWidget(const SizedBox());
  });
}
