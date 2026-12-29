import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_text_field.dart';
import '../../../i18n/strings.g.dart';
import '../../../widgets/app_icon.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_text_field.dart';
import '../tv_tokens.dart';
import 'tv_form_page.dart';

/// "New profile" on TV: name, optional PIN, Continue, Cancel. The screen keeps
/// the state and the saving.
class KTvAddProfile extends StatefulWidget {
  const KTvAddProfile({
    super.key,
    required this.controller,
    required this.nameFocus,
    required this.pinFocus,
    required this.continueFocus,
    required this.cancelFocus,
    required this.hasPin,
    required this.canContinue,
    required this.onNameChanged,
    required this.onSetPin,
    required this.onClearPin,
    required this.onContinue,
    required this.onCancel,
  });

  final TextEditingController controller;
  final FocusNode nameFocus;

  /// "Set PIN", and "Change PIN" once there is one.
  final FocusNode pinFocus;
  final FocusNode continueFocus;
  final FocusNode cancelFocus;
  final bool hasPin;
  final bool canContinue;
  final VoidCallback onNameChanged;
  final VoidCallback onSetPin;
  final VoidCallback onClearPin;
  final VoidCallback onContinue;
  final VoidCallback onCancel;

  @override
  State<KTvAddProfile> createState() => _KTvAddProfileState();
}

class _KTvAddProfileState extends State<KTvAddProfile> {
  final _grid = KTvFormGrid();
  final _removeFocus = FocusNode(debugLabel: 'AddLocalProfile:RemovePin');

  @override
  void didUpdateWidget(KTvAddProfile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // "Remove PIN" leaves the page with the PIN: back to "Set PIN".
    if (oldWidget.hasPin && !widget.hasPin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.pinFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _grid.dispose();
    _removeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _grid
      ..rows = [
        [widget.nameFocus],
        [widget.pinFocus, if (widget.hasPin) _removeFocus],
        [widget.continueFocus],
        [widget.cancelFocus],
      ]
      ..fields = {widget.nameFocus};
    return KTvFormPage(
      grid: _grid,
      title: t.profiles.newProfile,
      child: KTvFormCard(
        children: [
          Text(t.profiles.profileNameLabel, style: kTvFormLabel),
          const SizedBox(height: 16),
          KTvTextField(
            controller: widget.controller,
            node: widget.nameFocus,
            label: t.profiles.profileNameHint,
            autofocus: true,
            action: TextInputAction.done,
            presentation: TvTextInputPresentation.automatic,
            onChanged: (_) => widget.onNameChanged(),
            onUp: () => _grid.up(widget.nameFocus),
            onDown: () => _grid.down(widget.nameFocus),
            onLeft: () => _grid.left(widget.nameFocus),
            onRight: () {},
          ),
          const SizedBox(height: 40),
          Text(t.profiles.pinProtectionOptional, style: kTvFormLabel),
          const SizedBox(height: 8),
          Text(t.profiles.pinExplain, style: kTvFormNote),
          const SizedBox(height: 24),
          if (!widget.hasPin)
            Align(
              alignment: Alignment.centerLeft,
              child: KTvButton(
                focusNode: widget.pinFocus,
                icon: Symbols.lock_rounded,
                label: t.profiles.setPin,
                onSelect: widget.onSetPin,
              ),
            )
          else ...[
            Row(
              children: [
                const AppIcon(Symbols.lock_rounded, fill: 1, size: 28, color: KColors.text),
                const SizedBox(width: 12),
                Expanded(child: Text(t.profiles.pinSet, style: kTvFormLabel)),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: KTv.buttonGap,
              runSpacing: KTv.buttonGap,
              children: [
                KTvButton(focusNode: widget.pinFocus, label: t.profiles.changePin, onSelect: widget.onSetPin),
                KTvButton(focusNode: _removeFocus, label: t.profiles.removePin, onSelect: widget.onClearPin),
              ],
            ),
          ],
          const SizedBox(height: 48),
          Opacity(
            opacity: widget.canContinue ? 1 : 0.4,
            child: KTvButton(
              focusNode: widget.continueFocus,
              primary: true,
              expand: true,
              label: t.profiles.continueButton,
              onSelect: widget.onContinue,
            ),
          ),
          const SizedBox(height: KTv.buttonGap),
          KTvButton(focusNode: widget.cancelFocus, expand: true, label: t.common.cancel, onSelect: widget.onCancel),
        ],
      ),
    );
  }
}
