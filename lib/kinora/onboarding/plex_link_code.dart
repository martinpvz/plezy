import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../exceptions/media_server_exceptions.dart';
import '../../focus/dpad_navigator.dart';
import '../../i18n/strings.g.dart';
import '../../services/plex_auth_service.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_helper.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import '../tokens.dart';
import '../tv/tv_button.dart';
import '../tv/tv_text_swap.dart';
import '../tv/tv_tokens.dart';
import 'welcome_view.dart';
import '../loader.dart';

/// Plex sign-in for the phone onboarding (docs/design/Conectar.dc.html): a
/// short plex.tv/link PIN shown as big glass code boxes while the existing
/// [PlexAuthService] polls for the claim. An expired PIN is replaced with a
/// fresh one. The token goes to [onTokenReceived], exactly like
/// `PlexPinAuthFlow`.
class KPlexLinkCode extends StatefulWidget {
  const KPlexLinkCode({
    super.key,
    required this.onTokenReceived,
    this.serviceFactory,
    this.footer,
    this.initializeService = true,
    this.tv = false,
    this.tvFocusNode,
    this.onTvUp,
  });

  final Future<void> Function(String token) onTokenReceived;

  /// Test seam; defaults to [PlexAuthService.create].
  final Future<PlexAuthService> Function()? serviceFactory;

  /// Extra actions under the buttons (e.g. the browser sign-in).
  final Widget? footer;

  /// False in tests that must not open an HTTP client; the boxes stay empty.
  final bool initializeService;

  /// The TV look: a 900 px card on the 1920 canvas with the QR beside its
  /// instructions, the code under them and one D-pad button. The sign-in logic
  /// is the same.
  final bool tv;

  /// TV: the focus node of the card's button, and what Up from it does.
  final FocusNode? tvFocusNode;
  final VoidCallback? onTvUp;

  @override
  State<KPlexLinkCode> createState() => _KPlexLinkCodeState();
}

class _KPlexLinkCodeState extends State<KPlexLinkCode> {
  static final Uri _linkUri = Uri.parse('https://plex.tv/link');

  PlexAuthService? _service;
  String? _code;
  String? _error;
  int _attempt = 0;
  bool _initializing = false;
  FocusNode? _ownNode;

  FocusNode get _tvNode => widget.tvFocusNode ?? (_ownNode ??= FocusNode(debugLabel: 'KPlexLinkCode.new'));

  @override
  void initState() {
    super.initState();
    if (widget.initializeService) unawaited(_init());
  }

  Future<void> _init() async {
    _initializing = true;
    try {
      final svc = await (widget.serviceFactory?.call() ?? PlexAuthService.create());
      if (!mounted) {
        svc.dispose();
        return;
      }
      _service = svc;
      _initializing = false;
      await _run();
    } catch (e) {
      _initializing = false;
      appLogger.w('Plex link code: service init failed', error: e);
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// Expired PINs are renewed on their own this many times; then the screen
  /// waits for the user ("Código nuevo") instead of polling plex.tv forever.
  static const int maxAutoRenewals = 3;
  int _renewals = 0;
  bool _expired = false;

  Future<void> _run({bool auto = false}) async {
    final svc = _service;
    if (svc == null) return;
    final attempt = ++_attempt;
    _renewals = auto ? _renewals + 1 : 0;
    setState(() {
      _code = null;
      _error = null;
      _expired = false;
    });
    try {
      final pin = await svc.createPin(strong: false);
      if (!_current(attempt)) return;
      final id = pin['id'] as int;
      setState(() => _code = (pin['code'] as String).toUpperCase());
      final token = await svc.pollPinUntilClaimed(
        id,
        timeout: const Duration(minutes: 10),
        shouldCancel: () => !_current(attempt),
      );
      if (!_current(attempt)) return;
      if (token == null) {
        // Expired unclaimed: show a fresh code rather than a dead one, a few
        // times; a TV left on this screen must not poll plex.tv all night.
        if (_renewals >= maxAutoRenewals) {
          setState(() {
            _code = null;
            _expired = true;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _expired && widget.tv) _tvNode.requestFocus();
          });
          return;
        }
        unawaited(_run(auto: true));
        return;
      }
      await widget.onTokenReceived(token);
      // Still here means the caller could not use the token (it shows its own
      // error); the claimed code is spent, so offer a fresh one.
      if (_current(attempt) && mounted && (ModalRoute.of(context)?.isCurrent ?? true)) unawaited(_run());
    } catch (e) {
      appLogger.w('Plex link code auth failed', error: e);
      if (!_current(attempt)) return;
      setState(() {
        _code = null;
        _error = switch (e) {
          MediaServerPinExpiredException() => t.addServer.pinExpired,
          MediaServerAuthException(:final display, :final message) => display ?? message,
          MediaServerHttpException(:final display, :final message) =>
            display ?? t.addServer.couldNotReachServer(error: message),
          _ => e.toString(),
        };
      });
    }
  }

  bool _current(int attempt) => mounted && attempt == _attempt;

  @override
  void dispose() {
    _attempt++;
    _service?.dispose();
    _ownNode?.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    final code = _code;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) showAppSnackBar(context, t.welcome.codeCopied);
  }

