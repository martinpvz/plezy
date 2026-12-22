import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/painting.dart' show FileImage, ImageProvider;
import 'package:path/path.dart' as path;

import '../media/media_source_info.dart';
import '../media/scrub_preview_download.dart';
import '../utils/app_logger.dart';
import 'jellyfin_trickplay_service.dart';
import 'scrub_preview_source.dart';

/// What a download's preview folder holds, told by its manifest.
enum StoredScrubPreviewKind {
  /// `index.bif`: Plex and Emby.
  bif,

  /// `sheet_N.jpg` sprite sheets of one width: Jellyfin.
  trickplay,

  /// The server answered and has no previews for this file (yet: Plex makes
  /// them in its nightly maintenance). Remembered, so it is not asked at every
  /// launch, but only again after [StoredScrubPreviewManifest.noneLasts].
  none,

  /// The server could not be asked or answered badly; [attempts] says how
  /// often that happened.
  failed,
}

/// `previews.json` of a preview folder. It is written last, so a folder
/// without one is an unfinished write, never a usable copy.
class StoredScrubPreviewManifest {
  const StoredScrubPreviewManifest({
    required this.kind,
    this.aspectRatio,
    this.trickplay,
    this.attempts = 0,
    this.askedAt,
  });

  static const _version = 1;

  /// A failed copy is asked for again this many times, then left alone.
  static const maxAttempts = 3;

  /// How long "the server has none" is believed.
  static const noneLasts = Duration(days: 7);

  final StoredScrubPreviewKind kind;
  final double? aspectRatio;
  final TrickplayInfo? trickplay;
  final int attempts;

  /// When the server said it has none; null for any other answer.
  final DateTime? askedAt;

  /// Whether a repair pass should try this file again.
  bool get wantsRetry => switch (kind) {
    StoredScrubPreviewKind.failed => attempts < maxAttempts,
    // `abs`: a clock that was wrong and is right now must not keep it forever.
    StoredScrubPreviewKind.none => askedAt == null || clock.now().difference(askedAt!).abs() > noneLasts,
    StoredScrubPreviewKind.bif || StoredScrubPreviewKind.trickplay => false,
  };

  bool get isUsable => kind == StoredScrubPreviewKind.bif || kind == StoredScrubPreviewKind.trickplay;

  Map<String, Object?> toJson() => {
    'v': _version,
    'kind': kind.name,
    'aspect': ?aspectRatio,
    if (kind == StoredScrubPreviewKind.failed) 'attempts': attempts,
    'asked': ?askedAt?.millisecondsSinceEpoch,
    if (trickplay case final info?)
      'trickplay': {
        'width': info.width,
        'height': info.height,
        'tileWidth': info.tileWidth,
        'tileHeight': info.tileHeight,
        'thumbnailCount': info.thumbnailCount,
        'interval': info.interval,
        'bandwidth': info.bandwidth,
      },
  };

  static StoredScrubPreviewManifest? fromJson(Object? json) {
    if (json is! Map || json['v'] != _version) return null;
    final kind = StoredScrubPreviewKind.values.asNameMap()[json['kind']];
    if (kind == null) return null;
    TrickplayInfo? trickplay;
    final raw = json['trickplay'];
    if (raw is Map) {
      int field(String key) => (raw[key] as num).toInt();
      trickplay = TrickplayInfo(
        width: field('width'),
        height: field('height'),
        tileWidth: field('tileWidth'),
        tileHeight: field('tileHeight'),
        thumbnailCount: field('thumbnailCount'),
        interval: field('interval'),
        bandwidth: raw['bandwidth'] is num ? field('bandwidth') : 0,
      );
    }
    if (kind == StoredScrubPreviewKind.trickplay && trickplay == null) return null;
    return StoredScrubPreviewManifest(
      kind: kind,
      aspectRatio: (json['aspect'] as num?)?.toDouble(),
      trickplay: trickplay,
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      askedAt: switch (json['asked']) {
        final num ms => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
        _ => null,
      },
    );
  }
}

