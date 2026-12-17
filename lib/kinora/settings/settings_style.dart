import 'package:flutter/material.dart';
import '../desktop/geometry.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/key_event_utils.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/system_bottom_inset.dart';
import '../glass.dart';
import '../motion.dart';
import '../phone_layout.dart';
import '../pressable.dart';
import '../tokens.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_list.dart';
import '../tv/tv_tokens.dart';
import 'tv_settings.dart';

/// iOS inset-grouped settings look (docs/design/Ajustes.dc.html) for the phone
/// layout. TV and desktop keep the M3E settings widgets untouched; every
/// shared settings widget checks [useKinoraSettings] and branches.
bool useKinoraSettings(BuildContext context) =>
    (PlatformDetector.isMobile(context) && !PlatformDetector.isAutomotive()) || kinoraDesktop(context);

/// Whether the shared settings widgets (rows, groups, headers, switches, the
/// page scaffold) draw the Kinora look: phones (iOS inset groups) and TVs (the
/// same rows at 10-foot size: 76 px, focus = white row). Screens that exist
/// only as phone designs (onboarding, profile picker, add connection) keep
/// asking [useKinoraSettings].
bool useKinoraSettingsLook(BuildContext context) => useKinoraSettings(context) || kinoraTvLayout(context);

/// Width of the settings column: the full width on phones, at most
/// [KTablet.contentMaxWidth] on tablets (rows keep the phone style instead of
/// stretching over a 1000 px screen).
double kinoraSettingsColumnWidth(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return kinoraTablet(context) ? width.clamp(0.0, KTablet.contentMaxWidth).toDouble() : width;
}

/// Space each side of the centred settings column: 0 on phones. Centres the
/// column in the whole width; on desktop use [kinoraSettingsGutters], which
/// centres it in the width the sidebar leaves free.
double kinoraSettingsGutter(BuildContext context) {
  if (!kinoraTablet(context)) return 0;
  return ((MediaQuery.sizeOf(context).width - KTablet.contentMaxWidth) / 2).clamp(0.0, double.infinity).toDouble();
}

/// Left / right space of the settings column. Off desktop it is
/// [kinoraSettingsGutter] on both sides. On desktop the column is centred in
/// the width the sidebar leaves free (width - [kinoraSidebarInset]) and always
/// clears the sidebar, whatever the window size (also under the tablet
/// breakpoint, where the centred margin is 0).
EdgeInsets kinoraSettingsGutters(BuildContext context) {
  final inset = kinoraSidebarInset(context);
  if (inset == 0) {
    final gutter = kinoraSettingsGutter(context);
    return EdgeInsets.symmetric(horizontal: gutter);
  }
  final free = MediaQuery.sizeOf(context).width - inset;
  final centred = kinoraTablet(context) ? ((free - KTablet.contentMaxWidth) / 2).clamp(0.0, double.infinity) : 0.0;
  return Directionality.of(context) == TextDirection.rtl
      ? EdgeInsets.only(left: centred.toDouble(), right: inset + centred)
      : EdgeInsets.only(left: inset + centred, right: centred.toDouble());
}

/// Measurements and colours of the canvas `.grp/.row/.ic/.gh` classes.
abstract final class KSettings {
  static const Color groupFill = Color(0xFF1C1C1E);

  /// Group fill inside a sheet (the sheet is already #1C1C1F): white 7 %.
  static const Color sheetGroupFill = Color(0x12FFFFFF);
  static const Color separator = Color(0x1FFFFFFF); // .12
  static const Color header = Color(0x8CFFFFFF); // .55
  static const Color footer = Color(0x73FFFFFF); // .45
  static const Color value = Color(0x8CFFFFFF); // .55
  static const Color chevron = Color(0x66FFFFFF); // .40
  static const Color pressed = Color(0x14FFFFFF);
  static const Color destructive = Color(0xFFFF453A);

  static const double groupRadius = 16;
  static const double groupMarginH = 16;
  static const double rowPaddingH = 16;
  static const double rowMinHeight = 46;
  static const double iconBox = 20;
  static const double iconGap = 14;

  /// Separators run the full width of the group (menu language).
  static const double separatorInset = 0;

