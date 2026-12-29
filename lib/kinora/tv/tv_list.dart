import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../motion.dart';
import 'tv_focus.dart';
import 'tv_tokens.dart';

/// Colours and measures of the TV list language (side panels, actions,
/// settings).
abstract final class KTvList {
  /// A group inside a side panel (white 7 %).
  static const Color panelGroup = Color(0x12FFFFFF);

  /// A group on the page (the settings groups).
  static const Color pageGroup = Color(0xFF1C1C1E);
  static const Color separator = Color(0x1FFFFFFF);
  static const Color destructive = Color(0xFFFF453A);
  static const Color destructiveFocused = Color(0xFFD70015);
  static const double radius = 16;
  static const double rowHeight = 76;
}

/// Whether the [KTvListRow] above is focused: switches and other custom
/// accessories flip their colours with it (white on dark, black on white).
class KTvRowFocused extends InheritedWidget {
  const KTvRowFocused({super.key, required this.focused, required super.child});

  final bool focused;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<KTvRowFocused>()?.focused ?? false;

  @override
  bool updateShouldNotify(KTvRowFocused oldWidget) => focused != oldWidget.focused;
}

/// A rounded group of rows with hairlines between them (the panel's
/// `rgba(255,255,255,.07)` card, or the settings' `#1c1c1e` one).
class KTvListGroup extends StatelessWidget {
  const KTvListGroup({
    super.key,
    required this.children,
    this.color = KTvList.panelGroup,
    this.radius = KTvList.radius,
    this.separator = KTvList.separator,
    this.border,
  });

  final List<Widget> children;
  final Color color;
  final double radius;
  final Color separator;

  /// A 1 px line round the card (the settings' translucent groups).
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.all(Radius.circular(radius));
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: 1, child: ColoredBox(color: separator)),
          children[i],
        ],
      ],
    );
    return ClipRRect(
      borderRadius: shape,
      child: ColoredBox(
        color: color,
        child: border == null
            ? body
            : DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: shape,
                  border: Border.fromBorderSide(BorderSide(color: border!)),
                ),
                child: body,
              ),
      ),
    );
  }
}

/// One row of a TV list: focusable, and focused it is a white row with black
/// text (the design's one focus language for lists). Select runs [onSelect].
///
/// Fully custom contents go in [child] (it gets the foreground colour through
/// [DefaultTextStyle] / [IconTheme]); otherwise [label] / [subtitle] / [value]
/// / [icon] / [selected] draw the usual row.
class KTvListRow extends StatefulWidget {
  const KTvListRow({
    super.key,
    this.label,
    this.subtitle,
    this.value,
    this.icon,
    this.leading,
    this.trailing,
    this.child,
    this.selected = false,
    this.onSelect,
    this.autofocus = false,
    this.focusNode,
    this.height = KTvList.rowHeight,
    this.fontSize = KTv.textBody,
    this.fontWeight = FontWeight.w600,
    this.horizontalPadding = 28,
    this.destructive = false,
    this.enabled = true,
    // 1: the white fill already marks focus, and a row that grows inside a clipped group shifts its text and
    // loses its edges.
    this.scale = 1,
    this.radius = 0,
    this.chevron = false,
    this.semanticLabel,
    this.onKeyEvent,
  });

  final String? label;
  final String? subtitle;

  /// Right-aligned secondary text.
  final String? value;
  final IconData? icon;

  /// Something other than an [icon] before the label (a brand mark).
  final Widget? leading;

  /// Replaces the check / chevron accessory.
  final Widget? trailing;
  final Widget? child;

  /// Draws the check mark.
  final bool selected;
  final VoidCallback? onSelect;
  final bool autofocus;
  final FocusNode? focusNode;
  final double height;
  final double fontSize;
  final FontWeight fontWeight;
  final double horizontalPadding;
  final bool destructive;
  final bool enabled;
  final double scale;

  /// Corner radius of the focused row's white fill: 0 inside a group (the group clips its rows), more for a row that
  /// stands on its own.
  final double radius;
  final bool chevron;
  final String? semanticLabel;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  State<KTvListRow> createState() => _KTvListRowState();
}

class _KTvListRowState extends State<KTvListRow> {
  bool _focused = false;

  void _onFocus(bool focused) {
    if (_focused != focused) setState(() => _focused = focused);
    if (!focused || !mounted) return;
    // Lists scroll; keep the focused row in view.
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: KMotion.d(context, KTvKeyRepeat.pick(const Duration(milliseconds: 120), KTvKeyRepeat.fastScroll)),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final on = _focused;
    final Color fg;
    if (widget.destructive) {
      fg = on ? KTvList.destructiveFocused : KTvList.destructive;
    } else {
      fg = on ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    }
    final secondary = fg.withValues(alpha: 0.6);
    final label = widget.label;
    final Widget content =
        widget.child ??
        LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              if (widget.icon != null) ...[
                AppIcon(widget.icon!, size: 30, weight: 500, fill: 0, color: fg.withValues(alpha: 0.85)),
                const SizedBox(width: 22),
              ] else if (widget.leading != null) ...[
                widget.leading!,
                const SizedBox(width: 22),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (label != null)
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: widget.fontSize,
                          fontWeight: widget.fontWeight,
                          height: 1.2,
                          color: fg,
                        ),
                      ),
                    if (widget.subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          widget.subtitle!,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, height: 1.3, color: secondary),
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.value != null && widget.value!.isNotEmpty) ...[
                const SizedBox(width: 16),
                // The label takes the rest of the row and the value keeps its natural width at the right edge
                // (a Flexible beside the Expanded label left it floating mid-row); a long one stops at 45 %.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
                  child: Text(
                    widget.value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, color: secondary),
                  ),
                ),
              ],
              if (widget.trailing != null) ...[const SizedBox(width: 16), widget.trailing!],
              if (widget.selected && widget.trailing == null) ...[
                const SizedBox(width: 16),
                AppIcon(Symbols.check_rounded, size: 32, weight: 600, color: fg),
              ] else if (widget.chevron && widget.trailing == null) ...[
                const SizedBox(width: 18),
                AppIcon(Symbols.chevron_right_rounded, size: 30, weight: 600, color: fg.withValues(alpha: 0.5)),
              ],
            ],
          ),
        );
    final body = Container(
      constraints: BoxConstraints(minHeight: widget.height),
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding, vertical: 10),
      alignment: Alignment.centerLeft,
      decoration: on
          ? BoxDecoration(
              color: const Color(0xFFFFFFFF),
              borderRadius: widget.radius > 0 ? BorderRadius.all(Radius.circular(widget.radius)) : null,
            )
          : null,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: fg),
        child: IconTheme.merge(
          data: IconThemeData(color: fg),
          child: KTvRowFocused(
            focused: on,
            child: widget.enabled ? content : Opacity(opacity: 0.4, child: content),
          ),
        ),
      ),
    );
    return KTvFocusable(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      ring: false,
      shadow: false,
      scrollIntoView: false,
      scale: widget.scale,
      borderRadius: BorderRadius.zero,
      semanticLabel: widget.semanticLabel ?? label,
      onSelect: widget.enabled ? widget.onSelect : null,
      onFocusChange: _onFocus,
      onKeyEvent: widget.onKeyEvent,
      child: body,
    );
  }
}
