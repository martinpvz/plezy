import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../kinora/settings/settings_style.dart';
import '../screens/settings/settings_utils.dart';
import '../services/settings_service.dart';
import '../services/settings_mutation_service.dart';
import '../utils/snackbar_helper.dart';
import 'app_icon.dart';
import 'focusable_list_tile.dart';
import 'settings_section.dart';

/// Reactive setting tiles bound to a [Pref] via [SettingsService.listenable].
/// Eliminates the field-mirror + setState + manual reload pattern that used to
/// surround every settings row.

/// Shared commit path for every tile: persist [value] under [pref], then hand
/// it to the tile's optional [onAfterWrite] callback.
///
/// `onChanged` returns a future nobody awaits, so a declining effect has to be
/// reported here — thrown past this point it becomes an unhandled async error.
Future<void> _writeAndNotify<T>(
  BuildContext context,
  Pref<T> pref,
  T value,
  FutureOr<void> Function(T)? onAfterWrite,
) async {
  final failure = await const SettingsMutationService().write(context, pref, value);
  if (failure != null && context.mounted) showErrorSnackBar(context, failure.display);
  if (onAfterWrite != null) await onAfterWrite(value);
}

/// Shared scaffold for the tiles that render a tappable settings row: same
/// leading icon, title style and row density everywhere. [trailing] defaults
/// to the chevron used by every row that opens a dialog.
///
/// On phones the row renders as an iOS inset-group row ([KSettingsRow]); a
/// [value] then sits right-aligned before the chevron instead of under the
/// title.
class _SettingRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  /// The setting's current value (phones show it right-aligned).
  final String? value;
  final IconData? trailingIcon;

  const _SettingRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.focusNode,
    this.value,
    this.trailingIcon,
  });

  @override
  Widget build(BuildContext context) {
    if (useKinoraSettingsLook(context)) {
      return KSettingsRow(
        focusNode: focusNode,
        icon: icon,
        title: Text(title),
        subtitle: subtitle,
        value: value != null ? Text(value!) : null,
        trailing: trailing ?? SettingsChevron(icon: trailingIcon),
        onTap: onTap,
      );
    }
    final valueText = value;
    return FocusableListTile(
      focusNode: focusNode,
      leading: AppIcon(icon, fill: 1),
      title: Text(title),
      subtitle: subtitle ?? (valueText != null ? Text(valueText) : null),
      trailing: trailing ?? AppIcon(trailingIcon ?? Symbols.chevron_right_rounded, fill: 1),
      onTap: onTap,
    );
  }
}

/// SwitchListTile bound to a [Pref<bool>].
class SettingSwitchTile extends StatelessWidget {
  final Pref<bool> pref;
  final IconData icon;
  final String title;
  final String? subtitle;
  final FutureOr<void> Function(bool)? onAfterWrite;
  final bool enabled;
  final FocusNode? focusNode;

  const SettingSwitchTile({
    super.key,
    required this.pref,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onAfterWrite,
    this.enabled = true,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (_, value, _) => useKinoraSettingsLook(context)
          ? KSettingsRow(
              focusNode: focusNode,
              icon: icon,
              title: Text(title),
              subtitle: subtitle != null ? Text(subtitle!) : null,
              enabled: enabled,
              onTap: () => _writeAndNotify(context, pref, !value, onAfterWrite),
              trailing: KSettingsSwitch(
                value: value,
                onChanged: enabled ? (v) => _writeAndNotify(context, pref, v, onAfterWrite) : null,
              ),
            )
          : FocusableSwitchListTile(
              focusNode: focusNode,
              secondary: AppIcon(icon, fill: 1),
              title: Text(title),
              subtitle: subtitle != null ? Text(subtitle!) : null,
              value: value,
              onChanged: enabled ? (v) => _writeAndNotify(context, pref, v, onAfterWrite) : null,
            ),
    );
  }
}

