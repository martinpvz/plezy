import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../widgets/app_icon.dart';
import '../tokens.dart';
import 'tv_button.dart';
import 'tv_tokens.dart';

/// The empty and error states of Plezy's screens on Kinora TV, at 10-foot
/// size: quiet outline icon, white title, one grey line and the action.
///
/// Used both inside a [KTvCanvas] and on pages drawn at the screen's own size,
/// so every measure is a canvas number times [KTv.scaleOf].
class KTvStateMessage extends StatelessWidget {
  const KTvStateMessage({
    super.key,
    required this.message,
    this.subtitle,
    this.icon,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.actionFocusNode,
    this.actionAutofocus = false,
    this.onActionNavigateUp,
    this.onActionNavigateLeft,
    this.onActionBack,
  });

  final String message;
  final String? subtitle;
  final IconData? icon;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final FocusNode? actionFocusNode;
  final bool actionAutofocus;
  final VoidCallback? onActionNavigateUp;
  final VoidCallback? onActionNavigateLeft;
  final VoidCallback? onActionBack;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final back = onActionBack;
    if (back != null && event.logicalKey.isBackKey) return handleBackKeyAction(event, back);
    if (!event.isActionable) return KeyEventResult.ignored;
    final move = event.logicalKey == LogicalKeyboardKey.arrowUp
        ? onActionNavigateUp
        : event.logicalKey == LogicalKeyboardKey.arrowLeft
        ? onActionNavigateLeft
        : null;
    if (move == null) return KeyEventResult.ignored;
    move();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = KTv.scaleOf(context);
    TextStyle style(double size, FontWeight weight, Color color) =>
        TextStyle(fontFamily: 'Inter', fontSize: size * s, fontWeight: weight, height: 1.3, color: color);
    final action = onAction;
    final label = actionLabel;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: KTv.padH * s, vertical: 32 * s),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              AppIcon(icon!, size: 88 * s, fill: 0, color: KColors.textTertiary),
              SizedBox(height: 24 * s),
            ],
            Text(message, textAlign: TextAlign.center, style: style(36, FontWeight.w700, KColors.text)),
            if (subtitle != null) ...[
              SizedBox(height: 12 * s),
              Text(subtitle!, textAlign: TextAlign.center, style: style(26, FontWeight.w500, KColors.textSecondary)),
            ],
            if (action != null && label != null) ...[
              SizedBox(height: 36 * s),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The TV button has canvas sizes; off the canvas the plain one is already large enough.
                  if (s > 0.99)
                    KTvButton(
                      label: label,
                      icon: actionIcon,
                      primary: true,
                      focusNode: actionFocusNode,
                      autofocus: actionAutofocus,
                      onSelect: action,
                      onKeyEvent: _onKey,
                    )
                  else
                    FocusableButton(
                      focusNode: actionFocusNode,
                      autofocus: actionAutofocus,
                      useBackgroundFocus: true,
                      onNavigateUp: onActionNavigateUp,
                      onNavigateLeft: onActionNavigateLeft,
                      onBack: onActionBack,
                      onPressed: action,
                      child: FilledButton(onPressed: action, child: Text(label)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
