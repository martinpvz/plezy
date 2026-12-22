import 'dart:collection';
import '../desktop/geometry.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../phone_layout.dart';
import '../resume_progress.dart';
import '../../media/catalog_item_ref.dart';
import '../../media/ids.dart';
import '../../utils/provider_extensions.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/placeholder_container.dart';
import '../../utils/media_navigation_helper.dart';
import '../detail/detail_hero_image.dart';
import '../hero_source.dart';
import '../pressable.dart';
import '../tokens.dart';
import 'image_slot.dart';

/// The seasons a featured collection can dress up for.
enum KSeason { christmas, halloween, neutral }

/// Look of the Home "featured collection" section for one season: the sky it
/// is painted on, its lights, and the words over it. Data only, so another
/// season is one more entry in [_themes] (and its keywords in [_keywords]).
@immutable
class KSeasonTheme {
  const KSeasonTheme({
    required this.season,
    required this.sky,
    required this.glows,
    required this.lights,
    required this.titleGlow,
    this.snow = false,
  });

  final KSeason season;

  /// Top-to-bottom base gradient.
  final List<Color> sky;

  /// Large soft glows: (centre as a fraction of the section, radius as a
  /// fraction of its width and height, colour).
  final List<(Alignment, Size, Color)> glows;

  /// Colours of the out-of-focus lights in the lower half.
  final List<Color> lights;

  /// Halo behind the title.
  final Color titleGlow;

  /// Faint snowflake glyphs in the upper part.
  final bool snow;

  static const KSeasonTheme christmas = KSeasonTheme(
    season: KSeason.christmas,
    sky: [Color(0xFF0B1828), Color(0xFF0C1522), Color(0xFF1B120C)],
    glows: [
      (Alignment(-0.7, -0.64), Size(0.8, 0.45), Color(0xBF2E608C)),
      (Alignment(0.84, -0.76), Size(0.7, 0.40), Color(0xB3781A28)),
      (Alignment(0, 1), Size(1.2, 0.50), Color(0x99783C14)),
    ],
    lights: [Color(0xFFFFBE6E), Color(0xFFFFE6BE), Color(0xFFFFD796), Color(0xFFFF8C50), Color(0xFFFF6E5A)],
    titleGlow: Color(0x59FFBE78),
    snow: true,
  );

  static const KSeasonTheme halloween = KSeasonTheme(
    season: KSeason.halloween,
    sky: [Color(0xFF120B1C), Color(0xFF140C18), Color(0xFF1C0F08)],
    glows: [
      (Alignment(-0.7, -0.64), Size(0.8, 0.45), Color(0xB34A2A78)),
      (Alignment(0.84, -0.76), Size(0.7, 0.40), Color(0x99203A2A)),
      (Alignment(0, 1), Size(1.2, 0.50), Color(0xA6A04A0C)),
    ],
    lights: [Color(0xFFFF9A3C), Color(0xFFFFC27A), Color(0xFFB98CFF), Color(0xFFFF7A2E)],
    titleGlow: Color(0x59FF9A3C),
  );

  static const KSeasonTheme neutral = KSeasonTheme(
    season: KSeason.neutral,
    sky: [Color(0xFF0E1420), Color(0xFF0D1118), Color(0xFF14110F)],
    glows: [
      (Alignment(-0.7, -0.64), Size(0.8, 0.45), Color(0x8C3A4A66)),
      (Alignment(0.84, -0.76), Size(0.7, 0.40), Color(0x664A3A5A)),
      (Alignment(0, 1), Size(1.2, 0.50), Color(0x66665038)),
    ],
    lights: [Color(0xFFFFE6BE), Color(0xFFFFFFFF), Color(0xFFFFD796)],
    titleGlow: Color(0x40FFFFFF),
  );

  static const Map<KSeason, KSeasonTheme> _themes = {
    KSeason.christmas: christmas,
    KSeason.halloween: halloween,
    KSeason.neutral: neutral,
  };

  // Words a server (or a collection tool) puts in a seasonal hub's title.
  static const Map<KSeason, List<String>> _keywords = {
    KSeason.christmas: [
      'navidad',
      'navide',
      'christmas',
      'xmas',
      'holiday',
      'noël',
      'noel',
      'weihnacht',
      'natal',
      'natale',
      'jul ',
    ],
    KSeason.halloween: ['halloween', 'noche de brujas', 'spooky'],
    KSeason.neutral: ['especial de temporada', 'seasonal', 'de temporada', 'saisonal', 'saison'],
  };

