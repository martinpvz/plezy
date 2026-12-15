import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../utils/app_logger.dart';
import 'avatar_catalog.dart';

/// Custom (user-imported) profile avatars, stored as square 512 px PNGs in
/// `<app support dir>/profile_avatars/`.
///
/// Every photo belongs to the profile that imported it. The owner is encoded
/// in the file name, `<owner>_<uuid>.png`, where `<owner>` is [ownerPrefix] of
/// the profile id, so no database column is needed and the existing
/// `file:<name>` avatar keys keep working. A profile only lists its own files
/// ([listCustom]) and [deleteAllFor] removes them when the profile is deleted.
/// Files without an owner prefix are pre-ownership imports; see
/// `migrateLegacyProfileAvatars`.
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

  static const String _ownerSeparator = '_';

  /// File-name prefix identifying [profileId] as owner: a fixed-length hash,
  /// so any id (Plex Home ids included) is safe in a file name.
  static String ownerPrefix(String profileId) =>
      crypto.sha256.convert(utf8.encode(profileId)).toString().substring(0, 16);

  /// Owner prefix of an imported file name, or null for a legacy ownerless one.
  static String? ownerOfFileName(String fileName) {
    final i = fileName.indexOf(_ownerSeparator);
    return i <= 0 ? null : fileName.substring(0, i);
  }

  /// Whether [fileName] is owned by [profileId].
  static bool isOwnedBy(String fileName, String profileId) => ownerOfFileName(fileName) == ownerPrefix(profileId);

  /// Decode [bytes], crop to a square, resize to 512 and save as PNG, owned by
  /// [profileId]. Returns the `file:<name>` avatar key.
  ///
  /// [crop] is the square to keep, as fractions (0..1) of the picture's width
  /// and height; null centre-crops.
  Future<String> importCustom(Uint8List bytes, {required String profileId, ui.Rect? crop}) async {
    final png = await encodeSquarePng(bytes, crop: crop);
    final dir = await _dir();
    await dir.create(recursive: true);
    final name = '${ownerPrefix(profileId)}$_ownerSeparator${const Uuid().v4()}.png';
    await File(p.join(dir.path, name)).writeAsBytes(png, flush: true);
    return ProfileAvatarKey.file(name);
  }

  /// Longest side a picture is decoded at before cropping. A 48 MP photo would
  /// otherwise decode to ~190 MB; the output is 512 px, so nothing is lost.
  static const int maxDecodeSide = 2048;

  /// Crop [bytes] to a square and resize to [imageSize], as PNG bytes.
  ///
  /// [crop] is a normalized rect (fractions of width and height); null keeps
  /// the centred square. It is clamped to the picture.
  static Future<Uint8List> encodeSquarePng(Uint8List bytes, {ui.Rect? crop}) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? source;
    ui.Image? output;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final longest = descriptor.width > descriptor.height ? descriptor.width : descriptor.height;
      final shrink = longest > maxDecodeSide;
      final factor = shrink ? maxDecodeSide / longest : 1.0;
      codec = await descriptor.instantiateCodec(
        targetWidth: shrink ? (descriptor.width * factor).round().clamp(1, maxDecodeSide) : null,
        targetHeight: shrink ? (descriptor.height * factor).round().clamp(1, maxDecodeSide) : null,
      );
      source = (await codec.getNextFrame()).image;
      final w = source.width.toDouble();
      final h = source.height.toDouble();
      final ui.Rect src;
      if (crop == null) {
        final side = w < h ? w : h;
        src = ui.Rect.fromLTWH((w - side) / 2, (h - side) / 2, side, side);
      } else {
        src = _squareWithin(ui.Rect.fromLTRB(crop.left * w, crop.top * h, crop.right * w, crop.bottom * h), w, h);
      }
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
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  /// [r] as a square that lies inside `0,0,w,h` (shifted, then shrunk if needed).
  static ui.Rect _squareWithin(ui.Rect r, double w, double h) {
    final maxSide = w < h ? w : h;
    var side = r.width < r.height ? r.width : r.height;
    if (side.isNaN || side <= 0 || side > maxSide) side = maxSide;
    return ui.Rect.fromLTWH(r.left.clamp(0.0, w - side), r.top.clamp(0.0, h - side), side, side);
  }

  /// Remove one imported file by name (the part after `file:`).
  Future<void> delete(String fileName) async {
    if (ProfileAvatarKey.parse(ProfileAvatarKey.file(fileName)) == null) return;
    final file = File(p.join((await _dir()).path, fileName));
    if (await file.exists()) await file.delete();
  }

  /// Remove every file [profileId] imported (profile deletion). Never touches
  /// another profile's files.
  Future<void> deleteAllFor(String profileId) async {
    final dir = await _dir();
    if (!await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && isOwnedBy(p.basename(entity.path), profileId)) await entity.delete();
    }
  }

  /// Names of the pre-ownership files (no owner prefix) still in the store.
  Future<List<String>> legacyFileNames() async {
    final dir = await _dir();
    if (!await dir.exists()) return const [];
    return [
      await for (final entity in dir.list(followLinks: false))
        if (entity is File &&
            p.extension(entity.path).toLowerCase() == '.png' &&
            ownerOfFileName(p.basename(entity.path)) == null)
          p.basename(entity.path),
    ];
  }

  /// Copy [fileName] to a file owned by [profileId]; returns the new `file:` key.
  Future<String> copyForOwner(String fileName, String profileId) async {
    final dir = await _dir();
    final name = '${ownerPrefix(profileId)}$_ownerSeparator${const Uuid().v4()}.png';
    await File(p.join(dir.path, fileName)).copy(p.join(dir.path, name));
    return ProfileAvatarKey.file(name);
  }

  /// [profileId]'s imported avatars as `file:<name>` keys, newest first.
  Future<List<String>> listCustom({required String profileId}) async {
    final dir = await _dir();
    if (!await dir.exists()) return const [];
    final entries = <(String, DateTime)>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File || p.extension(entity.path).toLowerCase() != '.png') continue;
      if (!isOwnedBy(p.basename(entity.path), profileId)) continue;
      entries.add((p.basename(entity.path), (await entity.stat()).modified));
    }
    entries.sort((a, b) {
      final byTime = b.$2.compareTo(a.$2);
      return byTime != 0 ? byTime : b.$1.compareTo(a.$1);
    });
    return [for (final e in entries) ProfileAvatarKey.file(e.$1)];
  }
}
