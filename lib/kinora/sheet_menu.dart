import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../widgets/app_icon.dart';
import 'pressable.dart';
import 'settings/settings_style.dart';
import 'settings/tv_settings.dart' show KTvSettingsPane;
import 'tokens.dart';
import 'tv/tv_focus.dart';
import 'tv/tv_layout.dart';
import 'tv/tv_list.dart';

/// Pieces shared by the Kinora phone menus that live in a [KSheet] (title
/// actions, profile menu). They reuse the settings look ([KSettings],
/// [KSettingsRow], [SettingsIconBadge]) so menus and settings read as one
/// family; only what a sheet needs on top lives here.
abstract final class KSheetMenu {
  /// Group fill inside a sheet: one step lighter than the sheet surface so the
  /// group reads (white 7 %).
  static const Color groupFill = KSettings.sheetGroupFill;

  /// Quick-action tile fill (white 9 %).
  static const Color tileFill = Color(0x17FFFFFF);
  static const double tileRadius = 16;
  static const double tileHeight = 72;
  static const double tileGap = 8;

  /// Gap between the blocks of a sheet.
  static const double blockGap = 16;
  static const EdgeInsets padding = EdgeInsets.fromLTRB(16, 22, 16, 20);

  static const Color closeFill = Color(0x1FFFFFFF);
}

/// A sheet body that scrolls when taller than the sheet's constraints:
/// blocks stacked with [KSheetMenu.blockGap], inside a [KSheetMenu.padding]
/// inset. Give it a height cap through the sheet's `constraints` (about 90 %
/// of the screen).
class KSheetMenuBody extends StatelessWidget {
  const KSheetMenuBody({super.key, required this.children, this.padding = KSheetMenu.padding});

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final tv = kinoraTvLayout(context);
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      // TV: the whole panel is the body (the actions panel, 40 px margins).
      padding: tv ? const EdgeInsets.fromLTRB(40, 34, 40, 40) : padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: tv ? 24 : KSheetMenu.blockGap),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Sheet header: small poster, title, meta line and a round close button.
class KSheetMenuHeader extends StatelessWidget {
  const KSheetMenuHeader({super.key, required this.title, this.subtitle, this.poster, this.onClose});

  final String title;
  final String? subtitle;

  /// Poster (or any leading picture) already sized to [posterWidth] ×
  /// [posterHeight]; clipped to a 6 px radius here.
  final Widget? poster;
  final VoidCallback? onClose;

  static const double posterWidth = 40;
  static const double posterHeight = 60;

  /// TV: the poster at 100 x 150, the title at 36 / 800 and a 60 px close
  /// button.
  Widget _buildTv(BuildContext context) {
    return SizedBox(
      height: 150,
      child: Row(
        children: [
          if (poster != null) ...[
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(10)),
              child: SizedBox(width: 100, height: 150, child: poster),
            ),
            const SizedBox(width: 24),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    height: 1.1,
                    color: KColors.text,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 22,
                        fontWeight: FontWeight.w500,
                        color: Color(0x99FFFFFF),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (onClose != null) ...[const SizedBox(width: 24), KSheetCloseButton(onTap: onClose!)],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          if (poster != null) ...[
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(6)),
              child: SizedBox(width: posterWidth, height: posterHeight, child: poster),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: KColors.text,
                    height: 1.2,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: KColors.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
          if (onClose != null) ...[const SizedBox(width: 12), KSheetCloseButton(onTap: onClose!)],
        ],
      ),
    );
  }
}

/// 32 px round close button of a sheet header.
class KSheetCloseButton extends StatelessWidget {
  const KSheetCloseButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _TvCloseButton(onTap: onTap);
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).closeButtonTooltip,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: const SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(color: KSheetMenu.closeFill, shape: BoxShape.circle),
              child: SizedBox(
                width: 32,
                height: 32,
                child: Center(child: AppIcon(Symbols.close_rounded, size: 16, weight: 600, color: KColors.text)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section label above a group ("Administrar"), same style and placement as a
/// settings section header.
class KSheetSectionLabel extends StatelessWidget {
  const KSheetSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      return Padding(
        padding: const EdgeInsets.only(left: 12, top: 4, bottom: 10),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: Color(0x8CFFFFFF),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(left: KSettings.rowPaddingH, bottom: 7),
      child: Text(label, style: KSettings.headerText),
    );
  }
}

/// Rounded group of rows with a hairline between them. A [Material] (not a
/// bare coloured box) so the rows' press highlight shows above the fill.
class KSheetGroup extends StatelessWidget {
  const KSheetGroup({super.key, required this.children, this.label, this.tvSettings = false});

  /// Rows, usually [KSheetRow]s.
  final List<Widget> children;

  /// Optional section label shown above the group.
  final String? label;

  /// TV: the settings' card (the pane's translucent fill, radius 24 and hairline edge) for panels that a
  /// settings page opens, instead of the menus' 16 px group.
  final bool tvSettings;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      final tvGroup = tvSettings
          ? KTvListGroup(
              color: KTvSettingsPane.groupFill,
              radius: KTvSettingsPane.groupRadius,
              separator: KTvSettingsPane.separator,
              border: KTvSettingsPane.groupBorder,
              children: children,
            )
          : KTvListGroup(children: children);
      if (label == null) return tvGroup;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14, top: 8, bottom: 12),
            child: Text(
              label!,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 21,
                fontWeight: FontWeight.w500,
                color: KSettings.header,
              ),
            ),
          ),
          tvGroup,
        ],
      );
    }
    final group = Material(
      color: KSheetMenu.groupFill,
      borderRadius: const BorderRadius.all(Radius.circular(KSettings.groupRadius)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const ColoredBox(color: KSettings.separator, child: SizedBox(height: 1)),
            children[i],
          ],
        ],
      ),
    );
    if (label == null) return group;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [KSheetSectionLabel(label!), group],
    );
  }
}

