import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The Kinora "K" mark as a [ui.Path], built synchronously (no asset load) so
/// it can be painted on the very first Flutter frame: the launch animation
/// needs it before any asset-bundle future could resolve.
///
/// Source: `assets/kinora/logo.svg` (one even-odd path, viewBox
/// `324 269 375 482`). Keep both in sync if the mark ever changes; the
/// Android splash vector (`res/drawable/splash_icon.xml`) uses it too.
class KinoraLogoPath {
  KinoraLogoPath._();

  /// The SVG viewBox the path coordinates live in.
  static const Rect viewBox = Rect.fromLTWH(324, 269, 375, 482);

  /// Width / height of the mark.
  static const double aspectRatio = 375 / 482;

  /// Scale origin of the launch reveal: inside the logo's middle (diagonal)
  /// block, as a fraction of the logo box.
  static const Offset revealOrigin = Offset(0.629, 0.604);

  static const String _d =
      'M326.0 667.4 C326.0 587.8 326.1 584.4 328.1 574.7 C331.8 556.4 339.7 541.3 351.9 529.0 C359.9 520.9 366.9 516.0 417.0 483.5 '
      'C432.1 473.7 459.5 455.8 477.8 443.8 C496.2 431.8 511.4 422.0 511.6 422.0 C511.8 422.0 512.1 448.8 512.2 481.5 '
      'L512.5 541.0 L544.0 520.3 C561.3 509.0 601.1 482.8 632.5 462.2 C663.9 441.6 690.5 424.1 691.8 423.2 '
      'L694.0 421.8 L694.0 488.4 L694.0 555.0 L651.8 583.2 C628.5 598.7 591.3 623.5 569.0 638.3 C546.7 653.1 524.9 667.6 520.5 670.6 '
      'L512.5 676.1 L512.2 615.5 C512.1 582.2 511.7 555.0 511.4 555.0 C510.5 555.0 449.1 595.9 444.6 599.4 '
      'C439.0 603.9 433.2 612.5 431.0 619.8 C429.4 624.9 429.0 629.1 429.0 639.9 C429.0 665.2 426.2 679.8 418.5 695.5 '
      'C404.9 723.1 378.5 742.3 345.8 748.5 C341.4 749.3 335.1 750.0 331.9 750.0 L326.0 750.0 L326.0 667.4 '
      'Z M599.8 748.9 C593.2 747.4 583.9 742.0 579.1 737.0 C574.9 732.7 566.7 720.0 547.6 688.7 C544.0 682.7 541.0 677.5 541.0 677.1 '
      'C541.0 676.7 558.8 664.5 580.5 650.0 C614.4 627.4 620.3 623.8 621.4 625.1 C622.2 625.9 626.6 632.8 631.3 640.5 '
      'C635.9 648.2 646.8 666.0 655.5 680.0 C682.5 723.6 698.0 749.0 698.0 749.5 C698.0 750.4 603.6 749.8 599.8 748.9 '
      'Z M326.0 386.5 L326.0 270.7 L335.2 271.4 C360.1 273.3 380.1 281.2 397.3 295.8 C410.4 306.9 420.7 323.9 425.7 342.5 '
      'C428.4 352.4 428.4 352.8 428.5 386.5 C428.5 418.4 428.4 421.0 426.3 429.2 C423.3 441.0 419.8 448.9 413.4 458.8 '
      'C397.3 483.5 367.7 499.9 336.2 501.7 L326.0 502.3 L326.0 386.5 Z M589.0 423.0 C579.6 420.7 573.4 418.0 566.3 413.3 '
      'C543.9 398.4 530.9 375.0 530.8 349.0 C530.7 335.5 532.8 326.1 538.4 314.6 C550.8 289.2 575.0 273.0 603.0 271.3 '
      'C640.6 269.1 674.8 295.1 682.6 331.9 C684.7 341.8 684.4 357.1 682.0 366.6 C674.8 394.6 653.8 415.9 626.2 422.9 '
      'C615.8 425.6 599.7 425.6 589.0 423.0 Z';

  static ui.Path? _cached;

  /// The mark in viewBox coordinates. Cached: transform it with
  /// [ui.Path.transform] (which returns a copy), never mutate it.
  static ui.Path get path => _cached ??= parseSvgPathData(_d)..fillType = ui.PathFillType.evenOdd;

  /// The mark fitted into [box] (a box with aspect ratio [aspectRatio]).
  static ui.Path fitted(Rect box) {
    final k = box.width / viewBox.width;
    return path.transform(scaleMatrix(k, box.left - viewBox.left * k, box.top - viewBox.top * k));
  }

  /// Column-major uniform scale + translate matrix for [ui.Path.transform].
  static Float64List scaleMatrix(double scale, double dx, double dy) =>
      Float64List.fromList(<double>[scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, dx, dy, 0, 1]);
}

/// Minimal SVG path-data parser (absolute and relative M, L, H, V, C, Z): enough
/// for the marks shipped in `assets/kinora/`, without a path-parsing package.
ui.Path parseSvgPathData(String d) {
  final tokens = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?').allMatches(d).map((m) => m[0]!).toList();
  final path = ui.Path();
  var i = 0;
  var cmd = 'M';
  var x = 0.0, y = 0.0, startX = 0.0, startY = 0.0;

  bool isCommand(String t) => t.length == 1 && RegExp('[A-Za-z]').hasMatch(t);
  double next() => double.parse(tokens[i++]);

  while (i < tokens.length) {
    // A number where a command is expected repeats the previous command.
    if (isCommand(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M':
        x = (rel ? x : 0) + next();
        y = (rel ? y : 0) + next();
        startX = x;
        startY = y;
        path.moveTo(x, y);
        cmd = rel ? 'l' : 'L';
      case 'L':
        x = (rel ? x : 0) + next();
        y = (rel ? y : 0) + next();
        path.lineTo(x, y);
      case 'H':
        x = (rel ? x : 0) + next();
        path.lineTo(x, y);
      case 'V':
        y = (rel ? y : 0) + next();
        path.lineTo(x, y);
      case 'C':
        final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
        final x1 = ox + next(), y1 = oy + next(), x2 = ox + next(), y2 = oy + next();
        x = ox + next();
        y = oy + next();
        path.cubicTo(x1, y1, x2, y2, x, y);
      case 'Z':
        path.close();
        x = startX;
        y = startY;
      default:
        throw FormatException('Unsupported SVG path command: $cmd');
    }
  }
  return path;
}

/// The Kinora mark, sized by [height] (width follows the aspect ratio).
/// Painted from [KinoraLogoPath], so it is ready on the first frame.
class KinoraLogo extends StatelessWidget {
  const KinoraLogo({super.key, this.height = 36, this.color = const Color(0xFFFFFFFF), this.semanticLabel});

  final double height;
  final Color color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final logo = CustomPaint(
      size: Size(height * KinoraLogoPath.aspectRatio, height),
      painter: _KinoraLogoPainter(color),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: logo);
    return Semantics(label: semanticLabel, image: true, child: logo);
  }
}

class _KinoraLogoPainter extends CustomPainter {
  _KinoraLogoPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(KinoraLogoPath.fitted(Offset.zero & size), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_KinoraLogoPainter old) => old.color != color;
}
