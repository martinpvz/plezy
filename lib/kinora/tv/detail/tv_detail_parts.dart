import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../resume_progress.dart';
import '../../../media/media_rating.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/formatters.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/media_rating_badge.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../detail/detail_traits.dart';
import '../../home/card_overlays.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';

/// The pieces of the TV detail page (Pelicula.dc.html / Detalle.dc.html):
/// badges, the Reanudar / Reproducir capsule, the circle buttons, the MÁS
/// link, the season capsule and the three card kinds (episode, extra, cast).
/// All are [KTvFocusable]s; drawn on the 1920 canvas.

const Color _chipFill = Color(0xD93C3C42); // rgba(60,60,66,.85)
const Color _pillFill = Color(0xD928282C); // rgba(40,40,44,.85)
const TextStyle _inter = TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF));

/// One circle button of the hero (Tráiler, visto, descargar, ⋯).
class KTvDetailAction {
  const KTvDetailAction({required this.icon, required this.label, required this.onSelect, this.fill = 0, this.wrap});

  final IconData icon;

  /// Semantic label and tooltip.
  final String label;
  final VoidCallback onSelect;

  /// Icon fill (1 = the filled glyph, e.g. "visto").
  final double fill;

  /// Wraps the built button (the ⋯ button lives inside the context menu).
  final Widget Function(Widget button)? wrap;
}

/// A cast member of the Reparto row.
class KTvCastEntry {
  const KTvCastEntry({required this.name, this.role, this.imagePath});

  final String name;
  final String? role;
  final String? imagePath;
}

/// A season of the picker.
class KTvSeasonOption {
  const KTvSeasonOption({required this.label, this.count});

  final String label;

  /// "8 episodios".
  final String? count;
}

// ---------------------------------------------------------------- badges ---

/// `.ob`: outlined badge (30 px tall, 2 px border, radius 7).
class KTvOutlineBadge extends StatelessWidget {
  const KTvOutlineBadge(this.label, {super.key, this.leading});