/// A row of a [KSheetGroup]: a [KSettingsRow] with the menu's conventions
/// (icon badge, optional value on the right, chevron when it opens something
/// else, red when destructive).
class KSheetRow extends StatelessWidget {
  const KSheetRow({
    super.key,
    this.icon,
    required this.label,
    this.value,
    this.chevron = false,
    this.destructive = false,
    this.centered = false,
    this.onTap,
    this.autofocus = false,
  });

  final IconData? icon;
  final String label;
  final String? value;
  final bool chevron;
  final bool destructive;
  final bool centered;
  final VoidCallback? onTap;

  /// TV: take the D-pad when the panel opens.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return KSettingsRow(
      icon: centered ? null : icon,
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      value: value != null ? Text(value!) : null,
      trailing: chevron ? const SettingsChevron() : null,
      destructive: destructive,
      centered: centered,
      autofocus: autofocus,
      tvHeight: 66,
      onTap: onTap,
    );
  }
}

/// One tile of a [KQuickActionRow].
class KQuickActionTile extends StatelessWidget {
  const KQuickActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// TV: take the D-pad when the panel opens.
  final bool autofocus;

  /// TV: a 120 px tile (icon over label), white with black text when focused.
  Widget _buildTv(BuildContext context) {
    return _TvQuickTile(icon: icon, label: label, onTap: onTap, autofocus: autofocus);
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv(context);
    return Pressable(
      onTap: onTap,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: KSheetMenu.tileFill,
            borderRadius: BorderRadius.all(Radius.circular(KSheetMenu.tileRadius)),
          ),
          child: SizedBox(
            height: KSheetMenu.tileHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(icon, size: 22, fill: 0, weight: 500, color: KColors.text),
                  const SizedBox(height: 7),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: KColors.text,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Equal-width quick-action tiles that share the row; with fewer actions the
/// remaining tiles simply get wider.
class KQuickActionRow extends StatelessWidget {
  const KQuickActionRow({super.key, required this.tiles});

  final List<KQuickActionTile> tiles;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: KSheetMenu.tileGap),
          Expanded(child: tiles[i]),
        ],
      ],
    );
  }
}

/// TV quick-action tile: 120 px tall, icon over label; focused it is white
/// with black text, scaled with the ring of the TV focus.
class _TvQuickTile extends StatefulWidget {
  const _TvQuickTile({required this.icon, required this.label, required this.onTap, required this.autofocus});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<_TvQuickTile> createState() => _TvQuickTileState();
}

class _TvQuickTileState extends State<_TvQuickTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final fg = _focused ? const Color(0xFF000000) : KColors.text;
    return KTvFocusable(
      autofocus: widget.autofocus,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      semanticLabel: widget.label,
      onSelect: widget.onTap,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      child: Container(
        height: 120,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFFFFFFFF) : const Color(0x12FFFFFF),
          borderRadius: const BorderRadius.all(Radius.circular(16)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon(widget.icon, size: 34, fill: 0, weight: 500, color: fg),
            const SizedBox(height: 10),
            Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.w600, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

/// TV close button of a panel header: a 60 px circle, white when focused.
class _TvCloseButton extends StatefulWidget {
  const _TvCloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_TvCloseButton> createState() => _TvCloseButtonState();
}

class _TvCloseButtonState extends State<_TvCloseButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(30)),
      semanticLabel: MaterialLocalizations.of(context).closeButtonTooltip,
      onSelect: widget.onTap,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      child: Container(
        width: 60,
        height: 60,
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFFFFFFFF) : const Color(0x1FFFFFFF),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: AppIcon(
            Symbols.close_rounded,
            size: 28,
            weight: 700,
            color: _focused ? const Color(0xFF000000) : KColors.text,
          ),
        ),
      ),
    );
  }
}