  Future<void> _openLink() async {
    try {
      await launchUrl(_linkUri, mode: LaunchMode.externalApplication);
    } catch (e) {
      appLogger.w('Could not open plex.tv/link', error: e);
    }
  }

  /// TV: the card's one button. A service that failed to start is started
  /// again, so the button is never a dead end.
  void _newCode() {
    if (_service != null) {
      unawaited(_run());
    } else if (widget.initializeService && !_initializing) {
      setState(() => _error = null);
      unawaited(_init());
    }
  }

  KeyEventResult _tvKey(FocusNode _, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      widget.onTvUp?.call();
      return KeyEventResult.handled;
    }
    // The card's only control: the other directions have nowhere to go.
    if (key.isDpadDirection) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  Widget _buildTv(BuildContext context) {
    final code = _code;
    final error = _error;
    final failed = error != null || _expired;
    final chars = (code ?? '').split('');
    final count = chars.isEmpty ? 4 : chars.length;
    const white = Color(0xFFFFFFFF);
    const link = 'plex.tv/link';
    final body = t.welcome.plexScanBody(link: link);
    final linkAt = body.indexOf(link);
    return Container(
      width: 900,
      padding: const EdgeInsets.all(64),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: const BorderRadius.all(Radius.circular(42)),
        border: Border.all(color: const Color(0x12FFFFFF), width: 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: t.auth.scanQRToSignIn,
                image: true,
                child: Container(
                  width: 300,
                  height: 300,
                  padding: const EdgeInsets.all(24),
                  decoration: const BoxDecoration(color: white, borderRadius: BorderRadius.all(Radius.circular(28))),
                  child: QrImageView(data: _linkUri.toString(), padding: EdgeInsets.zero),
                ),
              ),
              const SizedBox(width: 56),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The word fills only the middle of the file's square: cut to it, so it starts at the text's edge.
                    SizedBox(
                      width: 96,
                      height: 42,
                      child: FittedBox(
                        fit: BoxFit.cover,
                        clipBehavior: Clip.hardEdge,
                        child: SvgPicture.asset(
                          'assets/kinora/brands/plex.svg',
                          height: 96,
                          colorFilter: const ColorFilter.mode(white, BlendMode.srcIn),
                          semanticsLabel: 'Plex',
                        ),
                      ),
                    ),
                    const SizedBox(height: 26),
                    Text(
                      t.welcome.plexScanTitle,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        color: white,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text.rich(
                      TextSpan(
                        children: linkAt < 0
                            ? [TextSpan(text: body)]
                            : [
                                TextSpan(text: body.substring(0, linkAt)),
                                const TextSpan(
                                  text: link,
                                  style: TextStyle(fontWeight: FontWeight.w700, color: white),
                                ),
                                TextSpan(text: body.substring(linkAt + link.length)),
                              ],
                      ),
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: KTv.textBody,
                        height: 1.45,
                        color: Color(0xB8FFFFFF),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 44),
          // One height for the code and for what replaces it, so nothing on the card moves.
          SizedBox(
            height: 116,
            child: KTvTextSwap(
              child: failed
                  ? Center(
                      key: const ValueKey('failed'),
                      child: Text(
                        error ?? t.welcome.plexCodeExpired,
                        key: _expired && error == null ? const ValueKey('ktv-plex-expired') : null,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: KTv.textBody,
                          height: 1.35,
                          color: KTv.danger,
                        ),
                      ),
                    )
                  : Semantics(
                      key: const ValueKey('code'),
                      label: code,
                      liveRegion: true,
                      child: ExcludeSemantics(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < count; i++) ...[
                              if (i > 0) const SizedBox(width: 20),
                              Expanded(
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    color: Color(0x1AFFFFFF),
                                    borderRadius: BorderRadius.all(Radius.circular(24)),
                                  ),
                                  child: Center(
                                    child: KTvTextSwap(
                                      child: Text(
                                        i < chars.length ? chars[i] : '',
                                        key: ValueKey(i < chars.length ? chars[i] : ''),
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 64,
                                          fontWeight: FontWeight.w700,
                                          height: 1.1,
                                          color: white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 44),
          Row(
            children: [
              Expanded(
                child: failed
                    ? const SizedBox.shrink()
                    : Row(
                        children: [
                          // The spinner turns forever: its own layer, so the card (and the QR) is not repainted.
                          const RepaintBoundary(child: KLoader(size: 30, color: Color(0x99FFFFFF))),
                          const SizedBox(width: 14),
                          Flexible(
                            child: Text(
                              t.welcome.waitingConfirmation,
                              style: const TextStyle(fontFamily: 'Inter', fontSize: 24, color: Color(0x99FFFFFF)),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: KTv.buttonGap),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 260),
                child: KTvButton(label: t.welcome.newCode, focusNode: _tvNode, onSelect: _newCode, onKeyEvent: _tvKey),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tv) return _buildTv(context);
    final code = _code;
    final error = _error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(26),
            border: const Border(top: BorderSide(color: Color(0x14FFFFFF))),
          ),
          child: Column(
            children: [
              SvgPicture.asset(
                'assets/kinora/brands/plex.svg',
                height: 30,
                colorFilter: const ColorFilter.mode(KColors.text, BlendMode.srcIn),
                semanticsLabel: 'Plex',
              ),
              const SizedBox(height: 12),
              Text(
                t.welcome.plexCodeInstructions,
                textAlign: TextAlign.center,
                style: KText.body.copyWith(fontSize: 15, color: KColors.textSecondary),
              ),
              const SizedBox(height: 18),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    error,
                    textAlign: TextAlign.center,
                    style: KText.callout.copyWith(color: const Color(0xFFFF6961)),
                  ),
                )
              else
                Semantics(
                  label: code,
                  liveRegion: true,
                  child: ExcludeSemantics(child: _CodeBoxes(code: code)),
                ),
              const SizedBox(height: 16),
              if (error == null && !_expired)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const KLoader(size: 20, color: KColors.textTertiary),
                    const SizedBox(width: 8),
                    Text(t.welcome.waitingConfirmation, style: KText.caption.copyWith(fontSize: 13)),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (error != null)
          KPrimaryButton(label: t.common.retry, onPressed: () => unawaited(_run()))
        else if (_expired)
          KPrimaryButton(label: t.welcome.newCode, onPressed: () => unawaited(_run()))
        else
          KPrimaryButton(label: t.welcome.openPlexLink, onPressed: () => unawaited(_openLink())),
        const SizedBox(height: 12),
        Center(
          child: Pressable(
            onTap: code == null ? null : () => unawaited(_copy()),
            child: GlassCapsule(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(t.welcome.copyCode, style: KText.button.copyWith(fontSize: 15)),
            ),
          ),
        ),
        if (widget.footer != null) ...[const SizedBox(height: 8), widget.footer!],
      ],
    );
  }
}

class _CodeBoxes extends StatelessWidget {
  const _CodeBoxes({required this.code});
  final String? code;

  @override
  Widget build(BuildContext context) {
    final chars = (code ?? '').split('');
    final count = chars.isEmpty ? 4 : chars.length;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          GlassSurface(
            borderRadius: const BorderRadius.all(Radius.circular(14)),
            shadow: false,
            child: SizedBox(
              width: 54,
              height: 64,
              child: Center(
                child: AnimatedSwitcher(
                  duration: KMotion.d(context, KMotion.normal),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(scale: Tween(begin: 0.8, end: 1.0).animate(a), child: child),
                  ),
                  child: Text(
                    i < chars.length ? chars[i] : '',
                    key: ValueKey('$i${i < chars.length ? chars[i] : ''}'),
                    style: KText.largeTitle.copyWith(fontSize: 32, letterSpacing: 0),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
