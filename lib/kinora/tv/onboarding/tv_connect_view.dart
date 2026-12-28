import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_browser_dialect.dart';
import '../../motion.dart';
import '../../onboarding/connect_view.dart' show KConnectBackend;
import '../../onboarding/poster_wall.dart';
import '../../splash/kinora_logo.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';

/// "Connect your server" on TV (Conectar mockup): the pitch and a Plex /
/// Jellyfin switch on the left, the sign-in card on the right, over a dimmed
/// poster wall. The Plex card is supplied by the screen (a `KPlexLinkCode` in
/// its TV look) so it stays wired to the existing auth flow; the Jellyfin card
/// is `KTvJellyfinPanel` (server, user, password, Quick Connect), or two buttons
/// that open the classic sign-in when no builder is given.
///
/// D-pad: the switch follows the focus (Left / Right), Down reaches the card's
/// buttons, Up returns to the switch.
class KTvConnectView extends StatefulWidget {
  const KTvConnectView({
    super.key,
    required this.plexBuilder,
    required this.onJellyfin,
    required this.onEmby,
    this.jellyfinBuilder,
    this.error,
    this.background,
  });

  /// Builds the Plex card; gets the node of its first button and what Up from
  /// it should do (focus the switch).
  final Widget Function(BuildContext context, FocusNode firstButton, VoidCallback onUp) plexBuilder;
  final VoidCallback onJellyfin;
  final VoidCallback onEmby;

  /// Builds the Jellyfin card (a `KTvJellyfinPanel`): gets the node of its
  /// first field, what Up from it does (focus the switch) and what Left does.
  /// Without it the card is two buttons that open the classic sign-in
  /// ([onJellyfin] / [onEmby]).
  final Widget Function(BuildContext context, FocusNode firstField, VoidCallback onUp, VoidCallback onLeft)?
  jellyfinBuilder;
  final String? error;

  /// The dimmed wall behind; defaults to [KPosterWall].
  final Widget? background;

  @override
  State<KTvConnectView> createState() => _KTvConnectViewState();
}

class _KTvConnectViewState extends State<KTvConnectView> {
  final _plexSeg = FocusNode(debugLabel: 'KTvConnect.plex');
  final _jellySeg = FocusNode(debugLabel: 'KTvConnect.jellyfin');
  final _plexFirst = FocusNode(debugLabel: 'KTvConnect.plexCard');
  final _jellyFirst = FocusNode(debugLabel: 'KTvConnect.jellyCard');
  final _embyNode = FocusNode(debugLabel: 'KTvConnect.emby');
  KConnectBackend _backend = KConnectBackend.plex;