/// Reads and writes the preview folder of one downloaded video file.
///
/// The folder sits next to the video (`{video}_previews`), or for a SAF
/// document in an app-managed folder, and holds a fixed set of names, so
/// nothing in the database points at it.
abstract final class StoredScrubPreview {
  static const manifestName = 'previews.json';
  static const bifName = 'index.bif';
  static String sheetName(int index) => 'sheet_$index.jpg';

  static Future<StoredScrubPreviewManifest?> readManifest(Directory dir) async {
    try {
      final file = File(path.join(dir.path, manifestName));
      if (!await file.exists()) return null;
      return StoredScrubPreviewManifest.fromJson(jsonDecode(await file.readAsString()));
    } catch (e) {
      appLogger.d('Unreadable scrub preview manifest in ${dir.path}', error: e);
      return null;
    }
  }

  /// Replace the folder's content with [preview], the manifest last.
  static Future<void> write(Directory dir, FetchedScrubPreview preview) async {
    await _reset(dir);
    final bif = preview.bif;
    if (bif != null) {
      await _writeFile(File(path.join(dir.path, bifName)), bif);
    } else {
      for (final (index, sheet) in preview.sheets.indexed) {
        await _writeFile(File(path.join(dir.path, sheetName(index))), sheet);
      }
    }
    await _writeManifest(
      dir,
      StoredScrubPreviewManifest(
        kind: bif != null ? StoredScrubPreviewKind.bif : StoredScrubPreviewKind.trickplay,
        aspectRatio: preview.aspectRatio,
        trickplay: preview.trickplay,
      ),
    );
  }

  /// Remember that the server has no previews for this file today.
  static Future<void> writeNone(Directory dir) async {
    await _reset(dir);
    await _writeManifest(dir, StoredScrubPreviewManifest(kind: StoredScrubPreviewKind.none, askedAt: clock.now()));
  }

  /// Remember that asking failed for the [attempts]th time.
  static Future<void> writeFailed(Directory dir, int attempts) async {
    await _reset(dir);
    await _writeManifest(dir, StoredScrubPreviewManifest(kind: StoredScrubPreviewKind.failed, attempts: attempts));
  }

  static Future<void> _reset(Directory dir) async {
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
  }

  static Future<void> _writeManifest(Directory dir, StoredScrubPreviewManifest manifest) =>
      _writeFile(File(path.join(dir.path, manifestName)), utf8.encode(jsonEncode(manifest.toJson())));

  /// Through a temporary name, so a half-written file never has a final one.
  static Future<void> _writeFile(File file, List<int> bytes) async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }

  /// A source reading the previews in [dir], or null when it holds none that
  /// can be shown. Nothing is loaded up front: a BIF is read frame by frame.
  static Future<ScrubPreviewSource?> open(Directory dir) async {
    final manifest = await readManifest(dir);
    if (manifest == null || !manifest.isUsable) return null;
    try {
      final ScrubPreviewSource? source;
      if (manifest.kind == StoredScrubPreviewKind.bif) {
        source = await LocalBifPreviewSource.open(
          File(path.join(dir.path, bifName)),
          aspectRatio: manifest.aspectRatio,
        );
      } else {
        source = LocalTrickplayPreviewSource(dir, manifest.trickplay!);
      }
      return source != null && source.isAvailable ? source : null;
    } catch (e, st) {
      appLogger.w('Stored scrub previews in ${dir.path} could not be opened', error: e, stackTrace: st);
      return null;
    }
  }
}

/// A BIF file on disk. The index (a few KB: 8 bytes per frame) is held in
/// memory and each frame is read from the file when shown, with the last few
/// kept, so a tens-of-MB file of a long film is never loaded whole — the
/// online service holds the whole file for as long as the player is open.
class LocalBifPreviewSource implements ScrubPreviewSource {
  LocalBifPreviewSource._(this._file, this._times, this._offsets, this._ends, this._aspectRatio);

  /// Frames kept after being shown: scrubbing dwells on one frame for many
  /// pointer events, and a repeated frame keeps its bytes (so its decoded
  /// image) instead of reading and decoding them again.
  static const _cacheFrames = 12;

  final RandomAccessFile _file;
  final Int64List _times;
  final Uint32List _offsets;
  final Uint32List _ends;
  final double? _aspectRatio;
  final _cache = <int, Uint8List>{};
  bool _disposed = false;

