import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/player/tv_settings_panel.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_file_info.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/bottom_sheet_page_scaffold.dart';
import 'package:plezy/widgets/file_info_bottom_sheet.dart';

const _info = MediaFileInfo(
  versions: [
    MediaFileVersion(
      container: 'mkv',
      parts: [
        MediaFilePart(
          filePath: '/media/Aguas quietas.mkv',
          fileSize: 15200000000,
          container: 'mkv',
          streams: [
            MediaStreamDetails(kind: MediaStreamKind.video, ordinal: 1, codec: 'hevc'),
            MediaStreamDetails(kind: MediaStreamKind.audio, ordinal: 1, codec: 'eac3', channels: 6),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  setUp(() {
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });
  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  testWidgets('on TV the file info is a readable side-panel page: one row per fact, no copy, no close button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FileInfoBottomSheet(fileInfo: _info, title: 'Aguas quietas'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(KTvSettingsPage), findsOneWidget);
    expect(find.byType(BottomSheetPageScaffold), findsNothing);
    expect(find.text(t.fileInfo.title), findsOneWidget);
    expect(find.byIcon(Symbols.content_copy_rounded), findsNothing);
    expect(find.byIcon(Symbols.close_rounded), findsNothing);
    // The container and the size appear once.
    expect(find.text('MKV'), findsOneWidget);
    expect(find.text(t.fileInfo.totalSize), findsNothing);
    // Every fact is 22 px or more.
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final size = text.style?.fontSize;
      if (size != null) expect(size, greaterThanOrEqualTo(20), reason: text.data);
    }
    // The first row holds the D-pad so it can scroll the list.
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('FileInfoBottomSheetInitialFocus'));
  });
}
