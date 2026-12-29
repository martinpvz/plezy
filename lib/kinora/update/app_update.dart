import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../i18n/strings.g.dart';
import '../../utils/app_logger.dart';
import '../../utils/platform_detector.dart';
import 'update_downloader.dart';
import 'update_manifest.dart';
import 'update_platform.dart';

/// Kinora's own updater: the APK is not in any store, so the Android app finds,
/// downloads and installs new releases itself. Plezy's `UpdateService` stays
/// off.
class KAppUpdate {
  const KAppUpdate._();

  static KUpdatePlatform platform = KUpdatePlatform();
  static KUpdateDownloader downloader = KUpdateDownloader();
  static http.Client Function() httpClient = http.Client.new;

  static bool get isSupported => platform.isSupported && !PlatformDetector.isAutomotive();

  static String get language => LocaleSettings.currentLocale.languageCode;

  @visibleForTesting
  static void debugReset() {
    platform = KUpdatePlatform();
    downloader = KUpdateDownloader();
    httpClient = http.Client.new;
  }

  /// Looks at the latest release. Never throws.
  static Future<KUpdateCheck> check() async {
    final client = httpClient();
    try {
      final device = await platform.device();
      // Nothing about the device or the user goes with the request.
      final response = await client.get(Uri.parse(kUpdateManifestUrl)).timeout(const Duration(seconds: 15));
      // No release published yet.
      if (response.statusCode == 404) return KUpdateCheck(device: device);
      if (response.statusCode != 200 || response.bodyBytes.length > 64 * 1024) {
        appLogger.d('Update check: HTTP ${response.statusCode}');
        return const KUpdateCheck.failed();
      }
      return KUpdateCheck(
        device: device,
        // Release assets come without a charset: decode as UTF-8 ourselves.
        info: parseUpdateManifest(
          utf8.decode(response.bodyBytes),
          installedCode: device.versionCode,
          abis: device.abis,
        ),
      );
    } catch (e) {
      appLogger.d('Update check failed', error: e);
      return const KUpdateCheck.failed();
    } finally {
      client.close();
    }
  }
}

/// What a check found: [failed], or [info] (null when this is the latest).
class KUpdateCheck {
  const KUpdateCheck({this.device, this.info}) : failed = false;
  const KUpdateCheck.failed() : failed = true, device = null, info = null;

  final bool failed;
  final KUpdateDevice? device;
  final KUpdateInfo? info;
}
