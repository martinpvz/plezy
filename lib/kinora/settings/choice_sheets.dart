import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/input_mode_tracker.dart';
import '../../i18n/strings.g.dart';
import '../../widgets/app_icon.dart';
import '../phone_layout.dart';
import '../pressable.dart';
import '../sheet.dart';
import '../sheet_menu.dart';
import '../tokens.dart';
import '../tv/tv_focus.dart';
import '../tv/tv_list.dart';
import '../tv/tv_layout.dart';
import 'settings_style.dart';

/// Whether settings pickers, confirmations and text inputs open as Kinora
/// sheets instead of centred dialogs: phones (a bottom sheet) outside the
/// keyboard / D-pad mode, and the Kinora TV always (the right side panel,
/// see `showKTvSidePanel`). Desktop and keyboard phones keep their dialogs.
bool useKinoraChoiceSheets(BuildContext context) =>
    kinoraTvLayout(context) || (useKinoraSettings(context) && !InputModeTracker.isKeyboardMode(context, listen: false));

/// Opens [builder] in a Kinora sheet capped at 90 % of the screen height.
Future<T?> _showSheet<T>(BuildContext context, WidgetBuilder builder) {
  final height = MediaQuery.sizeOf(context).height;
  return showKSheet<T>(
    context,
    isScrollControlled: true,
    // An explicit constraint replaces the sheet's default 700 px width cap,
    // so tablets restate it (phones keep the full width).
    constraints: BoxConstraints(
      maxWidth: kinoraTablet(context) ? KTablet.sheetMaxWidth : double.infinity,
      maxHeight: height * 0.9,
    ),
    builder: builder,
  );
}

/// Closes the sheet [context] belongs to with [result], only while it is the
/// top route (stale taps on a covered or closing sheet are dropped).
void _closeSheet<T>(BuildContext context, [T? result]) {
  if (!(ModalRoute.isCurrentOf(context) ?? false)) return;
  Navigator.of(context).pop<T>(result);
}

const TextStyle _titleStyle = TextStyle(
  fontFamily: 'Inter',
  fontSize: 20,
  fontWeight: FontWeight.w700,
  color: KColors.text,
);
const TextStyle _messageStyle = TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.4, color: KColors.textSecondary);

EdgeInsets _bodyPadding(BuildContext context) => kinoraTvLayout(context)
    ? const EdgeInsets.fromLTRB(56, 64, 56, 48)
    : EdgeInsets.fromLTRB(20, 28, 20, 24 + MediaQuery.viewInsetsOf(context).bottom);

/// Centred sheet title with an optional message below.
class KSheetTitle extends StatelessWidget {
  const KSheetTitle(this.title, {super.key, this.message});

  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      // The panel's header: left aligned, 40 / 800, the message quiet under it.
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 40,
                fontWeight: FontWeight.w800,
                height: 1.15,
                color: KColors.text,
              ),
            ),
          ),
          if (message != null && message!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                message!,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 22,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: KColors.textTertiary,
                ),
              ),
            ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, textAlign: TextAlign.center, style: _titleStyle),
        if (message != null && message!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(message!, textAlign: TextAlign.center, style: _messageStyle),
          ),
      ],
    );
  }
}

enum KCapsuleStyle { primary, destructive, plain }

/// Full-width 50 px capsule: white (primary), red (destructive) or a quiet
/// translucent one (plain, e.g. "Cancelar").
class KSheetCapsule extends StatefulWidget {
  const KSheetCapsule({
    super.key,
    required this.label,
    required this.onTap,
    this.style = KCapsuleStyle.primary,
    this.enabled = true,
    this.autofocus = false,
    this.focusNode,
  });

  final String label;
  final VoidCallback? onTap;
  final KCapsuleStyle style;
  final bool enabled;

  /// TV: take the D-pad when the panel opens.
  final bool autofocus;

  /// TV: the capsule's focus node, for a form that moves the D-pad onto it.
  final FocusNode? focusNode;

  @override
  State<KSheetCapsule> createState() => _KSheetCapsuleState();
}

class _KSheetCapsuleState extends State<KSheetCapsule> {
  bool _focused = false;

  String get label => widget.label;
  VoidCallback? get onTap => widget.onTap;
  KCapsuleStyle get style => widget.style;
  bool get enabled => widget.enabled;