/// Standard settings row that navigates to another screen.
class SettingNavigationTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final WidgetBuilder? destinationBuilder;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final IconData trailingIcon;

  /// The current value, drawn right-aligned before the chevron on the Kinora look.
  final String? value;

  const SettingNavigationTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.destinationBuilder,
    this.onTap,
    this.focusNode,
    this.trailingIcon = Symbols.chevron_right_rounded,
  }) : assert(destinationBuilder != null || onTap != null);

  @override
  Widget build(BuildContext context) {
    return _SettingRow(
      focusNode: focusNode,
      icon: icon,
      title: title,
      subtitle: subtitle != null ? Text(subtitle!) : null,
      value: value,
      trailingIcon: trailingIcon,
      onTap: onTap ?? () => Navigator.push(context, MaterialPageRoute(builder: destinationBuilder!)),
    );
  }
}

/// ListTile that opens [showNumericInputDialog] and writes back.
class SettingNumberTile extends StatelessWidget {
  final Pref<int> pref;
  final IconData icon;
  final String title;
  final String Function(int) subtitleBuilder;
  final String labelText;
  final String suffixText;
  final FutureOr<void> Function(int)? onAfterWrite;

  /// Value-sheet extras (Kinora phones): one-line description, step of the
  /// slider and -/+ buttons, and quick-pick chips.
  final String? description;
  final int step;
  final List<int> presets;

  const SettingNumberTile({
    super.key,
    required this.pref,
    required this.icon,
    required this.title,
    required this.subtitleBuilder,
    required this.labelText,
    required this.suffixText,
    this.onAfterWrite,
    this.description,
    this.step = 1,
    this.presets = const [],
  });

  @override
  Widget build(BuildContext context) {
    final bounds = SettingsService.numericBounds(pref);
    if (bounds == null) throw StateError('A numeric setting must declare its bounds');
    return ValueListenableBuilder<int>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (_, value, _) => _SettingRow(
        icon: icon,
        title: title,
        value: subtitleBuilder(value),
        onTap: () => showNumericInputDialog(
          context: context,
          title: title,
          labelText: labelText,
          suffixText: suffixText,
          min: bounds.$1.toInt(),
          max: bounds.$2.toInt(),
          currentValue: value,
          description: description,
          step: step,
          presets: presets,
          onSave: (v) => _writeAndNotify(context, pref, v, onAfterWrite),
        ),
      ),
    );
  }
}

/// ListTile that opens [showSelectionDialog] and writes the chosen value.
class SettingSelectionTile<T> extends StatelessWidget {
  final Pref<T> pref;
  final IconData icon;
  final String title;
  final String Function(T) subtitleBuilder;
  final List<DialogOption<T>> options;
  final FutureOr<void> Function(T)? onAfterWrite;

  const SettingSelectionTile({
    super.key,
    required this.pref,
    required this.icon,
    required this.title,
    required this.subtitleBuilder,
    required this.options,
    this.onAfterWrite,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<T>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (_, value, _) => _SettingRow(
        icon: icon,
        title: title,
        value: subtitleBuilder(value),
        onTap: () async {
          final picked = await showSelectionDialog<T>(
            context: context,
            title: title,
            options: options,
            currentValue: value,
          );
          // Null = dismissed; a picked option's value may itself be null
          // (nullable prefs use a "same as default" option).
          if (picked == null) return;
          if (context.mounted) await _writeAndNotify(context, pref, picked.value, onAfterWrite);
        },
      ),
    );
  }
}

/// ListTile that opens [showChecklistDialog] for a pref holding the
/// *unchecked* option values, so an option added later starts checked. The
/// subtitle lists the checked options, then [description].
class SettingChecklistTile extends StatelessWidget {
  final Pref<List<String>> uncheckedPref;
  final IconData icon;
  final String title;
  final String description;
  final List<DialogOption<String>> options;

  /// Options that are always checked and cannot be unchecked.
  final Set<String> locked;

