import 'package:flutter/material.dart';

import '../kinora/loader.dart';
import '../kinora/tokens.dart';

/// Square [KLoader] sized to fit inside a
/// button or status row. The default 20 matches the
/// [FilledButton.icon] / [OutlinedButton.icon] icon slot; bump [size] for
/// list-row or app-bar contexts.
///
/// Centralises the `SizedBox(width:.., height:.., child:
/// CircularProgressIndicator(strokeWidth: 2))` pattern that previously
/// appeared inline in every async button.
class LoadingIndicatorBox extends StatelessWidget {
  final double size;
  final Color color;
  const LoadingIndicatorBox({super.key, this.size = 20, this.color = KColors.text});

  /// Full-screen centered spinner sized to fill the remaining space inside a
  /// [CustomScrollView]. Replaces inline
  /// `SliverFillRemaining(child: Center(child: KLoader()))`.
  static const Widget sliver = SliverFillRemaining(child: Center(child: KLoader()));

  @override
  Widget build(BuildContext context) {
    // The slot keeps the caller's size; the loader itself never draws below
    // [KLoader.minSize], so a smaller slot lets it spill over a few pixels.
    final side = size < KLoader.minSize ? KLoader.minSize : size;
    return SizedBox.square(
      dimension: size,
      child: OverflowBox(
        minWidth: side,
        maxWidth: side,
        minHeight: side,
        maxHeight: side,
        child: KLoader(size: side, color: color),
      ),
    );
  }
}
