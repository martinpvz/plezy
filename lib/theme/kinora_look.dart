import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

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

/// Font families the Kinora look draws with: Inter, with the bundled Go Noto
/// families as fallback for scripts Inter lacks (CJK, Hangul…).
const kinoraFontFamily = 'Inter';
const kinoraFontFamilyFallback = ['Go Noto Current', 'Go Noto Current Hangul'];
