import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../connection/connection.dart' show JellyfinConnection;
import '../../../exceptions/media_server_exceptions.dart';
import '../../../focus/dpad_navigator.dart';
import '../../../focus/focusable_text_field.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_browser_dialect.dart';
import '../../../profiles/active_profile_binder.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../profiles/profile.dart';
import '../../../profiles/profile_connection.dart';
import '../../../screens/profile/profile_switch_screen.dart';
import '../../../screens/settings/connection_persistence.dart';
import '../../../services/jellyfin_auth_header.dart';
import '../../../services/jellyfin_auth_service.dart';
import '../../../services/jellyfin_endpoint_discovery.dart';
import '../../../services/storage_service.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/app_version.dart';
import '../../../utils/device_identity.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_page_route.dart';
import '../tv_tokens.dart';
import '../../loader.dart';

/// Saves a freshly authenticated Jellyfin / Emby connection and binds it to a
/// profile; true when it stuck. The same steps the classic add-server screen
/// takes after its sign-in (first-run profile, profile pick, bind).
typedef KTvJellyfinPersist = Future<bool> Function(BuildContext context, JellyfinConnection connection);

/// The Jellyfin / Emby card of the TV "Conectar" view (Conectar mockup): the
/// server address, user and password as D-pad focusable fields (Select opens
/// the system keyboard), "Conectar a Jellyfin", "Conectar a Emby" and "Usar
/// Quick Connect".
///
/// The sign-in itself is the existing [JellyfinConnectionAuthService] flow
/// (probe the endpoint, `authenticateByName`, or Quick Connect); this widget is
/// only its TV surface.
class KTvJellyfinPanel extends StatefulWidget {
  const KTvJellyfinPanel({
    super.key,
    required this.firstField,
    required this.onUp,
    required this.onLeft,
    required this.onConnected,
    this.prepare,
    @visibleForTesting this.authServiceFactory,
    @visibleForTesting this.persist,
  });

  /// Focus node of the server field (Down from the backend switch lands here).
  final FocusNode firstField;

  /// Up from the server field: back to the backend switch.
  final VoidCallback onUp;

  /// Left from any control: back to the backend switch.
  final VoidCallback onLeft;

  /// The connection was saved; the screen moves on.
  final VoidCallback onConnected;

  /// Runs before a sign-in starts; false cancels it (the auth screen's local
  /// data recovery check).
  final Future<bool> Function()? prepare;

  final FutureOr<JellyfinConnectionAuthService> Function(MediaBrowserDialect dialect)? authServiceFactory;
  final KTvJellyfinPersist? persist;

  @override
  State<KTvJellyfinPanel> createState() => _KTvJellyfinPanelState();
}

