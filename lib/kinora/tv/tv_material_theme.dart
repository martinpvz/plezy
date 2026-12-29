import 'package:flutter/material.dart';

import '../settings/choice_sheets.dart';
import 'tv_tokens.dart';

/// How much larger Material text is drawn on a TV page: the screens wrote it
/// for a phone or a desk, and on the 1920 canvas 14 px cannot be read.
const double _textFactor = 1.75;

/// The theme under a settings page drawn on the TV canvas, for what on it is
/// still plain Material (tiles, fields, buttons): 10-foot sizes.
ThemeData kTvMaterialTheme(BuildContext context) {
  final base = Theme.of(context);
  final form = kinoraFormTheme(context);
  final scaled = base.textTheme.apply(fontSizeFactor: _textFactor);
  // Nothing under the smallest size that is read from the sofa.
  final text = scaled.copyWith(
    bodySmall: scaled.bodySmall?.copyWith(fontSize: KTv.textSmall),
    labelMedium: scaled.labelMedium?.copyWith(fontSize: KTv.textSmall),
    labelSmall: scaled.labelSmall?.copyWith(fontSize: KTv.textSmall),
  );
  final button = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(120, 64)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 32)),
    textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Inter', fontSize: 26, fontWeight: FontWeight.w600)),
    iconSize: const WidgetStatePropertyAll(32),
  );
  return base.copyWith(
    textTheme: text,
    iconTheme: base.iconTheme.copyWith(size: 32),
    inputDecorationTheme: form.inputDecorationTheme.copyWith(
      // Material draws the label over the field at three quarters of its size.
      floatingLabelStyle: (form.inputDecorationTheme.floatingLabelStyle ?? const TextStyle()).copyWith(
        fontSize: KTv.textSmall / 0.75,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: button.merge(base.filledButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button.merge(base.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: button.merge(base.textButtonTheme.style)),
  );
}
