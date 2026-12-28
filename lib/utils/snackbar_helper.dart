import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../kinora/phone_layout.dart';
import '../kinora/tokens.dart';
import '../kinora/tv/tv_layout.dart';
import '../kinora/tv/tv_toast.dart';
import '../navigation/profile_navigation_scope.dart';
import 'layout_constants.dart';
import 'platform_detector.dart';

/// Global key for the root ScaffoldMessenger, allowing snackbars to survive navigation.
final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Types of snackbars available in the app
enum SnackBarType { info, success, error }

const double _kDesktopSnackBarMaxWidth = 480.0;
const double _kDesktopSnackBarHorizontalInset = 16.0;
const double _kKinoraToastMaxWidth = 420.0;
const Color _kKinoraToastFill = Color(0xFF2C2C2E);
const EdgeInsets _kDismissibleSnackBarPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 14);

/// Utility functions for showing snackbars throughout the application

SnackBar _buildSnackBar(
  BuildContext context,
  ScaffoldMessengerState messenger, {
  required Widget content,
  required Color? backgroundColor,
  required Duration duration,
  bool? dismissible,
}) {
  if (kinoraTvLayout(context)) {
    return buildKTvToast(context, content: content, icon: kTvToastIcon(backgroundColor), duration: duration);
  }
  if (kinoraPhoneLayout(context)) {
    return _buildKinoraSnackBar(
      context,
      messenger,
      content: content,
      backgroundColor: backgroundColor,
      duration: duration,
      dismissible: dismissible,
    );
  }
  final isDesktop = PlatformDetector.isDesktopOS();
  final tapToDismiss = dismissible ?? isDesktop;
  final body = tapToDismiss
      ? MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => messenger.hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss),
            child: Padding(padding: _kDismissibleSnackBarPadding, child: content),
          ),
        )
      : content;

  return SnackBar(
    content: body,
    backgroundColor: backgroundColor,
    duration: duration,
    behavior: isDesktop ? SnackBarBehavior.floating : null,
    width: isDesktop ? _desktopSnackBarWidth(context) : null,
    padding: tapToDismiss ? EdgeInsets.zero : null,
  );
}

/// The TV toast spans most of the screen's height to sit at the top, so it
/// appears without the bar's slide and fade.
AnimationStyle? _snackBarAnimation(BuildContext context) => kinoraTvLayout(context) ? AnimationStyle.noAnimation : null;

/// Phone, tablet and desktop toast: a dark pill with a hairline border, white
/// Inter 14/500 and a 20 px status icon (green and red blocks become check and
/// error glyphs). `behavior` is set explicitly because `width` asserts without
/// it; tablets and desktops cap the width so it does not span the screen.
SnackBar _buildKinoraSnackBar(
  BuildContext context,
  ScaffoldMessengerState messenger, {
  required Widget content,
  required Color? backgroundColor,
  required Duration duration,
  bool? dismissible,
}) {
  final IconData? icon = backgroundColor == Colors.red
      ? Symbols.error_rounded
      : backgroundColor == Colors.green
      ? Symbols.check_circle_rounded
      : null;
  final windowWidth = MediaQuery.maybeSizeOf(context)?.width ?? 0;
  final inset = SnackBarTheme.of(context).insetPadding;
  final horizontalInset = inset == null ? _kDesktopSnackBarHorizontalInset * 2 : inset.left + inset.right;
  final capped = windowWidth - horizontalInset > _kKinoraToastMaxWidth;
  final tapToDismiss = dismissible ?? PlatformDetector.isDesktopOS();
  Widget body = Row(
    children: [
      if (icon != null) ...[Icon(icon, size: 20, fill: 1, color: KColors.text), const SizedBox(width: 10)],
      Expanded(
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w500, color: KColors.text),
          child: content,
        ),
      ),
    ],
  );
  if (tapToDismiss) {
    body = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => messenger.hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss),
        child: body,
      ),
    );
  }
  return SnackBar(
    content: body,
    backgroundColor: _kKinoraToastFill,
    duration: duration,
    behavior: SnackBarBehavior.floating,
    width: capped ? _kKinoraToastMaxWidth : null,
    elevation: 0,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(24)),
      side: BorderSide(color: KColors.glassBorder),
    ),
  );
}

