import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../kinora/settings/settings_style.dart';
import '../kinora/settings/value_sheet.dart' show KPillChips;
import '../kinora/staged.dart';
import '../kinora/tv/tv_layout.dart';
import '../theme/mono_tokens.dart';
import '../utils/platform_detector.dart';
import 'app_icon.dart';
import 'expressive_button_group.dart';

/// Standard settings-option title style, for group children that are not a
/// [ListTile] (segmented controls, sliders) and so don't inherit its
/// typography.
///
/// The app renders every row compactly — [ThemeData.listTileTheme] sets
/// `dense: true` and the `Focusable*ListTile`s default to it — and Flutter
/// draws a dense [ListTile] title at 13. Match that so a settings page reads
/// as one family instead of one size per row type.
TextStyle? settingsOptionTitleStyle(BuildContext context) {
  // TV: the same 26 px as the row titles beside it (KSettingsRow), not the phone's 16.
  if (kinoraTvLayout(context)) return KSettings.title.copyWith(fontSize: 26, fontWeight: FontWeight.w600, height: 1.2);
  return useKinoraSettingsLook(context)
      ? KSettings.title
      : Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 13);
}

class SettingsSectionHeader extends StatelessWidget {
  final String title;

  const SettingsSectionHeader(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    if (useKinoraSettingsLook(context)) return KSettingsHeader(title);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: tokens(context).textMuted, fontWeight: .w600),
      ),
    );
  }
}

/// M3E grouped list section: each child gets its own rounded surface card —
/// large radii on the section's outer corners, small radii between adjacent
/// items, hairline gaps — with an optional [SettingsSectionHeader] above.
///
/// Corner shapes are computed from the child list index, so conditional tiles
/// MUST be excluded with `if (...)` at list-build time. A child that renders
/// `SizedBox.shrink()` still occupies a corner slot and corrupts the group's
/// shape; hoist its condition (or wrap the whole group in a SettingsBuilder).
///
/// Each item is a shaped [Material] so the tiles' native ink focus/hover
/// highlight paints clipped inside the card — that is the d-pad focus visual
/// (background focus). The group adds no [Focus] nodes of its own; traversal
/// order and externally-owned tile focus nodes are untouched.
///
/// Children inherit the compact row geometry the `Focusable*ListTile`s default
/// to, so a plain [ListTile] used as a non-interactive info row lines up with
/// its interactive siblings instead of standing 11px taller.
class SettingsGroup extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  const SettingsGroup({
    super.key,
    this.title,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  @override
  Widget build(BuildContext context) {
    // A group with no rows (every option hidden on this device) draws nothing, header included.
    if (children.isEmpty) return const SizedBox.shrink();
    if (useKinoraSettingsLook(context)) return _buildKinora(context);
    final t = tokens(context);
    return Column(
      crossAxisAlignment: .start,
      children: [
        if (title != null) SettingsSectionHeader(title!),
        Padding(
          padding: margin,
          child: ListTileTheme.merge(
            visualDensity: PlatformDetector.isAutomotive() ? VisualDensity.standard : const VisualDensity(vertical: -3),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) SizedBox(height: t.groupGap),
                  Material(
                    color: t.surface,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(borderRadius: groupItemRadii(context, i, children.length)),
                    child: children[i],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Phone: iOS inset group. Plain [ListTile]s placed directly in a group
  /// (rather than through the setting tiles) pick up the row colours,
  /// geometry and the white-track switch from the themes below.
  Widget _buildKinora(BuildContext context) {
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (title != null) KSettingsHeader(title!) else const SizedBox(height: 20),
        Theme(
          data: _kinoraGroupTheme(context),
          child: KSettingsGroupBox(margin: margin, children: children),
        ),
      ],
    );
  }
}

/// The theme a Kinora group's rows read: the white-track switch and the row
/// geometry for plain [ListTile]s.
ThemeData _kinoraGroupTheme(BuildContext context) {
  final theme = Theme.of(context);
  return theme.copyWith(
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? KSettings.groupFill : const Color(0xFFFFFFFF),
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? const Color(0xFFF2F2F7) : const Color(0x5C787880),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Color(0x00000000)),
      thumbIcon: const WidgetStatePropertyAll(Icon(null)),
    ),
    listTileTheme: theme.listTileTheme.copyWith(
      textColor: KSettings.title.color,
      iconColor: KSettings.title.color,
      subtitleTextStyle: KSettings.subtitle,
      minLeadingWidth: KSettings.iconBox,
      horizontalTitleGap: KSettings.iconGap,
      contentPadding: const EdgeInsets.symmetric(horizontal: KSettings.rowPaddingH),
      minTileHeight: KSettings.rowMinHeight,
    ),
  );
}

/// A Kinora [SettingsGroup] as a sliver: the same look (one rounded box, a
/// hairline between rows), but the header and every row are children of a
/// lazy list of their own. A phone's Settings page has some forty rows, and a
/// group built whole costs all of its rows in one frame, when the page slides
/// in and again each time the list makes a section it dropped; built row by
/// row, a frame pays for the rows that came into view.
///
/// Each row draws its own slice of the box (top corners on the first, bottom
/// corners on the last), so a row can be built without its neighbours.
class SliverSettingsGroup extends StatelessWidget {
  const SliverSettingsGroup({
    super.key,
    this.title,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: KSettings.groupMarginH),
    this.queue,
    this.done,
  });

  SliverSettingsGroup.from(SettingsGroup group, {Key? key, KStageQueue? queue, ValueListenable<bool>? done})
    : this(key: key, title: group.title, children: group.children, margin: group.margin, queue: queue, done: done);

  final String? title;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  /// Spreads the rows over the frames of a page arriving; see [KStagedRow].
  final KStageQueue? queue;
  final ValueListenable<bool>? done;

  static const _radius = Radius.circular(KSettings.groupRadius);

  Widget _row(int i) {
    final first = i == 0;
    final last = i == children.length - 1;
    final borderRadius = BorderRadius.vertical(
      top: first ? _radius : Radius.zero,
      bottom: last ? _radius : Radius.zero,
    );
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!first)
          const Padding(
            padding: EdgeInsetsDirectional.only(start: KSettings.separatorInset),
            child: SizedBox(height: 0.5, child: ColoredBox(color: KSettings.separator)),
          ),
        children[i],
      ],
    );
    if (first) {
      content = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: const Border(top: BorderSide(color: Color(0x0FFFFFFF), width: 1)),
          borderRadius: borderRadius,
        ),
        child: content,
      );
    }
    return Padding(
      padding: margin,
      child: Material(
        color: KSettings.groupFill,
        clipBehavior: first || last ? Clip.antiAlias : Clip.none,
        shape: RoundedSuperellipseBorder(borderRadius: borderRadius),
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _kinoraGroupTheme(context),
      child: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index == 0) return title != null ? KSettingsHeader(title!) : const SizedBox(height: 20);
          final row = _row(index - 1);
          if (queue == null && done == null) return row;
          return KStagedRow(queue: queue, done: done, placeholder: const SizedBox.shrink(), builder: (_) => row);
        }, childCount: children.length + 1),
      ),
    );
  }
}