  final String label;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(7)),
          border: Border.all(color: const Color(0xB3FFFFFF), width: 2),
        ),
        // Center with widthFactor 1, not Container.alignment: inside a Wrap
        // (loose constraints, the row's full width) an aligned Container grows
        // to that width and the badge becomes a long empty box.
        child: Center(
          widthFactor: 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 8)],
              Text(
                label,
                maxLines: 1,
                style: _inter.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  height: 1,
                  color: const Color(0xD9FFFFFF),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.sb`: solid badge ("4K").
class KTvSolidBadge extends StatelessWidget {
  const KTvSolidBadge(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(color: Color(0xE6FFFFFF), borderRadius: BorderRadius.all(Radius.circular(7))),
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          maxLines: 1,
          style: _inter.copyWith(fontSize: 18, fontWeight: FontWeight.w800, height: 1, color: const Color(0xFF000000)),
        ),
      ),
    );
  }
}

Widget _dolby(String caption) => KTvOutlineBadge(
  caption,
  leading: SvgPicture.asset(
    'assets/kinora/brands/dolby.svg',
    width: 18,
    height: 12,
    colorFilter: const ColorFilter.mode(Color(0xD9FFFFFF), BlendMode.srcIn),
  ),
);

/// The quality / accessibility badges of [traits], then the scores and the
/// content rating: the phone's set (see `kQualityBadges`) at TV size, in the
/// mockup's order (4K, Dolby, CC, SDH, AD | scores | rating).
List<Widget> kTvQualityBadges({
  required KMediaTraits traits,
  String? contentRating,
  List<MediaRatingSource> ratings = const [],
}) {
  final quality = <Widget>[
    if (traits.is4k) const KTvSolidBadge('4K'),
    if (traits.dolbyVision) _dolby('VISION') else if (traits.hdr) const KTvOutlineBadge('HDR'),
    if (traits.atmos) _dolby('ATMOS') else if (traits.channels != null) KTvOutlineBadge(traits.channels!),
    if (traits.cc) const KTvOutlineBadge('CC'),
    if (traits.sdh) const KTvOutlineBadge('SDH'),
    if (traits.ad) const KTvOutlineBadge('AD'),
  ];
  final scores = <Widget>[
    if (ratings.isNotEmpty)
      InlineRatingBadges(
        ratings: ratings,
        iconSize: 24,
        spacing: 8,
        entrySpacing: 18,
        foregroundColor: const Color(0xD9FFFFFF),
        textStyle: _inter.copyWith(fontSize: 22, fontWeight: FontWeight.w700, color: const Color(0xD9FFFFFF)),
      ),
    if (contentRating != null && contentRating.isNotEmpty) KTvOutlineBadge(contentRating),
  ];
  return [
    ...quality,
    if (quality.isNotEmpty && scores.isNotEmpty)
      const SizedBox(width: 2, height: 26, child: ColoredBox(color: Color(0x40FFFFFF))),
    ...scores,
  ];
}

// --------------------------------------------------------------- buttons ---

/// Reanudar / Reproducir: the white 84 px capsule with the play glyph, the
/// label and, when started, a progress bar and "quedan …".
class KTvPlayCapsule extends StatelessWidget {
  const KTvPlayCapsule({
    super.key,
    required this.label,
    required this.onSelect,
    this.progress,
    this.remaining,
    this.autofocus = false,
    this.index,
    this.onFocusChange,
  });

  final String label;
  final double? progress;
  final String? remaining;
  final VoidCallback onSelect;
  final bool autofocus;
  final int? index;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    const black = Color(0xFF000000);
    return KTvFocusable(
      index: index,
      autofocus: autofocus,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(42)),
      semanticLabel: label,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      child: Container(
        height: 84,
        padding: const EdgeInsets.symmetric(horizontal: 44),
        decoration: const BoxDecoration(color: Color(0xFFFFFFFF), borderRadius: BorderRadius.all(Radius.circular(42))),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(Symbols.play_arrow_rounded, size: 40, fill: 1, color: black),
            const SizedBox(width: 18),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: _inter.copyWith(fontSize: 28, fontWeight: FontWeight.w700, height: 1.1, color: black),
                ),
                if (progress != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 150,
                        height: 6,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Color(0x33000000),
                            borderRadius: BorderRadius.all(Radius.circular(3)),
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: progress!.clamp(0.0, 1.0),
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  color: black,
                                  borderRadius: BorderRadius.all(Radius.circular(3)),
                                ),
                                child: SizedBox(height: 6),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (remaining != null) ...[
                        const SizedBox(width: 12),
                        Text(
                          remaining!,
                          maxLines: 1,
                          style: _inter.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xA6000000),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The 84 px round buttons next to the play capsule.
class KTvCircleButton extends StatelessWidget {
  const KTvCircleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onSelect,
    this.fill = 0,
    this.index,
    this.size = 84,
    this.onFocusChange,
  });

  final IconData icon;
  final String label;
  final double fill;
  final VoidCallback onSelect;
  final int? index;
  final double size;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: index,
      scrollIntoView: false,
      borderRadius: BorderRadius.all(Radius.circular(size / 2)),
      semanticLabel: label,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(color: _chipFill, shape: BoxShape.circle),
        child: Center(
          child: AppIcon(icon, size: size * 0.43, fill: fill, weight: 500, color: const Color(0xFFFFFFFF)),
        ),
      ),
    );
  }
}

/// The back button, top left of the hero.
class KTvBackButton extends StatelessWidget {
  const KTvBackButton({super.key, required this.onSelect, required this.label, this.index = 0, this.onFocusChange});

  final VoidCallback onSelect;
  final String label;
  final int index;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: index,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(32)),
      semanticLabel: label,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      child: Container(
        width: 64,
        height: 64,
        decoration: const BoxDecoration(color: _pillFill, shape: BoxShape.circle),
        child: const Center(
          child: AppIcon(Symbols.arrow_back_ios_new_rounded, size: 28, weight: 600, color: Color(0xFFFFFFFF)),
        ),
      ),
    );
  }
}

/// "MÁS" after the clamped synopsis.
class KTvMoreLink extends StatelessWidget {
  const KTvMoreLink({super.key, required this.label, required this.onSelect, this.index = 0, this.onFocusChange});

  final String label;
  final VoidCallback onSelect;
  final int index;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: index,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(10)),
      semanticLabel: label,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Text(label, maxLines: 1, style: _inter.copyWith(fontSize: 26, fontWeight: FontWeight.w700, height: 1.3)),
      ),
    );
  }
}

/// The synopsis clamped to three lines with "… MÁS" inline at the end of the
/// third (the mockup's paragraph). Text that fits has no link.
///
/// [onHasMore] reports (after layout) whether the link is shown, so the page
/// knows whether its row holds a focus target.
class KTvClampedSynopsis extends StatelessWidget {
  const KTvClampedSynopsis({
    super.key,
    required this.text,
    required this.moreLabel,
    required this.moreBuilder,
    this.lead,
    this.maxLines = 3,
    this.onHasMore,
  });

  final String text;
  final String? lead;
  final String moreLabel;
  final int maxLines;

  /// The focusable "MÁS" (a [KTvMoreLink]).
  final WidgetBuilder moreBuilder;
  final ValueChanged<bool>? onHasMore;

  static final TextStyle style = _inter.copyWith(
    fontSize: 26,
    fontWeight: FontWeight.w400,
    height: 1.45,
    color: const Color(0xE6FFFFFF),
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final full = '${lead ?? ''}$text';
        final painter = TextPainter(
          text: TextSpan(text: full, style: style),
          maxLines: maxLines,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: constraints.maxWidth);
        final overflow = painter.didExceedMaxLines;
        WidgetsBinding.instance.addPostFrameCallback((_) => onHasMore?.call(overflow));
        if (!overflow) {
          painter.dispose();
          return Text(full, style: style);
        }
        // Cut the text so the "… MÁS" fits at the end of the last line.
        final lines = painter.computeLineMetrics();
        final y = lines.take(maxLines - 1).fold<double>(0, (sum, m) => sum + m.height) + lines[maxLines - 1].height / 2;
        const reserve = 150.0;
        final offset = painter.getPositionForOffset(Offset(constraints.maxWidth - reserve, y)).offset;
        painter.dispose();
        var cut = full.substring(0, offset.clamp(0, full.length)).trimRight();
        cut = cut.replaceFirst(RegExp(r'[\s,;:.\-]+$'), '');
        return Text.rich(
          TextSpan(
            style: style,
            children: [
              TextSpan(text: '$cut… '),
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Builder(builder: moreBuilder),
              ),
            ],
          ),
          maxLines: maxLines + 1,
        );
      },
    );
  }
}

/// "Temporada 2 ⌄" capsule (64 px) and the episode count beside it.
class KTvSeasonCapsule extends StatelessWidget {
  const KTvSeasonCapsule({super.key, required this.label, this.count, required this.onSelect, this.index = 0});

  final String label;
  final String? count;
  final VoidCallback? onSelect;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KTvFocusable(
          index: index,
          borderRadius: const BorderRadius.all(Radius.circular(32)),
          semanticLabel: label,
          onSelect: onSelect,
          child: Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 28),
            decoration: const BoxDecoration(color: _chipFill, borderRadius: BorderRadius.all(Radius.circular(32))),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, maxLines: 1, style: _inter.copyWith(fontSize: 28, fontWeight: FontWeight.w700)),
                if (onSelect != null) ...[
                  const SizedBox(width: 14),
                  const AppIcon(Symbols.keyboard_arrow_down_rounded, size: 30, weight: 700, color: Color(0xFFFFFFFF)),
                ],
              ],
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 24),
          Text(
            count!,
            style: _inter.copyWith(fontSize: 24, fontWeight: FontWeight.w500, color: const Color(0x8CFFFFFF)),
          ),
        ],
      ],
    );
  }
}

// ----------------------------------------------------------------- cards ---

const double kTvDetailCardNameHeight = 12 + 29 + 2 + 23 + 8;

/// Height of an episode / extra card with its two text lines.
const double kTvDetailCardHeight = KTv.wideCardH + kTvDetailCardNameHeight;

Widget _cardTexts(String name, String? meta) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _inter.copyWith(fontSize: 24, fontWeight: FontWeight.w600, height: 1.2),
        ),
        if (meta != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _inter.copyWith(
                fontSize: 19,
                fontWeight: FontWeight.w500,
                height: 1.2,
                color: const Color(0x8CFFFFFF),
              ),
            ),
          ),
      ],
    ),
  );
}

Widget _wideArt(MediaItem item, MediaServerClient? client, {String? path, ImageType type = ImageType.thumb}) {
  return OptimizedMediaImage(
    client: client,
    imagePath: path,
    width: KTv.wideCardW,
    height: KTv.wideCardH,
    imageType: type,
    fadeInDuration: const Duration(milliseconds: 120),
    placeholder: (_, _) => const PlaceholderContainer(),
    errorWidget: (_, _, _) => const PlaceholderContainer(),
  );
}

/// A 416 x 234 card of the episode row: still, watched check, progress bar,
/// the "Siguiente episodio" pill, title and "T1 E5 · 42 min".
class KTvEpisodeCard extends StatelessWidget {
  const KTvEpisodeCard({
    super.key,
    required this.episode,
    required this.client,
    required this.index,
    required this.onSelect,
    this.isNext = false,
    this.hideSpoilers = false,
  });

  final MediaItem episode;
  final MediaServerClient? client;
  final int index;
  final VoidCallback onSelect;

  /// The episode Play would start.
  final bool isNext;
  final bool hideSpoilers;

  @override
  Widget build(BuildContext context) {
    final duration = episode.durationMs ?? 0;
    final offset = episode.viewOffsetMs ?? 0;
    final started = hasMeaningfulProgress(offset, duration) && !episode.isWatched;
    final art = kinoraTvArtworkOf(episode);
    const radius = BorderRadius.all(Radius.circular(KTv.wideRadius));
    final title = episode.displayTitle;
    return KTvFocusable(
      index: index,
      borderRadius: radius,
      semanticLabel: title,
      onSelect: onSelect,
      child: SizedBox(
        width: KTv.wideCardW,
        height: kTvDetailCardHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                width: KTv.wideCardW,
                height: KTv.wideCardH,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: _wideArt(episode, client, path: art.path, type: art.type),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0x00000000), Color(0xB3000000)],
                          stops: [0, 0.55, 1],
                        ),
                      ),
                    ),
                    if (isNext)
                      Positioned(
                        left: 14,
                        top: 14,
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFFFFF),
                            borderRadius: BorderRadius.all(Radius.circular(16)),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            t.kinoraHome.nextEpisode,
                            style: _inter.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF000000),
                            ),
                          ),
                        ),
                      ),
                    if (episode.isWatched)
                      Positioned(
                        right: 14,
                        top: 14,
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(color: _pillFill, shape: BoxShape.circle),
                          child: const Center(
                            child: AppIcon(Symbols.check_rounded, size: 22, weight: 700, color: Color(0xFFFFFFFF)),
                          ),
                        ),
                      ),
                    if (started)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 16,
                        height: 6,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Color(0x4DFFFFFF),
                            borderRadius: BorderRadius.all(Radius.circular(3)),
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (offset / duration).clamp(0.0, 1.0),
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Color(0xFFFFFFFF),
                                  borderRadius: BorderRadius.all(Radius.circular(3)),
                                ),
                                child: SizedBox(height: 6),
                              ),
                            ),
                          ),
                        ),
                      ),
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          border: Border.fromBorderSide(BorderSide(color: Color(0x1FFFFFFF))),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _cardTexts(
              episode.index != null ? '${episode.index}. $title' : title,
              KContinueCardOverlay.nextEpisodeMetaFor(episode),
            ),
          ],
        ),
      ),
    );
  }
}

/// Artwork of an episode card: its own still.
({String? path, ImageType type}) kinoraTvArtworkOf(MediaItem episode) {
  final thumb = episode.thumbPath;
  if (thumb != null && thumb.isNotEmpty) return (path: thumb, type: ImageType.thumb);
  return (path: episode.artPath, type: ImageType.art);
}

/// A trailer / extra card (Tráileres y extras): 416 x 234 still with the
/// duration pill, then the name and its kind.
class KTvExtraCard extends StatelessWidget {
  const KTvExtraCard({
    super.key,
    required this.item,
    required this.client,
    required this.index,
    required this.kind,
    required this.onSelect,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final int index;

  /// "Tráiler" / "Extra".
  final String kind;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(KTv.wideRadius));
    final duration = item.durationMs;
    return KTvFocusable(
      index: index,
      borderRadius: radius,
      semanticLabel: item.displayTitle,
      onSelect: onSelect,
      child: SizedBox(
        width: KTv.wideCardW,
        height: kTvDetailCardHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                width: KTv.wideCardW,
                height: KTv.wideCardH,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(child: _wideArt(item, client, path: item.thumbPath ?? item.artPath)),
                    if (duration != null && duration > 0)
                      Positioned(
                        left: 14,
                        bottom: 14,
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: const BoxDecoration(
                            color: _pillFill,
                            borderRadius: BorderRadius.all(Radius.circular(16)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const AppIcon(Symbols.play_arrow_rounded, size: 18, fill: 1, color: Color(0xFFFFFFFF)),
                              const SizedBox(width: 8),
                              Text(
                                formatDurationTimestamp(Duration(milliseconds: duration)),
                                style: _inter.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          border: Border.fromBorderSide(BorderSide(color: Color(0x1FFFFFFF))),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _cardTexts(item.displayTitle, kind),
          ],
        ),
      ),
    );
  }
}

/// A person of the Reparto row: 196 px round photo, name, role.
class KTvCastCard extends StatelessWidget {
  const KTvCastCard({
    super.key,
    required this.entry,
    required this.client,
    required this.index,
    required this.onSelect,
  });

  final KTvCastEntry entry;
  final MediaServerClient? client;
  final int index;
  final VoidCallback onSelect;

  static const double photo = 196;
  static const double height = photo + 12 + 26 + 22 + 8;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: index,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(photo / 2), bottom: Radius.circular(16)),
      semanticLabel: entry.name,
      onSelect: onSelect,
      child: SizedBox(
        width: photo,
        height: height,
        child: Column(
          children: [
            ClipOval(
              child: SizedBox(
                width: photo,
                height: photo,
                child: entry.imagePath == null
                    ? const PlaceholderContainer()
                    : OptimizedMediaImage(
                        client: client,
                        imagePath: entry.imagePath,
                        width: photo,
                        height: photo,
                        imageType: ImageType.square,
                        fadeInDuration: const Duration(milliseconds: 120),
                        placeholder: (_, _) => const PlaceholderContainer(),
                        errorWidget: (_, _, _) => const PlaceholderContainer(),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _inter.copyWith(fontSize: 21, fontWeight: FontWeight.w600, height: 1.2),
            ),
            if (entry.role != null)
              Text(
                entry.role!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: _inter.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                  color: const Color(0x8CFFFFFF),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
