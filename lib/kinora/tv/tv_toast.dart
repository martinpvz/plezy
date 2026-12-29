import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../tokens.dart';
import 'tv_tokens.dart';

/// Canvas distance from the top of the screen to the toast: under the top bar,
/// and well clear of the player's controls at the bottom.
const double kTvToastTop = 140;

/// The TV toast: the Kinora dark pill at 10-foot size, centred under the top
/// bar. It never takes focus and takes no touches.
///
/// Still a [SnackBar], so the messenger queues and times it like every other.
/// The bar itself is clear and reaches from [kTvToastTop] to the bottom margin,
/// which is what places the pill at the top; show it with
/// [AnimationStyle.noAnimation], so nothing that tall slides or fades.
SnackBar buildKTvToast(BuildContext context, {required Widget content, IconData? icon, required Duration duration}) {
  final size = MediaQuery.sizeOf(context);
  final scale = size.width / KTv.designWidth;
  final side = KTv.padH * scale;
  final bottom = KTv.padV * scale;
  final top = kTvToastTop * scale;
  return SnackBar(
    duration: duration,
    behavior: SnackBarBehavior.floating,
    backgroundColor: Colors.transparent,
    elevation: 0,
    padding: EdgeInsets.zero,
    margin: EdgeInsets.fromLTRB(side, 0, side, bottom),
    dismissDirection: DismissDirection.none,
    hitTestBehavior: HitTestBehavior.deferToChild,
    content: IgnorePointer(
      child: SizedBox(
        height: math.max(0, size.height - top - bottom),
        child: Align(
          alignment: Alignment.topCenter,
          child: _Pill(scale: scale, icon: icon, child: content),
        ),
      ),
    ),
  );
}

/// The glyph of a toast of [type]'s colour ([Colors.red] / [Colors.green]).
IconData? kTvToastIcon(Color? color) => color == Colors.red
    ? Symbols.error_rounded
    : color == Colors.green
    ? Symbols.check_circle_rounded
    : null;

class _Pill extends StatelessWidget {
  const _Pill({required this.scale, required this.icon, required this.child});

  final double scale;
  final IconData? icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = MediaQuery.withNoTextScaling(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppIcon(icon!, fill: 1, size: 32 * scale, color: KColors.text),
            SizedBox(width: 16 * scale),
          ],
          Flexible(
            child: DefaultTextStyle.merge(
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 26 * scale,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: KColors.text,
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
    return ConstrainedBox(
      key: const ValueKey('ktv-toast'),
      constraints: BoxConstraints(maxWidth: 960 * scale),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF2C2C2E),
          borderRadius: BorderRadius.all(Radius.circular(36 * scale)),
          border: const Border.fromBorderSide(BorderSide(color: KColors.glassBorder)),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 34 * scale, vertical: 22 * scale),
          child: content,
        ),
      ),
    );
  }
}
