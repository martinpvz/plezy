import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/macos_window_service.dart';
import '../../services/settings_service.dart';
import '../../utils/desktop_window_padding.dart';
import 'geometry.dart';

/// Builds the sidebar for the shell, which owns the fold state: [collapsed]
/// says whether the rail is showing and [toggle] folds / unfolds it.
typedef KinoraSidebarBuilder = Widget Function(BuildContext context, bool collapsed, VoidCallback toggle);

/// The Kinora desktop shell: the tab content edge to edge with the floating
/// glass sidebar ([KinoraSidebarBuilder]) over it.
///
/// * The sidebar floats [KDesktop.edge] from the window edges. Heroes and
///   backdrops stay full-bleed under it; everything else clears it through
///   `MediaQuery.padding.left` ([KDesktop.footprint]), which the shell sets
///   for its body (read it with [kinoraSidebarInset]).
/// * Folds to a 68 px rail: by the user (button, Ctrl / Cmd + B; persisted in
///   [SettingsService.kinoraSidebarCollapsed]) or on its own when the window
///   is narrower than [KDesktop.autoCollapseWidth].
/// * macOS: the traffic lights move inside the sidebar's top-left while the
///   shell is the page on show, and go back to the system place while another
///   page covers it.
/// * Builds no [Scaffold]: the shell goes inside the one the caller has.
class KinoraDesktopShell extends StatefulWidget {
  const KinoraDesktopShell({super.key, required this.body, required this.sidebarBuilder});

  final Widget body;
  final KinoraSidebarBuilder sidebarBuilder;

  /// Whether the sidebar shows as the rail at [width], given the user's [folded] choice.
  static bool railFor({required bool folded, required double width}) => folded || width < KDesktop.autoCollapseWidth;

  @override
  State<KinoraDesktopShell> createState() => _KinoraDesktopShellState();
}

class _KinoraDesktopShellState extends State<KinoraDesktopShell> {
  late bool _folded = SettingsService.instanceOrNull?.read(SettingsService.kinoraSidebarCollapsed) ?? false;
  bool _lastRail = false;
  Animation<double>? _covered;
  ValueListenable<TickerModeData>? _tickers;
  bool _lightsInside = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final covered = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(covered, _covered)) {
      _covered?.removeStatusListener(_onCovered);
      _covered = covered?..addStatusListener(_onCovered);
    }
    // A route pushed on a navigator ABOVE the profile one (ProfileSwitchScreen,
    // a root dialog page) never moves this route's secondaryAnimation, but it
    // does switch the tickers of everything beneath it off.
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickers)) {
      _tickers?.removeListener(_onTickerMode);
      _tickers = tickers..addListener(_onTickerMode);
    }
  }

  void _onTickerMode() => _placeLights(_lastRail);

  @override
  void dispose() {
    _covered?.removeStatusListener(_onCovered);
    _tickers?.removeListener(_onTickerMode);
    if (_lightsInside) MacOSWindowService.setTrafficLightOrigin();
    super.dispose();
  }

  void _onCovered(AnimationStatus status) => _placeLights(_lastRail);

  void _toggle() {
    setState(() => _folded = !_folded);
    SettingsService.instanceOrNull?.write(SettingsService.kinoraSidebarCollapsed, _folded);
  }

  /// macOS traffic lights inside the sidebar (close button's top-left):
  /// open, they line up with the 30 px row's content; on the rail the three
  /// sit centred on its axis.
  void _placeLights(bool rail) {
    if (!Platform.isMacOS) return;
    final covered =
        (_covered != null && _covered!.status != AnimationStatus.dismissed) || !(_tickers?.value.enabled ?? true);
    if (covered) {
      if (_lightsInside) MacOSWindowService.setTrafficLightOrigin();
      _lightsInside = false;
      return;
    }
    _lightsInside = true;
    // Close button 14 pt wide; the glass starts at KDesktop.edge.
    final x = rail ? KDesktop.edge + (KDesktop.railWidth - 54) / 2 : KDesktop.edge + 16.0;
    MacOSWindowService.setTrafficLightOrigin(x: x, y: KDesktop.edge + 14 + (KDesktop.lightsRow - 14) / 2);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final rail = KinoraDesktopShell.railFor(folded: _folded, width: width);
    if (Platform.isMacOS && (rail != _lastRail || !_lightsInside)) {
      _lastRail = rail;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _placeLights(_lastRail);
      });
    }
    final footprint = KDesktop.footprint(collapsed: rail);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final mq = MediaQuery.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): _toggle,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): _toggle,
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          MediaQuery(
            data: mq.copyWith(
              padding: rtl ? mq.padding.copyWith(right: footprint) : mq.padding.copyWith(left: footprint),
              viewPadding: rtl ? mq.viewPadding.copyWith(right: footprint) : mq.viewPadding.copyWith(left: footprint),
            ),
            // The sidebar already holds the macOS traffic lights: app bars
            // inside must not pad for them again.
            child: SideNavigationScope(child: widget.body),
          ),
          PositionedDirectional(
            start: KDesktop.edge,
            top: KDesktop.edge,
            bottom: KDesktop.edge,
            child: widget.sidebarBuilder(context, rail, _toggle),
          ),
        ],
      ),
    );
  }
}
