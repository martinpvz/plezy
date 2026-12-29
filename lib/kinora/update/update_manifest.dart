import 'dart:convert';

import 'package:flutter/widgets.dart' show StringCharacters;

/// Where Kinora's releases live. The app holds no token: everything here is public.
const kUpdateManifestUrl = 'https://github.com/martinpvz/plezy/releases/latest/download/version.json';
const _downloadPath = '/martinpvz/plezy/releases/download/';

/// A newer build for this device, as `version.json` describes it.
class KUpdateInfo {
  const KUpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.url,
    required this.size,
    required this.sha256,
    this.notes = const {},
  });

  final String versionName;

  /// The versionCode of this device's APK.
  final int versionCode;
  final Uri url;
  final int size;
  final String sha256;

  /// Release notes by language. Remote text: only ever drawn as plain text.
  final Map<String, String> notes;

  static const _maxNotes = 300;

  String notesFor(String language) {
    final text = (notes[language] ?? notes['en'] ?? '').trim();
    if (text.characters.length <= _maxNotes) return text;
    return '${text.characters.take(_maxNotes).toString().trimRight()}…';
  }
}

/// Whether [url] is an asset of one of this repository's releases.
bool isTrustedUpdateUrl(Uri url) =>
    url.scheme == 'https' &&
    url.host == 'github.com' &&
    !url.hasPort &&
    url.userInfo.isEmpty &&
    url.path.startsWith(_downloadPath);

/// The update [body] offers a device on [installedCode] that takes [abis]
/// (best first), or null when there is nothing newer for it.
///
/// An APK may carry its own `versionCode` (split-per-ABI builds number each one
/// differently); without it the manifest's applies. Unknown fields are ignored.
/// Throws [FormatException] for a manifest that cannot be trusted or read.
KUpdateInfo? parseUpdateManifest(String body, {required int installedCode, required List<String> abis}) {
  final json = jsonDecode(body);
  if (json is! Map) throw const FormatException('Manifest is not an object');
  final versionName = json['versionName'];
  final versionCode = json['versionCode'];
  final apks = json['apks'];
  if (versionName is! String || versionCode is! int || apks is! Map) {
    throw const FormatException('Manifest lacks versionName, versionCode or apks');
  }

  Object? apk;
  for (final abi in abis) {
    apk = apks[abi];
    if (apk != null) break;
  }
  if (apk == null) return null;
  if (apk is! Map) throw const FormatException('APK entry is not an object');

  final code = apk['versionCode'] ?? versionCode;
  if (code is! int) throw const FormatException('Bad versionCode');
  if (code <= installedCode) return null;

  final rawUrl = apk['url'];
  final size = apk['size'];
  final sha256 = apk['sha256'];
  final url = rawUrl is String ? Uri.tryParse(rawUrl) : null;
  if (url == null || !isTrustedUpdateUrl(url)) throw const FormatException('Untrusted APK address');
  if (size is! int || size <= 0 || size > 1 << 30) throw const FormatException('Bad APK size');
  if (sha256 is! String || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha256)) {
    throw const FormatException('Bad APK hash');
  }

  final notes = json['notes'];
  return KUpdateInfo(
    versionName: versionName,
    versionCode: code,
    url: url,
    size: size,
    sha256: sha256.toLowerCase(),
    notes: {
      if (notes is Map)
        for (final MapEntry(:key, :value) in notes.entries)
          if (key is String && value is String) key: value,
    },
  );
}
