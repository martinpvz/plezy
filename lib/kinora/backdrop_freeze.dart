import 'package:flutter/foundation.dart';

import '../widgets/overlay_sheet.dart';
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
/// sheets.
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
