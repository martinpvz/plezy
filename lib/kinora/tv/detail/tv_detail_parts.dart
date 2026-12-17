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
import '../../../media/media_item_types.dart';
import '../../../providers/watch_state_store.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart' show kinoraTvArtwork;
import '../../detail/detail_info.dart';
import '../../detail/detail_traits.dart';
import '../../home/card_overlays.dart';
import '../tv_focus.dart';
import '../tv_list.dart';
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
  const KTvSeasonOption({required this.label, this.count, this.episodes});

  final String label;

  /// How many episodes it has (for the show's totals); null when unknown.
  final int? episodes;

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
    this.text,
  });

  final IconData icon;
  final String label;
  final double fill;
  final VoidCallback onSelect;
  final int? index;

  /// Short bold text (the quality button's "4K") instead of the [icon].
  final String? text;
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
          child: text != null
              ? Text(
                  text!,
                  maxLines: 1,
                  // Sized to the circle, like the phone glyph: system text scale would overflow it.
                  textScaler: TextScaler.noScaling,
                  style: _inter.copyWith(fontSize: size * 0.3, fontWeight: FontWeight.w800, height: 1),
                )
              : AppIcon(icon, size: size * 0.43, fill: fill, weight: 500, color: const Color(0xFFFFFFFF)),
        ),
      ),
    );
  }
}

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
//
// The three card kinds follow the phone detail (`KEpisodeTile`, `KExtraCard`,
// `CastMemberStrip`, the shelf posters): one rounded card with the artwork
// edge to edge and the words over a bottom scrim, not artwork with a caption
// block under it. Sizes are the phone's at TV scale; the focus is the TV's
// (scale, ring, shadow) and wraps the card only.

/// Episode card, the phone's 264 x 234 at TV scale.
const double kTvEpisodeW = 440;
const double kTvEpisodeH = 390;

/// Extra / trailer card: the phone's 300 x 186 (0.62) at TV scale.
const double kTvExtraW = 440;
const double kTvExtraH = kTvExtraW * 0.62;

/// Related poster and its caption (title, year) underneath.
const double kTvRelatedW = 200;
const double kTvRelatedPosterH = 300;
// Captions: title (~28) + year (~24), plus slack so a larger system font does
// not overflow the fixed-height card.
/// Captions under fixed-height cards scale with the system font up to this.
const double _kTvCaptionMaxScale = 1.2;

const double kTvRelatedH = kTvRelatedPosterH + 12 + 28 + 24 + 10;

const double _kCardRadius = 16;
const BorderRadius _kCardBorder = BorderRadius.all(Radius.circular(_kCardRadius));

/// The artwork's focal point: the phone crops stills a little above centre,
/// where the faces are.
const Alignment _stillAlignment = Alignment(0, -0.35);

const TextStyle _overlayTitle = TextStyle(
  fontFamily: 'Inter',
  fontWeight: FontWeight.w700,
  height: 1.2,
  color: Color(0xFFFFFFFF),
);

Widget _hairline() => const Positioned.fill(
  child: IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _kCardBorder,
        border: Border.fromBorderSide(BorderSide(color: Color(0x24FFFFFF))),
      ),
    ),
  ),
);

Widget _stillArt(
  MediaServerClient? client,
  String? path, {
  required double width,
  required double height,
  ImageType type = ImageType.thumb,
  IconData fallbackIcon = Symbols.movie_rounded,
}) {
  final fallback = PlaceholderContainer(child: AppIcon(fallbackIcon, fill: 1, size: 44));
  if (path == null || path.isEmpty) return fallback;
  // Every caller sits inside a KTvFocusable, which already isolates the card
  // behind a RepaintBoundary.
  return OptimizedMediaImage(
    client: client,
    imagePath: path,
    width: width,
    height: height,
    imageType: type,
    alignment: _stillAlignment,
    fadeInDuration: const Duration(milliseconds: 120),
    placeholder: (_, _) => const PlaceholderContainer(),
    errorWidget: (_, _, _) => fallback,
  );
}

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

/// The phone's episode scrim: clear over the top, ramping to near black.
const Widget _episodeScrim = Positioned.fill(
  child: DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x00000000),
          Color(0x00000000),
          Color(0x2E000000),
          Color(0x7A000000),
          Color(0xB8000000),
          Color(0xD6000000),
        ],
        stops: [0.0, 0.28, 0.44, 0.62, 0.82, 1.0],
      ),
    ),
  ),
);

