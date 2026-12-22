import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../motion/bitmap_scale.dart';
import '../pressable.dart';
import '../tokens.dart';
import 'season_progress.dart';

/// Season header ("Temporada 1 ▾  8 episodios"). Tapping opens the glass
/// season menu; long press is forwarded (season context menu).
class KSeasonHeader extends StatelessWidget {
  const KSeasonHeader({
    super.key,
    required this.label,
    this.count,
    this.progress,
    this.onTap,
    this.onLongPress,
    this.focusNode,
  });

  final String label;
  final String? count;

  /// How much of the season is watched; null shows nothing.
  final KSeasonProgress? progress;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focusNode,
      child: Pressable(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Semantics(
          button: onTap != null,
          header: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: KText.title),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                const AppIcon(Symbols.unfold_more_rounded, size: 20, color: KColors.textSecondary),
              ],
              if (count != null) ...[
                const SizedBox(width: 6),
                Text(
                  count!,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: Color(0x80FFFFFF)),
                ),
              ],
              if (progress != null) ...[const SizedBox(width: 8), KSeasonProgressMark(progress: progress!, size: 16)],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a Liquid Glass menu under [anchor] listing [labels]; resolves to the
/// picked index (null when dismissed). Springs in from the anchor.
Future<int?> showKSeasonMenu(
  BuildContext context, {
  required Rect anchor,
  required List<String> labels,
  required int selected,
  List<KSeasonProgress?>? progress,
}) {
  return Navigator.of(context).push<int>(
    _SeasonMenuRoute(
      anchor: anchor,
      labels: labels,
      selected: selected,
      progress: progress,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

/// Height of one row (16px label, 10px vertical padding), to decide which
/// side of the header the menu opens on before it is laid out.
const double _kItemExtent = 42;

class _SeasonMenuRoute extends PopupRoute<int> {
  _SeasonMenuRoute({
    required this.anchor,
    required this.labels,
    required this.selected,
    required this.barrierLabel,
    this.progress,
  });

  final Rect anchor;
  final List<String> labels;
  final int selected;

  /// Per label: how much of that season is watched (null: nothing to mark).
  final List<KSeasonProgress?>? progress;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => KMotion.normal;

  @override
  Duration get reverseTransitionDuration => KMotion.fast;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    const width = 220.0;
    final left = anchor.left.clamp(12.0, size.width - width - 12);
    // Below the header when the list fits there; otherwise, if there is more
    // room above (the header sits low on the screen, e.g. with the page
    // scrolled to the top), it opens upwards, as iOS menus do.
    final below = size.height - anchor.bottom - 8 - padding.bottom - 24;
    final above = anchor.top - 8 - padding.top - 12;
    final natural = labels.length * _kItemExtent + 12;
    final up = natural > below && above > below;
    final maxHeight = (up ? above : below).clamp(120.0, 480.0);
    final curve = CurvedAnimation(parent: animation, curve: KMotion.springOut, reverseCurve: Curves.easeIn);
    final fade = CurvedAnimation(parent: animation, curve: KMotion.easeOut);

    return Stack(
      children: [
        Positioned(
          left: left,
          top: up ? null : anchor.bottom + 8,
          bottom: up ? size.height - anchor.top + 8 : null,
          width: width,
          child: FadeTransition(
            opacity: fade,
            // As a bitmap while it grows (it is inside the fade's layer
            // anyway): the labels are not rasterised once per scale.
            child: _MenuGrow(
              animation: curve,
              alignment: up ? Alignment.bottomLeft : Alignment.topLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                // Flat glass: the menu fades and scales in, and a backdrop
                // read inside that fade is an offscreen pass per frame (and
                // blurs nothing until the fade ends).
                child: FlatGlassScope(
                  child: GlassSurface(
                    borderRadius: const BorderRadius.all(Radius.circular(22)),
                    tint: const Color(0xD92C2C30),
                    shadow: false,
                    padding: const EdgeInsets.all(6),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (i, label) in labels.indexed)
                            _SeasonMenuItem(
                              label: label,
                              selected: i == selected,
                              progress: progress != null && i < progress!.length ? progress![i] : null,
                              autofocus: i == selected,
                              onTap: () => Navigator.of(context).pop(i),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SeasonMenuItem extends StatelessWidget {
  const _SeasonMenuItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.progress,
    this.autofocus = false,
  });
  final String label;
  final KSeasonProgress? progress;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          autofocus: autofocus,
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          splashFactory: NoSplash.splashFactory,
          highlightColor: const Color(0x14FFFFFF),
          focusColor: const Color(0x24FFFFFF),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? const Color(0x1AFFFFFF) : null,
              borderRadius: const BorderRadius.all(Radius.circular(16)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: selected ? const AppIcon(Symbols.check_rounded, size: 18, color: KColors.text) : null,
                ),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: KColors.text,
                    ),
                  ),
                ),
                if (progress != null) ...[
                  const SizedBox(width: 10),
                  KSeasonProgressMark(progress: progress!, size: 18),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Grows the menu from 0.6 out of the corner nearest its header (top-left,
/// or bottom-left when it opens upwards), as a bitmap.
class _MenuGrow extends AnimatedWidget {
  const _MenuGrow({required Animation<double> animation, required this.alignment, required this.child})
    : super(listenable: animation);

  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final value = (listenable as Animation<double>).value;
    return KBitmapScale(scale: 0.6 + 0.4 * value, alignment: alignment, child: child);
  }
}
