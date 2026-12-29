import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_text_field.dart';
import '../../../i18n/strings.g.dart';
import '../../../services/jellyfin_lan_discovery_service.dart';
import '../../../widgets/app_icon.dart';
import '../../loader.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_list.dart';
import '../tv_text_field.dart';
import '../tv_tokens.dart';
import 'tv_form_page.dart';

/// "Add Jellyfin / Emby server" on TV, the same two steps as everywhere else:
/// find the server (typed, or one found on the network), then sign in (user and
/// password, or Quick Connect). The screen keeps the state and the sign-in.
class KTvAddJellyfin extends StatefulWidget {
  const KTvAddJellyfin({
    super.key,
    required this.product,
    required this.exampleUrl,
    required this.formKey,
    required this.url,
    required this.username,
    required this.password,
    required this.urlFocus,
    required this.findFocus,
    required this.changeFocus,
    required this.usernameFocus,
    required this.passwordFocus,
    required this.signInFocus,
    required this.quickConnectFocus,
    required this.cancelFocus,
    required this.serverFocus,
    required this.busy,
    required this.discovering,
    required this.servers,
    required this.serverName,
    required this.serverVersion,
    required this.quickConnectEnabled,
    required this.quickConnectCode,
    required this.error,
    required this.urlValidator,
    required this.usernameValidator,
    required this.onUrlChanged,
    required this.onFind,
    required this.onUseServer,
    required this.onChangeServer,
    required this.onSignIn,
    required this.onQuickConnect,
    required this.onCancelQuickConnect,
  });

  final String product;
  final String exampleUrl;
  final GlobalKey<FormState> formKey;
  final TextEditingController url;
  final TextEditingController username;
  final TextEditingController password;
  final FocusNode urlFocus;
  final FocusNode findFocus;
  final FocusNode changeFocus;
  final FocusNode usernameFocus;
  final FocusNode passwordFocus;
  final FocusNode signInFocus;
  final FocusNode quickConnectFocus;
  final FocusNode cancelFocus;

  /// The node of a server found on the network.
  final FocusNode Function(DiscoveredJellyfinServer server) serverFocus;
  final bool busy;
  final bool discovering;
  final List<DiscoveredJellyfinServer> servers;

  /// Null until the server answered: the first step.
  final String? serverName;
  final String? serverVersion;
  final bool quickConnectEnabled;
  final String? quickConnectCode;
  final String? error;
  final FormFieldValidator<String> urlValidator;
  final FormFieldValidator<String> usernameValidator;
  final ValueChanged<String> onUrlChanged;
  final VoidCallback onFind;
  final ValueChanged<DiscoveredJellyfinServer> onUseServer;
  final VoidCallback onChangeServer;
  final VoidCallback onSignIn;
  final VoidCallback onQuickConnect;
  final VoidCallback onCancelQuickConnect;

  @override
  State<KTvAddJellyfin> createState() => _KTvAddJellyfinState();
}

class _KTvAddJellyfinState extends State<KTvAddJellyfin> {
  final _grid = KTvFormGrid();

  @override
  void didUpdateWidget(KTvAddJellyfin old) {
    super.didUpdateWidget(old);
    // The code went (cancelled, expired): back to the button that asked for it.
    if (old.quickConnectCode != null && widget.quickConnectCode == null) {
      _afterFrame(() => _grid.focus(widget.quickConnectFocus));
    } else if ((old.busy && !widget.busy) || (old.serverName != null && widget.serverName == null)) {
      // A step that swaps or disables the focused control must not leave the D-pad nowhere.
      _afterFrame(() {
        final focused = FocusManager.instance.primaryFocus;
        if (focused != null && focused is! FocusScopeNode && focused.context != null) return;
        _grid.focus(widget.serverName == null ? widget.urlFocus : widget.usernameFocus);
      });
    }
  }

  /// Runs after the screen's own focus request, if it made one.
  void _afterFrame(VoidCallback move) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
        if (widget.quickConnectCode == null) move();
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  @override
  void dispose() {
    _grid.dispose();
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    FocusNode node,
    String label, {
    FormFieldValidator<String>? validator,
    TextInputAction? action,
    VoidCallback? onSubmitted,
    bool obscure = false,
  }) {
    return KTvTextField(
      controller: controller,
      node: node,
      label: label,
      validator: validator,
      action: action,
      obscure: obscure,
      enabled: !widget.busy,
      presentation: TvTextInputPresentation.automatic,
      onSubmitted: widget.busy ? null : onSubmitted,
      onUp: () => _grid.up(node),
      onDown: () => _grid.down(node),
      onLeft: () => _grid.left(node),
      onRight: () {},
    );
  }

  /// A button that does nothing while a step runs, with the spinner before its label.
  Widget _action(FocusNode node, String label, IconData icon, VoidCallback onSelect, {bool primary = false}) {
    final spinning = primary && widget.busy;
    return KTvButton(
      focusNode: node,
      primary: primary,
      expand: true,
      icon: spinning ? null : icon,
      leading: spinning ? const RepaintBoundary(child: KLoader(size: 30, color: KColors.textSecondary)) : null,
      label: label,
      onSelect: () {
        if (!widget.busy) onSelect();
      },
    );
  }