class _TvProgressBar extends StatelessWidget {
  const _TvProgressBar({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      height: 6,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: KColors.progressTrack,
          borderRadius: BorderRadius.all(Radius.circular(3)),
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value.clamp(0.04, 1.0),
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: KColors.progressFill,
                borderRadius: BorderRadius.all(Radius.circular(3)),
              ),
              child: SizedBox(height: 6),
            ),
          ),
        ),
      ),
    );
  }
}

/// An episode of the row, like the phone's tile: the still edge to edge, "EPISODIO 3",
/// the title, a short summary, then the progress bar or the watched check
/// with the runtime ("quedan 26 min", "44 min").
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
    final episode = context.withFreshWatchState(this.episode);
    final blur = hideSpoilers && episode.shouldHideSpoiler;
    final duration = episode.durationMs;
    final offset = episode.viewOffsetMs ?? 0;
    final progress = duration != null && hasMeaningfulProgress(offset, duration) && !episode.isWatched
        ? (offset / duration).clamp(0.0, 1.0)
        : null;
    final String? durationText;
    if (duration == null) {
      durationText = null;
    } else if (progress != null) {
      durationText = t.discover.minutesLeft(minutes: ((duration - offset) / 60000).ceil().toString());
    } else {
      durationText = formatDurationTextual(duration);
    }
    final art = kinoraTvArtworkOf(episode);
    final number = episode.index;
    final summary = episode.summary;
    final title = episode.title ?? episode.displayTitle;
    return KTvFocusable(
      index: index,
      borderRadius: _kCardBorder,
      semanticLabel: title,
      onSelect: onSelect,
      child: ClipRRect(
        borderRadius: _kCardBorder,
        child: SizedBox(
          width: kTvEpisodeW,
          height: kTvEpisodeH,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: KColors.surface),
              if (blur)
                _spoilerArt(context, client, art.path, art.type)
              else
                _stillArt(client, art.path, width: kTvEpisodeW, height: kTvEpisodeH, type: art.type),
              _episodeScrim,
              if (isNext)
                Positioned(
                  left: 16,
                  top: 16,
                  child: Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.all(Radius.circular(17)),
                    ),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        t.kinoraHome.nextEpisode,
                        maxLines: 1,
                        style: _inter.copyWith(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF000000),
                        ),
                      ),
                    ),
                  ),
                ),
              if (episode.isWatched)
                const Positioned(
                  top: 14,
                  right: 14,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Color(0xE6FFFFFF), shape: BoxShape.circle),
                    child: Padding(
                      padding: EdgeInsets.all(5),
                      child: AppIcon(Symbols.check_rounded, size: 24, weight: 700, color: Color(0xFF000000)),
                    ),
                  ),
                ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (number != null)
                      Text(
                        t.kinoraDetail.episodeNumber(number: number.toString()).toUpperCase(),
                        maxLines: 1,
                        style: _inter.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: const Color(0xB3FFFFFF),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _overlayTitle.copyWith(fontSize: 26),
                    ),
                    if (!blur && summary != null && summary.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        summary,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: _inter.copyWith(fontSize: 20, height: 1.32, color: const Color(0xC7FFFFFF)),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (progress != null) ...[
                          _TvProgressBar(value: progress),
                          const SizedBox(width: 12),
                        ] else if (episode.isWatched) ...[
                          const AppIcon(Symbols.check_circle_rounded, fill: 1, size: 22, color: Color(0xD9FFFFFF)),
                          const SizedBox(width: 8),
                        ],
                        if (durationText != null)
                          Flexible(
                            child: Text(
                              durationText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _inter.copyWith(
                                fontSize: 19,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xCCFFFFFF),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              _hairline(),
            ],
          ),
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

/// A trailer / extra card (Tráileres y extras), the phone's `KExtraCard`: the
/// still with the name and its runtime over the bottom scrim.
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

  /// "Tráiler" / "Extra": read out with the name.
  final String kind;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final duration = item.durationMs;
    return KTvFocusable(
      index: index,
      borderRadius: _kCardBorder,
      semanticLabel: '${item.displayTitle}, $kind',
      onSelect: onSelect,
      child: ClipRRect(
        borderRadius: _kCardBorder,
        child: SizedBox(
          width: kTvExtraW,
          height: kTvExtraH,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: KColors.surface),
              _stillArt(client, item.thumbPath ?? item.artPath, width: kTvExtraW, height: kTvExtraH),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x00000000), Color(0x99000000)],
                    stops: [0, 0.5, 1],
                  ),
                ),
              ),
              Positioned(
                left: 22,
                right: 22,
                bottom: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _overlayTitle.copyWith(fontSize: 24, fontWeight: FontWeight.w600),
                    ),
                    if (duration != null)
                      Text(
                        formatDurationTextual(duration),
                        style: _inter.copyWith(fontSize: 20, color: const Color(0xBFFFFFFF)),
                      ),
                  ],
                ),
              ),
              _hairline(),
            ],
          ),
        ),
      ),
    );
  }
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
  // Name 22 × 1.2 (26.4) + role 19 × 1.25 (23.75) is already past 50, plus
  // slack so a larger system font does not overflow the fixed-height card.
  static const double height = photo + 14 + 26 + 24 + 10;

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
                  style: _inter.copyWith(fontSize: 22, fontWeight: FontWeight.w600, height: 1.2),
                ),
                if (entry.role != null)
                  Text(
                    entry.role!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: _inter.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w500,
                      height: 1.25,
                      color: const Color(0x8CFFFFFF),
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

/// A "Más como esto" poster as the phone's shelf draws it: the poster with
/// its watch overlay, the title and the year under it. Episode hubs use
/// [KTvMediaCard] wide cards instead.
class KTvRelatedCard extends StatelessWidget {
  const KTvRelatedCard({
    super.key,
    required this.item,
    required this.client,
    required this.index,
    required this.onSelect,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final int index;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final art = kinoraTvArtwork(item, wide: false);
    const radius = BorderRadius.all(Radius.circular(KTv.posterRadius));
    final caption = item.year?.toString();
    return SizedBox(
      width: kTvRelatedW,
      height: kTvRelatedH,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KTvFocusable(
            index: index,
            borderRadius: radius,
            semanticLabel: item.displayTitle,
            onSelect: onSelect,
            child: ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                width: kTvRelatedW,
                height: kTvRelatedPosterH,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    OptimizedMediaImage(
                      client: client,
                      imagePath: art.path,
                      width: kTvRelatedW,
                      height: kTvRelatedPosterH,
                      imageType: art.type,
                      fadeInDuration: const Duration(milliseconds: 120),
                      placeholder: (_, _) => const PlaceholderContainer(),
                      errorWidget: (_, _, _) => const PlaceholderContainer(),
                    ),
                    Positioned.fill(child: KCardWatchOverlay(item: item, scale: 1.5)),
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          border: Border.fromBorderSide(BorderSide(color: KColors.hairline)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // The card height leaves room for captions up to 1.2× system text.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: _kTvCaptionMaxScale,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    item.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _inter.copyWith(fontSize: 21, fontWeight: FontWeight.w600, height: 1.3),
                  ),
                ),
                if (caption != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(
                      caption,
                      maxLines: 1,
                      style: _inter.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                        color: KColors.textTertiary,
                      ),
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

/// One "Información" card at the bottom of [KinoraTvDetail]: dark `#1C1C1E`
/// rounded surface with hairline border, title, uppercase caption and body.
class KTvInfoCard extends StatelessWidget {
  const KTvInfoCard({super.key, required this.card, required this.index, this.onSelect});

  final KInfoCardData card;
  final int index;
  final VoidCallback? onSelect;

  static const double width = 460;
  static const double height = 220;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(18));
    return KTvFocusable(
      index: index,
      borderRadius: radius,
      semanticLabel: [
        card.title,
        if (card.caption != null) card.caption!,
        if (card.body != null) card.body!,
      ].join(', '),
      onSelect: onSelect,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: KTvList.pageGroup,
          borderRadius: radius,
          border: const Border.fromBorderSide(BorderSide(color: KColors.hairline)),
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(26, 24, 26, 24),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: _kTvCaptionMaxScale,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _inter.copyWith(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.3, height: 1.2),
                  ),
                  if (card.caption != null && card.caption!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      card.caption!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _inter.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                        color: KColors.textTertiary,
                      ),
                    ),
                  ],
                  if (card.body != null && card.body!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      card.body!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: _inter.copyWith(fontSize: 20, height: 1.32, color: const Color(0xB3FFFFFF)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
