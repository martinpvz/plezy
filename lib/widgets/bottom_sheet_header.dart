import 'package:flutter/material.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../i18n/strings.g.dart';
import '../kinora/phone_layout.dart';
import '../kinora/sheet_page.dart';
import '../kinora/tokens.dart';
import '../utils/platform_detector.dart';

import 'overlay_sheet.dart';

/// A reusable header widget for bottom sheets
/// Provides consistent styling with title, optional leading widget, optional action, and close button
class BottomSheetHeader extends StatelessWidget {
  /// The title text to display
  final String title;

  /// Optional leading widget (e.g., icon or back button)
  /// Takes precedence over [icon] and [onBack]
  final Widget? leading;

  /// Optional action widget (e.g., clear button)
  final Widget? action;

  /// Optional callback when close button is pressed
  /// Defaults to closing the nearest hosted sheet, with modal-route fallback.
  final VoidCallback? onClose;

  /// Optional icon to display as leading widget
  /// Only used if [leading] and [onBack] are null
  final IconData? icon;

  /// Optional color for the icon
  /// Only used when [icon] is provided
  final Color? iconColor;

  /// Optional callback for back button
  /// When provided, displays a back button as the leading widget
  /// Takes precedence over [icon]
  final VoidCallback? onBack;

  final TextStyle? titleStyle;

  /// Optional text color for the title
  /// Only used if [titleStyle] is null
  final Color? titleColor;

  /// Whether to show the bottom border
  /// Defaults to true
  final bool showBorder;

  /// Optional focus node for the close button
  final FocusNode? closeFocusNode;

  const BottomSheetHeader({
    super.key,
    required this.title,
    this.leading,
    this.action,
    this.onClose,
    this.icon,
    this.iconColor,
    this.onBack,
    this.titleStyle,
    this.titleColor,
    this.showBorder = true,
    this.closeFocusNode,
  });

  @override
  Widget build(BuildContext context) {
    // Phones and tablets: the one Kinora sheet header (title left in 18 / 700, round close right, a round back on
    // a sub-page, no icon and no hairline), the same as the player, filter and sort sheets. A caller-supplied
    // [leading] widget still wins.
    if (kinoraPhoneLayout(context) && leading == null && titleStyle == null) {
      return KSheetHeader(
        title: title,
        onBack: onBack,
        onClose: onClose ?? () => OverlaySheetController.closeAdaptive(context),
        action: action,
      );
    }
    final usesBackButton = leading == null && onBack != null;

    Widget? resolvedLeading;
    if (leading != null) {
      resolvedLeading = leading;
    } else if (onBack != null) {
      resolvedLeading = SizedBox(
        width: 24,
        height: kMinInteractiveDimension,
        child: Align(
          alignment: Alignment.centerLeft,
          child: ExcludeSemantics(child: AppIcon(Symbols.arrow_back_rounded, fill: 1, color: iconColor)),
        ),
      );
    } else if (icon != null) {
      resolvedLeading = AppIcon(icon!, fill: 1, color: iconColor);
    }

    // Phones: Kinora sheet header (iOS-style bold title, hairline, round close).
    final kStyle = PlatformDetector.isMobile(context);
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveTitleStyle =
        titleStyle ??
        (kStyle
            ? KText.title.copyWith(fontSize: 19, color: titleColor ?? colorScheme.onSurface)
            : TextStyle(fontSize: 18, fontWeight: .bold, color: titleColor));
    final dividerColor = Theme.of(context).dividerColor;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: showBorder
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(color: kStyle ? dividerColor.withValues(alpha: dividerColor.a * 0.5) : dividerColor),
              ),
            )
          : null,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (resolvedLeading != null) ...[resolvedLeading, const SizedBox(width: 8)],
                Expanded(child: Text(title, style: effectiveTitleStyle)),
                ?action,
                ExcludeFocusTraversal(
                  child: IconButton(
                    focusNode: closeFocusNode,
                    tooltip: t.common.close,
                    style: kStyle
                        ? IconButton.styleFrom(
                            backgroundColor: colorScheme.onSurface.withValues(alpha: 0.12),
                            fixedSize: const Size.square(30),
                            minimumSize: const Size.square(30),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.padded,
                          )
                        : null,
                    iconSize: kStyle ? 18 : null,
                    icon: AppIcon(Symbols.close_rounded, fill: 1, color: iconColor, size: kStyle ? 18 : null),
                    onPressed: onClose ?? () => OverlaySheetController.closeAdaptive(context),
                  ),
                ),
              ],
            ),
          ),
          if (usesBackButton)
            PositionedDirectional(
              // Center the hit target (and thus the circular hover/press
              // highlight of the InkResponse) on the 24px arrow glyph, which
              // sits at the row's leading edge inside the 16px padding.
              start: 16 + 12 - kMinInteractiveDimension / 2,
              top: 0,
              bottom: 0,
              width: kMinInteractiveDimension,
              child: ExcludeFocusTraversal(
                child: Semantics(
                  label: MaterialLocalizations.of(context).backButtonTooltip,
                  button: true,
                  child: InkResponse(
                    onTap: onBack,
                    radius: kMinInteractiveDimension / 2,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
