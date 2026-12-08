import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../media/media_rating.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/media_rating_badge.dart';
import '../reveal_alpha.dart';
import '../tokens.dart';
import 'detail_traits.dart';

/// Height every quality badge shares (design rule: all 13 px, one line).
const double kBadgeHeight = 13;

/// Outlined badge: "13+", "CC", "SDH", "AD", "5.1", "HDR".
class KOutlineBadge extends StatelessWidget {
  const KOutlineBadge(this.label, {super.key, this.semanticsLabel});
  final String label;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final reveal = KRevealAlpha.of(context);
    return Semantics(
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(3)),
          border: Border.all(color: const Color(0xB3FFFFFF).faded(reveal), width: 1.1),
        ),
        child: SizedBox(
          height: kBadgeHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 8.5,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xCCFFFFFF).faded(reveal),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Solid badge used for "4K".
class KSolidBadge extends StatelessWidget {
  const KSolidBadge(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final reveal = KRevealAlpha.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xB8FFFFFF).faded(reveal),
        borderRadius: const BorderRadius.all(Radius.circular(3)),
      ),
      child: SizedBox(
        height: kBadgeHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3.5),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 9,
                height: 1,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF1A1A1A).faded(reveal),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dolby mark + "Dolby" over a tiny spaced caption ("VISION", "ATMOS").
class KDolbyBadge extends StatelessWidget {
  const KDolbyBadge(this.caption, {super.key});
  final String caption;