class _KTvJellyfinPanelState extends State<KTvJellyfinPanel> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _userNode = FocusNode(debugLabel: 'KTvJelly.user');
  final _passwordNode = FocusNode(debugLabel: 'KTvJelly.password');
  final _goNode = FocusNode(debugLabel: 'KTvJelly.connect');
  final _embyNode = FocusNode(debugLabel: 'KTvJelly.emby');
  final _quickNode = FocusNode(debugLabel: 'KTvJelly.quickConnect');
  final _cancelNode = FocusNode(debugLabel: 'KTvJelly.cancelQuickConnect');

  bool _busy = false;
  bool _preparing = false;
  String? _error;
  String? _quickCode;

  /// Generation of the sign-in run that owns [_busy] and may apply results.
  /// Starting a run, cancelling Quick Connect and disposing all bump it, so a
  /// superseded run's late finish is ignored.
  int _runId = 0;

  @override
  void dispose() {
    _runId++;
    for (final c in [_server, _user, _password]) {
      c.dispose();
    }
    for (final n in [_userNode, _passwordNode, _goNode, _embyNode, _quickNode, _cancelNode]) {
      n.dispose();
    }
    super.dispose();
  }

  Future<JellyfinConnectionAuthService> _auth(MediaBrowserDialect dialect) async {
    final factory = widget.authServiceFactory;
    if (factory != null) return await factory(dialect);
    final clientVersion = (await AppVersion.current()).versionOrUnknown;
    final identity = await DeviceIdentityService.resolve();
    return JellyfinConnectionAuthService(
      clientName: jellyfinClientName(identity),
      clientVersion: clientVersion,
      deviceName: jellyfinDeviceName(identity),
      dialect: dialect,
    );
  }

  Future<(JellyfinConnectionAuthService, JellyfinEndpointRaceResult)?> _probe(MediaBrowserDialect dialect) async {
    final input = JellyfinEndpointDiscovery.buildUserInputCandidates(
      JellyfinEndpointDiscovery.parseUserEnteredUrls(_server.text),
      dialect: dialect,
    );
    if (input.probeBaseUrls.isEmpty) {
      setState(() => _error = t.addServer.enterMediaBrowserUrlError(product: dialect.productName));
      widget.firstField.requestFocus();
      return null;
    }
    final auth = await _auth(dialect);
    final endpoint = await auth.raceEndpoints(
      input.probeBaseUrls,
      baseUrlsToPersist: input.explicitBaseUrls,
      baseUrlValidationGroups: input.validationBaseUrlGroups,
    );
    return (auth, endpoint);
  }

  String _mapError(Object e, {required String Function(String) generic}) {
    if (e is MediaServerUrlException) return e.display ?? e.message;
    if (e is MediaServerAuthException) return e.display ?? e.message;
    appLogger.e('TV Jellyfin sign-in failed', error: e);
    return generic(e.toString());
  }

  Future<void> _run(
    Future<void> Function(bool Function() active) body, {
    required String Function(String) generic,
  }) async {
    if (_busy || _preparing) return;
    final prepare = widget.prepare;
    if (prepare != null) {
      // prepare() is async (database recovery): a second press while it runs
      // must not start a second sign-in.
      _preparing = true;
      try {
        if (!await prepare()) return;
      } finally {
        _preparing = false;
      }
    }
    if (!mounted) return;
    final id = ++_runId;
    bool active() => mounted && id == _runId;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await body(active);
    } catch (e) {
      if (active()) setState(() => _error = _mapError(e, generic: generic));
    } finally {
      if (active()) setState(() => _busy = false);
    }
  }

  Future<void> _signIn(MediaBrowserDialect dialect) {
    return _run((_) async {
      final probed = await _probe(dialect);
      if (probed == null) return;
      final (auth, endpoint) = probed;
      final storage = await StorageService.getInstance();
      final deviceId = await storage.getOrCreateClientIdentifier();
      final connection = await auth.authenticateByName(
        baseUrl: endpoint.activeBaseUrl,
        baseUrls: endpoint.baseUrls,
        username: _user.text,
        password: _password.text,
        deviceId: deviceId,
        serverInfo: endpoint.serverInfo,
      );
      if (!mounted) return;
      await _finish(connection);
    }, generic: (e) => t.addServer.signInFailed(error: e));
  }

  Future<void> _quickConnect() {
    const dialect = MediaBrowserDialect.jellyfin;
    return _run((active) async {
      final probed = await _probe(dialect);
      if (probed == null) return;
      final (auth, endpoint) = probed;
      final info = endpoint.serverInfo;
      final supported = (info.dialect ?? dialect).supportsQuickConnect;
      if (!supported || !await auth.isQuickConnectEnabled(endpoint.activeBaseUrl)) {
        if (active()) setState(() => _error = t.auth.quickConnectUnavailable);
        return;
      }
      final storage = await StorageService.getInstance();
      final deviceId = await storage.getOrCreateClientIdentifier();
      bool aborted() => !active();
      final initiation = await auth.initiateQuickConnect(baseUrl: endpoint.activeBaseUrl, deviceId: deviceId);
      if (aborted()) return;
      setState(() {
        _quickCode = initiation.code;
        _busy = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cancelNode.requestFocus();
      });
      final connection = await auth.authenticateByQuickConnect(
        baseUrl: endpoint.activeBaseUrl,
        baseUrls: endpoint.baseUrls,
        secret: initiation.secret,
        deviceId: deviceId,
        serverInfo: info,
        shouldCancel: aborted,
      );
      if (aborted()) return;
      if (connection == null) {
        setState(() {
          _quickCode = null;
          _error = t.auth.quickConnectExpired;
        });
        return;
      }
      await _finish(connection);
    }, generic: (e) => t.addServer.quickConnectFailed(error: e));
  }

  void _cancelQuickConnect({bool refocus = true}) {
    _runId++;
    setState(() {
      _quickCode = null;
      _busy = false;
    });
    if (!refocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _quickNode.requestFocus();
    });
  }

  /// Cancel button keys: Left stops the poll and leaves the card like every
  /// other control's Left (otherwise focus would leave with the poll running);
  /// the rest stay on the button.
  KeyEventResult _cancelKey(KeyEvent event) {
    if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _cancelQuickConnect(refocus: false);
      widget.onLeft();
      return KeyEventResult.handled;
    }
    return _buttonKey(event);
  }

  Future<void> _finish(JellyfinConnection connection) async {
    final persist = widget.persist ?? persistTvJellyfinConnection;
    final ok = await persist(context, connection);
    if (ok && mounted) widget.onConnected();
  }

  @override
  Widget build(BuildContext context) {
    final code = _quickCode;
    return Container(
      width: 900,
      padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 40),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: const BorderRadius.all(Radius.circular(42)),
        border: Border.all(color: const Color(0x12FFFFFF), width: 2),
      ),
      child: Material(type: MaterialType.transparency, child: code != null ? _quickConnectView(code) : _form()),
    );
  }

  Widget _header() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgPicture.asset(
              'assets/kinora/brands/jellyfin.svg',
              height: 40,
              colorFilter: const ColorFilter.mode(KColors.text, BlendMode.srcIn),
            ),
            const SizedBox(width: 14),
            Text(
              t.welcome.jellyfinCardTitle,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 38,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: KColors.text,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          t.welcome.jellyfinInstructions,
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 24, height: 1.35, color: Color(0xB3FFFFFF)),
        ),
      ],
    );
  }

  Widget _form() {
    const jellyfin = MediaBrowserDialect.jellyfin;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(),
        const SizedBox(height: 28),
        _Field(
          key: const ValueKey('ktv-jelly-server'),
          controller: _server,
          node: widget.firstField,
          label: t.welcome.serverAddress,
          keyboardType: TextInputType.url,
          action: TextInputAction.next,
          enabled: !_busy,
          onUp: widget.onUp,
          onDown: _userNode.requestFocus,
          onSubmitted: _userNode.requestFocus,
        ),
        const SizedBox(height: 16),
        _Field(
          key: const ValueKey('ktv-jelly-user'),
          controller: _user,
          node: _userNode,
          label: t.addServer.username,
          action: TextInputAction.next,
          enabled: !_busy,
          onUp: widget.firstField.requestFocus,
          onDown: _passwordNode.requestFocus,
          onSubmitted: _passwordNode.requestFocus,
        ),
        const SizedBox(height: 16),
        _Field(
          key: const ValueKey('ktv-jelly-password'),
          controller: _password,
          node: _passwordNode,
          label: t.addServer.password,
          obscure: true,
          action: TextInputAction.go,
          enabled: !_busy,
          onUp: _userNode.requestFocus,
          onDown: _goNode.requestFocus,
          onSubmitted: () => unawaited(_signIn(jellyfin)),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: const BoxDecoration(
            color: Color(0x12FFFFFF),
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
          child: Text(
            t.welcome.keyboardHint,
            style: const TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, color: Color(0xB3FFFFFF)),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, color: KTv.danger),
          ),
        ],
        const SizedBox(height: 26),
        _ConnectButton(
          node: _goNode,
          busy: _busy,
          label: t.auth.connectToMediaBrowser(product: jellyfin.productName),
          onSelect: () => unawaited(_signIn(jellyfin)),
          onKey: (e) => _buttonKey(e, up: _passwordNode, down: _embyNode),
        ),
        const SizedBox(height: KTv.buttonGap),
        LayoutBuilder(builder: _secondaryButtons),
      ],
    );
  }

  /// Emby and Quick Connect: halves of one line, or one under the other in the languages whose labels need more.
  Widget _secondaryButtons(BuildContext context, BoxConstraints constraints) {
    final embyLabel = t.auth.connectToMediaBrowser(product: MediaBrowserDialect.emby.productName);
    final quickLabel = t.auth.useQuickConnect;
    final half = (constraints.maxWidth - KTv.buttonGap) / 2;
    bool fits(String label) => KTvButtonSize.regular.widthFor(context, label) <= half;
    final quick = MediaBrowserDialect.jellyfin.supportsQuickConnect;
    final stacked = quick && !(fits(embyLabel) && fits(quickLabel));
    final embyButton = KTvButton(
      focusNode: _embyNode,
      expand: true,
      label: embyLabel,
      onSelect: () => unawaited(_signIn(MediaBrowserDialect.emby)),
      onKeyEvent: (_, e) => stacked
          ? _buttonKey(e, up: _goNode, down: _quickNode)
          : _buttonKey(e, up: _goNode, right: quick ? _quickNode : null),
    );
    if (!quick) return embyButton;
    final quickButton = KTvButton(
      focusNode: _quickNode,
      expand: true,
      label: quickLabel,
      onSelect: () => unawaited(_quickConnect()),
      onKeyEvent: (_, e) => stacked ? _buttonKey(e, up: _embyNode) : _buttonKey(e, up: _goNode, left: _embyNode),
    );
    return stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              embyButton,
              const SizedBox(height: KTv.buttonGap),
              quickButton,
            ],
          )
        : Row(
            children: [
              Expanded(child: embyButton),
              const SizedBox(width: KTv.buttonGap),
              Expanded(child: quickButton),
            ],
          );
  }

  KeyEventResult _buttonKey(KeyEvent event, {FocusNode? up, FocusNode? down, FocusNode? left, FocusNode? right}) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    FocusNode? target;
    if (key == LogicalKeyboardKey.arrowUp) {
      target = up;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      target = down;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      if (left == null) {
        widget.onLeft();
        return KeyEventResult.handled;
      }
      target = left;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      target = right;
    } else {
      return KeyEventResult.ignored;
    }
    target?.requestFocus();
    return KeyEventResult.handled;
  }

  Widget _quickConnectView(String code) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(),
        const SizedBox(height: 28),
        Text(
          t.auth.quickConnectInstructions,
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 26, height: 1.35, color: Color(0xB3FFFFFF)),
        ),
        const SizedBox(height: 28),
        Center(
          child: Text(
            code,
            key: const ValueKey('ktv-jelly-code'),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 104,
              fontWeight: FontWeight.w800,
              letterSpacing: 12,
              color: KColors.text,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          t.auth.quickConnectWaiting,
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, color: Color(0x8CFFFFFF)),
        ),
        const SizedBox(height: 32),
        KTvButton(
          focusNode: _cancelNode,
          expand: true,
          label: t.auth.quickConnectCancel,
          onSelect: _cancelQuickConnect,
          onKeyEvent: (_, event) => _cancelKey(event),
        ),
      ],
    );
  }
}