  static const TextStyle title = TextStyle(fontFamily: 'Inter', fontSize: 16, color: KColors.text, height: 1.25);
  static const TextStyle subtitle = TextStyle(fontFamily: 'Inter', fontSize: 13, color: KSettings.value, height: 1.3);
  static const TextStyle valueText = TextStyle(fontFamily: 'Inter', fontSize: 15, color: KSettings.value);
  static const TextStyle headerText = TextStyle(fontFamily: 'Inter', fontSize: 13, color: KSettings.header);
}

/// Plain 20 px line icon at white 80 % in a 20 px box (menu language; the
/// old glass square is gone, the API stays).
class SettingsIconBadge extends StatelessWidget {
  const SettingsIconBadge({super.key, required this.icon, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: KSettings.iconBox,
      child: Center(child: AppIcon(icon, size: 20, color: color ?? const Color(0xCCFFFFFF))),
    );
  }
}

/// The 8×13 disclosure chevron of the canvas rows.
class SettingsChevron extends StatelessWidget {
  const SettingsChevron({super.key, this.icon});

  /// Replaces the chevron (e.g. an open-in-new glyph for external links).
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      final focused = KTvRowFocused.of(context);
      return AppIcon(
        icon ?? Symbols.chevron_right_rounded,
        size: 30,
        weight: 600,
        color: focused ? const Color(0x80000000) : const Color(0x80FFFFFF),
      );
    }
    if (icon != null && icon != Symbols.chevron_right_rounded) {
      return AppIcon(icon, size: 17, fill: 1, color: KSettings.chevron);
    }
    return const CustomPaint(size: Size(8, 13), painter: _ChevronPainter());
  }
}

class _ChevronPainter extends CustomPainter {
  const _ChevronPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = KSettings.chevron
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(1.5, 1.5)
        ..lineTo(6.5, 6.5)
        ..lineTo(1.5, 11.5),
      p,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => false;
}

/// One row of an inset group (canvas `.row`): icon square, title (+ optional
/// subtitle), right-aligned value and a trailing accessory (chevron, switch).
/// Press highlight like iOS; keeps a [focusNode] for keyboard/remote focus.
class KSettingsRow extends StatelessWidget {
  const KSettingsRow({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.destructive = false,
    this.centered = false,
    this.tvHeight = KTvList.rowHeight,
  });

  /// TV: the row's minimum height (the settings' 76; menus use 66).
  final double tvHeight;

  final IconData? icon;
  final Widget? leading;
  final Widget title;
  final Widget? subtitle;

  /// Current value, right-aligned in secondary text before [trailing].
  final Widget? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final bool destructive;

  /// Title centred with no accessories (e.g. "Sign out").
  final bool centered;