  static const _magic = [0x89, 0x42, 0x49, 0x46, 0x0D, 0x0A, 0x1A, 0x0A];

  /// Opens [file] and reads its index. Null when it is not a BIF with frames.
  static Future<LocalBifPreviewSource?> open(File file, {double? aspectRatio}) async {
    if (!await file.exists()) return null;
    final raf = await file.open();
    try {
      final length = await raf.length();
      if (length < 64) return await _reject(raf);
      final header = await raf.read(64);
      if (header.length < 64) return await _reject(raf);
      for (var i = 0; i < _magic.length; i++) {
        if (header[i] != _magic[i]) return await _reject(raf);
      }
      final head = ByteData.sublistView(header);
      final count = head.getUint32(12, Endian.little);
      var multiplier = head.getUint32(16, Endian.little);
      if (multiplier == 0) multiplier = 1000;
      final tableBytes = (count + 1) * 8;
      if (count == 0 || 64 + tableBytes > length) return await _reject(raf);
      final table = await raf.read(tableBytes);
      if (table.length < tableBytes) return await _reject(raf);
      final data = ByteData.sublistView(table);

      final times = <int>[];
      final offsets = <int>[];
      final ends = <int>[];
      for (var i = 0; i < count; i++) {
        final offset = data.getUint32(i * 8 + 4, Endian.little);
        final next = data.getUint32((i + 1) * 8 + 4, Endian.little);
        if (next <= offset || next > length) continue;
        times.add(data.getUint32(i * 8, Endian.little) * multiplier);
        offsets.add(offset);
        ends.add(next);
      }
      if (times.isEmpty) return await _reject(raf);
      return LocalBifPreviewSource._(
        raf,
        Int64List.fromList(times),
        Uint32List.fromList(offsets),
        Uint32List.fromList(ends),
        aspectRatio,
      );
    } catch (_) {
      await raf.close();
      rethrow;
    }
  }

  static Future<Null> _reject(RandomAccessFile raf) async {
    await raf.close();
    return null;
  }

  @override
  bool get isAvailable => !_disposed && _times.isNotEmpty;

  @override
  ScrubFrame? getFrame(Duration time) {
    if (_disposed) return null;
    final index = _indexAt(time.inMilliseconds);
    var bytes = _cache.remove(index);
    if (bytes == null) {
      try {
        _file.setPositionSync(_offsets[index]);
        bytes = _file.readSync(_ends[index] - _offsets[index]);
      } on FileSystemException catch (e) {
        appLogger.d('Stored BIF frame could not be read', error: e);
        return null;
      }
      if (bytes.length != _ends[index] - _offsets[index]) return null;
      if (_cache.length >= _cacheFrames) _cache.remove(_cache.keys.first);
    }
    _cache[index] = bytes;
    return BytesScrubFrame(bytes, aspectRatio: _aspectRatio ?? 16 / 9);
  }

  /// The largest frame whose timestamp is at or before [ms].
  int _indexAt(int ms) {
    var lo = 0;
    var hi = _times.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (_times[mid] <= ms) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cache.clear();
    try {
      _file.closeSync();
    } catch (_) {}
  }
}

/// Jellyfin sprite sheets on disk, painted straight from their files.
class LocalTrickplayPreviewSource implements ScrubPreviewSource {
  LocalTrickplayPreviewSource(this._dir, this._info);

  final Directory _dir;
  final TrickplayInfo _info;
  final _providers = <int, ImageProvider>{};
  bool _disposed = false;

  @override
  bool get isAvailable => !_disposed && _info.thumbnailCount > 0;

  @override
  ScrubFrame? getFrame(Duration time) {
    if (_disposed) return null;
    final loc = trickplayTileLocation(_info, time);
    if (loc == null) return null;
    final sheet = _providers.putIfAbsent(
      loc.sheetIndex,
      () => FileImage(File(path.join(_dir.path, StoredScrubPreview.sheetName(loc.sheetIndex)))),
    );
    return SheetScrubFrame(
      sheet: sheet,
      tileColumn: loc.tileColumn,
      tileRow: loc.tileRow,
      sheetColumns: loc.sheetColumns,
      sheetRows: loc.sheetRows,
      sourceTileSize: loc.sourceTileSize,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _providers.clear();
  }
}