  /// TV: a 76 px button, focusable; focused it is white with black text.
  Widget _buildTv(BuildContext context) {
    final (fill, fg) = switch (style) {
      KCapsuleStyle.primary => (const Color(0xFFFFFFFF), const Color(0xFF000000)),
      KCapsuleStyle.destructive => (KSettings.destructive, const Color(0xFFFFFFFF)),
      KCapsuleStyle.plain => (const Color(0x1FFFFFFF), KColors.text),
    };
    final lit = _focused && style != KCapsuleStyle.destructive;
    return KTvFocusable(
      autofocus: widget.autofocus,
      focusNode: widget.focusNode,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      semanticLabel: label,
      onSelect: enabled ? onTap : null,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Container(
          height: 76,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: lit ? const Color(0xFFFFFFFF) : fill,
            borderRadius: const BorderRadius.all(Radius.circular(16)),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: lit ? const Color(0xFF000000) : fg,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv(context);
    final (fill, fg) = switch (style) {
      KCapsuleStyle.primary => (const Color(0xFFFFFFFF), const Color(0xFF000000)),
      KCapsuleStyle.destructive => (KSettings.destructive, const Color(0xFFFFFFFF)),
      KCapsuleStyle.plain => (KSettings.sheetGroupFill, KColors.text),
    };
    return Semantics(
      button: true,
      enabled: enabled,
      child: Pressable(
        onTap: enabled ? onTap : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Container(
            height: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: fill, borderRadius: const BorderRadius.all(Radius.circular(25))),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Choice / checklist
// ---------------------------------------------------------------------------

/// One row of a choice or checklist sheet.
class KChoiceOption {
  const KChoiceOption({required this.title, this.subtitle, this.icon});

  final String title;
  final String? subtitle;
  final IconData? icon;
}

/// Persistent switch shown above the rows of a choice sheet.
class KChoiceToggle {
  const KChoiceToggle({required this.label, this.icon, required this.value, required this.onChanged});

  final String label;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool> onChanged;
}

/// Single-choice sheet: returns the picked index, or null when dismissed.
/// [selectedIndex] gets the white check mark and is scrolled into view.
Future<int?> showKChoiceSheet(
  BuildContext context, {
  required String title,
  required List<KChoiceOption> options,
  int selectedIndex = -1,
  KChoiceToggle? toggle,
}) {
  return _showSheet<int>(
    context,
    (sheetContext) => KChoiceSheetBody(
      title: title,
      options: options,
      selectedIndex: selectedIndex,
      toggle: toggle,
      onPick: (i) => _closeSheet<int>(sheetContext, i),
    ),
  );
}

/// Multi-choice sheet with a "Guardar" capsule. Returns the checked indices
/// (null when dismissed). [locked] rows show checked and dimmed.
Future<List<int>?> showKChecklistSheet(
  BuildContext context, {
  required String title,
  required List<KChoiceOption> options,
  required Set<int> checked,
  Set<int> locked = const {},
}) {
  return _showSheet<List<int>>(
    context,
    (sheetContext) => KChecklistSheetBody(
      title: title,
      options: options,
      checked: checked,
      locked: locked,
      onSave: (r) => _closeSheet<List<int>>(sheetContext, r),
    ),
  );
}

/// Above this many rows the list is built lazily in a fixed-height viewport.
const int _lazyThreshold = 14;
const double _estimatedRowHeight = 46;

/// Scrolling inset group of rows with hairlines. Small lists shrink-wrap;
/// long ones are lazy. The row at [focusIndex] is scrolled into view on open.
class _RowsGroup extends StatefulWidget {
  const _RowsGroup({required this.count, required this.rowBuilder, this.focusIndex = -1});

  final int count;
  final Widget Function(int index) rowBuilder;
  final int focusIndex;

  @override
  State<_RowsGroup> createState() => _RowsGroupState();
}

class _RowsGroupState extends State<_RowsGroup> {
  late final ScrollController _controller = ScrollController(
    initialScrollOffset: math.max(0, widget.focusIndex * _estimatedRowHeight - 2 * _estimatedRowHeight),
  );
  final GlobalKey _focusKey = GlobalKey();

  bool get _lazy => widget.count > _lazyThreshold;

  @override
  void initState() {
    super.initState();
    if (!_lazy && widget.focusIndex >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _focusKey.currentContext;
        if (ctx != null && ctx.mounted) Scrollable.ensureVisible(ctx, alignment: 0.5);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(KSettings.groupRadius));
    if (_lazy) {
      return Material(
        color: KSheetMenu.groupFill,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: ListView.separated(
          key: const ValueKey('kchoice-list'),
          controller: _controller,
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.zero,
          itemCount: widget.count,
          separatorBuilder: (_, _) => const ColoredBox(color: KSettings.separator, child: SizedBox(height: 1)),
          itemBuilder: (_, i) => widget.rowBuilder(i),
        ),
      );
    }
    return SingleChildScrollView(
      key: const ValueKey('kchoice-list'),
      physics: const ClampingScrollPhysics(),
      child: KSheetGroup(
        children: [
          for (var i = 0; i < widget.count; i++)
            KeyedSubtree(key: i == widget.focusIndex ? _focusKey : null, child: widget.rowBuilder(i)),
        ],
      ),
    );
  }
}

/// White, except on a focused TV row (which is white too): there it is black.
Widget _checkMark() => Builder(
  builder: (context) => AppIcon(
    Symbols.check_rounded,
    size: 22,
    weight: 600,
    color: KTvRowFocused.of(context) ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
  ),
);

Widget _choiceRow({
  required Key key,
  required KChoiceOption option,
  required bool selected,
  required VoidCallback? onTap,
  bool enabled = true,
  bool autofocus = false,
}) {
  return Semantics(
    selected: selected,
    child: KSettingsRow(
      key: key,
      autofocus: autofocus,
      icon: option.icon,
      title: Text(option.title),
      subtitle: option.subtitle == null ? null : Text(option.subtitle!, maxLines: 12),
      trailing: selected ? _checkMark() : null,
      enabled: enabled,
      onTap: onTap,
    ),
  );
}

/// Content of [showKChoiceSheet].
class KChoiceSheetBody extends StatefulWidget {
  const KChoiceSheetBody({
    super.key,
    required this.title,
    required this.options,
    this.selectedIndex = -1,
    this.toggle,
    required this.onPick,
  });

  final String title;
  final List<KChoiceOption> options;
  final int selectedIndex;
  final KChoiceToggle? toggle;
  final ValueChanged<int> onPick;

  @override
  State<KChoiceSheetBody> createState() => _KChoiceSheetBodyState();
}

class _KChoiceSheetBodyState extends State<KChoiceSheetBody> {
  late bool _toggle = widget.toggle?.value ?? false;

  @override
  Widget build(BuildContext context) {
    final toggle = widget.toggle;
    return Padding(
      padding: kinoraTvLayout(context)
          ? const EdgeInsets.fromLTRB(56, 64, 56, 48)
          : EdgeInsets.fromLTRB(16, 28, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSheetTitle(widget.title),
          const SizedBox(height: 18),
          if (toggle != null) ...[
            KSheetGroup(
              children: [
                KSettingsRow(
                  key: const ValueKey('kchoice-toggle'),
                  icon: toggle.icon,
                  title: Text(toggle.label),
                  trailing: KSettingsSwitch(value: _toggle, onChanged: _setToggle),
                  onTap: () => _setToggle(!_toggle),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Flexible(
            child: _RowsGroup(
              count: widget.options.length,
              focusIndex: widget.selectedIndex,
              rowBuilder: (i) => _choiceRow(
                key: ValueKey('kchoice-$i'),
                option: widget.options[i],
                selected: i == widget.selectedIndex,
                autofocus: i == (widget.selectedIndex < 0 ? 0 : widget.selectedIndex),
                onTap: () => widget.onPick(i),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _setToggle(bool value) {
    setState(() => _toggle = value);
    widget.toggle?.onChanged(value);
  }
}

/// Content of [showKChecklistSheet].
class KChecklistSheetBody extends StatefulWidget {
  const KChecklistSheetBody({
    super.key,
    required this.title,
    required this.options,
    required this.checked,
    this.locked = const {},
    required this.onSave,
  });

  final String title;
  final List<KChoiceOption> options;
  final Set<int> checked;
  final Set<int> locked;
  final ValueChanged<List<int>> onSave;

  @override
  State<KChecklistSheetBody> createState() => _KChecklistSheetBodyState();
}

class _KChecklistSheetBodyState extends State<KChecklistSheetBody> {
  late final Set<int> _current = {...widget.checked, ...widget.locked};

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: kinoraTvLayout(context)
          ? const EdgeInsets.fromLTRB(56, 64, 56, 48)
          : EdgeInsets.fromLTRB(16, 28, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSheetTitle(widget.title),
          const SizedBox(height: 18),
          Flexible(
            child: _RowsGroup(
              count: widget.options.length,
              rowBuilder: (i) => _choiceRow(
                key: ValueKey('kchoice-$i'),
                option: widget.options[i],
                selected: _current.contains(i),
                autofocus: i == 0,
                enabled: !widget.locked.contains(i),
                onTap: () => setState(() {
                  if (!_current.remove(i)) _current.add(i);
                }),
              ),
            ),
          ),
          const SizedBox(height: 16),
          KSheetCapsule(
            key: const ValueKey('kchoice-save'),
            label: t.common.save,
            onTap: () => widget.onSave([
              for (var i = 0; i < widget.options.length; i++)
                if (_current.contains(i)) i,
            ]),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Confirm
// ---------------------------------------------------------------------------

/// Action-sheet confirmation. Returns true on confirm, false on cancel or
/// dismissal.
Future<bool> showKConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmText,
  String? cancelText,
  bool destructive = false,
  String? warning,
}) async {
  final result = await _showSheet<bool>(
    context,
    (sheetContext) => KConfirmSheetBody(
      title: title,
      message: message,
      confirmText: confirmText,
      cancelText: cancelText,
      destructive: destructive,
      warning: warning,
      onConfirm: (_) => _closeSheet<bool>(sheetContext, true),
      onCancel: () => _closeSheet<bool>(sheetContext, false),
    ),
  );
  return result ?? false;
}

/// Confirmation with one opt-in switch (starts off). Returns null when
/// cancelled or dismissed, otherwise the switch value. The confirm capsule
/// turns red when [destructive] or once the switch is on.
Future<bool?> showKConfirmSwitchSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmText,
  required String switchTitle,
  String? switchSubtitle,
  bool destructive = false,
  Key? switchKey,
}) {
  return _showSheet<bool>(
    context,
    (sheetContext) => KConfirmSheetBody(
      title: title,
      message: message,
      confirmText: confirmText,
      destructive: destructive,
      switchTitle: switchTitle,
      switchSubtitle: switchSubtitle,
      switchKey: switchKey,
      onConfirm: (v) => _closeSheet<bool>(sheetContext, v),
      onCancel: () => _closeSheet<bool>(sheetContext),
    ),
  );
}

/// Content of [showKConfirmSheet] / [showKConfirmSwitchSheet]. [onConfirm]
/// receives the switch value (false without a switch).
class KConfirmSheetBody extends StatefulWidget {
  const KConfirmSheetBody({
    super.key,
    required this.title,
    required this.message,
    required this.confirmText,
    this.cancelText,
    this.destructive = false,
    this.warning,
    this.switchTitle,
    this.switchSubtitle,
    this.switchKey,
    required this.onConfirm,
    required this.onCancel,
  });

  final String title;
  final String message;
  final String confirmText;
  final String? cancelText;
  final bool destructive;
  final String? warning;
  final String? switchTitle;
  final String? switchSubtitle;
  final Key? switchKey;
  final ValueChanged<bool> onConfirm;
  final VoidCallback onCancel;

  @override
  State<KConfirmSheetBody> createState() => _KConfirmSheetBodyState();
}

class _KConfirmSheetBodyState extends State<KConfirmSheetBody> {
  bool _switch = false;

  @override
  Widget build(BuildContext context) {
    final red = widget.destructive || _switch;
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: _bodyPadding(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSheetTitle(widget.title, message: widget.message),
          if (widget.warning != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: KSettings.destructive.withValues(alpha: 0.16),
                borderRadius: const BorderRadius.all(Radius.circular(12)),
              ),
              child: Text(
                widget.warning!,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, height: 1.35, color: KSettings.destructive),
              ),
            ),
          ],
          if (widget.switchTitle != null) ...[
            const SizedBox(height: 18),
            KSheetGroup(
              children: [
                KSettingsRow(
                  key: widget.switchKey,
                  title: Text(widget.switchTitle!),
                  subtitle: widget.switchSubtitle == null ? null : Text(widget.switchSubtitle!, maxLines: 6),
                  trailing: KSettingsSwitch(value: _switch, onChanged: (v) => setState(() => _switch = v)),
                  onTap: () => setState(() => _switch = !_switch),
                ),
              ],
            ),
          ],
          const SizedBox(height: 22),
          KSheetCapsule(
            key: const ValueKey('kconfirm-confirm'),
            autofocus: true,
            label: widget.confirmText,
            style: red ? KCapsuleStyle.destructive : KCapsuleStyle.primary,
            onTap: () => widget.onConfirm(_switch),
          ),
          const SizedBox(height: 10),
          KSheetCapsule(
            key: const ValueKey('kconfirm-cancel'),
            label: widget.cancelText ?? t.common.cancel,
            style: KCapsuleStyle.plain,
            onTap: widget.onCancel,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Form (text / colour / regex inputs)
// ---------------------------------------------------------------------------

/// Group-styled rounded text fields for everything inside a form sheet.
ThemeData _formTheme(ThemeData base) {
  OutlineInputBorder border(Color? color) => OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(14)),
    borderSide: color == null ? BorderSide.none : BorderSide(color: color),
  );
  return base.copyWith(
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: KSettings.sheetGroupFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(null),
      enabledBorder: border(null),
      disabledBorder: border(null),
      focusedBorder: border(const Color(0x4DFFFFFF)),
      errorBorder: border(KSettings.destructive),
      focusedErrorBorder: border(KSettings.destructive),
      labelStyle: const TextStyle(fontFamily: 'Inter', color: KColors.textSecondary),
      hintStyle: const TextStyle(fontFamily: 'Inter', color: KColors.textTertiary),
      errorStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: KSettings.destructive),
      suffixStyle: const TextStyle(fontFamily: 'Inter', color: KColors.textSecondary),
    ),
  );
}

typedef KFormContentBuilder = Widget Function(BuildContext context, StateSetter setState, FocusNode saveFocusNode);
typedef KFormActionsBuilder = List<Widget> Function(BuildContext context, StateSetter setState);

/// Input sheet: [title], the fields from [contentBuilder] (rounded, filled
/// like a settings group; autofocus is up to the field), optional plain
/// action capsules and a "Guardar" capsule. Rises above the keyboard.
/// [onSave] returns whether to close; the sheet then completes with [result]
/// (null when dismissed).
Future<T?> showKFormSheet<T>(
  BuildContext context, {
  required String title,
  required KFormContentBuilder contentBuilder,
  required Future<bool> Function(BuildContext sheetContext) onSave,
  T? Function()? result,
  KFormActionsBuilder? actionsBuilder,
  String? saveLabel,
  VoidCallback? onDispose,
}) {
  return _showSheet<T>(
    context,
    (sheetContext) => KFormSheetBody(
      title: title,
      contentBuilder: contentBuilder,
      actionsBuilder: actionsBuilder,
      saveLabel: saveLabel,
      onDispose: onDispose,
      onSave: () async {
        if (await onSave(sheetContext) && sheetContext.mounted) {
          _closeSheet<T>(sheetContext, result?.call());
        }
      },
    ),
  );
}

/// Content of [showKFormSheet].
class KFormSheetBody extends StatefulWidget {
  const KFormSheetBody({
    super.key,
    required this.title,
    required this.contentBuilder,
    required this.onSave,
    this.actionsBuilder,
    this.saveLabel,
    this.onDispose,
  });

  final String title;
  final KFormContentBuilder contentBuilder;
  final Future<void> Function() onSave;
  final KFormActionsBuilder? actionsBuilder;
  final String? saveLabel;
  final VoidCallback? onDispose;

  @override
  State<KFormSheetBody> createState() => _KFormSheetBodyState();
}

class _KFormSheetBodyState extends State<KFormSheetBody> {
  final FocusNode _saveFocus = FocusNode(debugLabel: 'KFormSave');
  bool _saving = false;

  @override
  void dispose() {
    _saveFocus.dispose();
    widget.onDispose?.call();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    try {
      await widget.onSave();
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.actionsBuilder?.call(context, setState) ?? const <Widget>[];
    return Theme(
      data: _formTheme(Theme.of(context)),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: _bodyPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KSheetTitle(widget.title),
            const SizedBox(height: 18),
            widget.contentBuilder(context, setState, _saveFocus),
            const SizedBox(height: 20),
            KSheetCapsule(
              key: const ValueKey('kform-save'),
              label: widget.saveLabel ?? t.common.save,
              onTap: _save,
              focusNode: _saveFocus,
            ),
            for (final a in actions) ...[const SizedBox(height: 10), a],
          ],
        ),
      ),
    );
  }
}
