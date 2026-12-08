import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A backdrop filter that changes nothing (the identity colour matrix), over
/// a 2x2 box, while [on]: it only makes the engine draw the frame the way it
/// draws frames with glass.
///
/// A frame with glass in it (any backdrop filter) is not drawn straight to
/// the screen: Impeller draws it into an offscreen target the size of the
/// screen, which the filter reads from (4x MSAA colour + depth/stencil,
/// ~150 MB at 1440x3120). It keeps that target between frames, but only for
/// a handful of frames without glass, and only hands it back to a frame of
/// exactly the same size. So a few frames without glass free it, and the
/// next frame with glass allocates it again: tens of milliseconds on the
/// raster thread. One filter in every frame in between keeps it.
///
/// With a [backdropKey] the filter is a member of that backdrop group, like
/// the glass around it: the group still reads the frame once. Without one it
/// is a read of its own, and must not share a frame with a group's glass
/// (the group's pass gives up its second texture once it has been read, so
/// another read in the same pass allocates a third screen-sized one).
///
/// A render object rather than a [BackdropFilter] under a builder: it is
/// switched from route callbacks, some of which run while the navigator
/// builds, and a repaint is all the switch needs.
class KBackdropKeep extends LeafRenderObjectWidget {
  const KBackdropKeep({super.key, required this.on, this.backdropKey});

  final ValueListenable<bool> on;
  final BackdropKey? backdropKey;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKBackdropKeep(on, backdropKey);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderKBackdropKeep)
      ..on = on
      ..backdropKey = backdropKey;
  }
}

class _RenderKBackdropKeep extends RenderBox {
  _RenderKBackdropKeep(this._on, this._backdropKey);

  static const double _extent = 2;

  static const ui.ImageFilter _identity = ui.ColorFilter.matrix(<double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  ValueListenable<bool> _on;
  set on(ValueListenable<bool> value) {
    if (identical(value, _on)) return;
    if (attached) _on.removeListener(markNeedsPaint);
    _on = value;
    if (attached) _on.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  BackdropKey? _backdropKey;
  set backdropKey(BackdropKey? value) {
    if (value == _backdropKey) return;
    _backdropKey = value;
    markNeedsPaint();
  }

  final LayerHandle<BackdropFilterLayer> _filterLayer = LayerHandle<BackdropFilterLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _on.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _on.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _filterLayer.layer = null;
    super.dispose();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(const Size.square(_extent));

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_on.value || size.isEmpty) {
      layer = null;
      return;
    }
    final filter = (_filterLayer.layer ??= BackdropFilterLayer())
      ..filter = _identity
      ..backdropKey = _backdropKey;
    // Clipped: a backdrop filter's layer is as large as the clip around it.
    layer = context.pushClipRect(
      true,
      offset,
      Offset.zero & size,
      (context, offset) => context.pushLayer(filter, (context, offset) {}, offset),
      oldLayer: layer as ClipRectLayer?,
    );
  }
}
