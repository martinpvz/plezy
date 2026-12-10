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
import '../tv/tv_focus.dart';
import 'welcome_view.dart';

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

  /// The TV look (Conectar TV mockup): a 860 px card on the 1920 canvas with
  /// 140 x 176 code boxes and D-pad buttons. The sign-in logic is the same.
  final bool tv;

  /// TV: the focus node of the card's first button, and what Up from it does.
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
  bool _showQr = false;
  final _tvNewNode = FocusNode(debugLabel: 'KPlexLinkCode.new');
  FocusNode? _ownQrNode;

  FocusNode get _tvQrNode => widget.tvFocusNode ?? (_ownQrNode ??= FocusNode(debugLabel: 'KPlexLinkCode.qr'));

  @override
  void initState() {
    super.initState();
    if (widget.initializeService) unawaited(_init());
  }

  Future<void> _init() async {
    try {
      final svc = await (widget.serviceFactory?.call() ?? PlexAuthService.create());
      if (!mounted) {
        svc.dispose();
        return;
      }
      _service = svc;
      await _run();
    } catch (e) {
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
            if (mounted && _expired && widget.tv) _tvNewNode.requestFocus();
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
    _tvNewNode.dispose();
    _ownQrNode?.dispose();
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

  KeyEventResult _tvKey(KeyEvent event, {required bool first}) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown && first) {
      _tvNewNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (first) {
        widget.onTvUp?.call();
      } else {
        _tvQrNode.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildTv(BuildContext context) {
    final code = _code;
    final error = _error;
    final chars = (code ?? '').split('');
    final count = chars.isEmpty ? 4 : chars.length;
    const white = Color(0xFFFFFFFF);
    return Container(
      width: 860,
      padding: const EdgeInsets.fromLTRB(52, 48, 52, 44),
      decoration: const BoxDecoration(
        color: Color(0xFF1C1C1E),
        borderRadius: BorderRadius.all(Radius.circular(42)),
        border: Border(top: BorderSide(color: Color(0x14FFFFFF))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgPicture.asset(
            'assets/kinora/brands/plex.svg',
            height: 48,
            colorFilter: const ColorFilter.mode(white, BlendMode.srcIn),
            semanticsLabel: 'Plex',
          ),
          const SizedBox(height: 20),
          Text(
            t.welcome.plexCodeInstructions,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 28, height: 1.35, color: Color(0xB3FFFFFF)),
          ),
          const SizedBox(height: 32),
          if (error != null || _expired)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Text(
                error ?? t.addServer.pinExpired,
                key: _expired && error == null ? const ValueKey('ktv-plex-expired') : null,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 26, color: Color(0xFFFF6961)),
              ),
            )
          else if (_showQr)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(color: white, borderRadius: BorderRadius.all(Radius.circular(20))),
              child: QrImageView(data: _linkUri.toString(), size: 168, padding: EdgeInsets.zero),
            )
          else
            Semantics(
              label: code,
              liveRegion: true,
              child: ExcludeSemantics(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < count; i++) ...[
                      if (i > 0) const SizedBox(width: 20),
                      Container(
                        width: 140,
                        height: 176,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0x1AFFFFFF),
                          borderRadius: const BorderRadius.all(Radius.circular(26)),
                          border: Border.all(color: const Color(0x24FFFFFF)),
                        ),
                        child: Text(
                          i < chars.length ? chars[i] : '',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 104,
                            fontWeight: FontWeight.w800,
                            color: white,
                            height: 1,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 28),
          const Text(
            'plex.tv/link',
            style: TextStyle(fontFamily: 'Inter', fontSize: 36, fontWeight: FontWeight.w700, color: white),
          ),
          const SizedBox(height: 22),
          if (error == null && !_expired)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Color(0xB3FFFFFF)),
                ),
                const SizedBox(width: 14),
                Text(
                  t.welcome.waitingConfirmation,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 22, color: Color(0x8CFFFFFF)),
                ),
              ],
            ),
          const SizedBox(height: 36),
          SizedBox(
            width: 560,
            child: KTvFocusable(
              focusNode: _tvQrNode,
              scrollIntoView: false,
              borderRadius: const BorderRadius.all(Radius.circular(40)),
              semanticLabel: t.auth.showQRCode,
              onSelect: () => setState(() => _showQr = !_showQr),
              onKeyEvent: (_, event) => _tvKey(event, first: true),
              child: Container(
                height: 80,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: white, borderRadius: BorderRadius.all(Radius.circular(40))),
                child: Text(
                  t.auth.showQRCode,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF000000),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          KTvFocusable(
            focusNode: _tvNewNode,
            scrollIntoView: false,
            borderRadius: const BorderRadius.all(Radius.circular(32)),
            semanticLabel: t.welcome.newCode,
            onSelect: () {
              setState(() => _showQr = false);
              unawaited(_run());
            },
            onKeyEvent: (_, event) => _tvKey(event, first: false),
            child: Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 40),
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0x24FFFFFF),
                borderRadius: BorderRadius.all(Radius.circular(32)),
              ),
              child: Text(
                t.welcome.newCode,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 22, fontWeight: FontWeight.w700, color: white),
              ),
            ),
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
                    const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.6, color: KColors.textTertiary),
                    ),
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
