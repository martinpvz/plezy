import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_backend.dart';
import '../../widgets/app_icon.dart';
import '../motion.dart';
import '../settings/settings_style.dart';
import '../tokens.dart';
import 'welcome_view.dart';

/// One server listed on [KServersFoundScreen].
class KFoundServer {
  const KFoundServer({required this.name, required this.backend, this.meta});
  final String name;
  final MediaBackend backend;
  final String? meta;
}

/// "Your servers" (docs/design/Servidor.dc.html): the servers the new account
/// gave us, each with its brand mark and a white check, then "Continue".
/// Sign-in already connected every listed server; this is the confirmation
/// step, so it pops with `true` on Continue.
class KServersFoundScreen extends StatelessWidget {
  const KServersFoundScreen({super.key, required this.servers});

  final List<KFoundServer> servers;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final gutter = kinoraSettingsGutter(context);
    return Scaffold(
      backgroundColor: KColors.bg,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(20 + gutter, pad.top + 8, 20 + gutter, 24),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Navigator.of(context).canPop()
                      ? KGlassBackButton(onPressed: () => Navigator.of(context).maybePop(true))
                      : const SizedBox(height: 42),
                ),
                const SizedBox(height: 18),
                Text(t.welcome.chooseServerTitle, style: KText.largeTitle.copyWith(fontSize: 32)),
                const SizedBox(height: 8),
                Text(
                  t.welcome.chooseServerSubtitle,
                  style: KText.body.copyWith(fontSize: 16, color: KColors.textSecondary),
                ),
                const SizedBox(height: 24),
                KSettingsGroupBox(
                  margin: EdgeInsets.zero,
                  children: [for (var i = 0; i < servers.length; i++) _ServerRow(server: servers[i], index: i)],
                ),
                const SizedBox(height: 14),
                Text(
                  t.welcome.addMoreLater,
                  textAlign: TextAlign.center,
                  style: KText.caption.copyWith(fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20 + gutter, 8, 20 + gutter, pad.bottom + 20),
            child: KPrimaryButton(label: t.welcome.continueButton, onPressed: () => Navigator.of(context).pop(true)),
          ),
        ],
      ),
    );
  }
}

class _ServerRow extends StatelessWidget {
  const _ServerRow({required this.server, required this.index});
  final KFoundServer server;
  final int index;

  @override
  Widget build(BuildContext context) {
    final asset = switch (server.backend) {
      MediaBackend.plex => 'assets/kinora/brands/plex.svg',
      _ => 'assets/kinora/brands/jellyfin.svg',
    };
    final meta = server.meta;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: KMotion.d(context, Duration(milliseconds: 360 + index * 70)),
      curve: KMotion.easeOut,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, (1 - v) * 10), child: child),
      ),
      child: KSettingsRow(
        leading: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0x14FFFFFF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: KColors.glassBorder),
          ),
          child: SvgPicture.asset(
            asset,
            width: 26,
            height: 18,
            colorFilter: const ColorFilter.mode(KColors.text, BlendMode.srcIn),
          ),
        ),
        title: Text(server.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: meta == null ? null : Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: ExcludeSemantics(
          child: Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(color: KColors.text, shape: BoxShape.circle),
            child: const AppIcon(Symbols.check_rounded, size: 18, fill: 1, color: Color(0xFF000000)),
          ),
        ),
      ),
    );
  }
}
