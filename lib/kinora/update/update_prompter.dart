import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../services/settings_service.dart';
import '../../utils/app_logger.dart';
import 'app_update.dart';
import 'update_box.dart';
import 'update_manifest.dart';
import 'update_platform.dart';
import 'update_store.dart';

/// Looks for a new version at startup and on resume, and offers it once the
/// main screen is what the user is looking at.
class KUpdatePrompter {
  KUpdatePrompter({required this.context, required this.playing, required this.onTop, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final BuildContext? Function() context;

  /// Whether a player is open.
  final bool Function() playing;

  /// Whether the main screen is on top, with no page or dialog over it.
  final bool Function() onTop;
  final DateTime Function() _now;

  static const _retryEvery = Duration(seconds: 3);

  ({KUpdateInfo info, KUpdateDevice device})? _pending;
  Timer? _retry;
  bool _checking = false;
  bool _cleaned = false;
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _retry?.cancel();
  }

  bool get _automatic => SettingsService.instanceOrNull?.read(SettingsService.autoCheckUpdatesOnStartup) ?? false;

  Future<void> check() async {
    if (_disposed || _checking || !KAppUpdate.isSupported || KUpdateBox.isOpen) return;
    _checking = true;
    try {
      await SettingsService.getInstance();
      // Only the first time: a later download may be under way.
      if (!_cleaned) {
        _cleaned = true;
        final device = await KAppUpdate.platform.device();
        await KAppUpdate.downloader.cleanOld(device.directory, device.versionCode);
      }
      if (_disposed || !_automatic) return;
      final now = _now();
      if (!await KUpdateStore.checkDue(now)) return;
      await KUpdateStore.markChecked(now);
      final result = await KAppUpdate.check();
      if (result.failed) {
        // Often a TV that woke up before its Wi-Fi: look again on the next
        // resume. What an earlier look found stays.
        await KUpdateStore.forgetLastCheck();
        return;
      }
      final info = result.info;
      _pending = info == null || await KUpdateStore.isSnoozed(info.versionCode, _now())
          ? null
          : (info: info, device: result.device!);
    } catch (e) {
      appLogger.d('Update check skipped', error: e);
    } finally {
      _checking = false;
      flush();
    }
  }

  /// Offers what is waiting, if this is a good moment; otherwise tries again.
  void flush() {
    _retry?.cancel();
    final pending = _pending;
    final at = _disposed ? null : context();
    if (pending == null || at == null || !at.mounted) return;
    if (!_automatic || KUpdateBox.isOpen) {
      _pending = null;
      return;
    }
    if (playing() || !onTop()) {
      _retry = Timer(_retryEvery, flush);
      return;
    }
    _pending = null;
    unawaited(KUpdateBox.show(at, info: pending.info, device: pending.device, playing: playing));
  }
}