/// The card's text field: a filled 84 px row. Select opens the system
/// keyboard (the shared `FocusableTextField` host does that on TV); Up / Down
/// move to the neighbouring control.
class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.controller,
    required this.node,
    required this.label,
    required this.onUp,
    required this.onDown,
    required this.onSubmitted,
    required this.action,
    this.keyboardType,
    this.obscure = false,
    this.enabled = true,
  });

  final TextEditingController controller;
  final FocusNode node;
  final String label;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onSubmitted;
  final TextInputAction action;
  final TextInputType? keyboardType;
  final bool obscure;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: node,
      builder: (context, _) {
        final focused = node.hasFocus;
        return AnimatedScale(
          scale: focused ? 1.03 : 1,
          duration: KTvKeyRepeat.pick(KTv.focusDuration, KTvKeyRepeat.fastFocus),
          curve: KTvKeyRepeat.curve,
          child: Container(
            height: 84,
            decoration: BoxDecoration(
              color: const Color(0x1AFFFFFF),
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 4),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 22),
            alignment: Alignment.center,
            child: FocusableTextField(
              controller: controller,
              focusNode: node,
              enabled: enabled,
              obscureText: obscure,
              keyboardType: keyboardType,
              textInputAction: action,
              autocorrect: false,
              enableSuggestions: false,
              maxLines: 1,
              tvTextInputPresentation: TvTextInputPresentation.platform,
              onNavigateUp: onUp,
              onNavigateDown: onDown,
              onSubmitted: (_) => onSubmitted(),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 28,
                fontWeight: FontWeight.w600,
                color: KColors.text,
              ),
              decoration: InputDecoration(
                labelText: label,
                floatingLabelBehavior: FloatingLabelBehavior.never,
                labelStyle: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w500,
                  color: Color(0x8CFFFFFF),
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "Conectar", as wide as the card; the spinner of a running sign-in sits
/// before its label, in the colour the button's text has.
class _ConnectButton extends StatefulWidget {
  const _ConnectButton({
    required this.node,
    required this.label,
    required this.onSelect,
    required this.onKey,
    required this.busy,
  });

  final FocusNode node;
  final bool busy;
  final String label;
  final VoidCallback onSelect;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  State<_ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<_ConnectButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return KTvButton(
      focusNode: widget.node,
      primary: true,
      expand: true,
      label: widget.label,
      leading: widget.busy
          ? RepaintBoundary(child: KLoader(size: 30, color: _focused ? KTv.onFocus : KColors.text))
          : null,
      onSelect: widget.onSelect,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: (_, event) => widget.onKey(event),
    );
  }
}

/// The classic add-server screen's persistence step for a TV sign-in: provision
/// the first-run profile (or ask which profile owns the connection), save the
/// connection bound to it and rebind the active profile. False when nothing
/// could be saved.
Future<bool> persistTvJellyfinConnection(BuildContext context, JellyfinConnection connection) async {
  final activeProvider = context.read<ActiveProfileProvider>();
  await activeProvider.initialize();
  if (!context.mounted) return false;
  var boundProfile = activeProvider.active;
  final hasProfiles = activeProvider.profiles.isNotEmpty;
  if (boundProfile == null && hasProfiles) {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push<bool>(kinoraTvAwareRoute(builder: (_) => const ProfileSwitchScreen(requireSelection: true)));
    if (!context.mounted) return false;
    boundProfile = activeProvider.active;
    if (boundProfile == null) return false;
  }

  Profile? firstRunProfile;
  if (boundProfile == null && !hasProfiles) {
    final now = DateTime.now();
    firstRunProfile = Profile.local(
      id: 'local-${const Uuid().v4()}',
      displayName: connection.userName.isNotEmpty ? connection.userName : connection.serverName,
      sortOrder: now.millisecondsSinceEpoch,
      createdAt: now,
    );
    boundProfile = firstRunProfile;
  }
  final bind = boundProfile;
  if (bind == null) return false;

  await persistAndBindConnection(
    context: context,
    connection: connection,
    bindToProfile: ProfileConnection(
      profileId: bind.id,
      connectionId: connection.id,
      userToken: connection.accessToken,
      userIdentifier: connection.userId,
      tokenAcquiredAt: DateTime.now(),
    ),
    firstRunProfile: firstRunProfile,
  );
  if (!context.mounted) return false;
  if (bind.id == activeProvider.activeId) {
    await context.read<ActiveProfileBinder>().rebindIfActive(bind.id);
  }
  return context.mounted;
}