  /// The TV row: a [KTvListRow] holding the same parts at 10-foot size.
  Widget _buildTv(BuildContext context) {
    // In the settings pane (the iOS-style cards) rows carry no icon: the
    // section's coloured square on the left already says where you are.
    final hosted = KTvSettingsPaneScope.isHosted(context);
    Widget? lead = leading;
    if (lead is SettingsIconBadge && lead.color == null) {
      lead = hosted ? null : AppIcon(lead.icon, size: 30, fill: 0, weight: 500);
    }
    if (lead == null && !hosted) lead = icon != null ? AppIcon(icon!, size: 30, fill: 0, weight: 500) : null;
    return KTvListRow(
      focusNode: focusNode,
      autofocus: autofocus,
      enabled: enabled,
      onSelect: onTap,
      destructive: destructive,
      height: hosted && tvHeight == KTvList.rowHeight ? KTvSettingsPane.rowHeight : tvHeight,
      child: Builder(
        builder: (context) {
          final fg = DefaultTextStyle.of(context).style.color ?? const Color(0xFFFFFFFF);
          final secondary = fg.withValues(alpha: 0.6);
          return Row(
            mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              if (lead != null) ...[Opacity(opacity: 0.85, child: lead), const SizedBox(width: 22)],
              Flexible(
                fit: centered ? FlexFit.loose : FlexFit.tight,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                  children: [
                    DefaultTextStyle.merge(
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: hosted ? 25 : 27,
                        fontWeight: hosted ? FontWeight.w600 : FontWeight.w500,
                        height: 1.2,
                        color: fg,
                      ),
                      child: title,
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: DefaultTextStyle.merge(
                          style: TextStyle(fontFamily: 'Inter', fontSize: 20, height: 1.3, color: secondary),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          child: subtitle!,
                        ),
                      ),
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 16),
                // The title takes the rest of the row; the value stays at the
                // right edge (two equal Flexibles left it floating mid-row).
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: hosted ? 22 : 25,
                      fontWeight: hosted ? FontWeight.w500 : null,
                      color: secondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    child: value!,
                  ),
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 18), trailing!],
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv(context);
    final lead = leading ?? (icon != null ? SettingsIconBadge(icon: icon!) : null);
    final titleStyle = KSettings.title.copyWith(
      color: destructive ? KSettings.destructive : null,
      fontWeight: destructive || centered ? FontWeight.w500 : null,
    );
    Widget content = Row(
      mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        if (lead != null) ...[lead, const SizedBox(width: KSettings.iconGap)],
        Flexible(
          fit: centered ? FlexFit.loose : FlexFit.tight,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              DefaultTextStyle.merge(style: titleStyle, child: title),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: DefaultTextStyle.merge(
                    style: KSettings.subtitle,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    child: subtitle!,
                  ),
                ),
            ],
          ),
        ),
        if (value != null) ...[
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: kinoraSettingsColumnWidth(context) * 0.42),
            child: DefaultTextStyle.merge(
              style: KSettings.valueText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              child: value!,
            ),
          ),
        ],
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
    content = Padding(
      padding: EdgeInsets.symmetric(horizontal: KSettings.rowPaddingH, vertical: subtitle != null ? 10 : 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: KSettings.rowMinHeight - 12),
        child: Align(alignment: AlignmentDirectional.centerStart, widthFactor: 1, child: content),
      ),
    );
    if (!enabled) content = Opacity(opacity: 0.4, child: content);
    return InkWell(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: enabled ? onTap : null,
      onLongPress: enabled ? onLongPress : null,
      splashFactory: NoSplash.splashFactory,
      highlightColor: KSettings.pressed,
      focusColor: const Color(0x1FFFFFFF),
      hoverColor: const Color(0x0AFFFFFF),
      child: content,
    );
  }
}

/// iOS-style switch: white track with a dark knob when on (canvas `.sw`).
/// The knob rides a spring and can be interrupted mid-flight.
class KSettingsSwitch extends StatefulWidget {
  const KSettingsSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  State<KSettingsSwitch> createState() => _KSettingsSwitchState();
}

