import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../widgets/app_icon.dart';
import 'pressable.dart';
import 'settings/settings_style.dart';
import 'tokens.dart';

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
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: KSheetMenu.blockGap),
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

  @override
  Widget build(BuildContext context) {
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
    return Padding(
      padding: const EdgeInsets.only(left: KSettings.rowPaddingH, bottom: 7),
      child: Text(label, style: KSettings.headerText),
    );
  }
}

/// Rounded group of rows with a hairline between them. A [Material] (not a
/// bare coloured box) so the rows' press highlight shows above the fill.
class KSheetGroup extends StatelessWidget {
  const KSheetGroup({super.key, required this.children, this.label});

  /// Rows, usually [KSheetRow]s.
  final List<Widget> children;

  /// Optional section label shown above the group.
  final String? label;

  @override
  Widget build(BuildContext context) {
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
  });

  final IconData? icon;
  final String label;
  final String? value;
  final bool chevron;
  final bool destructive;
  final bool centered;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return KSettingsRow(
      icon: centered ? null : icon,
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      value: value != null ? Text(value!) : null,
      trailing: chevron ? const SettingsChevron() : null,
      destructive: destructive,
      centered: centered,
      onTap: onTap,
    );
  }
}

/// One tile of a [KQuickActionRow].
class KQuickActionTile extends StatelessWidget {
  const KQuickActionTile({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
