import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../glass.dart';
import '../pressable.dart';
import '../tokens.dart';
import 'detail_controls.dart';

/// Background of the "MÁS" sheet and of the information cards (#1C1C1E).
const Color kDetailSheetColor = Color(0xFF1C1C1E);

/// One "dt / dd" pair of a definition list.
typedef KInfoEntry = ({String label, String value});

/// A titled group of [KInfoEntry]s ("Ficha técnica", "Idiomas"…).
class KInfoGroup {
  const KInfoGroup({required this.title, required this.entries, this.footer});
  final String title;
  final List<KInfoEntry> entries;

  /// Small muted line under the list (copyright).
  final String? footer;

  bool get isEmpty => entries.isEmpty && footer == null;
}

/// h3 of the info sheet / page bottom: 21 bold.
class KInfoHeading extends StatelessWidget {
  const KInfoHeading(this.text, {super.key, this.top = 38});
  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 21,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: KColors.text,
          ),
        ),
      ),
    );
  }
}

const TextStyle _dtStyle = TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.25, color: Color(0xEBFFFFFF));
const TextStyle _ddStyle = TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.3, color: Color(0x7AFFFFFF));

/// dt (14, white 92 %) over dd (14, white 48 %), 15 px between pairs.
class KDefinition extends StatelessWidget {
  const KDefinition({super.key, required this.label, required this.value, this.valueWidget});
  final String label;
  final String value;
  final Widget? valueWidget;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 15),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: _dtStyle),
            const SizedBox(height: 1),
            valueWidget ?? Text(value, style: _ddStyle),
          ],
        ),
      ),
    );
  }
}

/// Renders a [KInfoGroup] (heading + definitions + footer).
class KInfoGroupView extends StatelessWidget {
  const KInfoGroupView(this.group, {super.key, this.headingTop = 38});
  final KInfoGroup group;
  final double headingTop;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KInfoHeading(group.title, top: headingTop),
        for (final e in group.entries) KDefinition(label: e.label, value: e.value),
        if (group.footer != null)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(
              group.footer!,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 13, height: 1.35, color: Color(0x7AFFFFFF)),
            ),
          ),
      ],
    );
  }
}

/// dd clamped to [maxLines]; on overflow the last line fades into a plain
/// "MÁS" text button (subtitle lists).
class KClampedValue extends StatelessWidget {
  const KClampedValue({
    super.key,
    required this.text,
    required this.moreLabel,
    required this.onMore,
    this.maxLines = 3,
  });
  final String text;
  final String moreLabel;
  final VoidCallback onMore;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: _ddStyle),
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        final lineHeight = painter.preferredLineHeight;
        painter.dispose();
        final textWidget = Text(text, style: _ddStyle, maxLines: maxLines, overflow: TextOverflow.clip);
        if (!overflows) return textWidget;
        return Stack(
          children: [
            KLastLineFade(lineHeight: lineHeight, clearWidth: 48, rampWidth: 48, child: textWidget),
            PositionedDirectional(
              end: 0,
              bottom: 0,
              child: Pressable(
                onTap: onMore,
                child: Text(
                  moreLabel,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xBFFFFFFF),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Accessibility badge (15 tall, outlined) with its explanation.
class KAccessibilityNote extends StatelessWidget {
  const KAccessibilityNote({super.key, required this.badge, required this.description, this.first = false});
  final String badge;
  final String description;
  final bool first;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: first ? 10 : 22),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.all(Radius.circular(3)),
              border: Border.all(color: const Color(0xCCFFFFFF), width: 1.3),
            ),
            child: SizedBox(
              height: 15,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    badge,
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 10,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: KColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.3, color: Color(0x8CFFFFFF)),
          ),
        ],
      ),
    );
  }
}

/// One "Información" card (326 wide, #1C1C1E, radius 12).
class KInfoCardData {
  const KInfoCardData({required this.title, this.caption, this.body});
  final String title;
  final String? caption;
  final String? body;
}

/// Horizontal row of [KInfoCardData] cards, equal height.
class KInfoCardsRow extends StatelessWidget {
  const KInfoCardsRow({super.key, required this.cards});
  final List<KInfoCardData> cards;

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 64).clamp(240.0, 326.0);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, card) in cards.indexed) ...[
              if (i > 0) const SizedBox(width: KSpace.rowGap),
              Container(
                width: width,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                decoration: const BoxDecoration(
                  color: kDetailSheetColor,
                  borderRadius: BorderRadius.all(Radius.circular(KRadii.card)),
                ),
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: KColors.text,
                        ),
                      ),
                      if (card.caption != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          card.caption!.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.35,
                            color: KColors.textTertiary,
                          ),
                        ),
                      ],
                      if (card.body != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          card.body!,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            height: 1.3,
                            color: Color(0x94FFFFFF),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Content of the "MÁS" sheet: centred title + subtitle, full synopsis,
/// metadata line, then the info groups. Shown through Plezy's shared
/// [OverlaySheetController] (drag down to dismiss).
class KDetailInfoSheet extends StatelessWidget {
  const KDetailInfoSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.synopsis,
    this.metaLine,
    this.groups = const [],
    required this.closeLabel,
    required this.onClose,
  });

  final String title;
  final String? subtitle;
  final String? synopsis;
  final Widget? metaLine;
  final List<KInfoGroup> groups;
  final String closeLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'Inter', color: KColors.text),
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(22, 14, 22, 40 + bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 50),
                  child: Center(
                    child: Column(
                      children: [
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.25),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Text(
                            subtitle!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 16, height: 1.3, color: Color(0xE6FFFFFF)),
                          ),
                      ],
                    ),
                  ),
                ),
                if (synopsis != null && synopsis!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 26, bottom: 10),
                    child: Text(synopsis!, style: const TextStyle(fontSize: 16, height: 1.32)),
                  )
                else
                  const SizedBox(height: 20),
                ?metaLine,
                for (final g in groups)
                  if (!g.isEmpty) KInfoGroupView(g),
              ],
            ),
          ),
          PositionedDirectional(
            top: 4,
            end: 18,
            // Flat: the sheet is an opaque surface, so a blur behind the button
            // has nothing to show, and a backdrop filter in the sheet (a
            // backdrop group of its own, over the page's own glass) made the
            // engine allocate another screen-sized target when it opened.
            child: FlatGlassScope(
              child: KGlassIconButton(
                icon: Symbols.close_rounded,
                iconSize: 20,
                size: 40,
                tooltip: closeLabel,
                onTap: onClose,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
