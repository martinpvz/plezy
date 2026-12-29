import 'package:flutter/material.dart';

import '../../widgets/app_icon.dart';
import 'tv_focus.dart';
import 'tv_glass.dart';
import 'tv_tokens.dart';

/// The one text button of the TV app: "Reproducir", "Cerrar", "Reintentar", "Código nuevo", "Aleatorio"…
///
/// One rule everywhere: **solid white is where you are**. At rest it is grey glass with white text; focused it is
/// solid white with black text and a little larger. No ring, no shadow.
///
/// Two sizes only ([KTvButtonSize]). Leave [KTv.buttonGap] between two buttons, so the focused one, grown, still has
/// air around it. In a column of buttons give them all the same width (the parent stretches them, [expand]).
class KTvButton extends StatefulWidget {
  const KTvButton({
    super.key,
    required this.label,
    required this.onSelect,
    this.icon,
    this.iconFill = 1,
    this.leading,
    this.size = KTvButtonSize.regular,
    this.primary = false,
    this.destructive = false,
    this.glass = false,
    this.expand = false,
    this.progress,
    this.index,
    this.focusNode,
    this.autofocus = false,
    this.onFocusChange,
    this.onKeyEvent,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback onSelect;
  final IconData? icon;
  final double iconFill;

  /// Something other than an [icon] before the label (the red dot of "Grabar").
  final Widget? leading;
  final KTvButtonSize size;

  /// The main action of a flat panel: a brighter grey at rest. Never white: that is the focus.
  final bool primary;

  /// Red text at rest ("Eliminar"); focused it is white with red text.
  final bool destructive;

  /// The player's glass at rest ([KTvGlassDecoration]) instead of the flat grey of the pages. With [primary] it is the
  /// brighter one.
  final bool glass;

  /// Fills the width it is given, with the label centred.
  final bool expand;

  /// A thin bar inside the button, 0 to 1 ("Continuar").
  final double? progress;

  /// Position in the enclosing [KTvRowHost]'s row.
  final int? index;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;
  final String? semanticLabel;

  @override
  State<KTvButton> createState() => _KTvButtonState();
}

enum KTvButtonSize {
  /// Actions: 68 high, 26 px text.
  regular(height: KTv.buttonHeight, fontSize: 26, iconSize: 34, padding: 34),

  /// Chips, filters and secondary actions in a header: 56 high, 24 px text.
  compact(height: KTv.pillHeight, fontSize: 24, iconSize: 28, padding: 28);

  const KTvButtonSize({required this.height, required this.fontSize, required this.iconSize, required this.padding});

  final double height;
  final double fontSize;
  final double iconSize;
  final double padding;

  TextStyle labelStyle(Color color) =>
      TextStyle(fontFamily: 'Inter', fontSize: fontSize, fontWeight: FontWeight.w700, height: 1.1, color: color);

  /// The width a button of this size needs to show [label] whole, without an icon.
  double widthFor(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: DefaultTextStyle.of(context).style.merge(labelStyle(KTv.onFocus))),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble() + padding * 2;
    painter.dispose();
    return width;
  }
}

class _KTvButtonState extends State<KTvButton> {
  late bool _focused = widget.focusNode?.hasFocus ?? false;

  void _onFocus(bool focused) {
    if (_focused != focused) setState(() => _focused = focused);
    widget.onFocusChange?.call(focused);
  }

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: widget.index,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      ring: false,
      shadow: false,
      scale: widget.expand ? KTv.wideButtonFocusScale : KTv.buttonFocusScale,
      scrollIntoView: false,
      borderRadius: BorderRadius.all(Radius.circular(widget.size.height / 2)),
      semanticLabel: widget.semanticLabel ?? widget.label,
      onSelect: widget.onSelect,
      onFocusChange: _onFocus,
      onKeyEvent: widget.onKeyEvent,
      child: KTvButtonFace(
        label: widget.label,
        readsLabel: false,
        icon: widget.icon,
        iconFill: widget.iconFill,
        leading: widget.leading,
        size: widget.size,
        primary: widget.primary,
        destructive: widget.destructive,
        glass: widget.glass,
        expand: widget.expand,
        progress: widget.progress,
        focused: _focused,
      ),
    );
  }
}

/// How a [KTvButton] looks, [focused] or not. On its own only where one widget owns the focus of several buttons (the
/// Home's hero).
class KTvButtonFace extends StatelessWidget {
  const KTvButtonFace({
    super.key,
    required this.label,
    required this.focused,
    this.readsLabel = true,
    this.icon,
    this.iconFill = 1,
    this.leading,
    this.size = KTvButtonSize.regular,
    this.primary = false,
    this.destructive = false,
    this.glass = false,
    this.expand = false,
    this.progress,
  });

  final String label;
  final bool focused;

  /// False inside a [KTvButton], which already says it: a screen reader would read it twice.
  final bool readsLabel;
  final IconData? icon;
  final double iconFill;
  final Widget? leading;
  final KTvButtonSize size;
  final bool primary;
  final bool destructive;
  final bool glass;
  final bool expand;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? (focused ? KTv.dangerOnWhite : KTv.danger)
        : (focused ? KTv.onFocus : const Color(0xFFFFFFFF));
    Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon case final icon?) ...[
          AppIcon(icon, size: size.iconSize, fill: iconFill, weight: 500, color: color),
          const SizedBox(width: 12),
        ] else if (leading case final leading?) ...[
          leading,
          const SizedBox(width: 14),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: readsLabel ? null : '',
            style: size.labelStyle(color),
          ),
        ),
      ],
    );
    if (progress case final progress?) {
      content = Stack(
        alignment: Alignment.center,
        children: [
          content,
          Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            height: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: focused ? const Color(0x2E000000) : const Color(0x3DFFFFFF),
                borderRadius: const BorderRadius.all(Radius.circular(2)),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress.clamp(0.04, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.all(Radius.circular(2))),
                    child: const SizedBox(height: 4),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Container(
      height: size.height,
      width: expand ? double.infinity : null,
      // Without an alignment a button that is not stretched hugs its label.
      alignment: expand ? Alignment.center : null,
      padding: EdgeInsets.symmetric(horizontal: size.padding),
      decoration: glass && !focused
          ? KTvGlassDecoration(bright: primary)
          : BoxDecoration(
              color: focused ? KTv.focusFill : (primary ? KTv.glassPrimary : KTv.glass),
              borderRadius: BorderRadius.all(Radius.circular(size.height / 2)),
            ),
      child: content,
    );
  }
}
