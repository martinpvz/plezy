import 'package:flutter/widgets.dart';

import '../loader.dart';
import '../tokens.dart';
import 'kinora_launch_reveal.dart';

/// The app's full-screen "getting ready" page: black, the K exactly where the
/// launch screen draws it, and the loader under it once the wait is noticeable
/// ([loaderDelay]). No text and no per-server check marks.
///
/// The cold start shows it, and on TV so do the two waits of a sign-in (after
/// the code is approved, and after the user is chosen), so every wait on the
/// way into the app is the same picture.
class KinoraLaunchLoading extends StatelessWidget {
  const KinoraLaunchLoading({super.key, this.loaderDelay = const Duration(milliseconds: 1200)});

  final Duration loaderDelay;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return ColoredBox(
      color: KColors.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const KinoraLaunchLogo(),
          Positioned(
            left: 24,
            right: 24,
            top: height / 2 + kLaunchLogoHeight / 2 + 56,
            child: LaunchDelayedFadeIn(
              delay: loaderDelay,
              child: const Center(child: KLoader(size: 20, color: KColors.textSecondary)),
            ),
          ),
        ],
      ),
    );
  }
}
