import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../utils/app_logger.dart';
import 'avatar_catalog.dart';

/// Custom (user-imported) profile avatars, stored as square 512 px PNGs in
/// `<app support dir>/profile_avatars/`.
///
/// Files are never deleted implicitly (deleting a profile leaves them, since
/// another profile may share one); only [delete] removes a file.
class ProfileAvatarStore {
  ProfileAvatarStore({Directory? directory}) : _override = directory;

  static const int imageSize = 512;
  static const String folderName = 'profile_avatars';

  final Directory? _override;
  static String? _cachedPath;

  /// Directory path once known, for synchronous `FileImage` construction.
  static String? get cachedDirectoryPath => _cachedPath;

  /// Resolve and cache the directory path. Safe to call repeatedly; never throws.
  static Future<void> warmUp() async {
    if (_cachedPath != null) return;
    try {
      final base = await getApplicationSupportDirectory();
      _cachedPath = p.join(base.path, folderName);
    } catch (e) {
      appLogger.d('ProfileAvatarStore: app support directory unavailable ($e)');
    }
  }

  static void debugSetDirectoryPath(String? path) => _cachedPath = path;

  Future<Directory> _dir() async {
    final override = _override;
    if (override != null) return override;
    await warmUp();
    final path = _cachedPath;
    if (path == null) throw StateError('App support directory unavailable');
    return Directory(path);
  }

  /// Decode [bytes], centre-crop to a square, resize to 512 and save as PNG.
  /// Returns the `file:<name>` avatar key.
  Future<String> importCustom(Uint8List bytes) async {
    final png = await encodeSquarePng(bytes);
    final dir = await _dir();
    await dir.create(recursive: true);
    final name = '${const Uuid().v4()}.png';
    await File(p.join(dir.path, name)).writeAsBytes(png, flush: true);
    return ProfileAvatarKey.file(name);
  }

  /// Centre-crop [bytes] to a square and resize to [imageSize], as PNG bytes.
  static Future<Uint8List> encodeSquarePng(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    ui.Image? source;
    ui.Image? output;
    try {
      source = (await codec.getNextFrame()).image;
      final w = source.width.toDouble();
      final h = source.height.toDouble();
      final side = w < h ? w : h;
      final src = ui.Rect.fromLTWH((w - side) / 2, (h - side) / 2, side, side);
      final dst = ui.Rect.fromLTWH(0, 0, imageSize.toDouble(), imageSize.toDouble());
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(source, src, dst, ui.Paint()..filterQuality = ui.FilterQuality.high);
      final picture = recorder.endRecording();
      output = await picture.toImage(imageSize, imageSize);
      picture.dispose();
      final data = await output.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException('Could not encode avatar');
      return data.buffer.asUint8List();
    } finally {
      source?.dispose();
      output?.dispose();
      codec.dispose();
    }
  }

  /// Remove one imported file by name (the part after `file:`).
  Future<void> delete(String fileName) async {
    if (ProfileAvatarKey.parse(ProfileAvatarKey.file(fileName)) == null) return;
    final file = File(p.join((await _dir()).path, fileName));
    if (await file.exists()) await file.delete();
  }

  /// Imported avatars as `file:<name>` keys, newest first.
  Future<List<String>> listCustom() async {
    final dir = await _dir();
    if (!await dir.exists()) return const [];
    final entries = <(String, DateTime)>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File || p.extension(entity.path).toLowerCase() != '.png') continue;
      entries.add((p.basename(entity.path), (await entity.stat()).modified));
    }
    entries.sort((a, b) {
      final byTime = b.$2.compareTo(a.$2);
      return byTime != 0 ? byTime : b.$1.compareTo(a.$1);
    });
    return [for (final e in entries) ProfileAvatarKey.file(e.$1)];
  }
}
