import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/painting.dart' show FileImage;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/media/scrub_preview_download.dart';
import 'package:plezy/services/scrub_preview_source.dart';
import 'package:plezy/services/stored_scrub_preview.dart';

import '../test_helpers/bif_fixtures.dart';

void main() {
  late Directory root;
  late Directory dir;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('stored_scrub_preview_test_');
    dir = Directory(p.join(root.path, 'Movie_previews'));
  });
  tearDown(() => root.delete(recursive: true));

  final bif = buildBif([
    (timestamp: 0, bytes: [0x01, 0x02]),
    (timestamp: 10, bytes: [0x03, 0x04, 0x05]),
    (timestamp: 20, bytes: [0x06]),
  ]);

  const info = TrickplayInfo(
    width: 320,
    height: 180,
    tileWidth: 10,
    tileHeight: 10,
    thumbnailCount: 150,
    interval: 10000,
    bandwidth: 7,
  );

  Uint8List bytesOf(ScrubFrame? frame) => (frame! as BytesScrubFrame).bytes;

  group('BIF on disk', () {
    test('serves the frame at or before the time, read from the file', () async {
      await StoredScrubPreview.write(dir, FetchedScrubPreview.bif(bytes: bif, aspectRatio: 2.0));

      final source = await StoredScrubPreview.open(dir);
      addTearDown(() => source?.dispose());

      expect(source, isNotNull);
      expect(source!.isAvailable, isTrue);
      expect(bytesOf(source.getFrame(Duration.zero)), [0x01, 0x02]);
      expect(bytesOf(source.getFrame(const Duration(seconds: 5))), [0x01, 0x02]);
      expect(bytesOf(source.getFrame(const Duration(seconds: 10))), [0x03, 0x04, 0x05]);
      expect(bytesOf(source.getFrame(const Duration(hours: 3))), [0x06]);
      expect(source.getFrame(Duration.zero)!.aspectRatio, 2.0);
    });

    test('a frame shown again keeps its bytes, so it is not decoded again', () async {
      await StoredScrubPreview.write(dir, FetchedScrubPreview.bif(bytes: bif));
      final source = (await StoredScrubPreview.open(dir))!;
      addTearDown(source.dispose);

      expect(
        identical(
          bytesOf(source.getFrame(const Duration(seconds: 12))),
          bytesOf(source.getFrame(const Duration(seconds: 15))),
        ),
        isTrue,
      );
    });

    test('a frame never shown before is read from the open file when asked', () async {
      await StoredScrubPreview.write(dir, FetchedScrubPreview.bif(bytes: bif));
      final source = (await StoredScrubPreview.open(dir))!;
      addTearDown(source.dispose);

      // Unlinked, the file is still read through the handle opened with it
      // (not on Windows, which refuses the delete): nothing but the cached
      // frames and the index is held in memory.
      await File(p.join(dir.path, StoredScrubPreview.bifName)).delete();

      expect(bytesOf(source.getFrame(const Duration(seconds: 20))), [0x06]);
    }, skip: Platform.isWindows);

    test('a disposed source shows nothing', () async {
      await StoredScrubPreview.write(dir, FetchedScrubPreview.bif(bytes: bif));
      final source = (await StoredScrubPreview.open(dir))!;

      source.dispose();

      expect(source.isAvailable, isFalse);
      expect(source.getFrame(Duration.zero), isNull);
    });

    test('a truncated file opens as nothing instead of throwing', () async {
      await StoredScrubPreview.write(dir, FetchedScrubPreview.bif(bytes: bif));
      final file = File(p.join(dir.path, StoredScrubPreview.bifName));
      await file.writeAsBytes((await file.readAsBytes()).sublist(0, 70));

      expect(await StoredScrubPreview.open(dir), isNull);
    });
  });

  group('Jellyfin sheets on disk', () {
    test('keeps the numbers and serves the tile with its sheet file', () async {
      await StoredScrubPreview.write(
        dir,
        FetchedScrubPreview.trickplay(
          trickplay: info,
          sheets: [
            Uint8List.fromList([1]),
            Uint8List.fromList([2]),
          ],
        ),
      );

      final manifest = await StoredScrubPreview.readManifest(dir);
      expect(manifest!.kind, StoredScrubPreviewKind.trickplay);
      expect(manifest.trickplay!.thumbnailCount, 150);
      expect(manifest.trickplay!.interval, 10000);

      final source = (await StoredScrubPreview.open(dir))!;
      addTearDown(source.dispose);
      final frame = source.getFrame(const Duration(seconds: 1050)) as SheetScrubFrame;

      // 1050 s / 10 s = thumbnail 105 → sheet 1, tile 5 of that sheet: column 5, row 0.
      expect((frame.sheet as FileImage).file.path, p.join(dir.path, 'sheet_1.jpg'));
      expect((frame.tileColumn, frame.tileRow, frame.sheetColumns, frame.sheetRows), (5, 0, 10, 10));
      expect(frame.aspectRatio, closeTo(16 / 9, 0.001));
    });
  });

  group('remembered answers', () {
    test('none and failed are remembered and show nothing', () async {
      await StoredScrubPreview.writeNone(dir);
      var manifest = (await StoredScrubPreview.readManifest(dir))!;
      expect(manifest.kind, StoredScrubPreviewKind.none);
      expect(manifest.wantsRetry, isFalse);
      // Plex makes its previews at night: a week later the server is asked again.
      expect(withClock(Clock.fixed(DateTime.now().add(const Duration(days: 6))), () => manifest.wantsRetry), isFalse);
      expect(withClock(Clock.fixed(DateTime.now().add(const Duration(days: 8))), () => manifest.wantsRetry), isTrue);
      expect(await StoredScrubPreview.open(dir), isNull);

      await StoredScrubPreview.writeFailed(dir, 1);
      manifest = (await StoredScrubPreview.readManifest(dir))!;
      expect(manifest.kind, StoredScrubPreviewKind.failed);
      expect(manifest.wantsRetry, isTrue);

      await StoredScrubPreview.writeFailed(dir, StoredScrubPreviewManifest.maxAttempts);
      expect((await StoredScrubPreview.readManifest(dir))!.wantsRetry, isFalse);
    });

    test('a folder without a manifest is an unfinished write and is not used', () async {
      await dir.create(recursive: true);
      await File(p.join(dir.path, StoredScrubPreview.bifName)).writeAsBytes(bif);

      expect(await StoredScrubPreview.readManifest(dir), isNull);
      expect(await StoredScrubPreview.open(dir), isNull);
    });

    test('writing again replaces what an earlier attempt left', () async {
      await StoredScrubPreview.write(dir, FetchedScrubPreview.bif(bytes: bif));
      await StoredScrubPreview.writeNone(dir);

      expect(dir.listSync().map((e) => p.basename(e.path)), [StoredScrubPreview.manifestName]);
    });

    test('an unreadable manifest reads as missing', () async {
      await dir.create(recursive: true);
      await File(p.join(dir.path, StoredScrubPreview.manifestName)).writeAsString('{nope');

      expect(await StoredScrubPreview.readManifest(dir), isNull);
    });
  });
}
