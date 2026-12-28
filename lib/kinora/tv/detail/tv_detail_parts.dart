import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../media/media_item.dart';
import '../../../media/media_rating.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/media_rating_badge.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../tokens.dart';
import '../../detail/detail_traits.dart';
import '../../detail/season_progress.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';

/// The pieces of the TV detail page (Pelicula.dc.html / Detalle.dc.html):
/// badges, the back button, the cast card and the spoiler-safe stills.
/// All are [KTvFocusable]s where they take the D-pad; drawn on the 1920 canvas.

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
  const KTvSeasonOption({required this.label, this.count, this.episodes, this.viewed});

  final String label;

  /// How many episodes it has (for the show's totals); null when unknown.
  final int? episodes;

  /// "8 episodios" ("3 de 8 episodios" while it is partly watched).
  final String? count;

  /// How many of its [episodes] are watched; null when unknown.
  final int? viewed;

  /// What the tab marks: a check when all are watched, a ring while some are,
  /// nothing otherwise.
  KSeasonProgress? get progress => KSeasonProgress.from(total: episodes, viewed: viewed);
}

// ----------------------------------------------------------------- text ---

/// The title of a TV detail page: the [logo] when there is one, otherwise the
/// title in big bold type, stepping down in size before it wraps.
class KTvDetailTitle extends StatelessWidget {
  const KTvDetailTitle({super.key, required this.title, this.logo});

  final String title;
  final Widget? logo;

  /// Widest the title may be, and the sizes a text title steps down through.
  static const double width = 900;
  static const List<double> sizes = [104, 80, 64];

  static TextStyle style(double size) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    fontWeight: FontWeight.w800,
    height: 1,
    letterSpacing: -3,
    color: KColors.text,
    shadows: const [Shadow(color: Color(0x73000000), blurRadius: 30, offset: Offset(0, 6))],
  );

  /// The biggest size of [sizes] at which [title] fits on one line; the
  /// smallest one (then up to two lines) when none does.
  static double sizeFor(String title, TextScaler scaler, TextDirection direction) {
    for (final size in sizes) {
      final painter = TextPainter(
        text: TextSpan(text: title, style: style(size)),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout(maxWidth: width);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits) return size;
    }
    return sizes.last;
  }

  @override
  Widget build(BuildContext context) {
    if (logo != null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: width, maxHeight: 190),
        child: logo!,
      );
    }
    final size = sizeFor(title, MediaQuery.textScalerOf(context), Directionality.of(context));
    return SizedBox(
      width: width,
      child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: style(size)),
    );
  }
}

/// The meta line under the title: [parts] joined with bullets, then (when given) a white star and the [score].
class KTvDetailMetaLine extends StatelessWidget {
  const KTvDetailMetaLine({super.key, required this.parts, this.score});

  final List<String> parts;
  final String? score;

  static const TextStyle _style = TextStyle(
    fontFamily: 'Inter',
    fontSize: 24,
    fontWeight: FontWeight.w700,
    color: KColors.text,
  );
  static const TextSpan _bullet = TextSpan(
    text: '   •   ',
    style: TextStyle(color: Color(0x8CFFFFFF)),
  );

  @override
  Widget build(BuildContext context) {
    final score = this.score;
    if (parts.isEmpty && score == null) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, part) in parts.indexed) ...[if (i > 0) _bullet, TextSpan(text: part)],
          if (score != null) ...[
            if (parts.isNotEmpty) _bullet,
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(right: 8),
                child: AppIcon(Symbols.star_rounded, size: 26, fill: 1, color: Color(0xFFFFFFFF)),
              ),
            ),
            TextSpan(text: score),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _style,
    );
  }
}

/// The meta line and the badges beside it: one line when they fit, the badges under it when they do not.
class KTvDetailMetaRow extends StatelessWidget {
  const KTvDetailMetaRow({super.key, required this.parts, this.score, this.badges = const []});

  final List<String> parts;
  final String? score;
  final List<Widget> badges;

  @override
  Widget build(BuildContext context) {
    final meta = KTvDetailMetaLine(parts: parts, score: score);
    if (badges.isEmpty) return meta;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (parts.isNotEmpty || score != null) Padding(padding: const EdgeInsets.only(right: 8), child: meta),
        ...badges,
      ],
    );
  }
}

/// The page's synopsis: [maxLines] (three) lines, 860 wide.
class KTvDetailSynopsis extends StatelessWidget {
  const KTvDetailSynopsis(this.text, {super.key, this.maxLines = 3});

  final String text;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 860,
      child: Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 26,
          height: 1.45,
          fontWeight: FontWeight.w500,
          color: Color(0xE6FFFFFF),
        ),
      ),
    );
  }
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

