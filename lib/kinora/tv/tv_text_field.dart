import 'package:flutter/material.dart';

import '../../focus/focusable_text_field.dart';
import '../tokens.dart';
import 'tv_focus.dart';
import 'tv_tokens.dart';

/// The TV forms' text field: a filled 84 px row on the 1920 canvas with a white
/// ring while focused. Select opens the keyboard (the shared
/// `FocusableTextField` host does that on TV).
///
/// [label] is the placeholder. With a [validator] it is a form field, and its
/// message shows inside the box.
class KTvTextField extends StatelessWidget {
  const KTvTextField({
    super.key,
    required this.controller,
    required this.node,
    required this.label,
    this.onUp,
    this.onDown,
    this.onLeft,
    this.onRight,
    this.onSubmitted,
    this.onChanged,
    this.validator,
    this.action,
    this.keyboardType,
    this.minLines,
    this.maxLines = 1,
    this.obscure = false,
    this.enabled = true,
    this.autofocus = false,
    this.presentation = TvTextInputPresentation.platform,
    this.autoOpen = TvTextInputAutoOpenBehavior.automatic,
  });

  final TextEditingController controller;
  final FocusNode node;
  final String label;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final VoidCallback? onSubmitted;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;
  final TextInputAction? action;
  final TextInputType? keyboardType;
  final int? minLines;
  final int maxLines;
  final bool obscure;
  final bool enabled;
  final bool autofocus;
  final TvTextInputPresentation presentation;
  final TvTextInputAutoOpenBehavior autoOpen;

  static const TextStyle _style = TextStyle(
    fontFamily: 'Inter',
    fontSize: 28,
    fontWeight: FontWeight.w600,
    color: KColors.text,
  );

  InputDecoration get _decoration => InputDecoration(
    hintText: label,
    hintStyle: const TextStyle(
      fontFamily: 'Inter',
      fontSize: 24,
      fontWeight: FontWeight.w500,
      color: Color(0x8CFFFFFF),
    ),
    errorStyle: const TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, color: KTv.danger),
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    filled: false,
    isDense: true,
    contentPadding: EdgeInsets.zero,
  );

  Widget _field() {
    final submitted = onSubmitted == null ? null : (String _) => onSubmitted!();
    if (validator != null) {
      return FocusableTextFormField(
        controller: controller,
        focusNode: node,
        enabled: enabled,
        autofocus: autofocus,
        obscureText: obscure,
        keyboardType: keyboardType,
        textInputAction: action,
        autocorrect: false,
        enableSuggestions: false,
        minLines: minLines,
        maxLines: maxLines,
        tvTextInputPresentation: presentation,
        tvTextInputAutoOpenBehavior: autoOpen,
        onNavigateUp: onUp,
        onNavigateDown: onDown,
        onNavigateLeft: onLeft,
        onNavigateRight: onRight,
        onChanged: onChanged,
        onFieldSubmitted: submitted,
        validator: validator,
        style: _style,
        decoration: _decoration,
      );
    }
    return FocusableTextField(
      controller: controller,
      focusNode: node,
      enabled: enabled,
      autofocus: autofocus,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: action,
      autocorrect: false,
      enableSuggestions: false,
      minLines: minLines,
      maxLines: maxLines,
      tvTextInputPresentation: presentation,
      tvTextInputAutoOpenBehavior: autoOpen,
      onNavigateUp: onUp,
      onNavigateDown: onDown,
      onNavigateLeft: onLeft,
      onNavigateRight: onRight,
      onChanged: onChanged,
      onSubmitted: submitted,
      style: _style,
      decoration: _decoration,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: node,
      builder: (context, _) {
        final focused = node.hasFocus;
        return AnimatedScale(
          scale: focused ? 1.03 : 1,
          duration: KTvKeyRepeat.pick(KTv.focusDuration, KTvKeyRepeat.fastFocus),
          curve: KTvKeyRepeat.curve,
          child: Container(
            constraints: const BoxConstraints(minHeight: 84),
            decoration: BoxDecoration(
              color: const Color(0x1AFFFFFF),
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 4),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            alignment: Alignment.centerLeft,
            // Text selection needs a Material above it; the forms give one.
            child: _field(),
          ),
        );
      },
    );
  }
}