double _desktopSnackBarWidth(BuildContext context) {
  final windowWidth = MediaQuery.maybeSizeOf(context)?.width;
  if (windowWidth == null) return _kDesktopSnackBarMaxWidth;

  final insetPadding = SnackBarTheme.of(context).insetPadding;
  final horizontalInset = insetPadding == null
      ? _kDesktopSnackBarHorizontalInset * 2
      : insetPadding.left + insetPadding.right;
  final availableWidth = windowWidth - horizontalInset;
  final width = availableWidth > 0 ? availableWidth : windowWidth;
  return width < _kDesktopSnackBarMaxWidth ? width : _kDesktopSnackBarMaxWidth;
}

(Color?, Duration) _snackBarStyle(SnackBarType type) => switch (type) {
  SnackBarType.info => (null, AppDurations.snackBarDefault),
  SnackBarType.success => (Colors.green, AppDurations.snackBarDefault),
  SnackBarType.error => (Colors.red, AppDurations.snackBarLong),
};

/// [showSnackBar] on an already captured messenger, for code that outlives its
/// BuildContext (a popped screen).
void showSnackBarOn(
  ScaffoldMessengerState messenger,
  String message, {
  SnackBarType type = SnackBarType.info,
  Duration? duration,
}) {
  final (backgroundColor, defaultDuration) = _snackBarStyle(type);
  messenger.showSnackBar(
    _buildSnackBar(
      messenger.context,
      messenger,
      content: Text(message),
      backgroundColor: backgroundColor,
      duration: duration ?? defaultDuration,
    ),
    snackBarAnimationStyle: _snackBarAnimation(messenger.context),
  );
}

void showSnackBar(
  BuildContext context,
  String message, {
  SnackBarType type = SnackBarType.info,
  Duration? duration,
  bool? dismissible,
}) {
  if (!context.mounted) return;

  final (backgroundColor, defaultDuration) = _snackBarStyle(type);
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    _buildSnackBar(
      context,
      messenger,
      content: Text(message),
      backgroundColor: backgroundColor,
      duration: duration ?? defaultDuration,
      dismissible: dismissible,
    ),
    snackBarAnimationStyle: _snackBarAnimation(context),
  );
}

void showAppSnackBar(BuildContext context, String message, {Duration? duration}) {
  showSnackBar(context, message, type: SnackBarType.info, duration: duration);
}

void showErrorSnackBar(BuildContext context, String message) {
  showSnackBar(context, message, type: SnackBarType.error);
}

/// Shows an error snackbar using the root ScaffoldMessenger (survives navigation).
void showGlobalErrorSnackBar(String message) {
  final messenger = rootScaffoldMessengerKey.currentState;
  if (messenger == null) return;
  messenger.showSnackBar(
    _buildSnackBar(
      messenger.context,
      messenger,
      content: Text(message),
      backgroundColor: Colors.red,
      duration: AppDurations.snackBarLong,
    ),
    snackBarAnimationStyle: _snackBarAnimation(messenger.context),
  );
}

/// Shows an info snackbar through the main-screen messenger when available
/// (so it floats above the mobile NavigationBar), falling back to the root
/// messenger when the main screen is not mounted.
void showMainSnackBar(String message, {Duration duration = AppDurations.snackBarDefault}) {
  final messenger = profileNavigationRegistry.mainScaffoldMessenger ?? rootScaffoldMessengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      _buildSnackBar(messenger.context, messenger, content: Text(message), backgroundColor: null, duration: duration),
      snackBarAnimationStyle: _snackBarAnimation(messenger.context),
    );
}

void showSuccessSnackBar(BuildContext context, String message) {
  showSnackBar(context, message, type: SnackBarType.success);
}