  /// The theme for [hub] if it is a seasonal collection, otherwise null (the
  /// hub stays a plain row).
  static KSeasonTheme? forHub(MediaHub hub) {
    final text = '${hub.title} ${hub.identifier ?? ''}'.toLowerCase();
    for (final season in const [KSeason.christmas, KSeason.halloween]) {
      if (_keywords[season]!.any(text.contains)) return _themes[season];
    }
    if (_keywords[KSeason.neutral]!.any(text.contains)) return neutral;
    return null;
  }

  /// The big title: the season's own, or what the server calls the hub (the
  /// part after "…: " when it has one).
  String titleFor(MediaHub hub) {
    switch (season) {
      case KSeason.christmas:
        return t.kinoraHome.christmasTitle;
      case KSeason.halloween:
        return t.kinoraHome.halloweenTitle;
      case KSeason.neutral:
        final title = hub.title.trim();
        final colon = title.indexOf(':');
        final tail = colon >= 0 ? title.substring(colon + 1).trim() : '';
        return tail.isEmpty ? title : tail;
    }
  }
}

/// Home "Colección destacada" (Main board): a full-bleed seasonal section. A
/// night sky with lights, the collection's title in a serif italic, a row of
/// posters and an "Explorar todo" pill.
///
/// The sky is painted once into a texture (and again only if the width
/// changes): scrolling the page moves a single quad. No blur, no mask layer:
/// the top and bottom fade into the page's black inside that same texture.
class KFeaturedCollection extends StatelessWidget {
  const KFeaturedCollection({
    super.key,
    required this.hub,
    required this.theme,
    required this.onExplore,
    required this.onItemTap,
  });

  final MediaHub hub;
  final KSeasonTheme theme;
  final VoidCallback onExplore;
  final void Function(MediaItem item) onItemTap;

  static const double posterWidth = 132;
  static const double posterHeight = 198;

  /// Poster size for this window: the phone's 132 x 198, scaled by
  /// [KTablet.cardScale] on tablets (exactly 1.0 on phones).
  static Size posterSizeOf(BuildContext context) {
    final k = kinoraTablet(context) ? KTablet.cardScale : 1.0;
    return Size(posterWidth * k, posterHeight * k);
  }

  static const double _fade = 80;