  @override
  void initState() {
    super.initState();
    // Start on the Plex card's first button, as the mockup does.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && FocusManager.instance.primaryFocus?.context == null) _plexFirst.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final node in [_plexSeg, _jellySeg, _plexFirst, _jellyFirst, _embyNode]) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode get _segNode => _backend == KConnectBackend.plex ? _plexSeg : _jellySeg;
  FocusNode get _cardNode => _backend == KConnectBackend.plex ? _plexFirst : _jellyFirst;

  void _setBackend(KConnectBackend b) {
    if (_backend != b) setState(() => _backend = b);
  }

  KeyEventResult _segKey(KConnectBackend self, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight) {
      if (self == KConnectBackend.plex) {
        _jellySeg.requestFocus();
      } else {
        _cardNode.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (self == KConnectBackend.jellyfin) _plexSeg.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _cardNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.error;
    return ColoredBox(
      color: KColors.bg,
      child: KTvCanvas(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: Opacity(opacity: 0.5, child: widget.background ?? const KPosterWall())),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xFF000000), Color(0xEB000000), Color(0x8C000000)],
                    stops: [0, 0.48, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              left: KTv.padH,
              top: 120,
              width: 700,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const KinoraLogo(height: 70, semanticLabel: 'Kinora'),
                  const SizedBox(height: 80),
                  Text(
                    t.welcome.connectTitle,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 64,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.5,
                      height: 1.08,
                      color: KColors.text,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    t.welcome.connectSubtitle,
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 28, height: 1.35, color: Color(0xB3FFFFFF)),
                  ),
                  const SizedBox(height: 44),
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Color(0x1AFFFFFF),
                      borderRadius: BorderRadius.all(Radius.circular(40)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _Segment(
                            label: 'Plex',
                            node: _plexSeg,
                            selected: _backend == KConnectBackend.plex,
                            autofocus: false,
                            onFocus: () => _setBackend(KConnectBackend.plex),
                            onKey: (e) => _segKey(KConnectBackend.plex, e),
                          ),
                          _Segment(
                            label: 'Jellyfin',
                            node: _jellySeg,
                            selected: _backend == KConnectBackend.jellyfin,
                            onFocus: () => _setBackend(KConnectBackend.jellyfin),
                            onKey: (e) => _segKey(KConnectBackend.jellyfin, e),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 28),
                    Text(
                      error,
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 24, color: Color(0xFFFF6961)),
                    ),
                  ],
                  const SizedBox(height: 48),
                  SizedBox(
                    width: 620,
                    child: Text(
                      t.welcome.privacyNote,
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 24, height: 1.4, color: Color(0x99FFFFFF)),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: KTv.padH,
              top: 0,
              bottom: 0,
              child: Center(
                child: AnimatedSwitcher(
                  duration: KMotion.d(context, KMotion.normal),
                  child: _backend == KConnectBackend.plex
                      ? KeyedSubtree(
                          key: const ValueKey('plex'),
                          child: widget.plexBuilder(context, _plexFirst, () => _plexSeg.requestFocus()),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('jellyfin'),
                          child:
                              widget.jellyfinBuilder?.call(
                                context,
                                _jellyFirst,
                                () => _jellySeg.requestFocus(),
                                () => _jellySeg.requestFocus(),
                              ) ??
                              _jellyCard(),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _jellyCard() {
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
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SvgPicture.asset(
                'assets/kinora/brands/jellyfin.svg',
                height: 44,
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
          const SizedBox(height: 20),
          Text(
            t.welcome.jellyfinInstructions,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 26, height: 1.4, color: Color(0xB3FFFFFF)),
          ),
          const SizedBox(height: 56),
          KTvButton(
            focusNode: _jellyFirst,
            primary: true,
            expand: true,
            label: t.auth.connectToMediaBrowser(product: MediaBrowserDialect.jellyfin.productName),
            onSelect: widget.onJellyfin,
            onKeyEvent: (_, event) => _cardKey(event, up: _jellySeg, down: _embyNode),
          ),
          const SizedBox(height: KTv.buttonGap),
          KTvButton(
            focusNode: _embyNode,
            expand: true,
            label: t.auth.connectToMediaBrowser(product: MediaBrowserDialect.emby.productName),
            onSelect: widget.onEmby,
            onKeyEvent: (_, event) => _cardKey(event, up: _jellyFirst, down: null),
          ),
        ],
      ),
    );
  }

  KeyEventResult _cardKey(KeyEvent event, {required FocusNode up, required FocusNode? down}) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      up.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      down?.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _segNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }
}

/// One side of the Plex / Jellyfin switch: white while focused, grey while it
/// is the chosen one and the D-pad is elsewhere.
class _Segment extends StatefulWidget {
  const _Segment({
    required this.label,
    required this.node,
    required this.selected,
    required this.onFocus,
    required this.onKey,
    this.autofocus = false,
  });

  final String label;
  final FocusNode node;
  final bool selected;
  final bool autofocus;
  final VoidCallback onFocus;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(KTv.buttonHeight / 2));
    final fg = _focused ? KTv.onFocus : (widget.selected ? KColors.text : const Color(0xBFFFFFFF));
    return KTvFocusable(
      focusNode: widget.node,
      autofocus: widget.autofocus,
      ring: false,
      shadow: false,
      scale: KTv.buttonFocusScale,
      scrollIntoView: false,
      borderRadius: radius,
      semanticLabel: widget.label,
      onSelect: widget.onFocus,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocus();
      },
      onKeyEvent: (_, event) => widget.onKey(event),
      child: Container(
        height: KTv.buttonHeight,
        padding: const EdgeInsets.symmetric(horizontal: 52),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _focused ? KTv.focusFill : (widget.selected ? KTv.selectedFill : Colors.transparent),
          borderRadius: radius,
        ),
        child: Text(
          widget.label,
          style: TextStyle(fontFamily: 'Inter', fontSize: KTv.textBody, fontWeight: FontWeight.w700, color: fg),
        ),
      ),
    );
  }
}