/// A setting with a label + icon row and a full-width button group below.
/// Used for settings with 2-3 short options.
class SegmentedSetting<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<ButtonSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  const SegmentedSetting({
    super.key,
    required this.icon,
    required this.title,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      return KTvSettingsControlRow(
        icon: icon,
        title: title,
        child: KPillChips<ButtonSegment<T>>(
          values: segments,
          selected: segments.where((s) => s.value == selected).firstOrNull,
          builder: (s) => s.label ?? (s.icon ?? const SizedBox.shrink()),
          onSelected: (s) => onChanged(s.value),
        ),
      );
    }
    if (useKinoraSettingsLook(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(KSettings.rowPaddingH, 12, KSettings.rowPaddingH, 14),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Row(
              children: [
                SettingsIconBadge(icon: icon),
                const SizedBox(width: KSettings.iconGap),
                Expanded(child: Text(title, style: settingsOptionTitleStyle(context))),
              ],
            ),
            const SizedBox(height: 12),
            KPillChips<ButtonSegment<T>>(
              values: segments,
              selected: segments.where((s) => s.value == selected).firstOrNull,
              builder: (s) => s.label ?? (s.icon ?? const SizedBox.shrink()),
              onSelected: (s) => onChanged(s.value),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              AppIcon(icon, fill: 1),
              const SizedBox(width: 16),
              Text(title, style: settingsOptionTitleStyle(context)),
            ],
          ),
          const SizedBox(height: 12),
          ExpressiveButtonGroup<T>(segments: segments, selected: selected, onChanged: onChanged),
        ],
      ),
    );
  }
}
