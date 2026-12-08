import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// A layer of the frame that the engine draws through an offscreen pass (a
/// `saveLayer`): what a frame pays for with a render target of its own.
class OffscreenPass {
  OffscreenPass(this.layer, this.bounds);

  final Layer layer;

  /// What the pass covers on screen, in logical pixels: the clip around a
  /// backdrop filter (its layer is as large as that clip), the mask of a
  /// shader mask, the painted content of the others. Null when the layer has
  /// nothing that bounds it (a backdrop filter with no clip: the whole
  /// screen).
  final Rect? bounds;

  bool get isBackdrop => layer is BackdropFilterLayer;

  @override
  String toString() => '${layer.runtimeType}${bounds == null ? ' (unbounded)' : ' $bounds'}';
}

Matrix4 _toGlobal(Layer layer) {
  final chain = <Layer>[];
  for (Layer? l = layer; l != null; l = l.parent) {
    chain.add(l);
  }
  final matrix = Matrix4.identity();
  for (var i = chain.length - 1; i > 0; i--) {
    (chain[i] as ContainerLayer).applyTransform(chain[i - 1], matrix);
  }
  return matrix;
}

Rect? _clipOf(Layer layer) => switch (layer) {
  ClipRectLayer(:final clipRect?) => clipRect,
  ClipRRectLayer(:final clipRRect?) => clipRRect.outerRect,
  ClipRSuperellipseLayer(:final clipRSuperellipse?) => clipRSuperellipse.outerRect,
  ClipPathLayer(:final clipPath?) => clipPath.getBounds(),
  _ => null,
};

/// The clips above [layer], intersected, in global coordinates.
Rect? _clipAround(Layer layer) {
  Rect? result;
  for (Layer? l = layer.parent; l != null; l = l.parent) {
    final clip = _clipOf(l);
    if (clip == null) continue;
    final global = MatrixUtils.transformRect(_toGlobal(l), clip);
    result = result == null ? global : result.intersect(global);
  }
  return result;
}

Rect? _paintedBounds(Layer layer) {
  Rect? result;
  void visit(Layer l) {
    if (l is PictureLayer) {
      final global = MatrixUtils.transformRect(_toGlobal(l), l.canvasBounds);
      result = result == null ? global : result!.expandToInclude(global);
    } else if (l is ContainerLayer) {
      for (Layer? child = l.firstChild; child != null; child = child.nextSibling) {
        visit(child);
      }
    }
  }

  visit(layer);
  final clip = _clipAround(layer);
  if (result != null && clip != null) return result!.intersect(clip);
  return result;
}

/// Every layer of the frame on screen that needs an offscreen pass, in paint
/// order. A subtree shown from a snapshot texture is not in the frame's layer
/// tree, and so is not listed: it costs the frame one image.
List<OffscreenPass> offscreenPasses(WidgetTester tester) {
  final passes = <OffscreenPass>[];
  for (final layer in tester.layers) {
    switch (layer) {
      case BackdropFilterLayer():
        passes.add(OffscreenPass(layer, _clipAround(layer)));
      case OpacityLayer(:final alpha):
        if (alpha != null && alpha > 0 && alpha < 255) passes.add(OffscreenPass(layer, _paintedBounds(layer)));
      case ShaderMaskLayer(:final maskRect):
        passes.add(
          OffscreenPass(layer, maskRect == null ? null : MatrixUtils.transformRect(_toGlobal(layer), maskRect)),
        );
      case ImageFilterLayer() || ColorFilterLayer():
        passes.add(OffscreenPass(layer, _paintedBounds(layer)));
      case ClipRectLayer(clipBehavior: Clip.antiAliasWithSaveLayer) ||
          ClipRRectLayer(clipBehavior: Clip.antiAliasWithSaveLayer) ||
          ClipPathLayer(clipBehavior: Clip.antiAliasWithSaveLayer):
        passes.add(OffscreenPass(layer, _paintedBounds(layer)));
      default:
        break;
    }
  }
  return passes;
}

/// The backdrop filters among [offscreenPasses].
List<OffscreenPass> backdropPasses(WidgetTester tester) => [
  for (final pass in offscreenPasses(tester))
    if (pass.isBackdrop) pass,
];
