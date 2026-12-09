import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';

import '../../utils/platform_detector.dart';

/// Whether the Kinora TV look applies: Android TV and Fire TV (the same APK
/// as the phone). Decided from the real OS, so a desktop run that forces the
/// TV layout, tvOS and the test host keep Plezy's TV UI.
bool get isKinoraTvLook =>
    debugKinoraTvLookOverride ?? (Platform.isAndroid && PlatformDetector.isTV() && !PlatformDetector.isAppleTV());

/// Test-only override for [isKinoraTvLook] (tests run on the Linux host, where
/// the real answer is always false).
@visibleForTesting
bool? debugKinoraTvLookOverride;

/// THE test for "this is a TV, use the Kinora TV design". Every screen and the
/// shell ask this one function, the TV twin of `kinoraPhoneLayout`, so a
/// device never mixes Kinora and Plezy layouts.
///
/// TV-only: never true on a phone, tablet, desktop or car head unit, and the
/// phone gate ([kinoraPhoneLayout]) is never true on a TV.
bool kinoraTvLayout(BuildContext context) => isKinoraTvLook && PlatformDetector.isTV();