  const SettingChecklistTile({
    super.key,
    required this.uncheckedPref,
    required this.icon,
    required this.title,
    required this.description,
    required this.options,
    this.locked = const {},
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: SettingsService.instance.listenable(uncheckedPref),
      builder: (_, unchecked, _) {
        final checked = [
          for (final option in options)
            if (locked.contains(option.value) || !unchecked.contains(option.value)) option,
        ];
        return _SettingRow(
          icon: icon,
          title: title,
          subtitle: Text('${checked.map((option) => option.title).join(', ')} · $description'),
          onTap: () => showChecklistDialog<String>(
            context: context,
            title: title,
            options: options,
            checked: {for (final option in checked) option.value},
            locked: locked,
            onSave: (values) => _writeAndNotify(context, uncheckedPref, [
              for (final option in options)
                if (!values.contains(option.value)) option.value,
            ], null),
          ),
        );
      },
    );
  }
}

/// ListTile that opens [showRegexInputDialog] for a [Pref<String>].
class SettingRegexTile extends StatelessWidget {
  final Pref<String> pref;
  final IconData icon;
  final String title;
  final String subtitle;
  final String defaultValue;
  final FutureOr<void> Function(String)? onAfterWrite;

  const SettingRegexTile({
    super.key,
    required this.pref,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.defaultValue,
    this.onAfterWrite,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (_, value, _) => _SettingRow(
        icon: icon,
        title: title,
        subtitle: Text(subtitle),
        onTap: () => showRegexInputDialog(
          context: context,
          title: title,
          currentValue: value,
          defaultValue: defaultValue,
          onSave: (v) => _writeAndNotify(context, pref, v, onAfterWrite),
        ),
      ),
    );
  }
}

/// SegmentedSetting bound to a [Pref<T>].
class SettingSegmentedTile<T> extends StatelessWidget {
  final Pref<T> pref;
  final IconData icon;
  final String title;
  final List<ButtonSegment<T>> segments;
  final FutureOr<void> Function(T)? onAfterWrite;

  const SettingSegmentedTile({
    super.key,
    required this.pref,
    required this.icon,
    required this.title,
    required this.segments,
    this.onAfterWrite,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<T>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (_, value, _) => SegmentedSetting<T>(
        icon: icon,
        title: title,
        segments: segments,
        selected: value,
        onChanged: (v) => _writeAndNotify(context, pref, v, onAfterWrite),
      ),
    );
  }
}

/// ListTile that opens [showColorInputDialog] for a hex-string [Pref].
/// Trailing widget is a small color swatch.
class SettingColorTile extends StatelessWidget {
  final Pref<String> pref;
  final IconData icon;
  final String title;
  final String? subtitle;
  final FutureOr<void> Function(String hex)? onAfterWrite;

  const SettingColorTile({
    super.key,
    required this.pref,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onAfterWrite,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (_, hex, _) => _SettingRow(
        icon: icon,
        title: title,
        subtitle: subtitle != null ? Text(subtitle!) : null,
        trailing: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: hexToColor(hex),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
        ),
        onTap: () => showColorInputDialog(
          context: context,
          title: title,
          currentHex: hex,
          onSave: (v) => _writeAndNotify(context, pref, v, onAfterWrite),
        ),
      ),
    );
  }
}

/// Generic action row for settings screens: an iOS inset-group row on phones,
/// the usual [FocusableListTile] elsewhere. Use it instead of a bare
/// [FocusableListTile] inside a [SettingsGroup] so phones get the badge icon,
/// typography and chevron.
class SettingsActionTile extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final Widget title;
  final Widget? subtitle;

  /// Defaults to the chevron.
  final Widget? trailing;
  final VoidCallback? onTap;
  final FocusNode? focusNode;

  const SettingsActionTile({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    if (useKinoraSettingsLook(context)) {
      return KSettingsRow(
        focusNode: focusNode,
        leading: SettingsIconBadge(icon: icon, color: iconColor),
        title: title,
        subtitle: subtitle,
        trailing: trailing ?? const SettingsChevron(),
        onTap: onTap,
      );
    }
    return FocusableListTile(
      focusNode: focusNode,
      leading: AppIcon(icon, fill: 1, color: iconColor),
      title: title,
      subtitle: subtitle,
      trailing: trailing ?? const AppIcon(Symbols.chevron_right_rounded, fill: 1),
      onTap: onTap,
    );
  }
}
