import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../i18n/strings.g.dart';
import '../motion.dart';
import '../pressable.dart';
import '../settings/settings_style.dart';
import '../splash/kinora_logo.dart';
import '../tokens.dart';
import 'poster_wall.dart';

/// First-run welcome (docs/design/Bienvenida.dc.html): a slowly drifting,
/// tilted wall of trending posters ([KPosterWall], from the bundled TMDB list)
/// behind the logo, tagline and "Get started". The bottom fade is a plain
/// gradient scrim, never a blur, so the drifting wall stays cheap.
class KWelcomeView extends StatelessWidget {
  const KWelcomeView({super.key, required this.onStart, this.footer});

  final VoidCallback onStart;

  /// Extra content under the brand marks (errors, debug actions).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final gutter = kinoraSettingsGutter(context);
    return ColoredBox(
      color: KColors.bg,
      child: Stack(
        children: [
          const Positioned.fill(child: RepaintBoundary(child: KPosterWall())),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x33000000), Color(0x00000000), Color(0xCC000000), Color(0xFF000000)],
                    stops: [0, 0.25, 0.55, 0.72],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24 + gutter,
            right: 24 + gutter,
            bottom: bottom + 24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const KinoraLogo(height: 44),
                      const SizedBox(width: 12),
                      Text('Kinora', style: KText.largeTitle.copyWith(fontSize: 40, letterSpacing: -1, height: 1)),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  t.welcome.tagline,
                  textAlign: TextAlign.center,
                  style: KText.title.copyWith(fontSize: 22, height: 1.25),
                ),
                const SizedBox(height: 12),
                Text(
                  t.welcome.subtitle,
                  textAlign: TextAlign.center,
                  style: KText.body.copyWith(fontSize: 15, color: const Color(0x99FFFFFF)),
                ),
                const SizedBox(height: 30),
                KPrimaryButton(label: t.welcome.getStarted, onPressed: onStart),
                const SizedBox(height: 22),
                const KWorksWith(),
                if (footer != null) ...[const SizedBox(height: 12), footer!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// White capsule primary button with black text (Kinora's main action).
class KPrimaryButton extends StatelessWidget {
  const KPrimaryButton({super.key, required this.label, required this.onPressed, this.height = 52});

  final String label;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Pressable(
        onTap: onPressed,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.4,
          duration: KMotion.fast,
          child: Container(
            height: height,
            width: double.infinity,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xF5FFFFFF),
              borderRadius: BorderRadius.circular(height / 2),
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6))],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
                style: KText.button.copyWith(fontSize: 17, color: const Color(0xFF000000)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Works with" + Plex and Jellyfin marks.
class KWorksWith extends StatelessWidget {
  const KWorksWith({super.key});

  @override
  Widget build(BuildContext context) {
    const mark = ColorFilter.mode(Color(0xD9FFFFFF), BlendMode.srcIn);
    final label = KText.caption.copyWith(fontSize: 13, color: KColors.textTertiary);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t.welcome.worksWith, style: label),
          const SizedBox(width: 12),
          SvgPicture.asset('assets/kinora/brands/plex.svg', height: 20, colorFilter: mark, semanticsLabel: 'Plex'),
          const SizedBox(width: 12),
          SvgPicture.asset('assets/kinora/brands/jellyfin.svg', height: 14, colorFilter: mark),
          const SizedBox(width: 5),
          Text(
            'Jellyfin',
            style: label.copyWith(color: const Color(0xD9FFFFFF), fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
