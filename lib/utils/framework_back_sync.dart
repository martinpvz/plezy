import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Tells Android whether Flutter handles the back gesture, only when that
/// changes.
///
/// The framework's default handler sends `SystemNavigator.setFrameworkHandlesBack`
/// on every [NavigationNotification]: one per navigator for each history
/// change, and one each time a `PopScope` mounts, unmounts or flips. Opening a
/// page with a few of them is a burst of identical platform messages, each
/// decoded and answered on Android's main thread (which is also Flutter's UI
/// thread). The value itself rarely changes: it is true from the moment
/// anything can be popped.
abstract final class FrameworkBackSync {
  static bool? _sent;

  /// For `MaterialApp.onNavigationNotification`.
  static bool onNavigationNotification(NavigationNotification notification) {
    switch (WidgetsBinding.instance.lifecycleState) {
      case null:
      case AppLifecycleState.detached:
        // Not attached to an activity: nothing to tell (as the framework).
        return true;
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        final handles = notification.canHandlePop;
        if (_sent == handles) return true;
        _sent = handles;
        unawaited(SystemNavigator.setFrameworkHandlesBack(handles));
        return true;
    }
  }

  /// Forgets what was sent, so the next notification goes through. Call when
  /// the app comes back: the activity may be a new one.
  static void invalidate() => _sent = null;

  @visibleForTesting
  static bool? get debugSent => _sent;
}
