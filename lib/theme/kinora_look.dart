import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../kinora/phone_layout.dart' show isKinoraDesktopApp;
import '../utils/platform_detector.dart';

/// Whether the Kinora look applies: Android/iOS handsets and tablets and the
/// Kinora desktop app ([isKinoraDesktopApp]), never TV (Android TV, Apple TV
/// or forced TV layout).
///
/// Decided from the real OS rather than [defaultTargetPlatform], so a desktop
/// debug run that overrides the target platform (and the test host) keeps
/// Plezy's look.
bool get isKinoraPhoneLook =>
    debugKinoraPhoneLookOverride ??
    (((Platform.isAndroid || Platform.isIOS) && !PlatformDetector.isTV()) || isKinoraDesktopApp);

/// Test-only override for [isKinoraPhoneLook].
@visibleForTesting
bool? debugKinoraPhoneLookOverride;

/// Whether the Kinora phone design (and its fixed palette) applies, for code
/// that has no BuildContext (theme palette resolution): [isKinoraPhoneLook] on
/// a handset or a tablet alike (the same set of devices as `kinoraPhoneLayout`;
/// size does not matter). Automotive head units keep Plezy's look.
bool get isKinoraPhoneDevice {
  final override = debugKinoraPhoneDeviceOverride;
  if (override != null) return override;
  return isKinoraPhoneLook && !PlatformDetector.isAutomotive();
}

/// Test-only override for [isKinoraPhoneDevice].
@visibleForTesting
bool? debugKinoraPhoneDeviceOverride;

/// Font families the Kinora look draws with: Inter, with the bundled Go Noto
/// families as fallback for scripts Inter lacks (CJK, Hangul…).
const kinoraFontFamily = 'Inter';
const kinoraFontFamilyFallback = ['Go Noto Current', 'Go Noto Current Hangul'];
