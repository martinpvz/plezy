import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The Kinora mark (a K built from a circle, a play triangle, two bars and a
/// quarter disc) as a [ui.Path], built synchronously (no asset load) so
/// it can be painted on the very first Flutter frame: the launch animation
/// needs it before any asset-bundle future could resolve.
///
/// Source: `assets/kinora/logo.svg` (five non-overlapping subpaths, viewBox
/// `0 0 912 912`). Keep both in sync if the mark ever changes; the Android
/// splash vector (`res/drawable/splash_icon.xml`) and launcher icon
/// (`res/drawable/ic_launcher_foreground.xml`, `ic_launcher_monochrome.xml`)
/// use it too.
class KinoraLogoPath {
  KinoraLogoPath._();

  /// The SVG viewBox the path coordinates live in.
  static const Rect viewBox = Rect.fromLTWH(0, 0, 912, 912);

  /// Width / height of the mark.
  static const double aspectRatio = 1;

  /// Scale origin of the launch reveal: the centre of the mark's circle, its
  /// largest solid block, as a fraction of the logo box.
  static const Offset revealOrigin = Offset(218 / 912, 218 / 912);

  static const String _d =
      'M436 218 C436 338.4 338.4 436 218 436 C97.6 436 0 338.4 0 218 C-0 97.6 97.6 0 218 0 C338.4 -0 436 97.6 436 218 Z M32 476 L181 476 C194.25 476 205 486.75 205 500 L205 888 C205 901.25 194.25 912 181 912 L32 912 C18.75 912 8 901.25 8 888 L8 500 C8 486.75 18.75 476 32 476 Z M255 476 L404 476 C417.25 476 428 486.75 428 500 L428 888 C428 901.25 417.25 912 404 912 L255 912 C241.75 912 231 901.25 231 888 L231 500 C231 486.75 241.75 476 255 476 Z M543.77 6.1 L841.54 178.98 C855.44 187.06 864 201.92 864 218 C864 234.08 855.44 248.94 841.54 257.02 L543.77 429.9 C529.82 438 512.59 438.04 498.61 429.98 C484.62 421.93 476 407.02 476 390.88 L476 45.12 C476 28.98 484.62 14.07 498.61 6.02 C512.59 -2.04 529.82 -2 543.77 6.1 Z M476 888 L476 500.7 C476 494.09 478.72 487.78 483.53 483.24 C488.34 478.71 494.8 476.36 501.4 476.74 C722.2 489.62 898.38 665.8 911.26 886.6 C911.64 893.2 909.29 899.66 904.76 904.47 C900.22 909.28 893.91 912 887.3 912 L500 912 C486.75 912 476 901.25 476 888 Z';

  static ui.Path? _cached;

  /// The mark in viewBox coordinates. Cached: transform it with
  /// [ui.Path.transform] (which returns a copy), never mutate it.
  static ui.Path get path => _cached ??= parseSvgPathData(_d);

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
