import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../widgets/overlay_sheet.dart';
import 'backdrop_keep.dart';
import 'sheet.dart';

/// Whether the page under a sheet must stop reading its backdrop.
///
/// Impeller re-reads and re-blurs every live backdrop on every raster frame
/// of the frame it is in. While a sheet is open (and while it animates in or
/// out) the page behind it does not change, but its glass still re-blurred
/// on each frame of the sheet's spring and scroll: 8-16 ms of GPU per frame
/// on a phone, for pixels the scrim dims anyway.
///
/// [frozen] is true from the moment a sheet opens until it has finished
/// closing, for both kinds of sheet: Plezy's hosted sheets
/// ([OverlaySheetController.openSheetCount]) and [showKSheet] routes
/// ([KSheet.openRoutes]). [GlassSurface] is the one consumer (it wears its
/// flat tint, as under a [GlassHold], and eases back when this lets go); any
/// other live blur on a page should listen here too rather than to the
/// sheets. Glass inside a sheet ([KInsideSheet]) is not frozen. With the
/// page's glass off, nothing keeps a backdrop filter in the frame: see
/// [KBackdropFreezeKeep].
class KBackdropFreeze {
  KBackdropFreeze._();

  /// Listen to this, not to the sheet counters.
  static ValueListenable<bool> get frozen => _frozen;

  static final ValueNotifier<bool> _frozen = _init();

  static ValueNotifier<bool> _init() {
    final notifier = ValueNotifier<bool>(_count > 0);
    void update() => notifier.value = _count > 0;
    OverlaySheetController.openSheetCount.addListener(update);
    KSheet.openRoutes.addListener(update);
    return notifier;
  }

  static int get _count => OverlaySheetController.openSheetCount.value + KSheet.openRoutes.value;
}

/// Keeps one backdrop filter in the frame while [KBackdropFreeze.frozen].
///
/// With every glass of the page off, the frames of an open sheet have no
/// backdrop filter, Impeller frees its screen-sized offscreen target after a
/// few of them, and allocates it again (tens of milliseconds of raster) on the
/// frame the sheet closes and the glass returns. One [KBackdropKeep] in the
/// frame keeps the target. It is in the app's backdrop group, like the glass
/// it stands in for (see [KBackdropKeep] on groups), so [child] has to sit
/// below that [BackdropGroup]; the filter is its member, never a read of its
/// own. A sheet's glass is in the sheet's own group.
class KBackdropFreezeKeep extends StatelessWidget {
  const KBackdropFreezeKeep({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          left: 0,
          top: 0,
          child: KBackdropKeep(on: KBackdropFreeze.frozen, backdropKey: BackdropGroup.of(context)?.backdropKey),
        ),
      ],
    );
  }
}
