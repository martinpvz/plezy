import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_tokens.dart';

/// "Still watching?" on the TV player, the sibling of the play-next card:
/// the seconds left, Continue watching and Pause.
class KTvStillWatchingCard extends StatelessWidget {
  const KTvStillWatchingCard({
    super.key,
    required this.countdown,
    required this.continueFocusNode,
    required this.pauseFocusNode,
    required this.onContinue,
    required this.onPause,
  });

  final ValueListenable<int> countdown;
  final FocusNode continueFocusNode;
  final FocusNode pauseFocusNode;
  final VoidCallback onContinue;
  final VoidCallback onPause;

  KeyEventResult _onKey(FocusNode self, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight && self == continueFocusNode) {
      pauseFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft && self == pauseFocusNode) {
      continueFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    // Up / Down / the other horizontal edge stay on the card.
    if (key.isDpadDirection) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 760,
      padding: const EdgeInsets.all(36),
      decoration: const BoxDecoration(color: Color(0xFF1C1C1E), borderRadius: BorderRadius.all(Radius.circular(28))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.videoControls.stillWatching,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 34, fontWeight: FontWeight.w800, color: KColors.text),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<int>(
            valueListenable: countdown,
            builder: (context, seconds, _) => Text(
              t.videoControls.pausingIn(seconds: '$seconds'),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: KTv.textBody,
                fontWeight: FontWeight.w500,
                color: Color(0xA6FFFFFF),
              ),
            ),
          ),
          const SizedBox(height: 30),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                KTvButton(
                  label: t.videoControls.continueWatching,
                  primary: true,
                  focusNode: continueFocusNode,
                  onSelect: onContinue,
                  onKeyEvent: _onKey,
                ),
                const SizedBox(width: KTv.buttonGap),
                KTvButton(
                  label: t.videoControls.pauseButton,
                  focusNode: pauseFocusNode,
                  onSelect: onPause,
                  onKeyEvent: _onKey,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
