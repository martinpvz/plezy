import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_server_client.dart';
import '../../../services/settings_service.dart';
import '../../../utils/content_utils.dart';
import '../../../widgets/fitting_title_text.dart';
import '../../../widgets/optimized_media_image.dart' show ClearLogoImage;
import '../../tokens.dart';
import '../detail/tv_detail_parts.dart' show kTvQualityBadges;
import 'tv_home_info.dart';

/// The title of a TV Home block: the item's clear logo when the server has
/// one, else the name in bold type. Left-aligned, bottom-anchored in a
/// [logoWidth] x [logoHeight] slot (the text may use [textWidth]).
class KTvTitle extends StatelessWidget {
  const KTvTitle({
    super.key,
    required this.item,
    required this.client,
    required this.logoWidth,
    required this.logoHeight,
    required this.textWidth,
    required this.fontSize,
    this.letterSpacing = -2,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final double logoWidth;
  final double logoHeight;
  final double textWidth;
  final double fontSize;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    final title = item.grandparentTitle ?? item.displayTitle;
    return ClearLogoImage(
      client: client,
      logoPath: item.clearLogoPath,
      width: logoWidth,
      height: logoHeight,
      fallbackWidth: textWidth,
      alignment: Alignment.bottomLeft,
      fallbackBuilder: (context) => FittingTitleText(
        title,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: letterSpacing,
          height: 1.0,
          color: KColors.text,
          shadows: const [Shadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 4))],
        ),
        textAlign: TextAlign.start,
        alignment: Alignment.bottomLeft,
      ),
    );
  }
}

/// "Película • Misterio • 2024 • 2h 8m" then the rating and the quality
/// badges (4K, HDR / Dolby Vision, Atmos) the item's file really has.
class KTvMetaLine extends StatelessWidget {
  const KTvMetaLine({super.key, required this.item, this.fontSize = 24});

  final MediaItem item;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final parts = KTvHomeInfo.metaParts(item);
    final rating = item.contentRating;
    final badges = kTvQualityBadges(
      traits: KTvHomeInfo.heroTraits(item),
      contentRating: rating == null || rating.isEmpty ? null : formatContentRating(rating),
    );
    final style = TextStyle(
      fontFamily: 'Inter',
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      height: 1.2,
      color: const Color(0xE0FFFFFF),
    );
    return Wrap(
      spacing: 14,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (parts.isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                for (var i = 0; i < parts.length; i++) ...[
                  if (i > 0)
                    const TextSpan(
                      text: '  •  ',
                      style: TextStyle(color: Color(0x80FFFFFF)),
                    ),
                  TextSpan(text: parts[i]),
                ],
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ...badges,
      ],
    );
  }
}

/// The item's synopsis, two lines at most; nothing when it has none (or when
/// the spoiler setting hides an unwatched episode's).
class KTvSynopsis extends StatelessWidget {
  const KTvSynopsis({super.key, required this.item, this.width = 820, this.fontSize = 24});

  final MediaItem item;
  final double width;
  final double fontSize;

  /// The text to show, or null.
  static String? textFor(MediaItem item) {
    final summary = item.summary?.trim();
    if (summary == null || summary.isEmpty) return null;
    if (item.isEpisode && SettingsService.instance.read(SettingsService.hideSpoilers) && item.shouldHideSpoiler) {
      return null;
    }
    return summary;
  }

  @override
  Widget build(BuildContext context) {
    final text = textFor(item);
    if (text == null) return const SizedBox.shrink();
    return SizedBox(
      width: width,
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: fontSize,
          fontWeight: FontWeight.w400,
          height: 1.45,
          color: const Color(0xD1FFFFFF),
        ),
      ),
    );
  }
}