  @override
  Widget build(BuildContext context) {
    final color = const Color(0xBFFFFFFF).faded(KRevealAlpha.of(context));
    return Semantics(
      label: 'Dolby ${caption[0]}${caption.substring(1).toLowerCase()}',
      excludeSemantics: true,
      child: SizedBox(
        height: kBadgeHeight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.asset(
                  'assets/kinora/brands/dolby.svg',
                  width: 8,
                  height: 5.6,
                  colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                ),
                const SizedBox(width: 1),
                Text(
                  'Dolby',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 8.5,
                    height: 0.95,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.2,
                    color: color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 1),
            Text(
              caption,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 4.3,
                height: 0.95,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The quality / accessibility badges for [traits] (+ content rating and
/// scores), in Apple's order.
List<Widget> kQualityBadges({
  required KMediaTraits traits,
  String? contentRating,
  List<MediaRatingSource> ratings = const [],
}) {
  return [
    if (contentRating != null && contentRating.isNotEmpty) KOutlineBadge(contentRating),
    if (ratings.isNotEmpty)
      // Source logos are images: the one leaf of the line that fades through
      // an opacity of its own (a few dozen pixels) rather than its colours.
      KRevealFade(
        child: SizedBox(
          height: kBadgeHeight,
          child: InlineRatingBadges(
            ratings: ratings,
            iconSize: 11,
            spacing: 3,
            entrySpacing: 7,
            foregroundColor: const Color(0xB3FFFFFF),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              height: 1,
              fontWeight: FontWeight.w600,
              color: Color(0xB3FFFFFF),
            ),
          ),
        ),
      ),
    if (traits.is4k) const KSolidBadge('4K'),
    if (traits.dolbyVision) const KDolbyBadge('VISION') else if (traits.hdr) const KOutlineBadge('HDR'),
    if (traits.atmos) const KDolbyBadge('ATMOS'),
    if (!traits.atmos && traits.channels != null) KOutlineBadge(traits.channels!),
    if (traits.cc) const KOutlineBadge('CC'),
    if (traits.sdh) const KOutlineBadge('SDH'),
    if (traits.ad) const KOutlineBadge('AD'),
  ];
}

/// "2024 · 2 h 6 min" followed by badges on ONE line; trailing items that do
/// not fit are dropped instead of wrapping or shrinking.
class KMetaLine extends StatelessWidget {
  const KMetaLine({super.key, this.text, required this.badges, this.center = false});
  final String? text;
  final List<Widget> badges;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final children = [
      if (text != null && text!.isNotEmpty)
        Text(
          text!,
          maxLines: 1,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            height: 1.1,
            color: const Color(0x9EFFFFFF).faded(KRevealAlpha.of(context)),
          ),
        ),
      ...badges,
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return KOneLineRow(spacing: 6, center: center, children: children);
  }
}

/// Lays children out left-to-right on a single line, vertically centred,
/// and hides (does not paint or hit-test) every child from the first one
/// that would overflow. With [center], the kept run is centred.
class KOneLineRow extends MultiChildRenderObjectWidget {
  const KOneLineRow({super.key, required super.children, this.spacing = 6, this.center = false});
  final double spacing;
  final bool center;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderKOneLineRow(spacing, center);

  @override
  void updateRenderObject(BuildContext context, RenderKOneLineRow renderObject) {
    renderObject
      ..spacing = spacing
      ..center = center;
  }
}

/// Parent data of [KOneLineRow] children.
class KOneLineParentData extends ContainerBoxParentData<RenderBox> {
  bool visible = true;
}

/// Render object of [KOneLineRow].
class RenderKOneLineRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, KOneLineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, KOneLineParentData> {
  RenderKOneLineRow(this._spacing, this._center);

  double _spacing;
  set spacing(double v) {
    if (v == _spacing) return;
    _spacing = v;
    markNeedsLayout();
  }

  bool _center;
  set center(bool v) {
    if (v == _center) return;
    _center = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! KOneLineParentData) child.parentData = KOneLineParentData();
  }

  @override
  void performLayout() {
    final maxW = constraints.maxWidth;
    var x = 0.0;
    var height = 0.0;
    var overflowed = false;
    var child = firstChild;
    final kept = <RenderBox>[];
    while (child != null) {
      final pd = child.parentData! as KOneLineParentData;
      child.layout(const BoxConstraints(), parentUsesSize: true);
      final w = child.size.width;
      final start = kept.isEmpty ? 0.0 : x + _spacing;
      if (overflowed || (maxW.isFinite && start + w > maxW)) {
        overflowed = true;
        pd.visible = false;
      } else {
        pd.visible = true;
        kept.add(child);
        x = start + w;
        if (child.size.height > height) height = child.size.height;
      }
      child = pd.nextSibling;
    }
    final width = maxW.isFinite ? (_center ? maxW : x) : x;
    size = constraints.constrain(Size(width, height));
    var dx = _center ? (size.width - x) / 2 : 0.0;
    for (final c in kept) {
      final pd = c.parentData! as KOneLineParentData;
      pd.offset = Offset(dx, (size.height - c.size.height) / 2);
      dx += c.size.width + _spacing;
    }
  }

  @override
  double computeMinIntrinsicHeight(double width) => computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    var h = 0.0;
    var child = firstChild;
    while (child != null) {
      final ch = child.getMaxIntrinsicHeight(double.infinity);
      if (ch > h) h = ch;
      child = (child.parentData! as KOneLineParentData).nextSibling;
    }
    return h;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as KOneLineParentData;
      if (pd.visible) context.paintChild(child, pd.offset + offset);
      child = pd.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final pd = child.parentData! as KOneLineParentData;
      if (pd.visible) {
        final hit = result.addWithPaintOffset(
          offset: pd.offset,
          position: position,
          hitTest: (r, p) => child!.hitTest(r, position: p),
        );
        if (hit) return true;
      }
      child = pd.previousSibling;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as KOneLineParentData;
      if (pd.visible) visitor(child);
      child = pd.nextSibling;
    }
  }
}

/// Section title (22 bold) with an optional chevron, as in the mockups.
class KSectionTitle extends StatelessWidget {
  const KSectionTitle(
    this.title, {
    super.key,
    this.chevron = false,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 12),
  });
  final String title;
  final bool chevron;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Semantics(
        header: true,
        child: Row(
          children: [
            Flexible(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: KText.title),
            ),
            if (chevron) ...[
              const SizedBox(width: 3),
              const AppIcon(Symbols.chevron_right_rounded, size: 20, color: KColors.textTertiary),
            ],
          ],
        ),
      ),
    );
  }
}