  @override
  Widget build(BuildContext context) {
    final count = hub.size > hub.items.length ? hub.size : hub.items.length;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scaler),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(child: KSeasonSky(theme: theme)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 84, bottom: 92),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.only(left: KSpace.screenH + kinoraSidebarInset(context), right: KSpace.screenH),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.kinoraHome.featuredCollection.toUpperCase(),
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 2.64,
                          color: Color(0xB8FFFFFF),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        theme.titleFor(hub),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Playfair Display',
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          fontVariations: const [FontVariation('wght', 600)],
                          fontSize: 42,
                          height: 1.02,
                          color: KColors.text,
                          shadows: [Shadow(color: theme.titleGlow, blurRadius: 32)],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t.kinoraHome.seasonalCount(n: count),
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 15, color: Color(0xB3FFFFFF)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  // Room under the posters for their shadow.
                  height: posterSizeOf(context).height + 28,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    padding: EdgeInsets.fromLTRB(KSpace.screenH + kinoraSidebarInset(context), 0, KSpace.screenH, 28),
                    itemCount: hub.items.length,
                    separatorBuilder: (_, _) => const SizedBox(width: KSpace.rowGap),
                    // A reordered collection moves each poster's element
                    // with its item (a poster hidden for its flying detail
                    // page stays that item's) instead of rebuilding the row.
                    findItemIndexCallback: (key) {
                      if (key is! ValueKey<String>) return null;
                      final index = hub.items.indexWhere((item) => item.globalKey == key.value);
                      return index < 0 ? null : index;
                    },
                    itemBuilder: (context, index) {
                      final item = hub.items[index];
                      return _FeaturedPoster(key: ValueKey(item.globalKey), item: item, onTap: () => onItemTap(item));
                    },
                  ),
                ),
                Center(
                  child: Pressable(
                    onTap: onExplore,
                    child: Semantics(
                      button: true,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Color(0xF5FFFFFF),
                          borderRadius: BorderRadius.all(Radius.circular(22)),
                        ),
                        child: SizedBox(
                          height: 44,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: Center(
                              widthFactor: 1,
                              child: Text(
                                t.kinoraHome.exploreAll,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF000000),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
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

class _FeaturedPoster extends StatefulWidget {
  const _FeaturedPoster({super.key, required this.item, required this.onTap});

  final MediaItem item;
  final VoidCallback onTap;

  @override
  State<_FeaturedPoster> createState() => _FeaturedPosterState();
}

class _FeaturedPosterState extends State<_FeaturedPoster> {
  final KImageSlot _slot = KImageSlot();

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(14));

  bool get _recentlyAdded {
    final item = widget.item;
    final added = item.addedAt;
    if (added == null || item.isWatched || item.hasResumeProgress) return false;
    final ms = added < 100000000000 ? added * 1000 : added;
    final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    return !age.isNegative && age.inDays < 14;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final posterSize = KFeaturedCollection.posterSizeOf(context);
    final w = posterSize.width;
    final h = posterSize.height;
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(item.serverId));
    final warms = !item.isCatalogItem;
    // The page a tap opens (an episode opens its show).
    final heroItem = warms ? mediaDetailHeroItemFor(item) : item;
    Widget card = KHeroSource(
      id: item.globalKey,
      image: _slot,
      borderRadius: _radius,
      onPress: warms ? () => KDetailHeroImage.warm(context, heroItem, client) : null,
      onPressCancel: () => KDetailHeroImage.cancel(heroItem.globalKey),
      child: ClipRRect(
        borderRadius: _radius,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            fit: StackFit.expand,
            children: [
              OptimizedMediaImage(
                client: client,
                imagePath: item.isEpisode ? (item.grandparentThumbPath ?? item.thumbPath) : item.thumbPath,
                width: w,
                height: h,
                placeholder: (_, _) => const PlaceholderContainer(),
                errorWidget: (_, _, _) => PlaceholderContainer(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        item.displayTitle,
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
                heroImageSlot: _slot,
              ),
              if (_recentlyAdded) ...[
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x00000000), Color(0x4D000000)],
                      stops: [0, 0.5, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 9,
                  child: Center(
                    child: DecoratedBox(
                      // Flat stand-in for glass: no backdrop read per card.
                      decoration: const BoxDecoration(
                        color: Color(0xB3222226),
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                        border: Border.fromBorderSide(BorderSide(color: Color(0x21FFFFFF))),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        child: Text(
                          t.kinoraHome.recentlyAddedBadge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: KColors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: _radius,
                  border: Border.fromBorderSide(BorderSide(color: Color(0x29FFFFFF))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (warms) {
      card = KDetailHeroPrefetch(
        item: heroItem,
        client: (context) => context.tryGetMediaClientWithFallback(serverIdOrNull(item.serverId)),
        child: card,
      );
    }
    return Pressable(
      onTap: widget.onTap,
      pressedScale: 0.97,
      child: Semantics(
        button: true,
        label: item.displayTitle,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            borderRadius: _radius,
            boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 6))],
          ),
          child: card,
        ),
      ),
    );
  }
}

/// The section's background, drawn from a texture rendered once per size.
class KSeasonSky extends StatefulWidget {
  const KSeasonSky({super.key, required this.theme, this.fade = KFeaturedCollection._fade});
  final KSeasonTheme theme;
  final double fade;

  @override
  State<KSeasonSky> createState() => _KSeasonSkyState();
}

class _KSeasonSkyState extends State<KSeasonSky> {
  static final LinkedHashMap<(KSeasonTheme, int, int, int), ui.Image> _skyCache =
      LinkedHashMap<(KSeasonTheme, int, int, int), ui.Image>();
  static const int _maxCache = 4;
  static const double _scale = 0.5;

  ui.Image? _image;
  Size? _imageSize;
  KSeasonTheme? _imageTheme;
  double? _imageFade;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  ui.Image? _ensure(Size size) {
    if (size.isEmpty || !size.isFinite) return null;
    if (_image != null && _imageSize == size && identical(_imageTheme, widget.theme) && _imageFade == widget.fade) {
      return _image;
    }
    _image?.dispose();
    _image = null;

    final w = math.max(1, (size.width * _scale).ceil());
    final h = math.max(1, (size.height * _scale).ceil());
    final key = (widget.theme, w, h, widget.fade.round());
    final cached = _skyCache.remove(key);
    if (cached != null) {
      _skyCache[key] = cached;
      _image = cached.clone();
      _imageSize = size;
      _imageTheme = widget.theme;
      _imageFade = widget.fade;
      return _image;
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(_scale);
    paintSeasonSky(canvas, size, widget.theme, fadeColor: KColors.bg, fade: widget.fade);
    final picture = recorder.endRecording();
    try {
      // Soft glows and gradients stay indistinguishable at half resolution
      // while cutting pixel raster cost and memory by 4x.
      final baked = picture.toImageSync(w, h);
      while (_skyCache.length >= _maxCache) {
        _skyCache.remove(_skyCache.keys.first)?.dispose();
      }
      _skyCache[key] = baked;
      _image = baked.clone();
      _imageSize = size;
      _imageTheme = widget.theme;
      _imageFade = widget.fade;
    } catch (_) {
      _image = null;
    } finally {
      picture.dispose();
    }
    return _image;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final image = _ensure(size);
        if (image == null) return ColoredBox(color: widget.theme.sky[1]);
        return RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.low);
      },
    );
  }
}

/// Paints a season's sky into [size]: base gradient, big glows, out-of-focus
/// lights, sparkles, snowflakes, and a fade to [fadeColor] over the first and
/// last [fade] pixels (the canvas's vertical mask, baked in).
@visibleForTesting
void paintSeasonSky(Canvas canvas, Size size, KSeasonTheme theme, {required Color fadeColor, double fade = 80}) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, theme.sky, const [0, 0.55, 1]),
  );

  // Elliptical glows: a unit radial gradient stretched to the ellipse.
  for (final (alignment, radii, color) in theme.glows) {
    final centre = alignment.alongSize(size);
    final rx = radii.width * size.width;
    final ry = radii.height * size.height;
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.scale(rx, ry);
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()..shader = ui.Gradient.radial(Offset.zero, 1, [color, color.withValues(alpha: 0)], const [0, 0.7]),
    );
    canvas.restore();
  }

  // Deterministic scatter: the same sky every time for a given season.
  final random = math.Random(theme.season.index * 7919 + 24);

  // Out-of-focus lights, in the lower half (behind the posters).
  for (var i = 0; i < 16; i++) {
    final centre = Offset(random.nextDouble() * size.width, size.height * (0.56 + random.nextDouble() * 0.38));
    final radius = 7 + random.nextDouble() * 15;
    final alpha = 0.38 + random.nextDouble() * 0.46;
    final color = theme.lights[random.nextInt(theme.lights.length)];
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          radius,
          [color.withValues(alpha: alpha), color.withValues(alpha: alpha * 0.6), color.withValues(alpha: 0)],
          const [0, 0.45, 1],
        ),
    );
  }

  // Sparkles.
  for (var i = 0; i < 34; i++) {
    final centre = Offset(random.nextDouble() * size.width, size.height * (0.08 + random.nextDouble() * 0.66));
    final radius = 1.8 + random.nextInt(3) * 0.5;
    final alpha = 0.3 + random.nextDouble() * 0.4;
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(centre, radius, [Color.fromRGBO(255, 255, 255, alpha), const Color(0x00FFFFFF)]),
    );
  }

  if (theme.snow) {
    _paintSnowflake(canvas, Offset(size.width - 26 - 17, 70 + 17), 34, 0.45);
    _paintSnowflake(canvas, Offset(size.width - 92 - 9, 150 + 9), 18, 0.3);
    _paintSnowflake(canvas, Offset(size.width * 0.58 + 7, 46 + 7), 14, 0.3);
  }

  // The vertical mask, baked in.
  if (fade > 0) {
    final transparent = fadeColor.withValues(alpha: 0);
    final top = Rect.fromLTWH(0, 0, size.width, fade);
    canvas.drawRect(
      top,
      Paint()..shader = ui.Gradient.linear(top.topCenter, top.bottomCenter, [fadeColor, transparent]),
    );
    final bottom = Rect.fromLTWH(0, size.height - fade, size.width, fade);
    canvas.drawRect(
      bottom,
      Paint()..shader = ui.Gradient.linear(bottom.topCenter, bottom.bottomCenter, [transparent, fadeColor]),
    );
  }
}

/// The canvas's snowflake glyph (24-unit box): three crossing arms with a
/// small chevron near each tip.
void _paintSnowflake(Canvas canvas, Offset centre, double size, double opacity) {
  final paint = Paint()
    ..color = Color.fromRGBO(255, 255, 255, opacity)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..strokeCap = StrokeCap.round;
  canvas.save();
  canvas.translate(centre.dx, centre.dy);
  canvas.scale(size / 24);
  for (var arm = 0; arm < 6; arm++) {
    canvas.save();
    canvas.rotate(arm * math.pi / 3);
    canvas.drawLine(Offset.zero, const Offset(0, -10), paint);
    canvas.drawLine(const Offset(-2.5, -8.5), const Offset(0, -6), paint);
    canvas.drawLine(const Offset(2.5, -8.5), const Offset(0, -6), paint);
    canvas.restore();
  }
  canvas.restore();
}
