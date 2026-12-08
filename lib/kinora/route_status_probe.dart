import 'package:flutter/widgets.dart';

/// Reports the enclosing [ModalRoute] and [TickerMode] to [onChanged]
/// without making the widget that owns it depend on them.
///
/// `ModalRoute.of(context)` subscribes to every change of the route's status:
/// it flips when a page is pushed over it, when it goes offstage under that
/// page, when the page starts leaving and when it has left. A screen that
/// reads it (or `TickerMode.valuesOf`) in its own state rebuilds all of its
/// content on each flip — on a phone Home that is every row and card, inside
/// the very frames a detail page opens and closes in. Under this probe only
/// the probe rebuilds: it hands back the same [child], so nothing below it
/// does.
///
/// [onChanged] runs while the tree is being built: it must not call
/// `setState` on an ancestor. Defer such work to after the frame.
class RouteStatusProbe extends StatefulWidget {
  const RouteStatusProbe({super.key, required this.onChanged, required this.child});

  final void Function(ModalRoute<dynamic>? route, bool tickersEnabled) onChanged;
  final Widget child;

  @override
  State<RouteStatusProbe> createState() => _RouteStatusProbeState();
}

class _RouteStatusProbeState extends State<RouteStatusProbe> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.onChanged(ModalRoute.of(context), TickerMode.valuesOf(context).enabled);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
