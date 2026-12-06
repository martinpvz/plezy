import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// 1×1 transparent PNG, used until the real artwork provider is known.
final Uint8List _kTransparentPng = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

final MemoryImage _transparent = MemoryImage(_kTransparentPng);

/// An [ImageProvider] that stands for "whatever artwork this card is showing
/// right now".
///
/// Cards hand one of these to [KHeroSource] before they know the final,
/// size-bucketed provider (that is computed deep inside
/// `OptimizedMediaImage`, which writes it into [current] as it builds).
/// Resolving the slot resolves the current provider, so the card→detail
/// route hits the very same [ImageCache] entry the card already decoded.
class KImageSlot extends ImageProvider<Object> {
  KImageSlot();

  /// The provider the card is currently painting, or null before it has one.
  ImageProvider<Object>? current;

  ImageProvider<Object> get _target => current ?? _transparent;

  /// The provider that produced the last key, so [loadImage] hands the key
  /// back to its owner even if [current] changed while the key was pending.
  (Object, ImageProvider<Object>)? _keyOwner;

  // Keys come from the current provider, so the shared ImageCache lookup in
  // ImageProvider.resolve hits the entry the card itself already decoded.
  @override
  Future<Object> obtainKey(ImageConfiguration configuration) {
    final target = _target;
    return target.obtainKey(configuration).then((key) {
      _keyOwner = (key, target);
      return key;
    });
  }

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) {
    final owner = _keyOwner;
    final target = owner != null && identical(owner.$1, key) ? owner.$2 : _target;
    return target.loadImage(key, decode);
  }

  @override
  String toString() => 'KImageSlot($current)';
}
