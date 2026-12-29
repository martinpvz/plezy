import 'package:flutter/material.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../kinora/settings/settings_style.dart';
import '../../kinora/tv/tv_layout.dart';
import '../../kinora/splash/kinora_logo.dart';
import '../../widgets/focused_scroll_scaffold.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/settings_section.dart';
import '../../i18n/strings.g.dart';
import '../../theme/mono_tokens.dart';
import '../../services/settings_service.dart';
import '../../utils/app_version.dart';
import 'licenses_screen.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static final Future<AppVersion> _appVersionFuture = AppVersion.current();

  /// Taps on the version line in a row; seven toggle the frame-time overlay.
  static int _versionTaps = 0;
  static DateTime _lastVersionTap = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<void> _onVersionTap(BuildContext context) async {
    final now = DateTime.now();
    if (now.difference(_lastVersionTap) > const Duration(seconds: 2)) _versionTaps = 0;
    _lastVersionTap = now;
    if (++_versionTaps < 7) return;
    _versionTaps = 0;
    final settings = SettingsService.instance;
    final enabled = !settings.read(SettingsService.appPerformanceOverlay);
    await settings.write(SettingsService.appPerformanceOverlay, enabled);
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(enabled ? 'Rendimiento: activado' : 'Rendimiento: desactivado')));
  }

  @override
  Widget build(BuildContext context) {
    final appName = t.app.title;
    final kinoraLook = useKinoraSettingsLook(context);

    void openLicenses() {
      Navigator.push(context, MaterialPageRoute(builder: (context) => const LicensesScreen()));
    }

    return FutureBuilder<AppVersion>(
      future: _appVersionFuture,
      builder: (context, snapshot) {
        final appVersion = snapshot.data?.version;
        final slivers = [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Center(
                  child: Column(
                    children: [
                      const SizedBox(height: 24),
                      KinoraLogo(height: 88, color: Theme.of(context).colorScheme.onSurface),
                      const SizedBox(height: 16),
                      Text(
                        appName,
                        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: .bold,
                          // TV: the page is on the 1920 canvas.
                          fontSize: kinoraTvLayout(context) ? 48 : null,
                        ),
                      ),
                      const SizedBox(height: 8),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _onVersionTap(context),
                        child: Text(
                          // Blank while loading or when the platform can't report it; the line keeps its height.
                          appVersion == null ? '' : t.about.versionLabel(version: appVersion),
                          style: kTvReadable(
                            context,
                            Theme.of(context).textTheme.bodyMedium?.copyWith(color: tokens(context).textMuted),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        t.about.appDescription,
                        style: kTvReadable(context, Theme.of(context).textTheme.bodyLarge),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 40),

                if (kinoraLook)
                  KSettingsGroupBox(
                    margin: EdgeInsets.zero,
                    children: [
                      KSettingsRow(
                        icon: Symbols.description_rounded,
                        title: Text(t.about.openSourceLicenses),
                        subtitle: Text(t.about.viewLicensesDescription),
                        trailing: const SettingsChevron(),
                        onTap: openLicenses,
                      ),
                    ],
                  )
                else
                  SettingsGroup(
                    margin: EdgeInsets.zero,
                    children: [
                      FocusableListTile(
                        leading: const AppIcon(Symbols.description_rounded, fill: 1),
                        title: Text(t.about.openSourceLicenses),
                        subtitle: Text(t.about.viewLicensesDescription),
                        trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
                        onTap: openLicenses,
                      ),
                    ],
                  ),

                const SizedBox(height: 24),
                Text(
                  t.about.basedOn,
                  textAlign: TextAlign.center,
                  style: kTvReadable(
                    context,
                    Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens(context).textMuted),
                  ),
                ),
                const SizedBox(height: 8),
                // TMDB attribution (the welcome poster wall uses TMDB artwork).
                Text(
                  t.about.tmdbNotice,
                  textAlign: TextAlign.center,
                  style: kTvReadable(
                    context,
                    Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens(context).textMuted),
                  ),
                ),
                const SizedBox(height: 24),
              ]),
            ),
          ),
        ];
        if (useKinoraSettings(context)) {
          return KinoraSettingsScaffold(title: Text(t.about.title), slivers: slivers);
        }
        return FocusedScrollScaffold(tvPage: true, title: Text(t.about.title), slivers: slivers);
      },
    );
  }
}
