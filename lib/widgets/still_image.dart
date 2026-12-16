import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// An [Image] for artwork (posters, stills, backdrops, logos) that does
/// nothing when the page it is on is covered or uncovered.
///
/// [Image] depends on [TickerMode], so that an animated image stops while its
/// route is offstage. The price is paid by every image, animated or not: when
/// a pushed page lands (the page underneath goes offstage) and again in the
/// first frame of the way back, each one resolves its provider again, leaves
/// or rejoins its stream (which hands it its frame again, a `setState`), and
/// is rebuilt. Under a row's `LayoutBuilder` that rebuild runs inside layout
/// and takes the row's layout along with it.
///
/// Measured on a phone Home with 122 cards: a pushed page landing rebuilt 124
/// images and ran 220 layouts, and the first frame of the pop the same again,
/// in the two frames of a transition that have the least time to spare. With
/// this widget those frames rebuild no image and lay out nothing of Home.
///
/// What it keeps of [Image]: resolving through [ScrollAwareImageProvider]
/// (no decode is started in a fling), gapless replacement (the frame in hand
/// stays up while another image, or the same one again, is resolved), the
/// frame and error builders, paint-time [opacity]. An image that turns out to
/// be animated (it delivers a second frame) is paused while tickers are off,
/// as [Image] does, but by listening to the mode instead of depending on it:
/// a still image never hears of it.
///
/// Always excluded from semantics: artwork is decorative here, the card that
/// shows it carries the label.
class StillImage extends StatefulWidget {
  const StillImage({
    super.key,
    required this.image,
    this.frameBuilder,
    this.errorBuilder,
    this.width,
    this.height,
    this.color,
    this.opacity,
    this.colorBlendMode,
    this.colorFilter,
    this.fit,
    this.alignment = Alignment.center,
    this.filterQuality = FilterQuality.medium,
  });

  final ImageProvider image;
  final ImageFrameBuilder? frameBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;
  final double? width;
  final double? height;
  final Color? color;
  final Animation<double>? opacity;
  final BlendMode? colorBlendMode;

  /// A colour filter applied by the image's own paint (no offscreen layer, as
  /// a `ColorFiltered` ancestor would be). Needs an explicit [width] and
  /// [height]; [color] and [colorBlendMode] are ignored when it is set.
  final ColorFilter? colorFilter;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final FilterQuality filterQuality;

  @override
  State<StillImage> createState() => _StillImageState();
}

class _StillImageState extends State<StillImage> {
  ImageStream? _imageStream;
  ImageInfo? _imageInfo;
  bool _listening = false;
  int? _frameNumber;
  bool _wasSynchronouslyLoaded = false;
  Object? _lastException;
  StackTrace? _lastStack;
  bool _invertColors = false;
  late final DisposableBuildContext<State<StillImage>> _scrollAwareContext;
  ImageStreamCompleterHandle? _completerHandle;
  ImageStreamListener? _listener;

  /// Listened to, not depended on: see the class comment.
  ValueListenable<TickerModeData>? _tickerMode;

