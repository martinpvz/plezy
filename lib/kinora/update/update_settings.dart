import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/loading_indicator_box.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_section.dart';
import 'app_update.dart';
import 'update_box.dart';
import 'update_platform.dart';

/// Settings' "Actualizaciones" group: the manual check and the automatic one.
class KUpdateSettingsGroup extends StatefulWidget {
  const KUpdateSettingsGroup({super.key, required this.focusNode, required this.playing, required this.autoCheckTile});

  final FocusNode focusNode;
  final bool Function() playing;
  final Widget autoCheckTile;

  @override
  State<KUpdateSettingsGroup> createState() => _KUpdateSettingsGroupState();
}

class _KUpdateSettingsGroupState extends State<KUpdateSettingsGroup> {
  KUpdateDevice? _device;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_readVersion());
  }

  Future<void> _readVersion() async {
    try {
      final device = await KAppUpdate.platform.device();
      if (mounted) setState(() => _device = device);
    } catch (e) {
      appLogger.d('Installed version unknown', error: e);
    }
  }

  /// Asked by hand, so it answers even when there is nothing, and ignores the
  /// six hours and "Más tarde".
  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    final result = await KAppUpdate.check();
    if (!mounted) return;
    setState(() => _checking = false);
    final info = result.info;
    if (result.failed) {
      showErrorSnackBar(context, t.appUpdate.checkFailed);
    } else if (info == null) {
      showAppSnackBar(context, t.appUpdate.upToDate);
    } else {
      await KUpdateBox.show(context, info: info, device: result.device!, playing: widget.playing);
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = _device;
    return SettingsGroup(
      title: t.settings.updates,
      children: [
        SettingsActionTile(
          focusNode: widget.focusNode,
          icon: Symbols.system_update_rounded,
          title: Text(t.settings.checkForUpdates),
          subtitle: device == null
              ? null
              : Text(t.appUpdate.currentVersion(version: '${device.versionName} (${device.versionCode})')),
          trailing: _checking ? const LoadingIndicatorBox(size: 24) : null,
          onTap: () => unawaited(_check()),
        ),
        widget.autoCheckTile,
      ],
    );
  }
}
