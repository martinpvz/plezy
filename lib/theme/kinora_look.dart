import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../utils/layout_constants.dart';
import '../utils/platform_detector.dart';

/// Whether the Kinora phone look applies: Android/iOS handsets and tablets,
/// never TV (Android TV, Apple TV or forced TV layout) and never desktop.
///
/// Decided from the real OS rather than [defaultTargetPlatform], so a desktop
/// debug run that overrides the target platform (and the test host) keeps
/// Plezy's look.
bool get isKinoraPhoneLook =>
    debugKinoraPhoneLookOverride ?? ((Platform.isAndroid || Platform.isIOS) && !PlatformDetector.isTV());

/// Test-only override for [isKinoraPhoneLook].
@visibleForTesting
bool? debugKinoraPhoneLookOverride;

/// Whether this is a handset running the Kinora look ([isKinoraPhoneLook] with
/// a shortest side under the phone breakpoint, the same test as
/// `kinoraPhoneLayout`), for code that has no BuildContext (theme palette
/// resolution). Tablets keep every theme choice.
bool get isKinoraPhoneDevice {
  final override = debugKinoraPhoneDeviceOverride;
  if (override != null) return override;
  if (!isKinoraPhoneLook) return false;
  final view = PlatformDispatcher.instance.views.firstOrNull;
  if (view == null) return false;
  return view.physicalSize.shortestSide / view.devicePixelRatio < ScreenBreakpoints.mobile;
}

/// Test-only override for [isKinoraPhoneDevice].
@visibleForTesting
bool? debugKinoraPhoneDeviceOverride;

/// Font families the Kinora look draws with: Inter, with the bundled Go Noto
/// families as fallback for scripts Inter lacks (CJK, Hangul…).
const kinoraFontFamily = 'Inter';
const kinoraFontFamilyFallback = ['Go Noto Current', 'Go Noto Current Hangul'];
