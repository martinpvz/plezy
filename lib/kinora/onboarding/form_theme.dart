import 'package:flutter/material.dart';

import '../tokens.dart';

/// Phone sign-in form look (docs/design/Conectar.dc.html, Jellyfin tab):
/// dark filled fields with no outline at rest, a hairline white focus ring,
/// a white capsule primary button and a glassy outlined secondary.
ThemeData kinoraFormTheme(ThemeData base) {
  const fieldFill = Color(0xFF1C1C1E);
  const radius = BorderRadius.all(Radius.circular(14));
  const stadium = StadiumBorder();
  final scheme = base.colorScheme.copyWith(
    primary: KColors.text,
    onPrimary: const Color(0xFF000000),
    surface: KColors.bg,
    onSurface: KColors.text,
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: KColors.bg,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: KColors.text,
      selectionColor: Color(0x55FFFFFF),
      selectionHandleColor: KColors.text,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: fieldFill,
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      disabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: Color(0x99FFFFFF)),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: Color(0xFFFF6961)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: Color(0xFFFF6961)),
      ),
      labelStyle: TextStyle(fontFamily: 'Inter', color: KColors.textTertiary),
      floatingLabelStyle: TextStyle(fontFamily: 'Inter', color: KColors.textSecondary),
      hintStyle: TextStyle(fontFamily: 'Inter', color: Color(0x59FFFFFF)),
      helperStyle: TextStyle(fontFamily: 'Inter', color: KColors.textTertiary),
      prefixIconColor: KColors.textTertiary,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xF5FFFFFF),
        foregroundColor: const Color(0xFF000000),
        disabledBackgroundColor: const Color(0x33FFFFFF),
        disabledForegroundColor: const Color(0x80000000),
        minimumSize: const Size.fromHeight(52),
        shape: stadium,
        textStyle: KText.button.copyWith(fontSize: 17),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: KColors.text,
        backgroundColor: const Color(0x14FFFFFF),
        side: const BorderSide(color: KColors.glassBorder),
        minimumSize: const Size.fromHeight(48),
        shape: stadium,
        textStyle: KText.button,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: KColors.textSecondary, textStyle: KText.callout),
    ),
  );
}

/// Wraps a sign-in form subtree in [kinoraFormTheme].
class KinoraFormTheme extends StatelessWidget {
  const KinoraFormTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(data: kinoraFormTheme(Theme.of(context)), child: child);
}
