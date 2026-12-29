import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../utils/owned_routes.dart';
import '../../utils/route_lookup.dart';
import '../motion.dart';
import '../settings/choice_sheets.dart';
import '../tokens.dart';
import '../tv/tv_button.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_page_route.dart';
import '../tv/tv_tokens.dart';
import 'update_flow.dart';
import 'update_manifest.dart';
import 'update_platform.dart';

/// Whether [route] and every route that holds its navigator are on top.
bool kRouteOnTop(Route<dynamic>? route) {
  var current = route;
  while (current != null) {
    if (!current.isCurrent) return false;
    final navigator = current.navigator;
    if (navigator == null) return false;
    current = routeOf(navigator.context);
  }
  return route != null;
}

/// The "there is a new version" box, which stays for the whole update: a card
/// in the middle on Kinora TV, a sheet on phones and tablets.
class KUpdateBox extends StatefulWidget {
  const KUpdateBox._({required this.info, required this.device, required this.playing});

  final KUpdateInfo info;
  final KUpdateDevice device;
  final bool Function() playing;

  static bool _pushing = false;
  static int _mounted = 0;

  static bool get isOpen => _pushing || _mounted > 0;

  /// Opens the box, unless one is up already. [playing] holds the install back
  /// while a player is open.
  static Future<void> show(
    BuildContext context, {
    required KUpdateInfo info,
    required KUpdateDevice device,
    required bool Function() playing,
  }) async {
    if (isOpen) return;
    _pushing = true;
    final box = KUpdateBox._(info: info, device: device, playing: playing);
    try {
      if (kinoraTvLayout(context)) {
        await _showTv(context, box);
      } else {
        await showKContentSheet<void>(context, useRootNavigator: true, dismissible: false, builder: (_) => box);
      }
    } finally {
      _pushing = false;
    }
  }

  static Future<void> _showTv(BuildContext context, KUpdateBox box) => pushOwnedRoute<void>(
    context,
    Navigator.of(context, rootNavigator: true),
    RawDialogRoute<void>(
      barrierDismissible: false,
      barrierColor: const Color(0xB3000000),
      transitionDuration: KMotion.d(context, const Duration(milliseconds: 220)),
      transitionBuilder: (_, animation, _, child) => KTvFadeScale(animation: animation, from: 0.94, child: child),
      pageBuilder: (_, _, _) => KTvCanvas(
        child: Center(
          child: Material(
            type: MaterialType.transparency,
            child: FocusScope(autofocus: true, child: box),
          ),
        ),
      ),
    ),
  );

  @override
  State<KUpdateBox> createState() => _KUpdateBoxState();
}

