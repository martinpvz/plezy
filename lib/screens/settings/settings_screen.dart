import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../kinora/tv/tv_page_route.dart';
import '../../focus/focus_memory_tracker.dart';
import '../../focus/focusable_text_field.dart';
import '../../focus/input_mode_tracker.dart';
import '../../i18n/strings.g.dart';
import '../../kinora/desktop/settings_two_pane.dart';
import '../../kinora/phone_layout.dart';
import '../../kinora/staged.dart';
import '../../kinora/touch_resampling.dart';
import '../main_screen.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../mixins/refreshable.dart';
import '../../providers/account_preferences_controller.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../services/donation_service.dart';
import '../../services/download_storage_service.dart';
import '../../services/file_picker_service.dart';
import '../../services/saf_storage_service.dart';
import '../../services/settings_export_service.dart';
import '../../providers/theme_provider.dart';
import '../../providers/seerr_account_provider.dart';
import '../../services/account_preferences_accounts.dart';
import '../../services/keyboard_shortcuts_service.dart';
import '../../services/background_work_diagnostics_service.dart';
import '../../services/settings_service.dart' as settings;
import '../../services/settings_mutation_service.dart';
import '../../services/supporter/supporter_mode.dart';
import '../../widgets/background_download_warning_banner.dart';
import '../../services/update_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/snackbar_helper.dart';
import '../../utils/build_flags.dart';
import '../../utils/platform_detector.dart';
import '../../utils/update_dialog.dart';
import '../../widgets/desktop_app_bar.dart';
import '../../widgets/dialog_action_button.dart';
import '../../widgets/library_management_sheet.dart';
import '../../widgets/overlay_sheet.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/settings_section.dart';
import '../../kinora/settings/choice_sheets.dart';
import '../../kinora/update/app_update.dart';
import '../../kinora/update/update_settings.dart';
import '../video_player_screen.dart';
import '../../kinora/tokens.dart';
import '../../kinora/settings/settings_style.dart';
import '../../kinora/settings/settings_profile_card.dart';
import '../../kinora/settings/tv_settings.dart';
import '../../kinora/settings/tv_settings_profile.dart';
import '../../kinora/tv/tv_layout.dart';
import '../../widgets/system_bottom_inset.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile.dart';
import '../../watch_together/services/watch_party_relays.dart';
import 'about_screen.dart';
import 'add_connection_screen.dart';
import 'account_preferences_screen.dart';
import 'appearance_settings_screen.dart';
import 'general_settings_screen.dart';
import 'keyboard_shortcuts_screen.dart';
import 'logs_screen.dart';
import 'playback_settings_screen.dart';
import '../profile/profile_switch_screen.dart';
import 'services_settings_screen.dart';
import 'settings_utils.dart';
import 'supporter_settings_tile.dart';
import 'tracker_service_info.dart';
import '../../widgets/loading_indicator_box.dart';
import '../../utils/route_lookup.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.downloadDirectoryWritableChecker,
    this.settingsExporter,
    this.settingsImporter,
    this.backgroundWorkDiagnosticsService,
  });

  @visibleForTesting
  final Future<bool> Function(Directory directory)? downloadDirectoryWritableChecker;

  @visibleForTesting
  final Future<String?> Function()? settingsExporter;

  @visibleForTesting
  final Future<ImportResult?> Function()? settingsImporter;
  @visibleForTesting
  final BackgroundWorkDiagnosticsService? backgroundWorkDiagnosticsService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with FocusableTab, MountedSetStateMixin {
  BackgroundWorkDiagnosticsService get _backgroundWorkDiagnostics =>
      widget.backgroundWorkDiagnosticsService ?? BackgroundWorkDiagnosticsService.instance;
  late final FocusMemoryTracker _focusTracker;

  // Focus tracking keys
  static const _kDonate = 'donate';
  static const _kSupporter = 'supporter';
  static const _kGeneral = 'general';
  static const _kAppearance = 'appearance';
  static const _kPlayback = 'playback';
  static const _kManageLibraries = 'manage_libraries';
  static const _kServices = 'services';
  static const _kDownloadLocation = 'download_location';
  static const _kDownloadOnWifiOnly = 'download_on_wifi_only';
  static const _kAutoRemoveWatchedDownloads = 'auto_remove_watched_downloads';
  static const _kBackgroundDownloads = 'background_downloads';
  static const _kVideoPlayerControls = 'video_player_controls';
  static const _kVideoPlayerNavigation = 'video_player_navigation';
  static const _kCompanionRemoteServer = 'companion_remote_server';
  static const _kCrashReporting = 'crash_reporting';
  static const _kDebugLogging = 'debug_logging';
  static const _kAutoHidePerformanceOverlay = 'auto_hide_performance_overlay';
  static const _kTouchResampling = 'touch_resampling';
  static const _kViewLogs = 'view_logs';
  static const _kClearImageCache = 'clear_image_cache';
  static const _kResetSettings = 'reset_settings';
  static const _kCheckForUpdates = 'check_for_updates';
  static const _kAutoCheckUpdatesOnStartup = 'auto_check_updates_on_startup';
  static const _kAbout = 'about';
  static const _kWatchTogetherRelay = 'watch_together_relay';
  static const _kExportSettings = 'export_settings';
  static const _kImportSettings = 'import_settings';
  static const _kAccountPreferences = 'account_preferences';

  KeyboardShortcutsService? _keyboardService;
  late final bool _keyboardShortcutsSupported = KeyboardShortcutsService.isPlatformSupported();

  // Update checking state
  bool _isCheckingForUpdate = false;
  Map<String, dynamic>? _updateInfo;

  @override
  void initState() {
    super.initState();
    _focusTracker = FocusMemoryTracker(debugLabelPrefix: 'settings');
    if (_keyboardShortcutsSupported) {
      KeyboardShortcutsService.getInstance().then((s) {
        setStateIfMounted(() => _keyboardService = s);
      });
    }
  }

  @override
  void dispose() {
    _arrival?.removeStatusListener(_onArrival);
    _arrived.dispose();
    _selection.dispose();
    _focusTracker.dispose();
    super.dispose();
  }

  @override
  void focusActiveTabIfReady() {
    if (InputModeTracker.isKeyboardMode(context, listen: false)) {
      _focusTracker.restoreFocus(fallbackKey: _topTileKey);
    }
  }

  /// Focus key of the first tile: Supporter in purchasable builds, the
  /// Liberapay link in donation builds (never both), else General.
  static String get _topTileKey => supporterBuildMode == SupporterMode.iap
      ? _kSupporter
      : DonationService.isEnabled
      ? _kDonate
      : _kGeneral;

  void _navigateToSidebar() {
    MainScreenFocusScope.focusSidebarOf(context);
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _navigateToSidebar();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  settings.SettingsService get _settingsService => settings.SettingsService.instance;

  /// The category the user opened in the tablet's two columns, or null while
  /// only the first one is on show by default. Turning the tablet upright
  /// opens that page over the list, and turning it back lands on it again.
  String? _openedSection;
  final KinoraSettingsController _selection = KinoraSettingsController();

  /// The pages the single column opens from its list.
  static const _pagePushes = <String>{'general', 'appearance', 'playback', 'services', 'about'};

  Widget _pageFor(String id) => switch (id) {
    'general' => const GeneralSettingsScreen(),
    'appearance' => const AppearanceSettingsScreen(),
    'playback' => const PlaybackSettingsScreen(),
    'services' => const ServicesSettingsScreen(),
    _ => const AboutScreen(),
  };

  /// A page of the single column, told apart so that turning to landscape can
  /// move it into the right pane (see [_SectionPage]).
  WidgetBuilder _sectionPage(String id) =>
      (_) => _SectionPage(id: id, onLandscape: _moveToPane, child: _pageFor(id));

  void _moveToPane(String id) {
    _openedSection = id;
    _selection.select(id);
  }

  /// Portrait after the user had a page open in the two columns: open it.
  void _restorePortraitPage(BuildContext context) {
    final id = _openedSection;
    if (id == null) return;
    _openedSection = null;
    if (!_pagePushes.contains(id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !context.mounted) return;
      if (routeOf(context)?.isCurrent != true) return;
      Navigator.of(context).push(MaterialPageRoute<void>(builder: _sectionPage(id)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasLibraries = context.select<LibrariesProvider, bool>((p) => p.libraries.isNotEmpty);

    if (OverlaySheetController.maybeOf(context) != null) {
      return _buildContent(context, hasLibraries: hasLibraries);
    }

    // Settings is hosted by MainScreen on side-navigation layouts, but it is a
    // separate pushed route on phones. Add a route-local host only for the
    // latter, and build its content from below the host so adaptive sheets do
    // not fall back to modal routes with a competing Android back path.
    return OverlaySheetHost(
      canPop: true,
      child: Builder(builder: (hostContext) => _buildContent(hostContext, hasLibraries: hasLibraries)),
    );
  }

  Widget _buildContent(BuildContext sheetContext, {required bool hasLibraries}) {
    if (kinoraTvLayout(sheetContext)) {
      // TV: two columns, sections on the left and the selected one's rows on
      // the right (Ajustes.dc.html).
      return KinoraTvSettings(
        title: t.settings.title,
        sections: _tvSections(hasLibraries: hasLibraries),
        profileBuilder: (context, node, onKey) => KTvSettingsProfileCard(node: node, onKey: onKey),
      );
    }
    if (kinoraDesktop(sheetContext)) {
      // Desktop: categories on the left, the selected page inline on the right.
      return KinoraDesktopSettings(
        title: t.settings.title,
        sections: _tvSections(hasLibraries: hasLibraries),
      );
    }
    if (KinoraDesktopSettings.tabletTwoPane(sheetContext)) {
      // Tablet held landscape: the categories at the left, the page at the right.
      return KinoraDesktopSettings(
        tablet: true,
        title: t.settings.title,
        sections: _tvSections(hasLibraries: hasLibraries),
        initialId: _openedSection,
        controller: _selection,
        onOpened: (id) => _openedSection = id,
        listHeader: const KSettingsProfileCard(),
      );
    }
    if (kinoraTablet(sheetContext)) _restorePortraitPage(sheetContext);
    if (useKinoraSettingsLook(sheetContext)) {
      // Phone: iOS inset-grouped list under a large title, the active
      // profile first (docs/design/Ajustes.dc.html).
      return KinoraSettingsScaffold(
        title: Text(t.settings.title),
        slivers: [
          SliverList(delegate: SliverChildListDelegate(const [KSettingsProfileCard(), SizedBox(height: 8)])),
          ..._buildSections(sheetContext, hasLibraries: hasLibraries, sliver: true),
        ],
      );
    }
    return Scaffold(
      body: Focus(
        onKeyEvent: _handleKeyEvent,
        // Horizontal-only SafeArea: the groups clear a landscape notch or
        // iPhone Duo's portrait sensor column.
        child: SafeArea(
          top: false,
          bottom: false,
          child: CustomScrollView(
            primary: false,
            slivers: [
              ExcludeFocus(child: CustomAppBar(title: Text(t.settings.title), pinned: true)),
              SliverList(
                delegate: SliverChildListDelegate([
                  const SizedBox(height: 8),
                  ..._buildSections(sheetContext, hasLibraries: hasLibraries),
                ]),
              ),
              const SliverSystemBottomInset(),
            ],
          ),
        ),
      ),
    );
  }

  /// Whether the page is still on its way in, decided when it is first built:
  /// the sections are then spread over the first frames of the slide
  /// ([KStaged]) instead of all being built, with their futures and
  /// preference reads, in the frame that starts it. Pages that are simply
  /// shown (a tab, a route already at rest) build everything at once.
  bool _stageSections = false;
  bool _stageDecided = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stageDecided) return;
    _stageDecided = true;
    // A route is built offstage once before it starts to move (its animation
    // reads as complete then), so offstage counts as "on its way in" too.
    final route = routeOf(context);
    final arriving = route != null && (route.offstage || !route.animation!.isCompleted);
    _stageSections = useKinoraSettingsLook(context) && !kinoraTvLayout(context) && arriving;
    if (_stageSections) {
      _arrival = route!.animation;
      _arrival!.addStatusListener(_onArrival);
    }
  }

  Animation<double>? _arrival;

  // Once the page has landed, a section the list makes again (it is lazy: a
  // section scrolled far off is dropped and rebuilt when it comes back) is
  // built at once. Staged again, it would hold no height for a few frames
  // while it scrolls in, and the list would jump.
  void _onArrival(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _arrived.value = true;
    _arrival?.removeStatusListener(_onArrival);
    _arrival = null;
  }

  final ValueNotifier<bool> _arrived = ValueNotifier(false);

  /// Kinora's phone list is made of slivers: a section is a [SliverSettingsGroup]
  /// whose rows the list builds one by one, so what a frame pays for is the
  /// rows that came into view, not whole sections.
  final KStageQueue _rowQueue = KStageQueue();

  List<Widget> _buildSections(BuildContext sheetContext, {required bool hasLibraries, bool sliver = false}) {
    // Each section is made only when its stage comes (stage 0 at once): the
    // closures hold everything a section reads or starts, so the ones below
    // the fold cost nothing in the frame that pushes the page.
    Widget asSliver(Widget w) => w is SettingsGroup
        ? SliverSettingsGroup.from(w, queue: _stageSections ? _rowQueue : null, done: _stageSections ? _arrived : null)
        : SliverToBoxAdapter(child: w);
    Widget Function(BuildContext) made(Widget Function(BuildContext context) build) =>
        sliver ? (c) => asSliver(build(c)) : build;
    Widget spacer(double height) =>
        sliver ? SliverToBoxAdapter(child: SizedBox(height: height)) : SizedBox(height: height);
    Widget stage(int n, Widget Function(BuildContext context) build) => _stageSections
        ? KStaged(
            stage: n,
            done: _arrived,
            placeholder: sliver ? const SliverToBoxAdapter() : const SizedBox.shrink(),
            builder: made(build),
          )
        : made(build)(sheetContext);

    return [
      stage(
        1,
        (_) => SettingsGroup(
          children: [
            if (supporterBuildMode == SupporterMode.iap)
              SupporterSettingsTile(focusNode: _focusTracker.get(_kSupporter))
            else if (DonationService.isEnabled && !kinoraPhoneLayout(sheetContext))
              _buildDonateTile(),
            _buildGeneralTile(),
            _buildAppearanceTile(),
            _buildPlaybackTile(),
            if (hasLibraries) _buildManageLibrariesTile(sheetContext),
            _buildServicesTile(),
          ],
        ),
      ),

      stage(2, _buildConnectionsSection),

      if (!PlatformDetector.isAppleTV()) stage(3, (_) => _buildDownloadsSection()),

      if (_keyboardShortcutsSupported || PlatformDetector.shouldActAsRemoteHost(sheetContext))
        stage(4, _buildControlsSection),

      stage(5, _buildAdvancedSection),

      if (UpdateService.isUpdateCheckAvailable || KAppUpdate.isSupported) stage(6, (_) => _buildUpdateSection()),

      // Hidden on Android TV / tvOS (no document picker); desktop in
      // force-TV mode keeps it — FilePickerService works there.
      if (!PlatformDetector.isTV() || PlatformDetector.isDesktopOS()) stage(7, (_) => _buildBackupSection()),

      spacer(24),
      stage(
        8,
        (_) => SettingsGroup(
          children: [
            SettingNavigationTile(
              focusNode: _focusTracker.get(_kAbout),
              icon: Symbols.info_rounded,
              title: t.settings.about,
              subtitle: t.settings.aboutDescription,
              destinationBuilder: _sectionPage('about'),
            ),
          ],
        ),
      ),
      spacer(24),
    ];
  }

  /// The sections of the TV settings: the sub-screens are hosted as they are
  /// (they draw only their rows in the pane), the groups of this page are
  /// the rest.
  List<KTvSettingsSection> _tvSections({required bool hasLibraries}) {
    KTvSettingsSection section(
      String id,
      String label,
      IconData icon,
      WidgetBuilder builder, {
      String? subtitle,
      int group = 0,
    }) => KTvSettingsSection(id: id, label: label, icon: icon, builder: builder, subtitle: subtitle, group: group);
    Widget group(BuildContext context, Widget Function(BuildContext) build) =>
        KTvSettingsPaneBody.list(children: [build(context)]);
    return [
      section(
        'general',
        t.settings.general,
        Symbols.settings_rounded,
        (_) => const GeneralSettingsScreen(),
        subtitle: t.settings.generalDescription,
      ),
      section('appearance', t.settings.appearance, Symbols.palette_rounded, (_) => const AppearanceSettingsScreen()),
      section(
        'playback',
        t.settings.videoPlayback,
        Symbols.play_circle_rounded,
        (_) => const PlaybackSettingsScreen(),
        subtitle: t.settings.videoPlaybackDescription,
      ),
      if (hasLibraries)
        section(
          'libraries',
          t.libraries.manageLibraries,
          Symbols.video_library_rounded,
          (c) => group(c, (c) => SettingsGroup(children: [_buildManageLibrariesTile(c)])),
          subtitle: t.settings.manageLibrariesDescription,
        ),
      section(
        'services',
        t.settings.services,
        Symbols.sync_rounded,
        (_) => const ServicesSettingsScreen(),
        subtitle: t.settings.servicesDescription,
      ),
      section(
        'connections',
        t.connections.sectionTitle,
        Symbols.link_rounded,
        (c) => group(c, _buildConnectionsSection),
        group: 1,
      ),
      if (!PlatformDetector.isAppleTV())
        section(
          'downloads',
          t.settings.downloads,
          Symbols.download_rounded,
          (c) => group(c, (_) => _buildDownloadsSection()),
          group: 1,
        ),
      if (_keyboardShortcutsSupported || PlatformDetector.shouldActAsRemoteHost(context))
        section(
          'controls',
          t.settings.controls,
          Symbols.gamepad_rounded,
          (c) => group(c, _buildControlsSection),
          group: 2,
        ),
      if (!PlatformDetector.isTV() || PlatformDetector.isDesktopOS())
        section(
          'backup',
          t.settings.backup,
          Symbols.backup_rounded,
          (c) => group(c, (_) => _buildBackupSection()),
          group: 2,
        ),
      section('advanced', t.settings.advanced, Symbols.tune_rounded, (c) => group(c, _buildAdvancedSection), group: 2),
      if (UpdateService.isUpdateCheckAvailable || KAppUpdate.isSupported)
        section(
          'updates',
          t.settings.updates,
          Symbols.system_update_rounded,
          (c) => group(c, (_) => _buildUpdateSection()),
          group: 2,
        ),
      section(
        'about',
        t.settings.about,
        Symbols.info_rounded,
        (_) => const AboutScreen(),
        subtitle: t.settings.aboutDescription,
        group: 3,
      ),
    ];
  }

  Widget _buildGeneralTile() {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kGeneral),
      icon: Symbols.settings_rounded,
      title: t.settings.general,
      subtitle: t.settings.generalDescription,
      destinationBuilder: _sectionPage('general'),
    );
  }

  Widget _buildDonateTile() {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kDonate),
      icon: Symbols.favorite_rounded,
      title: t.settings.supportDeveloper,
      subtitle: t.settings.supportDeveloperDescription,
      trailingIcon: Symbols.open_in_new_rounded,
      onTap: () async {
        final url = Uri.parse(DonationService.donationUrl);
        if (await canLaunchUrl(url)) {
          await launchUrl(url, mode: LaunchMode.externalApplication);
        }
      },
    );
  }

  Widget _buildAppearanceTile() {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) => SettingValueBuilder<int>(
        pref: settings.SettingsService.libraryDensity,
        builder: (context, libraryDensity, _) {
          final density = '${t.settings.libraryDensity} $libraryDensity';
          // Kinora phones have no theme choice (always the Kinora look).
          final summary = kinoraPhoneLayout(context)
              ? '$density · ${t.settings.homeScreen}'
              : '${themeModeLabel(themeProvider.themeMode)} · $density';
          return SettingNavigationTile(
            focusNode: _focusTracker.get(_kAppearance),
            icon: Symbols.palette_rounded,
            title: t.settings.appearance,
            subtitle: summary,
            destinationBuilder: _sectionPage('appearance'),
          );
        },
      ),
    );
  }

  Widget _buildPlaybackTile() {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kPlayback),
      icon: Symbols.play_circle_rounded,
      title: t.settings.videoPlayback,
      subtitle: t.settings.videoPlaybackDescription,
      destinationBuilder: _sectionPage('playback'),
    );
  }

  Widget _buildManageLibrariesTile(BuildContext context) {
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kManageLibraries),
      icon: Symbols.video_library_rounded,
      title: t.libraries.manageLibraries,
      subtitle: t.settings.manageLibrariesDescription,
      onTap: () => showLibraryManagementSheet(context),
    );
  }

  Widget _buildServicesTile() {
    // The tracker account providers are watched through [TrackerServiceInfo].
    return Consumer<SeerrAccountProvider>(
      builder: (context, seerr, _) {
        final connectedNames = <String>[
          for (final info in TrackerServiceInfo.all)
            if (info.isConnected(context)) info.displayName,
          if (seerr.isConnected) t.services.names.seerr,
        ];
        final subtitle = connectedNames.isEmpty ? t.settings.servicesDescription : connectedNames.join(' · ');
        return SettingNavigationTile(
          focusNode: _focusTracker.get(_kServices),
          icon: Symbols.sync_rounded,
          title: t.settings.services,
          subtitle: subtitle,
          destinationBuilder: _sectionPage('services'),
        );
      },
    );
  }

  Widget _buildConnectionsSection(BuildContext context) {
    final active = context.select<ActiveProfileProvider, Profile?>((p) => p.active);
    final subtitle = active == null
        ? t.connections.addConnectionSubtitleNoProfile
        : t.connections.addConnectionSubtitleScoped(displayName: active.displayName);

    return SettingsGroup(
      title: t.connections.sectionTitle,
      children: [
        // Connections are managed per-profile (via the Profiles section
        // and each profile's detail screen). The shortcut here just opens
        // the picker scoped to the active profile so users can add a Plex
        // account, Jellyfin server, or borrow from another profile.
        SettingNavigationTile(
          icon: Symbols.add_link_rounded,
          title: t.connections.addConnection,
          subtitle: subtitle,
          onTap: () {
            final active = context.read<ActiveProfileProvider>().active;
            Navigator.push(context, kinoraTvAwareRoute(builder: (_) => AddConnectionScreen(targetProfile: active)));
          },
        ),
        _buildProfilesTile(context),
        if (context.select<AccountPreferencesController, bool>((c) => c.accounts.isNotEmpty))
          _buildAccountPreferencesTile(context),
      ],
    );
  }

  /// Server-stored preferences for the accounts the active profile signed in
  /// with. Hidden when no account is reachable — an empty picker is noise.
  Widget _buildAccountPreferencesTile(BuildContext context) {
    final accounts = context.select<AccountPreferencesController, List<AccountPreferenceAccount>>((c) => c.accounts);
    final subtitle = accounts.length == 1
        ? t.accountPreferences.hubSubtitleSingle(account: accounts.single.target.label)
        : t.accountPreferences.hubSubtitleMultiple(count: accounts.length);
    return SettingNavigationTile(
      focusNode: _focusTracker.get(_kAccountPreferences),
      icon: Symbols.manage_accounts_rounded,
      title: t.accountPreferences.sectionTitle,
      subtitle: subtitle,
      destinationBuilder: (context) =>
          AccountPreferencesScreen(targets: [for (final account in accounts) account.target]),
    );
  }

  Widget _buildProfilesTile(BuildContext context) {
    // ActiveProfileProvider already merges local rows with virtual Plex
    // Home profiles — counting only the local DB rows made every Plex Home
    // household read as a single profile here. `context.select` keeps
    // rebuilds scoped to actual count/name changes (a StreamBuilder here
    // was also re-created on every settings rebuild).
    final count = context.select<ActiveProfileProvider, int>((p) => p.profiles.length);
    final activeName = context.select<ActiveProfileProvider, String?>((p) => p.active?.displayName);
    final subtitle = count <= 1
        ? t.profiles.summarySingle
        : (activeName != null
              ? t.profiles.summaryMultipleWithActive(count: count, activeName: activeName)
              : t.profiles.summaryMultiple(count: count));
    return SettingNavigationTile(
      icon: Symbols.group_rounded,
      title: t.profiles.sectionTitle,
      subtitle: subtitle,
      onTap: () => Navigator.of(
        context,
        rootNavigator: true,
      ).push(MaterialPageRoute(builder: (_) => const ProfileSwitchScreen())),
    );
  }

  // The path shown in the Downloads row, kept here and not in a FutureBuilder
  // under the row: the list drops the section when it scrolls away and makes
  // it again on the way back, and a fresh FutureBuilder starts at '...' (one
  // line) before the path (two) arrives, so the row changed height while the
  // list was moving and the content above the viewport shifted with it.
  String? _downloadPathDisplay;
  bool _downloadPathRequested = false;

  void _loadDownloadPathDisplay() {
    _downloadPathRequested = true;
    DownloadStorageService.instance.getCurrentDownloadPathDisplay().then((path) {
      if (mounted && path != _downloadPathDisplay) setState(() => _downloadPathDisplay = path);
    }, onError: (_) {});
  }

  Widget _buildDownloadsSection() {
    if (!_downloadPathRequested) _loadDownloadPathDisplay();
    final storageService = DownloadStorageService.instance;
    final isCustom = storageService.isUsingCustomPath();

    return SettingsGroup(
      title: t.settings.downloads,
      children: [
        if (!Platform.isIOS)
          SettingsActionTile(
            focusNode: _focusTracker.get(_kDownloadLocation),
            icon: Symbols.folder_rounded,
            title: Text(isCustom ? t.settings.downloadLocationCustom : t.settings.downloadLocationDefault),
            subtitle: Text(_downloadPathDisplay ?? '...', maxLines: 2, overflow: .ellipsis),
            onTap: () => _showDownloadLocationDialog(),
          ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kDownloadOnWifiOnly),
          pref: settings.SettingsService.downloadOnWifiOnly,
          icon: Symbols.wifi_rounded,
          title: t.settings.downloadOnWifiOnly,
          subtitle: t.settings.downloadOnWifiOnlyDescription,
        ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kAutoRemoveWatchedDownloads),
          pref: settings.SettingsService.autoRemoveWatchedDownloads,
          icon: Symbols.delete_sweep_rounded,
          title: t.settings.autoRemoveWatchedDownloads,
          subtitle: t.settings.autoRemoveWatchedDownloadsDescription,
        ),
        if (_backgroundWorkDiagnostics.isSupported) _buildBackgroundDownloadsTile(),
        // TODO: "Remove orphaned downloads" toggle (#1413) goes here, next to
        // autoRemoveWatchedDownloads.
      ],
    );
  }

  /// Standing answer to "why do my downloads stop when I leave the app" — also
  /// what support can ask a user to read out without needing a log upload.
  Widget _buildBackgroundDownloadsTile() {
    final diagnostics = _backgroundWorkDiagnostics;
    return ListenableBuilder(
      listenable: diagnostics,
      builder: (context, _) {
        final status = diagnostics.status;
        final scheme = Theme.of(context).colorScheme;
        final (icon, color, summary) = switch (status) {
          _ when !status.probed => (Symbols.help_rounded, null, t.downloads.backgroundWarning.statusUnknown),
          _ when status.isBlocked => (
            Symbols.battery_alert_rounded,
            scheme.error,
            t.downloads.backgroundWarning.statusBlocked,
          ),
          _ when !status.isHealthy => (
            Symbols.info_rounded,
            scheme.tertiary,
            t.downloads.backgroundWarning.statusDegraded,
          ),
          _ => (Symbols.check_circle_rounded, null, t.downloads.backgroundWarning.statusOk),
        };
        return SettingsActionTile(
          focusNode: _focusTracker.get(_kBackgroundDownloads),
          icon: icon,
          iconColor: color,
          title: Text(t.downloads.backgroundWarning.statusTile),
          subtitle: Text(summary),
          onTap: () async {
            await diagnostics.refresh();
            if (!context.mounted) return;
            if (diagnostics.status.isHealthy) {
              showAppSnackBar(context, t.downloads.backgroundWarning.statusOk);
              return;
            }
            await showBackgroundDownloadWarningDialog(context, service: diagnostics);
          },
        );
      },
    );
  }

  /// Input devices: keyboard shortcuts on platforms with a physical keyboard,
  /// and the companion-remote host on surfaces that can be controlled from a
  /// phone. Either half may be absent; the caller skips the section when both
  /// are.
  Widget _buildControlsSection(BuildContext context) {
    final children = <Widget>[
      if (_keyboardService != null) ...[
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kVideoPlayerControls),
          icon: Symbols.keyboard_rounded,
          title: t.settings.videoPlayerControls,
          subtitle: t.settings.keyboardShortcutsDescription,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => KeyboardShortcutsScreen(keyboardService: _keyboardService!)),
            );
          },
        ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kVideoPlayerNavigation),
          pref: settings.SettingsService.videoPlayerNavigationEnabled,
          icon: Symbols.gamepad_rounded,
          title: t.settings.videoPlayerNavigation,
          subtitle: t.settings.videoPlayerNavigationDescription,
        ),
      ],
      if (PlatformDetector.shouldActAsRemoteHost(context))
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kCompanionRemoteServer),
          pref: settings.SettingsService.enableCompanionRemoteServer,
          icon: Symbols.phone_android_rounded,
          title: t.settings.companionRemoteServer,
          subtitle: t.settings.companionRemoteServerDescription,
        ),
    ];
    // Keyboard platforms render nothing until the shortcuts service loads; an
    // empty SettingsGroup would paint a bare section title.
    if (children.isEmpty) return const SizedBox.shrink();
    return SettingsGroup(title: t.settings.controls, children: children);
  }

  Widget _buildAdvancedSection(BuildContext context) {
    final kinoraPhone = kinoraPhoneLayout(context);
    return SettingsGroup(
      title: t.settings.advanced,
      children: [
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kWatchTogetherRelay),
          icon: Symbols.dns_rounded,
          title: t.settings.watchTogetherRelay,
          subtitle: t.settings.watchTogetherRelayDescription,
          onTap: () => _showRelayUrlDialog(),
        ),
        // Nothing can be reported by a build without Sentry, so the opt-in
        // would do nothing.
        if (sentryCompiledIn)
          SettingSwitchTile(
            focusNode: _focusTracker.get(_kCrashReporting),
            pref: settings.SettingsService.crashReporting,
            icon: Symbols.monitoring_rounded,
            title: t.settings.crashReporting,
            subtitle: t.settings.crashReportingDescription,
          ),
        SettingSwitchTile(
          focusNode: _focusTracker.get(_kDebugLogging),
          pref: settings.SettingsService.enableDebugLogging,
          icon: Symbols.bug_report_rounded,
          title: t.settings.debugLogging,
          subtitle: t.settings.debugLoggingDescription,
        ),
        // The performance overlay is a desktop/TV tool; phones never show it.
        if (!kinoraPhone)
          SettingSwitchTile(
            focusNode: _focusTracker.get(_kAutoHidePerformanceOverlay),
            pref: settings.SettingsService.autoHidePerformanceOverlay,
            icon: Symbols.speed_rounded,
            title: t.settings.autoHidePerformanceOverlay,
            subtitle: t.settings.autoHidePerformanceOverlayDescription,
          ),
        // Only where it does anything: Android phones and tablets. Applied
        // at once by KTouchResampling, which follows the preference.
        if (KTouchResampling.supported && !PlatformDetector.isTV())
          SettingSwitchTile(
            focusNode: _focusTracker.get(_kTouchResampling),
            pref: settings.SettingsService.touchResampling,
            icon: Symbols.swipe_vertical_rounded,
            title: t.settings.touchResampling,
            subtitle: t.settings.touchResamplingDescription,
          ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kViewLogs),
          icon: Symbols.article_rounded,
          title: t.settings.viewLogs,
          subtitle: t.settings.viewLogsDescription,
          destinationBuilder: (context) => const LogsScreen(),
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kClearImageCache),
          icon: Symbols.cleaning_services_rounded,
          title: t.settings.clearImageCache,
          subtitle: t.settings.clearImageCacheDescription,
          onTap: () => _showClearImageCacheDialog(),
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kResetSettings),
          icon: Symbols.restore_rounded,
          title: t.settings.resetSettings,
          subtitle: t.settings.resetSettingsDescription,
          onTap: () => _showResetSettingsDialog(),
        ),
        if (kDebugMode)
          SettingNavigationTile(
            icon: Symbols.error_rounded,
            title: 'Test Sentry',
            subtitle: 'Send a test error',
            onTap: () {
              throw Exception("Example exception");
            },
          ),
        if (kDebugMode)
          SettingNavigationTile(
            icon: Symbols.timer_rounded,
            title: 'Test ANR',
            subtitle: 'Block the main thread for 10 seconds',
            onTap: () {
              showSnackBar(context, 'Blocking main thread...');
              final end = DateTime.now().add(const Duration(seconds: 10));
              while (DateTime.now().isBefore(end)) {}
            },
          ),
      ],
    );
  }

  Widget _buildBackupSection() {
    return SettingsGroup(
      title: t.settings.backup,
      children: [
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kExportSettings),
          icon: Symbols.upload_rounded,
          title: t.settings.exportSettings,
          subtitle: t.settings.exportSettingsDescription,
          onTap: _handleExportSettings,
        ),
        SettingNavigationTile(
          focusNode: _focusTracker.get(_kImportSettings),
          icon: Symbols.download_rounded,
          title: t.settings.importSettings,
          subtitle: t.settings.importSettingsDescription,
          onTap: _showImportSettingsDialog,
        ),
        // TODO: Cloud settings sync/backup (#1795, #1979) goes here once a
        // sync backend exists (iCloud on Apple platforms, or the relay).
      ],
    );
  }

  Widget _buildAutoCheckUpdatesOnStartupTile() => SettingSwitchTile(
    focusNode: _focusTracker.get(_kAutoCheckUpdatesOnStartup),
    pref: settings.SettingsService.autoCheckUpdatesOnStartup,
    icon: Symbols.notifications_active_rounded,
    title: t.settings.autoCheckUpdatesOnStartup,
    subtitle: t.settings.autoCheckUpdatesOnStartupDescription,
  );

  Widget _buildUpdateSection() {
    // Kinora updates itself on Android; Plezy's check below stays off.
    if (KAppUpdate.isSupported) {
      return KUpdateSettingsGroup(
        focusNode: _focusTracker.get(_kCheckForUpdates),
        playing: () => VideoPlayerScreenState.activeGlobalKey != null,
        autoCheckTile: _buildAutoCheckUpdatesOnStartupTile(),
      );
    }

    if (UpdateService.useNativeUpdater) {
      return SettingsGroup(
        title: t.settings.updates,
        children: [
          SettingNavigationTile(
            focusNode: _focusTracker.get(_kCheckForUpdates),
            icon: Symbols.system_update_rounded,
            title: t.settings.checkForUpdates,
            onTap: () => UpdateService.checkForUpdatesNative(inBackground: false),
          ),
          _buildAutoCheckUpdatesOnStartupTile(),
        ],
      );
    }

    final hasUpdate = _updateInfo != null && _updateInfo!['hasUpdate'] == true;

    return SettingsGroup(
      title: t.settings.updates,
      children: [
        SettingsActionTile(
          focusNode: _focusTracker.get(_kCheckForUpdates),
          icon: hasUpdate ? Symbols.system_update_rounded : Symbols.check_circle_rounded,
          iconColor: hasUpdate ? Colors.orange : null,
          title: Text(hasUpdate ? t.settings.updateAvailable : t.settings.checkForUpdates),
          subtitle: hasUpdate ? Text(t.update.versionAvailable(version: _updateInfo!['latestVersion'])) : null,
          trailing: _isCheckingForUpdate ? const LoadingIndicatorBox(size: 24) : null,
          onTap: _isCheckingForUpdate
              ? null
              : () {
                  if (hasUpdate) {
                    _showUpdateDialog();
                  } else {
                    _checkForUpdates();
                  }
                },
        ),
        _buildAutoCheckUpdatesOnStartupTile(),
      ],
    );
  }

  Future<void> _showDownloadLocationDialog() async {
    final storageService = DownloadStorageService.instance;
    final isCustom = storageService.isUsingCustomPath();

    if (useKinoraChoiceSheets(context)) {
      final pathDisplay = await storageService.getCurrentDownloadPathDisplay();
      if (!mounted) return;
      await showKFormSheet<void>(
        context,
        title: t.settings.downloads,
        saveLabel: t.settings.selectFolder,
        contentBuilder: (_, _, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t.settings.downloadLocationDescription,
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.4, color: KColors.textSecondary),
            ),
            const SizedBox(height: 10),
            Text(
              t.settings.currentPath(path: pathDisplay),
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: KColors.textTertiary),
            ),
          ],
        ),
        actionsBuilder: (sheetContext, _) => [
          if (isCustom)
            KSheetCapsule(
              label: t.settings.resetToDefault,
              style: KCapsuleStyle.plain,
              onTap: () async {
                await _resetDownloadLocation();
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              },
            ),
        ],
        onSave: (_) => _selectDownloadLocation(),
      );
      return;
    }

    await showScopedDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t.settings.downloads),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(t.settings.downloadLocationDescription),
            const SizedBox(height: 16),
            FutureBuilder<String>(
              future: storageService.getCurrentDownloadPathDisplay(),
              builder: (context, snapshot) {
                return Text(
                  t.settings.currentPath(path: snapshot.data ?? '...'),
                  style: Theme.of(context).textTheme.bodySmall,
                );
              },
            ),
          ],
        ),
        actions: [
          if (isCustom)
            DialogActionButton(
              onPressed: () async {
                // Run the async work first, then pop — popping first leaves
                // setState inside _resetDownloadLocation racing against the
                // already-dismissed dialog (and any re-opened instance).
                await _resetDownloadLocation();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              label: t.settings.resetToDefault,
            ),
          DialogActionButton(onPressed: () => Navigator.pop(dialogContext), label: t.common.cancel),
          DialogActionButton(
            onPressed: () async {
              final changed = await _selectDownloadLocation();
              if (changed && dialogContext.mounted) Navigator.pop(dialogContext);
            },
            label: t.settings.selectFolder,
            isPrimary: true,
          ),
        ],
      ),
    );
  }

  Future<bool> _selectDownloadLocation() async {
    final changed = await guardSettingsOperation<bool, DownloadStorageException>(
      context,
      operation: 'Download directory selection',
      body: () async {
        String? selectedPath;
        String pathType = 'file';

        if (Platform.isAndroid) {
          final safStorage = SafStorageService.instance;
          if (!safStorage.supportsDirectoryPicker) {
            showErrorSnackBar(context, t.settings.downloadLocationPickerUnavailable);
            return false;
          }
          selectedPath = await safStorage.pickDirectory();
          if (!mounted) return false;
          if (selectedPath != null) pathType = 'saf';
        } else {
          selectedPath = await FilePickerService.instance.getDirectoryPath(dialogTitle: t.settings.selectFolder);
          if (!mounted) return false;
        }
        if (selectedPath == null) return false;

        final writableChecker = widget.downloadDirectoryWritableChecker;
        if (pathType == 'file' && writableChecker != null) {
          final isWritable = await writableChecker(Directory(selectedPath));
          if (!mounted) return false;
          if (!isWritable) {
            showErrorSnackBar(context, t.settings.downloadLocationInvalid);
            return false;
          }
        }

        await context.read<DownloadProvider>().setDownloadLocation(path: selectedPath, pathType: pathType);
        if (!mounted) return false;

        _loadDownloadPathDisplay();
        // ignore: no-empty-block - setState triggers rebuild to reflect new download path
        setState(() {});
        showSuccessSnackBar(context, t.settings.downloadLocationChanged);
        return true;
      },
    );
    return changed ?? false;
  }

  Future<void> _resetDownloadLocation() async {
    await context.read<DownloadProvider>().resetDownloadLocation();

    if (mounted) {
      _loadDownloadPathDisplay();
      // ignore: no-empty-block - setState triggers rebuild to reflect reset path
      setState(() {});
      showAppSnackBar(context, t.settings.downloadLocationReset);
    }
  }

  Future<void> _showRelayUrlDialog() async {
    if (useKinoraChoiceSheets(context)) {
      final controller = TextEditingController(
        text: _settingsService.read(settings.SettingsService.watchPartyRelayUrl) ?? '',
      );
      var invalid = false;
      StateSetter? sheetState;
      await showKFormSheet<void>(
        context,
        title: t.settings.watchTogetherRelay,
        contentBuilder: (_, setState, saveFocusNode) {
          sheetState = setState;
          return FocusableTextField(
            controller: controller,
            decoration: InputDecoration(
              labelText: t.common.url,
              hintText: t.settings.watchTogetherRelayHint,
              errorText: invalid ? t.settings.watchTogetherRelayInvalid : null,
            ),
            autofocus: true,
            textInputAction: TextInputAction.done,
            keyboardType: TextInputType.url,
            onChanged: (_) {
              if (invalid) setState(() => invalid = false);
            },
            onEditingComplete: saveFocusNode.requestFocus,
          );
        },
        actionsBuilder: (sheetContext, _) => [
          KSheetCapsule(
            label: t.settings.resetToDefault,
            style: KCapsuleStyle.plain,
            onTap: () async {
              await _settingsService.write(settings.SettingsService.watchPartyRelayUrl, null);
              if (sheetContext.mounted) Navigator.pop(sheetContext);
            },
          ),
        ],
        onSave: (_) async {
          final value = controller.text;
          if (value.trim().isEmpty) {
            await _settingsService.write(settings.SettingsService.watchPartyRelayUrl, null);
            return true;
          }
          final base = canonicalRelayBaseUrl(value);
          if (base == null) {
            sheetState?.call(() => invalid = true);
            return false;
          }
          await _settingsService.write(settings.SettingsService.watchPartyRelayUrl, base);
          return true;
        },
        onDispose: controller.dispose,
      );
      return;
    }
    await showScopedDialog<void>(
      context: context,
      builder: (_) => _RelayUrlDialog(settingsService: _settingsService),
    );
  }

  Future<void> _showClearImageCacheDialog() async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.settings.clearImageCache,
      message: t.settings.clearImageCacheDescription,
      confirmText: t.common.clear,
    );
    if (!confirmed) return;
    await _settingsService.clearImageCache();
    if (mounted) showSuccessSnackBar(context, t.settings.clearImageCacheSuccess);
  }

  Future<void> _showResetSettingsDialog() async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.settings.resetSettings,
      message: t.settings.resetSettingsDescription,
      confirmText: t.common.reset,
      isDestructive: true,
    );
    if (!mounted || !confirmed) return;
    final previousRootConfiguration = SettingsMutationService.captureRootConfiguration();
    await context.read<DownloadProvider>().resetDownloadLocation();
    await _settingsService.resetAllSettings();
    if (!mounted) return;
    final failures = await const SettingsMutationService().applyStoredEffects(
      context,
      previousRootConfiguration: previousRootConfiguration,
    );
    if (!mounted) return;
    // Every pref is reset either way; only some runtime effect declined, so the
    // reset itself is not a failure — name what did not take.
    if (failures.isEmpty) {
      showSuccessSnackBar(context, t.settings.resetSettingsSuccess);
    } else {
      showErrorSnackBar(context, failures.first.display);
    }
  }

  Future<void> _handleExportSettings() async {
    await guardSettingsOperation<void, SettingsExportException>(
      context,
      operation: 'Settings export',
      body: () async {
        final path = await (widget.settingsExporter ?? SettingsExportService.exportToFile)();
        if (!mounted || path == null) return;
        showSuccessSnackBar(context, t.settings.exportSettingsSuccess);
      },
    );
  }

  Future<void> _showImportSettingsDialog() async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.settings.importSettings,
      message: t.settings.importSettingsConfirm,
      confirmText: t.settings.importSettings,
    );
    if (!mounted || !confirmed) return;
    await _handleImportSettings();
  }

  Future<void> _handleImportSettings() async {
    await guardSettingsOperation<void, SettingsExportException>(
      context,
      operation: 'Settings import',
      body: () async {
        // The two typed import failures carry their own message, so they are
        // handled here instead of falling through to the generic guard.
        try {
          final previousRootConfiguration = SettingsMutationService.captureRootConfiguration();
          final result = await (widget.settingsImporter ?? SettingsExportService.importFromFile)();
          if (!mounted) return;
          if (result == null) return; // user cancelled file picker

          final hiddenLibrariesProvider = context.read<HiddenLibrariesProvider>();
          final librariesProvider = context.read<LibrariesProvider>();

          // Import wrote directly to SharedPreferences, bypassing `write`. Push
          // fresh values into active listenables before providers re-read settings.
          _settingsService.refreshListenables();
          await hiddenLibrariesProvider.refresh();
          unawaited(librariesProvider.refresh());
          if (!mounted) return;
          final failures = await const SettingsMutationService().applyStoredEffects(
            context,
            previousRootConfiguration: previousRootConfiguration,
          );

          if (!mounted) return;
          if (failures.isEmpty) {
            showSuccessSnackBar(context, t.settings.importSettingsSuccess);
          } else {
            showErrorSnackBar(context, failures.first.display);
          }
        } on NoUserSignedInException {
          if (mounted) showErrorSnackBar(context, t.settings.importSettingsNoUser);
        } on InvalidExportFileException {
          if (mounted) showErrorSnackBar(context, t.settings.importSettingsInvalidFile);
        }
      },
    );
  }

  Future<void> _checkForUpdates() async {
    setState(() => _isCheckingForUpdate = true);

    try {
      final updateInfo = await UpdateService.checkForUpdates();

      if (mounted) {
        setState(() {
          _updateInfo = updateInfo;
          _isCheckingForUpdate = false;
        });

        if (updateInfo == null || updateInfo['hasUpdate'] != true) {
          showAppSnackBar(context, t.update.latestVersion);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isCheckingForUpdate = false);
        showErrorSnackBar(context, t.update.checkFailed);
      }
    }
  }

  void _showUpdateDialog() {
    final updateInfo = _updateInfo;
    if (updateInfo == null) return;
    unawaited(
      showUpdateAvailableDialog(context, updateInfo, title: t.settings.updateAvailable, dismissLabel: t.common.close),
    );
  }
}

