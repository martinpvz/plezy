import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/kinora/update/app_update.dart';
import 'package:plezy/kinora/update/update_downloader.dart';
import 'package:plezy/kinora/update/update_manifest.dart';
import 'package:plezy/kinora/update/update_platform.dart';

const base = 'https://github.com/martinpvz/plezy/releases/download/v2.26.0-161';
final hash = 'a' * 64;

const notesEs = 'Entrar a una película ya no pasa por negro y el botón Atrás responde siempre.';

Map<String, Object?> manifestJson({int code = 161, String? url, int size = 100000000}) => {
  'versionName': '2.26.0',
  'versionCode': code,
  'notes': {'es': notesEs, 'en': 'Fixes.'},
  'apks': {
    'arm64-v8a': {'url': url ?? '$base/kinora-phone.apk', 'size': size, 'sha256': hash},
    'armeabi-v7a': {'url': '$base/kinora-tv.apk', 'size': size, 'sha256': hash},
  },
};

class FakePlatform extends KUpdatePlatform {
  bool supported = true;
  bool allowed = true;
  bool settingsOpen = true;
  bool amazon = false;
  int free = 1 << 40;
  KInstallStatus? status;
  final installed = <String>[];
  final awake = <bool>[];
  int settingsOpened = 0;
  int cancelled = 0;

  @override
  bool get isSupported => supported;

  @override
  Future<KUpdateDevice> device() async => KUpdateDevice(
    versionName: '2.26.0',
    versionCode: 160,
    abis: const ['armeabi-v7a'],
    directory: '/nowhere/updates',
    isAmazon: amazon,
  );

  @override
  Future<int> freeSpace() async => free;

  @override
  Future<bool> canInstall() async => allowed;

  @override
  Future<bool> openInstallSettings() async {
    settingsOpened++;
    return settingsOpen;
  }

  /// Stays pending (as while Android installs) when [status] is null.
  @override
  Future<KInstallStatus> install(String path) {
    installed.add(path);
    return status == null ? Completer<KInstallStatus>().future : Future.value(status);
  }

  @override
  Future<void> cancelInstall() async => cancelled++;

  @override
  Future<void> keepAwake(bool on) async => awake.add(on);
}

/// A downloader the test drives by hand, without touching the disk.
class FakeDownloader extends KUpdateDownloader {
  Completer<File>? work;
  void Function(int)? progress;
  KCancelToken? token;
  int started = 0;

  @override
  Future<void> cleanOld(String directory, int installedCode) async {}

  @override
  Future<File> download(
    KUpdateInfo info, {
    required String directory,
    required Future<int> Function() freeSpace,
    required void Function(int received) onProgress,
    required KCancelToken cancel,
  }) {
    started++;
    progress = onProgress;
    token = cancel;
    final done = work = Completer<File>();
    unawaited(
      cancel.cancelled.then((_) {
        if (!done.isCompleted) done.completeError(KDownloadCancelled());
      }),
    );
    return done.future;
  }

  void finish() => work!.complete(File('/nowhere/updates/kinora-161.apk'));
  void fail([KDownloadFailure error = const KDownloadFailure(KDownloadError.network)]) => work!.completeError(error);
}

/// Installs the fakes; the manifest request answers with [body].
({FakePlatform platform, FakeDownloader downloader, List<http.BaseRequest> requests}) installFakes({
  String? body,
  int status = 200,
}) {
  final platform = FakePlatform();
  final downloader = FakeDownloader();
  final requests = <http.BaseRequest>[];
  KAppUpdate.platform = platform;
  KAppUpdate.downloader = downloader;
  KAppUpdate.httpClient = () => MockClient((request) async {
    requests.add(request);
    return http.Response.bytes(utf8.encode(body ?? jsonEncode(manifestJson())), status);
  });
  return (platform: platform, downloader: downloader, requests: requests);
}