  List<Widget> _codeView(String code) {
    return [
      Text(t.auth.quickConnectInstructions, textAlign: TextAlign.center, style: kTvFormBody),
      const SizedBox(height: 32),
      Center(
        child: Text(
          code,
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
      Text(t.auth.quickConnectWaiting, textAlign: TextAlign.center, style: kTvFormNote),
      if (widget.error != null) ...[
        const SizedBox(height: 16),
        Text(widget.error!, textAlign: TextAlign.center, style: kTvFormError),
      ],
      const SizedBox(height: 40),
      KTvButton(
        focusNode: widget.cancelFocus,
        expand: true,
        label: t.auth.quickConnectCancel,
        onSelect: widget.onCancelQuickConnect,
      ),
    ];
  }

  List<Widget> _findStep() {
    final servers = widget.servers;
    return [
      if (widget.discovering) ...[
        const SizedBox(height: 24),
        Row(
          children: [
            const RepaintBoundary(child: KLoader(size: 30, color: KColors.textSecondary)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(t.addServer.searchingLocalMediaBrowserServers(product: widget.product), style: kTvFormNote),
            ),
          ],
        ),
      ] else if (servers.isNotEmpty) ...[
        const SizedBox(height: 28),
        Text(t.addServer.localMediaBrowserServers(product: widget.product), style: kTvFormLabel),
        const SizedBox(height: 16),
        KTvListGroup(
          children: [
            for (final server in servers)
              KTvListRow(
                focusNode: widget.serverFocus(server),
                icon: Symbols.dns_rounded,
                label: server.name,
                subtitle: server.address,
                chevron: true,
                onSelect: () {
                  if (!widget.busy) widget.onUseServer(server);
                },
              ),
          ],
        ),
      ],
      const SizedBox(height: 32),
      _action(widget.findFocus, t.addServer.findServer, Symbols.travel_explore_rounded, widget.onFind, primary: true),
    ];
  }

  List<Widget> _signInStep(String serverName) {
    return [
      const SizedBox(height: 24),
      Row(
        children: [
          const AppIcon(Symbols.cloud_done_rounded, fill: 1, size: 34, color: KColors.text),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(serverName, maxLines: 1, overflow: TextOverflow.ellipsis, style: kTvFormLabel),
                Text('${widget.product} ${widget.serverVersion}', style: kTvFormNote),
              ],
            ),
          ),
          const SizedBox(width: 16),
          KTvButton(
            focusNode: widget.changeFocus,
            size: KTvButtonSize.compact,
            label: t.addServer.change,
            onSelect: () {
              if (!widget.busy) widget.onChangeServer();
            },
          ),
        ],
      ),
      const SizedBox(height: 24),
      _field(
        widget.username,
        widget.usernameFocus,
        t.addServer.username,
        validator: widget.usernameValidator,
        action: TextInputAction.next,
        onSubmitted: widget.passwordFocus.requestFocus,
      ),
      const SizedBox(height: 16),
      _field(
        widget.password,
        widget.passwordFocus,
        t.addServer.password,
        obscure: true,
        action: TextInputAction.done,
        onSubmitted: widget.onSignIn,
      ),
      const SizedBox(height: 32),
      _action(widget.signInFocus, t.addServer.signIn, Symbols.login_rounded, widget.onSignIn, primary: true),
      if (widget.quickConnectEnabled) ...[
        const SizedBox(height: KTv.buttonGap),
        _action(widget.quickConnectFocus, t.auth.useQuickConnect, Symbols.tap_and_play_rounded, widget.onQuickConnect),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.quickConnectCode;
    final serverName = widget.serverName;
    _grid
      ..rows = code != null
          ? [
              [widget.cancelFocus],
            ]
          : [
              [widget.urlFocus],
              if (serverName == null) ...[
                if (!widget.discovering)
                  for (final server in widget.servers) [widget.serverFocus(server)],
                [widget.findFocus],
              ] else ...[
                [widget.changeFocus],
                [widget.usernameFocus],
                [widget.passwordFocus],
                [widget.signInFocus],
                [widget.quickConnectFocus],
              ],
            ]
      ..fields = {widget.urlFocus, widget.usernameFocus, widget.passwordFocus};
    return KTvFormPage(
      grid: _grid,
      title: t.addServer.addMediaBrowserTitle(product: widget.product),
      child: Form(
        key: widget.formKey,
        child: KTvFormCard(
          children: code != null
              ? _codeView(code)
              : [
                  Text(t.addServer.serverUrls, style: kTvFormLabel),
                  const SizedBox(height: 16),
                  KTvTextField(
                    controller: widget.url,
                    node: widget.urlFocus,
                    // URL example — intentionally not localized.
                    label: widget.exampleUrl,
                    validator: widget.urlValidator,
                    autofocus: true,
                    autoOpen: deferredUrlFieldAutoOpen,
                    keyboardType: TextInputType.url,
                    minLines: 1,
                    maxLines: 4,
                    enabled: !widget.busy,
                    action: TextInputAction.go,
                    onChanged: widget.onUrlChanged,
                    onSubmitted: widget.busy ? null : widget.onFind,
                    onUp: () => _grid.up(widget.urlFocus),
                    onDown: () => _grid.down(widget.urlFocus),
                    onLeft: () => _grid.left(widget.urlFocus),
                    onRight: () {},
                  ),
                  if (serverName == null) ...[
                    const SizedBox(height: 12),
                    Text(t.addServer.serverUrlsHelper, style: kTvFormNote),
                    ..._findStep(),
                  ] else
                    ..._signInStep(serverName),
                  if (widget.error != null) ...[
                    const SizedBox(height: 24),
                    Text(widget.error!, textAlign: TextAlign.center, style: kTvFormError),
                  ],
                ],
        ),
      ),
    );
  }
}
