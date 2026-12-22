import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/dpad_navigator.dart';
import '../focus/key_event_utils.dart';
import '../i18n/strings.g.dart';
import '../widgets/app_icon.dart';
import '../widgets/overlay_sheet.dart';
import 'desktop/hover.dart';
import 'motion.dart';
import 'pressable.dart';
import 'settings/settings_style.dart';
import 'sheet_menu.dart';
import 'tokens.dart';

/// The one header of every Kinora sheet and panel (player settings, tracks, chapters, queue, library filters and
/// sort): the title at the left in 18 / 700, an optional action ("Restablecer") and a round close at the right;
/// a sub-page puts a round back at the left. No icon, no hairline.
class KSheetHeader extends StatelessWidget {
  const KSheetHeader({super.key, required this.title, this.onBack, this.onClose, this.action});

  final String title;

  /// A sub-page: the round back at the left.
  final VoidCallback? onBack;

  /// The round close at the right; null draws none (the desktop panel closes by clicking outside or Esc).
  final VoidCallback? onClose;

  /// Shown before the close: [KSheetHeaderAction].
  final Widget? action;

  static const TextStyle titleStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: KColors.text,
    height: 1.2,
  );

  @override
  Widget build(BuildContext context) {
    final onBack = this.onBack;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(onBack != null ? 10 : 20, 8, onClose != null ? 10 : 20, 2),
        child: Row(
          children: [
            if (onBack != null) ...[KSheetBackButton(onTap: onBack), const SizedBox(width: 4)],
            Expanded(
              child: Semantics(
                header: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: titleStyle),
                ),
              ),
            ),
            if (action != null) ...[const SizedBox(width: 8), action!],
            if (onClose != null) ...[const SizedBox(width: 4), KSheetCloseButton(onTap: onClose!)],
          ],
        ),
      ),
    );
  }
}

/// 32 px round back button of a sub-page header (44 px target), the twin of [KSheetCloseButton].
class KSheetBackButton extends StatelessWidget {
  const KSheetBackButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).backButtonTooltip,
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
                child: Center(
                  child: AppIcon(Symbols.arrow_back_ios_new_rounded, size: 15, weight: 600, color: KColors.text),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text action in a sheet header ("Restablecer"): white, 44 px high, keyboard ring and hover fill.
class KSheetHeaderAction extends StatelessWidget {
  const KSheetHeaderAction({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return KDesktopHover(
      onTap: onTap,
      semanticLabel: label,
      shape: const StadiumBorder(),
      builder: (hovered) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: hovered ? const Color(0x1AFFFFFF) : null,
            borderRadius: const BorderRadius.all(Radius.circular(22)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: KColors.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Restablecer" in the header while something is set.
KSheetHeaderAction kSheetResetAction(VoidCallback onTap) => KSheetHeaderAction(label: t.common.reset, onTap: onTap);

/// Blocks of a sheet page stacked with the menus' gap.
class KSheetStack extends StatelessWidget {
  const KSheetStack({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: KSheetMenu.blockGap),
          children[i],
        ],
      ],
    );
  }
}

/// A page of a sheet or panel: [KSheetHeader] and a body that scrolls when it is taller than the sheet lets it
/// be. The body is as tall as its content (the sheet hugs it) and is capped by the host's constraints.
///
/// A page with an [onBack] also takes the Back key / Esc as "one level up", so it never closes the whole sheet.
class KSheetPage extends StatelessWidget {
  const KSheetPage({
    super.key,
    required this.title,
    required this.child,
    this.onBack,
    this.onClose,
    this.showClose,
    this.action,
    this.scrollable = true,
    this.padding = bodyPadding,
  });

  final String title;
  final Widget child;
  final VoidCallback? onBack;

  /// Defaults to closing the hosted sheet.
  final VoidCallback? onClose;

  /// Null: a close button, except in the desktop's anchored panel (it closes by clicking outside or Esc).
  final bool? showClose;
  final Widget? action;

  /// False when [child] scrolls by itself (a lazy list): it then gets the page's remaining height.
  final bool scrollable;
  final EdgeInsetsGeometry padding;

  static const EdgeInsets bodyPadding = EdgeInsets.fromLTRB(16, 6, 16, 20);

  /// [padding] plus the bottom inset the sheet left to its lists (a sheet that scrolls under the home
  /// indicator keeps it in the MediaQuery; otherwise it is 0 here).
  static EdgeInsetsGeometry _withInset(BuildContext context, EdgeInsetsGeometry padding) =>
      padding.add(EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom));

  @override
  Widget build(BuildContext context) {
    final close = showClose ?? !(OverlaySheetController.maybeOf(context)?.isAnchored ?? false);
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        KSheetHeader(
          title: title,
          onBack: onBack,
          onClose: close ? (onClose ?? () => OverlaySheetController.closeAdaptive(context)) : null,
          action: action,
        ),
        Flexible(
          child: scrollable
              ? SingleChildScrollView(primary: false, padding: _withInset(context, padding), child: child)
              // A page with no padding leaves its own lists to pad their end by the inset.
              : Padding(padding: padding == EdgeInsets.zero ? padding : _withInset(context, padding), child: child),
        ),
      ],
    );
    final back = onBack;
    if (back != null) {
      content = _PageBackRegistration(onBack: back, child: content);
      content = Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (event.logicalKey.isBackKey) return handleBackKeyAction(event, back);
          return KeyEventResult.ignored;
        },
        child: content,
      );
    }
    return content;
  }
}

