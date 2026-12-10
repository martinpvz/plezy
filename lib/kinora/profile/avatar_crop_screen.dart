import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../utils/app_logger.dart';
import '../tokens.dart';
import 'profile_style.dart';

/// Diameter of the clear circle (and of the square it crops), in logical px.
const double kAvatarCropDiameter = 280;

/// Longest side the picture is decoded at for the crop view. The saved avatar
/// is 512 px, so a ~1600 px working copy keeps pan/zoom smooth on huge photos.
const int kAvatarCropDecodeSide = 1600;

/// The part of the picture inside the crop circle, as fractions (0..1) of the
/// picture's width and height.
///
/// [transform] maps the picture's own layout space ([content], the size it is
/// laid out at inside the [InteractiveViewer]) to the viewport, which is the
/// [viewport]-sized square the circle is inscribed in. Inverting it gives the
/// viewport's square in picture space.
Rect avatarCropRectFor(Matrix4 transform, {required Size content, double viewport = kAvatarCropDiameter}) {
  final inverse = Matrix4.tryInvert(transform);
  if (inverse == null || content.isEmpty) return const Rect.fromLTWH(0, 0, 1, 1);
  final scene = MatrixUtils.transformRect(inverse, Rect.fromLTWH(0, 0, viewport, viewport));
  final left = (scene.left / content.width).clamp(0.0, 1.0);
  final top = (scene.top / content.height).clamp(0.0, 1.0);
  final right = (scene.right / content.width).clamp(0.0, 1.0);
  final bottom = (scene.bottom / content.height).clamp(0.0, 1.0);
  return Rect.fromLTRB(left, top, right, bottom);
}

/// Pan and pinch a picked photo behind a circular mask. Pops the chosen square
/// as a normalized [Rect] (see [avatarCropRectFor]), or null when cancelled.
class AvatarCropScreen extends StatefulWidget {
  const AvatarCropScreen({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  State<AvatarCropScreen> createState() => _AvatarCropScreenState();
}

class _AvatarCropScreenState extends State<AvatarCropScreen> {
  final TransformationController _controller = TransformationController();
  ui.Image? _image;
  Size _content = Size.zero;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(widget.bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final longest = descriptor.width > descriptor.height ? descriptor.width : descriptor.height;
      final shrink = longest > kAvatarCropDecodeSide;
      final factor = shrink ? kAvatarCropDecodeSide / longest : 1.0;
      codec = await descriptor.instantiateCodec(
        targetWidth: shrink ? (descriptor.width * factor).round().clamp(1, kAvatarCropDecodeSide) : null,
        targetHeight: shrink ? (descriptor.height * factor).round().clamp(1, kAvatarCropDecodeSide) : null,
      );
      final frame = (await codec.getNextFrame()).image;
      if (!mounted) {
        frame.dispose();
        return;
      }
      // Lay the picture out so its short side exactly fills the circle's square.
      final w = frame.width.toDouble();
      final h = frame.height.toDouble();
      final fit = kAvatarCropDiameter / (w < h ? w : h);
      final content = Size(w * fit, h * fit);
      _controller.value = Matrix4.identity()
        ..translateByDouble(
          -(content.width - kAvatarCropDiameter) / 2,
          -(content.height - kAvatarCropDiameter) / 2,
          0,
          1,
        );
      setState(() {
        _image = frame;
        _content = content;
      });
    } catch (e, st) {
      appLogger.d('AvatarCropScreen: could not decode the picture', error: e, stackTrace: st);
      if (mounted) setState(() => _failed = true);
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _image?.dispose();
    super.dispose();
  }

  void _use() {
    Navigator.of(context).pop(avatarCropRectFor(_controller.value, content: _content));
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: KColors.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: SizedBox.square(
              dimension: kAvatarCropDiameter,
              child: image == null
                  ? Center(
                      child: _failed
                          ? Text(t.profiles.avatarPicker.importFailed, style: KText.callout)
                          : const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2, color: KColors.textSecondary),
                            ),
                    )
                  : InteractiveViewer(
                      transformationController: _controller,
                      constrained: false,
                      minScale: 1,
                      maxScale: 6,
                      boundaryMargin: EdgeInsets.zero,
                      // The picture keeps showing (dimmed by the mask) outside the circle.
                      clipBehavior: Clip.none,
                      child: SizedBox(
                        width: _content.width,
                        height: _content.height,
                        child: RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                      ),
                    ),
            ),
          ),
          const IgnorePointer(
            child: RepaintBoundary(child: CustomPaint(painter: _MaskPainter())),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: top + 8,
            child: IgnorePointer(
              child: Text(t.profiles.avatarPicker.cropHint, textAlign: TextAlign.center, style: KText.callout),
            ),
          ),
          Positioned(
            left: 12,
            right: 20,
            bottom: bottom + 14,
            child: Row(
              children: [
                KTextButton(label: t.common.cancel, onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                KWhiteButton(label: t.profiles.avatarPicker.cropUse, onTap: image == null ? null : _use, height: 40),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dark overlay with a clear circle in the middle.
class _MaskPainter extends CustomPainter {
  const _MaskPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final circle = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: kAvatarCropDiameter,
      height: kAvatarCropDiameter,
    );
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(circle);
    canvas.drawPath(path, Paint()..color = const Color(0xB3000000));
    canvas.drawOval(
      circle.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x66FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_MaskPainter oldDelegate) => false;
}
