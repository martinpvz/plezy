import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../widgets/cycling_media_backdrop.dart';

/// Hero height of the phone detail page: 640 on a normal phone (the mockup),
/// scaled down on short screens but never below what the hero content needs.
double kinoraDetailHeroHeight(Size viewport) => math.min(640.0, math.max(viewport.height * 0.76, 500.0));

/// The one artwork a phone detail page shows in its hero, and how to have it
/// decoded before the page is on screen.
///
/// The page must show its final image from its first frame: no card artwork
/// standing in, no cross-fade from one picture to another. So the artwork is
/// chosen from what the card already knows about the item ([candidatesFor]), a
/// card asks for it the moment a finger lands on it ([warm]), and the page
/// builds the very same provider ([providerFor]): a cache hit paints in the
/// page's first frame.
class KDetailHeroImage {
  KDetailHeroImage._();

  /// The hero's box for a [viewport].
  static Size boxFor(Size viewport) => Size(viewport.width, kinoraDetailHeroHeight(viewport));

  /// Artwork paths the hero may show, best first: the backdrops, then the
  /// poster (the show's for an episode) for items without any.
  static List<String> candidatesFor(MediaItem item, Size box) {
    final aspect = box.height <= 0 ? 1.0 : box.width / box.height;
    final backdrops = item.heroArtCandidates(containerAspectRatio: aspect);
    if (backdrops.isNotEmpty) return backdrops;
    final poster = item.isEpisode ? (item.grandparentThumbPath ?? item.thumbPath) : item.thumbPath;
    return poster == null || poster.isEmpty ? const [] : [poster];
  }

  /// The provider the hero's backdrop uses for [path] (same URL bucket, same
  /// decode size), or null when no URL can be built.
  static ImageProvider? providerFor(
    BuildContext context, {
    required MediaServerClient? client,
    required String path,
    required Size box,
  }) => CyclingMediaBackdrop.networkProvider(context, client: client, path: path, width: box.width, height: box.height);

  // Images asked for by a touch, kept listened to until the page that wants
  // them has them ([release]) or the touch turns out not to be a tap
  // ([cancel]): an image nobody listens to may be dropped while it loads.
  static final Map<Object, _Warm> _warming = <Object, _Warm>{};
  static const int _maxWarm = 2;

  /// Starts fetching and decoding [item]'s hero artwork. Call on pointer down
  /// on a card: by the time the tap is recognised and the page pushed, the
  /// image is usually decoded (when it is in the disk cache; a first visit
  /// still waits for the server).
  static void warm(BuildContext context, MediaItem item, MediaServerClient? client) {
    final id = item.globalKey;
    if (_warming.containsKey(id)) return;
    final box = boxFor(MediaQuery.sizeOf(context));
    final path = candidatesFor(item, box).firstOrNull;
    if (path == null) return;
    final provider = providerFor(context, client: client, path: path, box: box);
    if (provider == null) return;
    while (_warming.length >= _maxWarm) {
      _warming.remove(_warming.keys.first)!.dispose();
    }
    _warming[id] = _Warm(provider, createLocalImageConfiguration(context));
  }

  /// The touch on [id]'s card became a scroll, or was cancelled.
  static void cancel(Object id) => _warming.remove(id)?.dispose();

  /// The page for [id] is showing (or has given up on) its hero artwork.
  static void release(Object id) => _warming.remove(id)?.dispose();

  @visibleForTesting
  static int get debugWarmCount => _warming.length;

  @visibleForTesting
  static void debugReset() {
    for (final warm in _warming.values) {
      warm.dispose();
    }
    _warming.clear();
  }
}

class _Warm {
  _Warm(ImageProvider provider, ImageConfiguration configuration) : _stream = provider.resolve(configuration) {
    _stream.addListener(_listener);
  }

  final ImageStream _stream;
  // Errors are the page's to handle (it falls back to the next candidate).
  final ImageStreamListener _listener = ImageStreamListener((_, _) {}, onError: (_, _) {});

  void dispose() => _stream.removeListener(_listener);
}