/// The body of a sheet page whose content is a stack of groups: scrolls when taller than the sheet. For sheets
/// that build their own page under [BaseVideoControlSheet].
class KSheetScrollBody extends StatelessWidget {
  const KSheetScrollBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      primary: false,
      padding: KSheetPage._withInset(context, KSheetPage.bodyPadding),
      child: child,
    );
  }
}

/// Slides between the pages of one sheet (the menu and its sub-pages): the new page comes in from the right and
/// the old one leaves to the left, and the other way round going back. The old page cannot be touched or
/// focused while it leaves.
class KSheetPageSwitcher extends StatelessWidget {
  const KSheetPageSwitcher({super.key, required this.pageKey, required this.forward, required this.child});

  /// Identifies the page: a change starts the slide.
  final Object pageKey;

  /// Direction of the slide: true going into a sub-page, false going back.
  final bool forward;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final current = ValueKey<Object>(pageKey);
    final dir = forward ? 1.0 : -1.0;
    return AnimatedSwitcher(
      duration: KMotion.d(context, const Duration(milliseconds: 280)),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [
          for (final page in previous)
            IgnorePointer(
              child: ExcludeFocus(child: ExcludeSemantics(child: page)),
            ),
          ?current,
        ],
      ),
      transitionBuilder: (page, animation) {
        final entering = page.key == current;
        final offset = Tween<Offset>(
          begin: Offset((entering ? dir : -dir) * 0.18, 0),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: page),
        );
      },
      child: KeyedSubtree(key: current, child: child),
    );
  }
}

/// A [KSheetGroup] for a long list: only the rows that are on screen are built, and the list scrolls by itself
/// inside the page ([KSheetPage] with `scrollable: false`). The fill, radius and hairlines are the group's.
class KSheetListGroup extends StatelessWidget {
  const KSheetListGroup({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.controller,
    this.firstItemKey,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ScrollController? controller;

  /// Key of the first row, for measuring a row's height to scroll to the chosen one.
  final Key? firstItemKey;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KSheetMenu.groupFill,
      borderRadius: const BorderRadius.all(Radius.circular(KSettings.groupRadius)),
      clipBehavior: Clip.antiAlias,
      child: ListView.separated(
        primary: false,
        controller: controller,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: itemCount,
        itemBuilder: (context, index) =>
            KeyedSubtree(key: index == 0 ? firstItemKey : null, child: itemBuilder(context, index)),
        separatorBuilder: (_, _) => const ColoredBox(color: KSettings.separator, child: SizedBox(height: 1)),
      ),
    );
  }
}

/// An iOS-style on/off row for a group: the label at the left and a [KSettingsSwitch] at the right, the whole
/// row toggling.
class KSheetSwitchRow extends StatelessWidget {
  const KSheetSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.focusNode,
  });

  final String label;
  final String? subtitle;
  final bool value;

  /// Null disables the row (a write is in flight).
  final ValueChanged<bool>? onChanged;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final changed = onChanged;
    return KSheetRow(
      label: label,
      subtitle: subtitle,
      focusNode: focusNode,
      ring: true,
      maxLines: 2,
      trailing: KSettingsSwitch(value: value, onChanged: changed),
      onTap: changed == null ? null : () => changed(!value),
    );
  }
}

/// Tells the host which "one level up" the page on top has, so Esc / Back goes there first even when the keyboard
/// focus is on the sheet itself rather than on a row (a panel opened with the mouse).
class _PageBackRegistration extends StatefulWidget {
  const _PageBackRegistration({required this.onBack, required this.child});

  final VoidCallback onBack;
  final Widget child;

  @override
  State<_PageBackRegistration> createState() => _PageBackRegistrationState();
}

class _PageBackRegistrationState extends State<_PageBackRegistration> {
  OverlaySheetController? _controller;

  void _register() {
    _controller = OverlaySheetController.maybeOf(context);
    _controller?.setPageBack(() => widget.onBack(), this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _register();
  }

  @override
  void dispose() {
    _controller?.setPageBack(null, this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
