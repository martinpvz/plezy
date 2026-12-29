import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../i18n/strings.g.dart';
import '../../utils/app_logger.dart';
import 'app_update.dart';
import 'update_downloader.dart';
import 'update_manifest.dart';
import 'update_platform.dart';
import 'update_store.dart';

enum KUpdatePhase { offer, permission, downloading, installing, failed }

/// The steps of one update, from the offer to Android's installer.
class KUpdateFlow extends ChangeNotifier {
  KUpdateFlow({
    required this.info,
    required this.device,
    required this.canInstallNow,
    required this.playing,
    required this.close,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final KUpdateInfo info;
  final KUpdateDevice device;

  /// False while something (playback, another page) is over the box or the app
  /// is in the background: installing would cut it off.
  final bool Function() canInstallNow;

  /// Whether a player is open: it keeps the screen on by itself.
  final bool Function() playing;
  final VoidCallback close;
  final DateTime Function() _now;

  KUpdatePhase phase = KUpdatePhase.offer;
  int received = 0;

  /// Why it failed, ready to show.
  String? failure;

  /// Whether trying again can help.
  bool retryable = true;

  /// Whether Android's settings screen could not be opened.
  bool noSettings = false;

  KCancelToken? _download;
  bool _busy = false;

  /// The viewer left: the box is only fading out.
  bool _cancelled = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _download?.cancel();
    // However the box went away, Android must not ask to confirm later, over something else.
    if (phase == KUpdatePhase.installing && !_cancelled) unawaited(KAppUpdate.platform.cancelInstall());
    super.dispose();
  }

  void _go(KUpdatePhase next) {
    if (_disposed) return;
    phase = next;
    notifyListeners();
  }

  void _fail(String message, {bool retry = true}) {
    failure = message;
    retryable = retry;
    _go(KUpdatePhase.failed);
  }

  /// "Actualizar ahora" and "Reintentar".
  Future<void> start() async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await KAppUpdate.platform.canInstall()) {
        _go(KUpdatePhase.permission);
        return;
      }
      await _downloadAndInstall();
    } catch (e) {
      appLogger.w('Update failed', error: e);
      _fail(t.appUpdate.installFailed);
    } finally {
      _busy = false;
    }
  }

  Future<void> openSettings() async {
    // Some Android versions kill the app when the permission changes: look
    // again at the next start instead of in six hours.
    await KUpdateStore.forgetLastCheck();
    final opened = await KAppUpdate.platform.openInstallSettings();
    if (!opened && !_disposed) {
      noSettings = true;
      notifyListeners();
    }
  }

  /// Back from the background: carry on if the permission is there now.
  Future<void> resumed() async {
    if (phase != KUpdatePhase.permission || _busy) return;
    if (await KAppUpdate.platform.canInstall() && !_disposed) await start();
  }

  Future<void> _downloadAndInstall() async {
    final token = _download = KCancelToken();
    received = 0;
    _go(KUpdatePhase.downloading);
    final String path;
    try {
      await KAppUpdate.platform.keepAwake(true);
      final file = await KAppUpdate.downloader.download(
        info,
        directory: device.directory,
        freeSpace: KAppUpdate.platform.freeSpace,
        onProgress: (bytes) {
          if (_disposed || token.isCancelled) return;
          received = bytes;
          notifyListeners();
        },
        cancel: token,
      );
      path = file.path;
    } on KDownloadCancelled {
      return;
    } on KDownloadFailure catch (e) {
      if (e.error == KDownloadError.noSpace) {
        _fail(t.appUpdate.noSpace(mb: '${(e.missingBytes / 1e6).ceil()}'));
      } else {
        _fail(t.appUpdate.downloadFailed);
      }
      return;
    } finally {
      if (!playing()) await KAppUpdate.platform.keepAwake(false);
    }
    if (!token.isCancelled) await _install(path);
  }

  Future<void> _install(String path) async {
    _go(KUpdatePhase.installing);
    while (!_disposed && !_cancelled && !canInstallNow()) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (_disposed || _cancelled) return;
    final status = await KAppUpdate.platform.install(path);
    if (_disposed || _cancelled) return;
    switch (status) {
      // Android closes the app.
      case KInstallStatus.success:
        break;
      // Android's installer is on top now and tells nothing: whoever leaves it finds the offer again.
      case KInstallStatus.external:
      case KInstallStatus.aborted:
        _go(KUpdatePhase.offer);
      case KInstallStatus.blocked:
        _fail(t.appUpdate.blocked);
      case KInstallStatus.conflict:
        _fail(t.appUpdate.conflict, retry: false);
      case KInstallStatus.incompatible:
        _fail(t.appUpdate.incompatible, retry: false);
      case KInstallStatus.invalid:
        _fail(t.appUpdate.invalid, retry: false);
      case KInstallStatus.storage:
        _fail(t.appUpdate.storage);
      case KInstallStatus.failed:
        _fail(t.appUpdate.installFailed);
    }
  }

  /// "Más tarde".
  Future<void> later() async {
    close();
    await KUpdateStore.snooze(info.versionCode, _now());
  }

  void cancel() {
    _cancelled = true;
    _download?.cancel();
    // Now, not when the box is gone: Android could ask to confirm in between.
    if (phase == KUpdatePhase.installing) unawaited(KAppUpdate.platform.cancelInstall());
    close();
  }

  /// The Back button.
  void back() {
    switch (phase) {
      case KUpdatePhase.offer:
        unawaited(later());
      case KUpdatePhase.downloading:
      case KUpdatePhase.installing:
        cancel();
      case KUpdatePhase.permission:
      case KUpdatePhase.failed:
        close();
    }
  }
}
