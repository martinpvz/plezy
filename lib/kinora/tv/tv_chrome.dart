import 'package:flutter/foundation.dart';

/// What the TV top bar and the TV Home tell each other, without either owning
/// the other (the shell builds the bar, the Discover screen builds the Home).
///
/// Two flags, both plain notifiers, set from focus changes only:
///  * [barFocused]: the D-pad is on the top bar. The bar grows and the Home's
///    hero swaps its buttons for tags.
///  * [barAway]: the D-pad is in the Home's rows (the page scrolled under an
///    info header). The bar slides out of the way; only the logo stays.
abstract final class KTvChrome {
  static final ValueNotifier<bool> barFocused = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> barAway = ValueNotifier<bool>(false);

  /// Back to the resting state (tests, and a page that goes away).
  static void reset() {
    barFocused.value = false;
    barAway.value = false;
  }

  /// Clear one flag once the current frame is done: a widget that is being
  /// disposed must not notify listeners that are rebuilding in the same frame.
  static void clearBarFocusedSoon() => Future<void>.microtask(() => barFocused.value = false);

  static void clearBarAwaySoon() => Future<void>.microtask(() => barAway.value = false);
}
