import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../../widgets/app_icon.dart';
import '../../settings/settings_style.dart';
import '../tv_list.dart';
import '../tv_side_panel.dart';
import '../tv_tokens.dart';

/// The pieces of the TV player's settings panel (Kinora TV look): the same
/// right-hand panel as the audio / subtitles one ([KTvPanelScaffold], 36 px
/// title, white-focus rows of 76 px, grouped in 7 % cards), drawn from
/// ready-made rows so the logic (what appears when, what each pick does)
/// stays with `VideoSettingsSheet`, which builds these on a TV.

/// One page of the panel: a title, groups of rows and, on a sub-page, a Back
/// affordance (a chevron before the title; Left and Back return to the list
/// the page was opened from).
///
/// Give each page its own key, so moving between pages remounts the rows and
/// the one with `autofocus` takes the D-pad.
class KTvSettingsPage extends StatelessWidget {
  const KTvSettingsPage({
    super.key,
    required this.title,
    required this.groups,
    this.subtitle,
    this.onBack,
    this.onClose,
  });

  final String title;

  /// A quiet line under the title (the running sleep timer's countdown).
  final String? subtitle;
  final List<KTvSettingsGroup> groups;

  /// Set on a sub-page: Left, Back and a tap on the header call it.
  final VoidCallback? onBack;

  /// The root list: Left closes the panel (Back closes it through the host).
  final VoidCallback? onClose;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (event.isActionable) (onBack ?? onClose)?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    Widget body = KTvPanelScaffold(
      title: null,
      header: _Header(title: title, subtitle: subtitle, onBack: onBack),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: groups),
    );
    body = Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _onKey, child: body);
    final back = onBack;
    if (back != null) {
      // A sub-page consumes Back and returns to its list; the root list lets
      // it reach the host, which closes the panel.
      body = Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) =>
            event.logicalKey.isBackKey ? handleBackKeyAction(event, back) : KeyEventResult.ignored,
        child: body,
      );
    }
    return body;
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.subtitle, this.onBack});

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final text = Semantics(
      header: true,
      child: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 36,
          fontWeight: FontWeight.w800,
          height: 1.15,
          color: Color(0xFFFFFFFF),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onBack == null)
            text
          else
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onBack,
              child: Row(
                children: [
                  const AppIcon(Symbols.chevron_left_rounded, size: 48, weight: 600, color: Color(0xB3FFFFFF)),
                  const SizedBox(width: 8),
                  Expanded(child: text),
                ],
              ),
            ),
          if (subtitle != null)
            Padding(
              padding: EdgeInsets.only(top: 8, left: onBack == null ? 0 : 56),
              child: Text(
                subtitle!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: KTv.textSmall,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                  color: Color(0x8CFFFFFF),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A rounded card of rows with an optional quiet title above it (the audio /
/// subtitles panel's group).
class KTvSettingsGroup extends StatelessWidget {
  const KTvSettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 12),
              child: Text(
                title!,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: KTv.textSmall,
                  fontWeight: FontWeight.w600,
                  color: Color(0x8CFFFFFF),
                ),
              ),
            ),
          KTvListGroup(children: children),
        ],
      ),
    );
  }
}

/// One row: a label, its current [value] right-aligned and an accessory: a
/// chevron for a sub-page ([chevron]), a check on the chosen option
/// ([selected]) or a switch ([toggle]).
class KTvSettingRow extends StatelessWidget {
  const KTvSettingRow({
    super.key,
    required this.label,
    this.value,
    this.chevron = false,
    this.selected = false,
    this.toggle,
    this.onSelect,
    this.autofocus = false,
    this.destructive = false,
    this.enabled = true,
    this.stacked = false,
  });

  static const double fontSize = KTv.textBody;
  static const double valueFontSize = 24;

  final String label;
  final String? value;
  final bool chevron;
  final bool selected;

  /// Draws a switch showing this state (the row itself toggles on select).
  final bool? toggle;
  final VoidCallback? onSelect;
  final bool autofocus;
  final bool destructive;
  final bool enabled;

  /// The value goes on a second line under the label (a long one, like a version and its quality) instead of
  /// sharing the row's width.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    return KTvListRow(
      autofocus: autofocus,
      selected: selected,
      destructive: destructive,
      enabled: enabled,
      semanticLabel: value == null || value.isEmpty ? label : '$label, $value',
      onSelect: onSelect,
      child: Builder(
        builder: (context) {
          final fg = DefaultTextStyle.of(context).style.color ?? const Color(0xFFFFFFFF);
          return Row(
            children: [
              Expanded(
                child: stacked && value != null && value.isNotEmpty
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _label(fg),
                          const SizedBox(height: 4),
                          Text(
                            value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: KTv.textSmall,
                              fontWeight: FontWeight.w500,
                              height: 1.25,
                              color: fg.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      )
                    : _label(fg),
              ),
              if (!stacked && value != null && value.isNotEmpty) ...[
                const SizedBox(width: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: valueFontSize,
                      fontWeight: FontWeight.w500,
                      color: fg.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ],
              if (toggle != null) ...[const SizedBox(width: 16), KSettingsSwitch(value: toggle!, onChanged: (_) {})],
              if (toggle == null && selected) ...[
                const SizedBox(width: 16),
                AppIcon(Symbols.check_rounded, size: 32, weight: 700, color: fg),
              ],
              if (toggle == null && !selected && chevron) ...[
                const SizedBox(width: 12),
                AppIcon(Symbols.chevron_right_rounded, size: 30, weight: 600, color: fg.withValues(alpha: 0.5)),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _label(Color fg) => Text(
    label,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontFamily: 'Inter', fontSize: fontSize, fontWeight: FontWeight.w600, height: 1.2, color: fg),
  );
}