class _KSettingsSwitchState extends State<KSettingsSwitch> with SingleTickerProviderStateMixin {
  static const _trackOn = Color(0xFFF2F2F7);
  static const _trackOff = Color(0x5C787880);
  static const _knobOn = Color(0xFF1C1C1E);
  static const _knobOff = Color(0xFFFFFFFF);

  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: widget.value ? 1 : 0);

  @override
  void didUpdateWidget(KSettingsSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final target = widget.value ? 1.0 : 0.0;
      if (KMotion.reduced(context)) {
        _c.value = target;
      } else {
        KMotion.animateTo(_c, target, spring: KMotion.snappy, velocity: _c.velocity);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// TV: 80 x 48, white track with a black knob; on a focused (white) row it
  /// inverts, black track with a white knob. Slides with a transform. In the
  /// settings pane it is the iOS switch instead: green when on, a white knob.
  Widget _buildTv(BuildContext context) {
    final enabled = widget.onChanged != null;
    final focused = KTvRowFocused.of(context);
    final on = widget.value;
    if (KTvSettingsPaneScope.isHosted(context)) return _buildTvPane(context, enabled: enabled, focused: focused);
    final track = focused
        ? (on ? const Color(0xFF000000) : const Color(0x40000000))
        : (on ? const Color(0xFFFFFFFF) : const Color(0x40FFFFFF));
    final knob = focused ? const Color(0xFFFFFFFF) : (on ? const Color(0xFF000000) : const Color(0xFFFFFFFF));
    return Semantics(
      toggled: on,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: 80,
          height: 48,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: track, borderRadius: const BorderRadius.all(Radius.circular(24))),
          child: AnimatedSlide(
            duration: KMotion.d(context, const Duration(milliseconds: 200)),
            curve: Curves.easeOut,
            // The slide is a fraction of the 72 px inner width: 32 px is the knob's travel.
            offset: Offset(on ? 32 / 72 : 0, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(color: knob, shape: BoxShape.circle),
                child: const SizedBox.square(dimension: 40),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The settings pane's switch: 68 x 40, iOS green when on; off it is a
  /// grey track (dark on the focused white row). The knob slides by transform.
  Widget _buildTvPane(BuildContext context, {required bool enabled, required bool focused}) {
    final on = widget.value;
    final track = on ? const Color(0xFF34C759) : (focused ? const Color(0x33000000) : const Color(0x2EFFFFFF));
    return Semantics(
      toggled: on,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: 68,
          height: 40,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: track, borderRadius: const BorderRadius.all(Radius.circular(20))),
          child: AnimatedSlide(
            duration: KMotion.d(context, const Duration(milliseconds: 200)),
            curve: Curves.easeOut,
            // A fraction of the 62 px inner width: 28 px is the knob's travel.
            offset: Offset(on ? 28 / 62 : 0, 0),
            child: const Align(
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFFFFFFFF),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
                ),
                child: SizedBox.square(dimension: 34),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv(context);
    final enabled = widget.onChanged != null;
    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              final tc = t.clamp(0.0, 1.0);
              return Container(
                width: 52,
                height: 32,
                decoration: BoxDecoration(
                  color: Color.lerp(_trackOff, _trackOn, tc),
                  borderRadius: const BorderRadius.all(Radius.circular(16)),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: 3 + 20 * t,
                      top: 3,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Color.lerp(_knobOff, _knobOn, tc),
                          shape: BoxShape.circle,
                          boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 6, offset: Offset(0, 2))],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Segment of a [KSegmentedControl].
class KSegment<T> {
  const KSegment({required this.value, required this.label, this.icon});
  final T value;
  final Widget label;
  final Widget? icon;
}

/// iOS segmented control with a sliding thumb (spring, interruptible).
class KSegmentedControl<T> extends StatelessWidget {
  const KSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.height = 34,
    this.glass = false,
  });

  final List<KSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;
  final double height;

  /// Liquid Glass track (floating controls) instead of the flat iOS track.
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final index = segments.indexWhere((s) => s.value == selected);
    final count = segments.length;
    final radius = BorderRadius.circular(height / 2);
    final duration = KMotion.reduced(context) ? Duration.zero : KMotion.normal;
    final track = LayoutBuilder(
      builder: (context, constraints) {
        final segW = constraints.maxWidth / count;
        return SizedBox(
          height: height,
          child: Stack(
            children: [
              if (index >= 0)
                AnimatedPositioned(
                  duration: duration,
                  curve: KMotion.springOut,
                  left: segW * index + 2,
                  top: 2,
                  bottom: 2,
                  width: segW - 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: glass ? const Color(0xF2FFFFFF) : const Color(0xFF636366),
                      borderRadius: BorderRadius.circular(height / 2 - 2),
                      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
                    ),
                  ),
                ),
              Row(
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: Semantics(
                        selected: i == index,
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onChanged == null ? null : () => onChanged!(segments[i].value),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: duration,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: glass && i == index ? const Color(0xFF000000) : KColors.text,
                              ),
                              child: IconTheme.merge(
                                data: IconThemeData(
                                  size: 16,
                                  color: glass && i == index ? const Color(0xFF000000) : KColors.text,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (segments[i].icon != null) ...[segments[i].icon!, const SizedBox(width: 6)],
                                    Flexible(child: segments[i].label),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (glass) {
      return GlassSurface(borderRadius: radius, child: track);
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: const Color(0x3D767680), borderRadius: radius),
      child: track,
    );
  }
}

/// Section title above a group (canvas `.gh`).
class KSettingsHeader extends StatelessWidget {
  const KSettingsHeader(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      if (KTvSettingsPaneScope.isHosted(context)) {
        // iOS group header: small, upper case, letter-spaced, over the card.
        return Padding(
          padding: const EdgeInsets.fromLTRB(30, 30, 14, 12),
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: Color(0x80FFFFFF),
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 22, 14, 12),
        child: Text(
          title,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 21,
            fontWeight: FontWeight.w500,
            color: KSettings.header,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSettings.groupMarginH + 16, 28, KSettings.groupMarginH + 16, 7),
      child: Text(title, style: KSettings.headerText),
    );
  }
}

/// Footnote under a group (canvas `.gf`).
class KSettingsFooter extends StatelessWidget {
  const KSettingsFooter(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      final hosted = KTvSettingsPaneScope.isHosted(context);
      return Padding(
        padding: EdgeInsets.fromLTRB(hosted ? 30 : 14, hosted ? 14 : 10, hosted ? 30 : 14, 0),
        child: Text(
          text,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 19, height: 1.3, color: KSettings.footer),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSettings.groupMarginH + 16, 8, KSettings.groupMarginH + 16, 0),
      child: Text(text, style: KSettings.subtitle.copyWith(color: KSettings.footer)),
    );
  }
}

/// Rounded inset group with hairline separators inset after the icon.
class KSettingsGroupBox extends StatelessWidget {
  const KSettingsGroupBox({super.key, required this.children, this.margin, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      if (KTvSettingsPaneScope.isHosted(context)) {
        // The pane's cards: translucent, round, hairline edge.
        return Padding(
          padding: margin ?? EdgeInsets.zero,
          child: KTvListGroup(
            color: KTvSettingsPane.groupFill,
            radius: KTvSettingsPane.groupRadius,
            separator: KTvSettingsPane.separator,
            border: KTvSettingsPane.groupBorder,
            children: children,
          ),
        );
      }
      return Padding(
        padding: margin ?? EdgeInsets.zero,
        child: KTvListGroup(color: KTvList.pageGroup, children: children),
      );
    }
    return Padding(
      padding: margin ?? const EdgeInsets.symmetric(horizontal: KSettings.groupMarginH),
      child: Material(
        color: KSettings.groupFill,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(KSettings.groupRadius))),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Color(0x0FFFFFFF), width: 1)),
            borderRadius: BorderRadius.all(Radius.circular(KSettings.groupRadius)),
          ),
          child: Padding(
            padding: padding ?? EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(start: KSettings.separatorInset),
                      child: SizedBox(height: 0.5, child: ColoredBox(color: KSettings.separator)),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Glass circle back button (canvas: 42px, top-left).
class KGlassBackButton extends StatelessWidget {
  const KGlassBackButton({super.key, this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).backButtonTooltip,
      child: Pressable(
        onTap: onPressed ?? () => Navigator.of(context).maybePop(),
        child: const GlassCircle(
          size: 42,
          child: AppIcon(Symbols.arrow_back_ios_new_rounded, size: 18, fill: 1, color: KColors.text),
        ),
      ),
    );
  }
}

/// Key of the opaque top scrim of [KinoraSettingsScaffold] (tests).
const Key kinoraSettingsTopScrimKey = ValueKey('kinora-settings-top-scrim');

/// Phone settings page: black, iOS large title that hands over to a small
/// centred title when scrolled away, (flat) glass back button, content
/// dissolving under a gradient scrim at the top edge.
class KinoraSettingsScaffold extends StatefulWidget {
  const KinoraSettingsScaffold({
    super.key,
    required this.title,
    required this.slivers,
    this.actions,
    this.showBackButton = true,
    this.onBackPressed,
    this.bottomBar,
    this.controller,
  });

  final Widget title;
  final List<Widget> slivers;
  final List<Widget>? actions;
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final Widget? bottomBar;
  final ScrollController? controller;

  @override
  State<KinoraSettingsScaffold> createState() => _KinoraSettingsScaffoldState();
}

class _KinoraSettingsScaffoldState extends State<KinoraSettingsScaffold> {
  ScrollController? _own;
  ScrollController get _controller => widget.controller ?? (_own ??= ScrollController());
  final ValueNotifier<bool> _collapsed = ValueNotifier(false);

  static const double _barHeight = 56;
  static const double _scrimFade = 24;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(KinoraSettingsScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _own)?.removeListener(_onScroll);
      _controller.addListener(_onScroll);
    }
  }

  void _onScroll() {
    final c = _controller;
    if (!c.hasClients) return;
    _collapsed.value = c.offset > 44;
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _own?.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  /// TV: the page on the 1920 canvas: the title at the top left and the
  /// groups in a 1160 px column (Ajustes.dc.html), scrolling under it.
  Widget _buildTv(BuildContext context) {
    return KTvCanvas(
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (widget.onBackPressed != null) return handleBackKeyAction(event, widget.onBackPressed!);
          return handleBackKeyNavigation(context, event);
        },
        child: Scaffold(
          backgroundColor: KColors.bg,
          bottomNavigationBar: widget.bottomBar,
          body: Stack(
            children: [
              Positioned(
                left: KTv.padH,
                top: 52,
                right: KTv.padH,
                height: 70,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 52,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.5,
                    color: KColors.text,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: Semantics(header: true, child: widget.title),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 140,
                bottom: 0,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 1160,
                    child: CustomScrollView(
                      controller: _controller,
                      slivers: [
                        ...widget.slivers,
                        const SliverToBoxAdapter(child: SizedBox(height: 80)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Hosted in the TV settings' right pane: the rows only.
    if (KTvSettingsPaneScope.isHosted(context)) return KTvSettingsPaneBody(slivers: widget.slivers);
    if (kinoraTvLayout(context)) return _buildTv(context);
    final top = MediaQuery.paddingOf(context).top;
    final barTop = top + 6;
    final gutters = kinoraSettingsGutters(context);
    // Tablets: every sliver sits in the centred column; the scroll view (and
    // its scroll region) still spans the screen. Phones: gutter is 0, the
    // slivers are used as they are.
    Widget columned(Widget sliver) => gutters == EdgeInsets.zero
        ? sliver
        : SliverPadding(
            padding: EdgeInsets.only(left: gutters.left, right: gutters.right),
            sliver: sliver,
          );
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (widget.onBackPressed != null) return handleBackKeyAction(event, widget.onBackPressed!);
        return handleBackKeyNavigation(context, event);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: KColors.bg,
          bottomNavigationBar: widget.bottomBar == null
              ? null
              : Padding(
                  padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
                  child: widget.bottomBar,
                ),
          body: Stack(
            children: [
              SafeArea(
                top: false,
                bottom: false,
                // Desktop: the gutters already clear the sidebar.
                left: !kinoraDesktop(context),
                right: !kinoraDesktop(context),
                // Glass inside the list stays flat (no backdrop reads while
                // scrolling); the floating bar below keeps real glass.
                child: FlatGlassScope(
                  child: CustomScrollView(
                    controller: _controller,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          20 + gutters.left,
                          barTop + _barHeight + 4,
                          20 + gutters.right,
                          18,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Semantics(
                            header: true,
                            child: DefaultTextStyle.merge(
                              style: KText.largeTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              child: widget.title,
                            ),
                          ),
                        ),
                      ),
                      for (final sliver in widget.slivers) columned(sliver),
                      const SliverToBoxAdapter(child: SizedBox(height: 32)),
                      const SliverSystemBottomInset(),
                    ],
                  ),
                ),
              ),
              // Top edge: opaque black behind the bar (status bar + back button +
              // collapsed title), then a short fade, so scrolled rows never show
              // through or under the title text. A plain gradient: no backdrop
              // blur over scrolling content.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: barTop + _barHeight + _scrimFade,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: kinoraSettingsTopScrimKey,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: const [KColors.bg, KColors.bg, Color(0x00000000)],
                        stops: [0, (barTop + _barHeight) / (barTop + _barHeight + _scrimFade), 1],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 18 + gutters.left,
                right: 18 + gutters.right,
                top: barTop,
                height: _barHeight,
                // Flat glass: the bar sits on a black page under a dark scrim,
                // where a backdrop blur shows next to nothing, and every
                // settings page slides in and out with it. Real glass here is
                // a backdrop read and blur on each frame of each push and pop.
                child: FlatGlassScope(
                  child: Row(
                    children: [
                      // Desktop: Settings is a tab of the shell, nothing to go back to.
                      if (widget.showBackButton && (!kinoraDesktop(context) || Navigator.of(context).canPop()))
                        KGlassBackButton(onPressed: widget.onBackPressed)
                      else
                        const SizedBox(width: 42),
                      Expanded(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _collapsed,
                          // Only mounted while collapsed (plus its fade-out), so the
                          // title exists once in the tree at rest.
                          builder: (context, collapsed, child) => AnimatedSwitcher(
                            duration: KMotion.fast,
                            child: collapsed ? child : const SizedBox.shrink(),
                          ),
                          child: Center(
                            child: DefaultTextStyle.merge(
                              style: KText.button.copyWith(fontSize: 17),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              child: ExcludeSemantics(child: widget.title),
                            ),
                          ),
                        ),
                      ),
                      if (widget.actions != null && widget.actions!.isNotEmpty)
                        GlassSurface(
                          child: IconTheme.merge(
                            data: const IconThemeData(color: KColors.text),
                            child: Row(mainAxisSize: MainAxisSize.min, children: widget.actions!),
                          ),
                        )
                      else
                        const SizedBox(width: 42),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