class _KUpdateBoxState extends State<KUpdateBox> with WidgetsBindingObserver {
  late final KUpdateFlow _flow = KUpdateFlow(
    info: widget.info,
    device: widget.device,
    canInstallNow: _canInstallNow,
    playing: widget.playing,
    close: _close,
  );
  final _primary = FocusNode(debugLabel: 'kupdate-primary');
  final _secondary = FocusNode(debugLabel: 'kupdate-secondary');
  late KUpdatePhase _phase = _flow.phase;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    // Counted from here on: a navigator that goes away never completes its
    // routes, and the next box must still open.
    KUpdateBox._pushing = false;
    KUpdateBox._mounted++;
    WidgetsBinding.instance.addObserver(this);
    _flow.addListener(_focusNewPhase);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= routeOf(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_flow.resumed());
  }

  @override
  void dispose() {
    KUpdateBox._mounted--;
    WidgetsBinding.instance.removeObserver(this);
    _flow.dispose();
    _primary.dispose();
    _secondary.dispose();
    super.dispose();
  }

  bool _canInstallNow() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return false;
    return !widget.playing() && (_route?.isCurrent ?? false);
  }

  void _close() {
    final route = _route;
    if (!mounted || route == null || !route.isActive) return;
    route.isCurrent ? route.navigator!.pop() : route.navigator!.removeRoute(route);
  }

  /// The buttons change with the phase: the D-pad goes to the first one.
  void _focusNewPhase() {
    if (_flow.phase == _phase) return;
    _phase = _flow.phase;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && kinoraTvLayout(context)) _primary.requestFocus();
    });
  }

  String get _title => switch (_flow.phase) {
    KUpdatePhase.offer => t.appUpdate.title,
    KUpdatePhase.permission => t.appUpdate.permissionTitle,
    KUpdatePhase.downloading => t.appUpdate.downloading,
    KUpdatePhase.installing => t.appUpdate.installing,
    KUpdatePhase.failed => t.appUpdate.failedTitle,
  };

  String get _message {
    switch (_flow.phase) {
      case KUpdatePhase.offer:
        final notes = _flow.info.notesFor(LocaleSettings.currentLocale.languageCode);
        return notes.isEmpty ? t.appUpdate.version(version: _flow.info.versionName) : notes;
      case KUpdatePhase.permission:
        final device = _flow.device;
        return [
          // Before Android 8 the switch is for every app at once.
          device.sdk < 26 ? t.appUpdate.permissionBodyLegacy : t.appUpdate.permissionBody,
          if (device.isAmazon) t.appUpdate.permissionPathFireTv,
          if (!device.isAmazon && _flow.noSettings) t.appUpdate.permissionPath,
        ].join('\n\n');
      case KUpdatePhase.downloading:
        return t.appUpdate.progress(
          done: '${(_flow.received / 1e6).floor()}',
          total: '${(_flow.info.size / 1e6).round()}',
        );
      case KUpdatePhase.installing:
        return t.appUpdate.installingBody;
      case KUpdatePhase.failed:
        return _flow.failure ?? '';
    }
  }

  List<({String label, VoidCallback onTap})> get _buttons => switch (_flow.phase) {
    KUpdatePhase.offer => [
      (label: t.appUpdate.now, onTap: () => unawaited(_flow.start())),
      (label: t.appUpdate.later, onTap: () => unawaited(_flow.later())),
    ],
    KUpdatePhase.permission => [
      (label: t.appUpdate.openSettings, onTap: () => unawaited(_flow.openSettings())),
      (label: t.common.cancel, onTap: _flow.cancel),
    ],
    KUpdatePhase.downloading => [(label: t.common.cancel, onTap: _flow.cancel)],
    KUpdatePhase.installing => [(label: t.common.close, onTap: _close)],
    KUpdatePhase.failed => [
      if (_flow.retryable) (label: t.common.retry, onTap: () => unawaited(_flow.start())),
      (label: t.common.close, onTap: _close),
    ],
  };

  double get _value => (_flow.received / _flow.info.size).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _flow.back();
      },
      child: ListenableBuilder(
        listenable: _flow,
        builder: (context, _) => kinoraTvLayout(context) ? _buildTv(context) : _buildSheet(context),
      ),
    );
  }

  Widget _bar(double height) => ClipRRect(
    borderRadius: BorderRadius.circular(height / 2),
    child: LinearProgressIndicator(
      value: _value,
      minHeight: height,
      color: const Color(0xFFFFFFFF),
      backgroundColor: const Color(0x33FFFFFF),
    ),
  );

  Widget _buildTv(BuildContext context) {
    const title = TextStyle(
      fontFamily: 'Inter',
      fontSize: 44,
      fontWeight: FontWeight.w800,
      letterSpacing: -1,
      color: KColors.text,
    );
    const body = TextStyle(
      fontFamily: 'Inter',
      fontSize: 26,
      fontWeight: FontWeight.w500,
      height: 1.45,
      color: Color(0xB3FFFFFF),
    );
    return Container(
      width: 860,
      padding: const EdgeInsets.fromLTRB(56, 52, 56, 48),
      decoration: const BoxDecoration(color: Color(0xFF1C1C1E), borderRadius: BorderRadius.all(Radius.circular(36))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_title, style: title),
          const SizedBox(height: 14),
          Text(_message, maxLines: 7, overflow: TextOverflow.ellipsis, style: body),
          const SizedBox(height: 40),
          if (_flow.phase == KUpdatePhase.downloading) ...[_bar(10), const SizedBox(height: 40)],
          Row(
            children: [
              for (final (i, button) in _buttons.indexed) ...[
                if (i > 0) const SizedBox(width: KTv.buttonGap),
                KTvButton(
                  label: button.label,
                  focusNode: i == 0 ? _primary : _secondary,
                  autofocus: i == 0,
                  onSelect: button.onTap,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSheet(BuildContext context) {
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: kSheetBodyPadding(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSheetTitle(_title, message: _message),
          if (_flow.phase == KUpdatePhase.downloading) ...[const SizedBox(height: 20), _bar(6)],
          const SizedBox(height: 22),
          for (final (i, button) in _buttons.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            KSheetCapsule(
              // A lone "Cancelar" or "Cerrar" is the quiet capsule.
              label: button.label,
              style: i == 0 && _buttons.length > 1 ? KCapsuleStyle.primary : KCapsuleStyle.plain,
              onTap: button.onTap,
            ),
          ],
        ],
      ),
    );
  }
}
