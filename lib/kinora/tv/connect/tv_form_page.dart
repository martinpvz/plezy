import 'package:flutter/material.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../detail/tv_detail_parts.dart';
import '../onboarding/tv_profile_picker.dart' show kTvProfilePickerGlow;
import '../tv_baked_gradient.dart';
import '../tv_tokens.dart';

/// The D-pad map of a TV form: rows of controls, top to bottom, plus the back
/// button. Up / Down keep the column, Left / Right walk a row, and the top and
/// left edges go to the back button, so no direction ever leaves the page or
/// drops the focus.
class KTvFormGrid {
  KTvFormGrid();

  /// Top to bottom; replaced on every build of the page.
  List<List<FocusNode>> rows = const [];

  /// Text fields among [rows]: they handle their own arrows (the caret).
  Set<FocusNode> fields = const {};

  final FocusNode back = FocusNode(debugLabel: 'KTvForm.back');

  void dispose() => back.dispose();

  static bool _usable(FocusNode node) => node.context != null && node.canRequestFocus;

  List<List<FocusNode>> get _live => [
    for (final row in rows)
      if (row.any(_usable)) [...row.where(_usable)],
  ];

  void focus(FocusNode node) {
    node.requestFocus();
    final context = node.context;
    if (context == null || Scrollable.maybeOf(context) == null) return;
    Scrollable.ensureVisible(context, alignment: 0.5, duration: KMotion.d(context, KTv.scrollDuration));
  }

  void focusFirst() {
    final live = _live;
    focus(live.isEmpty ? back : live.first.first);
  }

  void up(FocusNode from) => _move(from, 0, -1);
  void down(FocusNode from) => _move(from, 0, 1);
  void left(FocusNode from) => _move(from, -1, 0);
  void right(FocusNode from) => _move(from, 1, 0);

  void _move(FocusNode from, int dx, int dy) {
    final live = _live;
    if (from == back) {
      if ((dx > 0 || dy > 0) && live.isNotEmpty) focus(live.first.first);
      return;
    }
    final r = live.indexWhere((row) => row.contains(from));
    if (r < 0) return;
    final c = live[r].indexOf(from);
    if (dy != 0) {
      final to = r + dy;
      if (to < 0) return focus(back);
      if (to < live.length) focus(live[to][c.clamp(0, live[to].length - 1)]);
      return;
    }
    final to = c + dx;
    if (to < 0) return focus(back);
    if (to < live[r].length) focus(live[r][to]);
  }

  KeyEventResult onKey(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (!key.isDpadDirection) return KeyEventResult.ignored;
    final from = FocusManager.instance.primaryFocus;
    if (from == null || fields.contains(from)) return KeyEventResult.ignored;
    if (from != back && !rows.any((row) => row.contains(from))) return KeyEventResult.ignored;
    if (!event.isActionable) return KeyEventResult.handled;
    if (key.isUpKey) {
      up(from);
    } else if (key.isDownKey) {
      down(from);
    } else if (key.isLeftKey) {
      left(from);
    } else {
      right(from);
    }
    return KeyEventResult.handled;
  }
}

/// A secondary TV page (add profile, add a server…), drawn like the sign-in:
/// the back button and the page's name on the left, [child] (usually a
/// [KTvFormCard]) on the right.
class KTvFormPage extends StatelessWidget {
  const KTvFormPage({super.key, required this.grid, required this.title, this.subtitle, required this.child});

  final KTvFormGrid grid;
  final String title;
  final String? subtitle;
  final Widget child;

  static const double cardWidth = 900;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        backgroundColor: KColors.bg,
        // The system keyboard covers the page; the canvas must not be squeezed by it.
        resizeToAvoidBottomInset: false,
        body: KTvCanvas(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(child: KTvBakedGradient(gradient: kTvProfilePickerGlow)),
              Focus(
                canRequestFocus: false,
                onKeyEvent: grid.onKey,
                child: Stack(
                  children: [
                    Positioned(
                      left: KTv.padH,
                      top: KTv.padV,
                      child: KTvBackButton(
                        focusNode: grid.back,
                        label: MaterialLocalizations.of(context).backButtonTooltip,
                        onSelect: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    Positioned(
                      left: KTv.padH,
                      top: 200,
                      width: 700,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: KTv.pageTitle,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.5,
                              height: 1.08,
                              color: KColors.text,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 20),
                            Text(subtitle, maxLines: 8, overflow: TextOverflow.ellipsis, style: kTvFormBody),
                          ],
                        ],
                      ),
                    ),
                    Positioned(
                      right: KTv.padH - KTv.focusBleed,
                      top: 0,
                      bottom: 0,
                      width: cardWidth + 2 * KTv.focusBleed,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: KTv.focusBleed, vertical: KTv.padV),
                          child: child,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const TextStyle kTvFormBody = TextStyle(fontFamily: 'Inter', fontSize: 28, height: 1.35, color: Color(0xB3FFFFFF));
const TextStyle kTvFormNote = TextStyle(
  fontFamily: 'Inter',
  fontSize: KTv.textSmall,
  height: 1.35,
  color: Color(0x99FFFFFF),
);
const TextStyle kTvFormLabel = TextStyle(
  fontFamily: 'Inter',
  fontSize: KTv.textBody,
  fontWeight: FontWeight.w700,
  color: KColors.text,
);
const TextStyle kTvFormError = TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, height: 1.35, color: KTv.danger);

/// The sign-in's grey card: the form of a [KTvFormPage].
class KTvFormCard extends StatelessWidget {
  const KTvFormCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: KTvFormPage.cardWidth,
      padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 48),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: const BorderRadius.all(Radius.circular(42)),
        border: Border.all(color: const Color(0x12FFFFFF), width: 2),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}