/// The outlined Dolby badge ("VISION", "ATMOS").
Widget kTvDolbyBadge(String caption) => _dolby(caption);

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
        textStyle: _inter.copyWith(
          fontSize: KTv.textSmall,
          fontWeight: FontWeight.w700,
          color: const Color(0xD9FFFFFF),
        ),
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

/// The back button, top left of the hero.
class KTvBackButton extends StatelessWidget {
  const KTvBackButton({
    super.key,
    required this.onSelect,
    required this.label,
    this.index = 0,
    this.focusNode,
    this.onFocusChange,
    this.onKeyEvent,
  });

  final VoidCallback onSelect;
  final String label;
  final int index;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: focusNode == null ? index : null,
      focusNode: focusNode,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(32)),
      semanticLabel: label,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      onKeyEvent: onKeyEvent,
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

// ----------------------------------------------------------------- cards ---
//
// The cast card follows the phone detail (`CastMemberStrip`); the focus is the TV's (scale, ring, shadow) and
// wraps the card only.

/// The still of an episode, the phone's 264 x 234 at TV scale (the spoiler art's size).
const double kTvEpisodeW = 440;
const double kTvEpisodeH = 390;

/// Captions under fixed-height cards scale with the system font up to this.
const double _kTvCaptionMaxScale = 1.2;

/// The artwork's focal point: the phone crops stills a little above centre,
/// where the faces are.
const Alignment _stillAlignment = Alignment(0, -0.35);

/// See [_spoilerArt]: a still reduced to colour and light.
Widget kTvSpoilerArt(BuildContext context, MediaServerClient? client, String? path, ImageType type) =>
    _spoilerArt(context, client, path, type);

/// A small, smoothly upscaled decode of a still: a hidden spoiler reads as
/// colour and light only, and costs nothing per frame (same idea as the phone).
Widget _spoilerArt(BuildContext context, MediaServerClient? client, String? path, ImageType type) {
  final url = MediaImageHelper.getOptimizedImageUrl(
    client: client,
    thumbPath: path,
    maxWidth: kTvEpisodeW,
    maxHeight: kTvEpisodeH,
    pixelRatio: MediaImageHelper.artworkPixelRatio(context, imageType: type),
    imageType: type,
  );
  if (url.isEmpty) return const ColoredBox(color: KColors.surface);
  return Image(
    image: MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: 20, memHeight: 20),
    fit: BoxFit.cover,
    alignment: _stillAlignment,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const ColoredBox(color: KColors.surface),
  );
}

/// Artwork of an episode card: its own still.
({String? path, ImageType type}) kinoraTvArtworkOf(MediaItem episode) {
  final thumb = episode.thumbPath;
  if (thumb != null && thumb.isNotEmpty) return (path: thumb, type: ImageType.thumb);
  return (path: episode.artPath, type: ImageType.art);
}

/// A person of the Reparto row, like the phone's circular strip: the photo
/// in a circle (the focus is the ring around it), name and role under it.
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
  // Name 24 × 1.2 (29) + role 23 × 1.25 (29), plus slack so a larger system
  // font does not overflow the fixed-height card.
  static const double height = photo + 14 + 29 + 29 + 12;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: photo,
      height: height,
      child: Column(
        children: [
          KTvFocusable(
            index: index,
            borderRadius: const BorderRadius.all(Radius.circular(photo / 2)),
            semanticLabel: [entry.name, if (entry.role != null) entry.role!].join(', '),
            onSelect: onSelect,
            child: ClipOval(
              child: SizedBox(
                width: photo,
                height: photo,
                child: entry.imagePath == null
                    ? const PlaceholderContainer(child: AppIcon(Symbols.person_rounded, fill: 1, size: 64))
                    : OptimizedMediaImage(
                        client: client,
                        imagePath: entry.imagePath,
                        width: photo,
                        height: photo,
                        imageType: ImageType.square,
                        fadeInDuration: const Duration(milliseconds: 120),
                        placeholder: (_, _) => const PlaceholderContainer(),
                        errorWidget: (_, _, _) =>
                            const PlaceholderContainer(child: AppIcon(Symbols.person_rounded, fill: 1, size: 64)),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // The card height leaves room for captions up to 1.2× system text.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: _kTvCaptionMaxScale,
            child: Column(
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: _inter.copyWith(fontSize: 24, fontWeight: FontWeight.w600, height: 1.2),
                ),
                if (entry.role != null)
                  Text(
                    entry.role!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: _inter.copyWith(
                      fontSize: KTv.textSmall,
                      fontWeight: FontWeight.w500,
                      height: 1.25,
                      color: const Color(0xB3FFFFFF),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