  @override
  void initState() {
    super.initState();
    _scrollAwareContext = DisposableBuildContext<State<StillImage>>(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _invertColors =
        MediaQuery.maybeInvertColorsOf(context) ?? SemanticsBinding.instance.accessibilityFeatures.invertColors;
    final tickerMode = TickerMode.getValuesNotifier(context);
    if (!identical(tickerMode, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = tickerMode..addListener(_onTickerMode);
    }
    _resolveImage();
    if (_pausedNow) {
      _stopListening(keepStreamAlive: true);
    } else {
      _listen();
    }
  }

  @override
  void didUpdateWidget(StillImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.errorBuilder == null) != (oldWidget.errorBuilder == null)) {
      final wasListening = _listening;
      if (wasListening) _imageStream!.removeListener(_getListener());
      _listener = null;
      if (wasListening) _imageStream!.addListener(_getListener());
    }
    if (widget.image != oldWidget.image) {
      _resolveImage();
      if (!_pausedNow) _listen();
    }
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_onTickerMode);
    _stopListening();
    _completerHandle?.dispose();
    _scrollAwareContext.dispose();
    _replaceImage(null);
    super.dispose();
  }

  /// More than one frame has arrived: an animated image.
  bool get _animated => (_frameNumber ?? 0) > 0;

  bool get _pausedNow => _animated && !(_tickerMode?.value.enabled ?? true);

  void _onTickerMode() {
    if (!mounted || !_animated) return;
    if (_pausedNow) {
      _stopListening(keepStreamAlive: true);
    } else {
      _listen();
    }
  }

  /// Call only from a lifecycle method that is followed by a build
  /// ([didChangeDependencies], [didUpdateWidget]): see [_updateSourceStream].
  void _resolveImage() {
    final provider = ScrollAwareImageProvider<Object>(context: _scrollAwareContext, imageProvider: widget.image);
    final size = widget.width != null && widget.height != null ? Size(widget.width!, widget.height!) : null;
    _updateSourceStream(provider.resolve(createLocalImageConfiguration(context, size: size)));
  }

  ImageStreamListener _getListener() {
    return _listener ??= ImageStreamListener(
      _handleImageFrame,
      onError: (Object error, StackTrace? stackTrace) {
        if (!mounted) return;
        setState(() {
          _lastException = error;
          _lastStack = stackTrace;
        });
      },
      reportErrors: widget.errorBuilder == null,
    );
  }

  void _handleImageFrame(ImageInfo imageInfo, bool synchronousCall) {
    setState(() {
      _replaceImage(imageInfo);
      _lastException = null;
      _lastStack = null;
      _frameNumber = _frameNumber == null ? 0 : _frameNumber! + 1;
      _wasSynchronouslyLoaded = _wasSynchronouslyLoaded | synchronousCall;
    });
    if (_pausedNow) _stopListening(keepStreamAlive: true);
  }

  void _replaceImage(ImageInfo? info) {
    final old = _imageInfo;
    if (old != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) => old.dispose(), debugLabel: 'StillImage.disposeOldInfo');
    }
    _imageInfo = info;
  }

  void _updateSourceStream(ImageStream newStream) {
    if (_imageStream?.key == newStream.key) return;
    if (_listening) _imageStream!.removeListener(_getListener());
    // Gapless: the frame in hand stays until the new stream has one.
    // No setState: this only runs from didChangeDependencies and
    // didUpdateWidget, and the framework builds right after either.
    _frameNumber = null;
    _wasSynchronouslyLoaded = false;
    _imageStream = newStream;
    if (_listening) _imageStream!.addListener(_getListener());
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    _imageStream!.addListener(_getListener());
    _completerHandle?.dispose();
    _completerHandle = null;
  }

  void _stopListening({bool keepStreamAlive = false}) {
    if (!_listening) return;
    final completer = _imageStream?.completer;
    if (keepStreamAlive && _completerHandle == null && completer != null) {
      _completerHandle = completer.keepAlive();
    }
    // As Image does: a stream that fails once nobody listens must not report
    // through FlutterError when the caller asked to handle errors itself.
    if (completer != null && widget.errorBuilder != null) {
      completer.addEphemeralErrorListener((Object exception, StackTrace? stackTrace) {});
    }
    _imageStream!.removeListener(_getListener());
    _listening = false;
  }

  @override
  Widget build(BuildContext context) {
    final errorBuilder = widget.errorBuilder;
    if (_lastException != null && errorBuilder != null) {
      return errorBuilder(context, _lastException!, _lastStack);
    }
    final filter = widget.colorFilter;
    final Widget result = filter != null
        ? _FilteredImage(
            image: _imageInfo?.image,
            scale: _imageInfo?.scale ?? 1.0,
            width: widget.width,
            height: widget.height,
            opacity: widget.opacity,
            colorFilter: filter,
            fit: widget.fit,
            alignment: widget.alignment,
            textDirection: Directionality.of(context),
            filterQuality: widget.filterQuality,
          )
        : RawImage(
            // Not cloned: disposed by this state when it is replaced or unmounted.
            image: _imageInfo?.image,
            debugImageLabel: _imageInfo?.debugLabel,
            width: widget.width,
            height: widget.height,
            scale: _imageInfo?.scale ?? 1.0,
            color: widget.color,
            opacity: widget.opacity,
            colorBlendMode: widget.colorBlendMode,
            fit: widget.fit,
            alignment: widget.alignment,
            invertColors: _invertColors,
            filterQuality: widget.filterQuality,
          );
    final frameBuilder = widget.frameBuilder;
    if (frameBuilder == null) return result;
    return frameBuilder(context, result, _frameNumber, _wasSynchronouslyLoaded);
  }
}

/// An image painted with a [ColorFilter] on its own paint: what `RawImage`
/// cannot do (it only takes a colour and a blend mode).
class _FilteredImage extends LeafRenderObjectWidget {
  const _FilteredImage({
    required this.image,
    required this.scale,
    required this.width,
    required this.height,
    required this.opacity,
    required this.colorFilter,
    required this.fit,
    required this.alignment,
    required this.textDirection,
    required this.filterQuality,
  });

  final ui.Image? image;
  final double scale;
  final double? width;
  final double? height;
  final Animation<double>? opacity;
  final ColorFilter colorFilter;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final TextDirection textDirection;
  final FilterQuality filterQuality;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFilteredImage()..update(this);

  @override
  void updateRenderObject(BuildContext context, covariant _RenderFilteredImage renderObject) =>
      renderObject.update(this);
}

class _RenderFilteredImage extends RenderBox {
  _FilteredImage? _w;
  Animation<double>? _listening;

  void update(_FilteredImage w) {
    final old = _w;
    _w = w;
    if (attached && !identical(_listening, w.opacity)) {
      _listening?.removeListener(markNeedsPaint);
      _listening = w.opacity?..addListener(markNeedsPaint);
    }
    if (old == null || old.width != w.width || old.height != w.height) markNeedsLayout();
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listening = _w?.opacity?..addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _listening?.removeListener(markNeedsPaint);
    _listening = null;
    super.detach();
  }

  @override
  bool get sizedByParent => false;

  @override
  void performLayout() {
    size = constraints.constrain(Size(_w?.width ?? 0, _w?.height ?? 0));
  }

  @override
  double computeMinIntrinsicWidth(double height) => _w?.width ?? 0;
  @override
  double computeMaxIntrinsicWidth(double height) => _w?.width ?? 0;
  @override
  double computeMinIntrinsicHeight(double width) => _w?.height ?? 0;
  @override
  double computeMaxIntrinsicHeight(double width) => _w?.height ?? 0;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(Size(_w?.width ?? 0, _w?.height ?? 0));

  @override
  void paint(PaintingContext context, Offset offset) {
    final w = _w;
    final image = w?.image;
    if (w == null || image == null) return;
    paintImage(
      canvas: context.canvas,
      rect: offset & size,
      image: image,
      scale: w.scale,
      opacity: w.opacity?.value ?? 1.0,
      colorFilter: w.colorFilter,
      fit: w.fit,
      alignment: w.alignment.resolve(w.textDirection),
      filterQuality: w.filterQuality,
    );
  }
}
