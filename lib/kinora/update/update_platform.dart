import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../utils/app_logger.dart';

/// What the updater needs to know about the running install.
class KUpdateDevice {
  const KUpdateDevice({
    required this.versionName,
    required this.versionCode,
    required this.abis,
    required this.directory,
    this.sdk = 34,
    this.isAmazon = false,
  });

  final String versionName;
  final int versionCode;

  /// The ABIs whose APK this install may take, best first: only the installed
  /// one when Android tells it.
  final List<String> abis;

  /// Where downloaded updates live (`cacheDir/updates`).
  final String directory;
  final int sdk;
  final bool isAmazon;
}

/// How an install ended. [external] means Android's own installer was opened
/// and nothing more will be heard.
enum KInstallStatus { success, aborted, blocked, conflict, incompatible, invalid, storage, failed, external }

/// The Android side of the updater (`AppUpdateChannel.kt`). Tests replace it.
class KUpdatePlatform {
  static const _channel = MethodChannel('com.plezy/app_update');

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<KUpdateDevice> device() async {
    final info = (await _channel.invokeMapMethod<String, Object?>('info'))!;
    final running = info['abi'] as String?;
    return KUpdateDevice(
      versionName: info['versionName'] as String,
      versionCode: info['versionCode'] as int,
      abis: running != null ? [running] : (info['supportedAbis'] as List).cast<String>(),
      directory: info['directory'] as String,
      sdk: info['sdk'] as int,
      isAmazon: info['amazon'] as bool,
    );
  }

  Future<int> freeSpace() async => (await _channel.invokeMethod<int>('freeSpace'))!;

  Future<bool> canInstall() async => (await _channel.invokeMethod<bool>('canInstall')) ?? false;

  /// Opens the screen where the user allows installs. False when the device
  /// has none that could be opened.
  Future<bool> openInstallSettings() async => (await _channel.invokeMethod<bool>('openInstallSettings')) ?? false;

  Future<KInstallStatus> install(String path) async {
    try {
      final name = await _channel.invokeMethod<String>('install', {'path': path});
      return KInstallStatus.values.asNameMap()[name] ?? KInstallStatus.failed;
    } on PlatformException {
      return KInstallStatus.failed;
    }
  }

  /// Gives up on the install in progress, if there is one: [install] ends as
  /// aborted. Too late once Android is replacing the app.
  Future<void> cancelInstall() async {
    try {
      await _channel.invokeMethod<void>('cancelInstall');
    } catch (e) {
      appLogger.d('Could not cancel the install', error: e);
    }
  }

  /// Never throws: an update does not depend on it.
  Future<void> keepAwake(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (e) {
      appLogger.d('Could not change the wakelock', error: e);
    }
  }
}
