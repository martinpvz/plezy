import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_browser_dialect.dart';
import '../motion.dart';
import '../settings/settings_style.dart';
import '../tokens.dart';
import 'welcome_view.dart';

enum KConnectBackend { plex, jellyfin }

/// "Connect your server" (docs/design/Conectar.dc.html): a glass Plex /
/// Jellyfin segmented control over the matching sign-in card. The cards are
/// supplied by the caller so they stay wired to the existing auth flows.
class KConnectView extends StatefulWidget {
  const KConnectView({
    super.key,
    required this.plex,
    required this.onJellyfin,
    required this.onEmby,
    this.onBack,
    this.error,
    this.extra,
  });

  /// Plex sign-in card (usually a `KPlexLinkCode`).
  final Widget plex;
  final VoidCallback onJellyfin;
  final VoidCallback onEmby;
  final VoidCallback? onBack;
  final String? error;

  /// Extra actions at the end (debug tools).
  final Widget? extra;

  @override
  State<KConnectView> createState() => _KConnectViewState();
}

class _KConnectViewState extends State<KConnectView> {
  KConnectBackend _backend = KConnectBackend.plex;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final error = widget.error;
    // Tablets: the form sits in the centred content column (0 on phones).
    final gutter = kinoraSettingsGutter(context);
    return ColoredBox(
      color: KColors.bg,
      child: ListView(
        padding: EdgeInsets.fromLTRB(20 + gutter, pad.top + 8, 20 + gutter, pad.bottom + 24),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: widget.onBack == null ? const SizedBox(height: 42) : KGlassBackButton(onPressed: widget.onBack),
          ),
          const SizedBox(height: 18),
          Text(t.welcome.connectTitle, style: KText.largeTitle.copyWith(fontSize: 32)),
          const SizedBox(height: 8),
          Text(t.welcome.connectSubtitle, style: KText.body.copyWith(fontSize: 16, color: KColors.textSecondary)),
          const SizedBox(height: 24),
          KSegmentedControl<KConnectBackend>(
            glass: true,
            height: 40,
            segments: const [
              KSegment(value: KConnectBackend.plex, label: Text('Plex')),
              KSegment(value: KConnectBackend.jellyfin, label: Text('Jellyfin')),
            ],
            selected: _backend,
            onChanged: (b) => setState(() => _backend = b),
          ),
          const SizedBox(height: 20),
          AnimatedSwitcher(
            duration: KMotion.d(context, KMotion.normal),
            switchInCurve: KMotion.easeOut,
            switchOutCurve: KMotion.easeOut,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
            child: _backend == KConnectBackend.plex
                ? KeyedSubtree(key: const ValueKey('plex'), child: widget.plex)
                : _JellyfinCard(key: const ValueKey('jellyfin'), onJellyfin: widget.onJellyfin, onEmby: widget.onEmby),
          ),
          if (error != null) ...[
            const SizedBox(height: 16),
            Text(
              error,
              textAlign: TextAlign.center,
              style: KText.callout.copyWith(color: const Color(0xFFFF6961)),
            ),
          ],
          const SizedBox(height: 24),
          Text(
            t.welcome.privacyNote,
            textAlign: TextAlign.center,
            style: KText.caption.copyWith(fontSize: 12.5, height: 1.4),
          ),
          if (widget.extra != null) ...[const SizedBox(height: 12), widget.extra!],
        ],
      ),
    );
  }
}

class _JellyfinCard extends StatelessWidget {
  const _JellyfinCard({super.key, required this.onJellyfin, required this.onEmby});

  final VoidCallback onJellyfin;
  final VoidCallback onEmby;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
          decoration: BoxDecoration(
            color: KSettings.groupFill,
            borderRadius: BorderRadius.circular(26),
            border: const Border(top: BorderSide(color: Color(0x14FFFFFF))),
          ),
          child: Column(
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgPicture.asset(
                    'assets/kinora/brands/jellyfin.svg',
                    height: 26,
                    colorFilter: const ColorFilter.mode(KColors.text, BlendMode.srcIn),
                  ),
                  const SizedBox(width: 10),
                  Text(t.welcome.jellyfinCardTitle, style: KText.title.copyWith(fontSize: 20)),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                t.welcome.jellyfinInstructions,
                textAlign: TextAlign.center,
                style: KText.body.copyWith(fontSize: 15, color: KColors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        KPrimaryButton(
          label: t.auth.connectToMediaBrowser(product: MediaBrowserDialect.jellyfin.productName),
          onPressed: onJellyfin,
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: onEmby,
            style: TextButton.styleFrom(foregroundColor: KColors.textSecondary),
            child: Text(
              t.auth.connectToMediaBrowser(product: MediaBrowserDialect.emby.productName),
              style: KText.callout,
            ),
          ),
        ),
      ],
    );
  }
}