class _RelayUrlDialog extends StatefulWidget {
  final settings.SettingsService settingsService;

  const _RelayUrlDialog({required this.settingsService});

  @override
  State<_RelayUrlDialog> createState() => _RelayUrlDialogState();
}

class _RelayUrlDialogState extends State<_RelayUrlDialog> {
  late final TextEditingController _controller;
  final _saveFocusNode = FocusNode(debugLabel: 'WatchTogetherRelaySave');
  bool _relayUrlInvalid = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.settingsService.read(settings.SettingsService.watchPartyRelayUrl) ?? '',
    );
  }

  @override
  void dispose() {
    _saveFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    _controller.clear();
    await widget.settingsService.write(settings.SettingsService.watchPartyRelayUrl, null);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _save() async {
    final value = _controller.text;
    if (value.trim().isEmpty) {
      await widget.settingsService.write(settings.SettingsService.watchPartyRelayUrl, null);
      if (mounted) Navigator.pop(context);
      return;
    }

    final base = canonicalRelayBaseUrl(value);
    if (base == null) {
      setState(() => _relayUrlInvalid = true);
      return;
    }
    await widget.settingsService.write(settings.SettingsService.watchPartyRelayUrl, base);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t.settings.watchTogetherRelay),
      content: FocusableTextField(
        controller: _controller,
        decoration: InputDecoration(
          labelText: t.common.url,
          hintText: t.settings.watchTogetherRelayHint,
          errorText: _relayUrlInvalid ? t.settings.watchTogetherRelayInvalid : null,
        ),
        autofocus: true,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          if (_relayUrlInvalid) {
            setState(() => _relayUrlInvalid = false);
          }
        },
        onEditingComplete: () => _saveFocusNode.requestFocus(),
        onNavigateDown: _saveFocusNode.requestFocus,
      ),
      actions: [
        DialogActionButton(onPressed: _reset, label: t.settings.resetToDefault),
        DialogActionButton(onPressed: () => Navigator.pop(context), label: t.common.cancel),
        DialogActionButton(focusNode: _saveFocusNode, onPressed: _save, label: t.common.save),
      ],
    );
  }
}

/// A page opened from the single column. When the device turns to a landscape
/// tablet while it is the page on top, it closes and the two columns show the
/// same category (its state lives in the settings, so nothing is lost).
class _SectionPage extends StatefulWidget {
  const _SectionPage({required this.id, required this.onLandscape, required this.child});

  final String id;
  final ValueChanged<String> onLandscape;
  final Widget child;

  @override
  State<_SectionPage> createState() => _SectionPageState();
}

class _SectionPageState extends State<_SectionPage> {
  bool _moving = false;

  @override
  Widget build(BuildContext context) {
    if (!_moving && KinoraDesktopSettings.tabletTwoPane(context)) {
      _moving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Subscribes on purpose: coming back to the front rebuilds this page, which tries again.
        final route = ModalRoute.of(context);
        if (route == null || !route.isCurrent) {
          // A deeper page is open above: leave it all as it is.
          _moving = false;
          return;
        }
        widget.onLandscape(widget.id);
        Navigator.of(context).pop();
      });
    }
    return widget.child;
  }
}
