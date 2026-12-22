part of 'components.dart';

/// The widget surface [ImageStreamLifecycle] reads while resolving an image.
abstract interface class ImageStreamWidget implements StatefulWidget {
  ImageProvider get image;

  double? get width;

  double? get height;

  bool get gaplessPlayback;
}

/// Resolves [ImageStreamWidget.image] and keeps the pixels, loading progress and
/// error of the last frame for the image widget state that applies it.
mixin ImageStreamLifecycle<T extends ImageStreamWidget>
    on State<T>, WidgetsBindingObserver {
  ImageStream? _imageStream;
  ImageInfo? _imageInfo;
  ImageChunkEvent? _loadingProgress;
  bool _isListeningToStream = false;
  late bool _invertColors;
  int? _frameNumber;
  bool _wasSynchronouslyLoaded = false;
  late DisposableBuildContext<State<T>> _scrollAwareContext;
  Object? _imageError;
  ImageStreamCompleterHandle? _completerHandle;
  ImageStreamListener? _imageStreamListener;
  Timer? _loadingProgressTimer;
  ImageChunkEvent? _pendingLoadingProgress;

  /// Chunk events are coalesced for this long before they reach
  /// [loadingProgress]; `null` reports every chunk as it arrives.
  Duration? get loadingProgressDelay => null;

  ImageInfo? get imageInfo => _imageInfo;

  ImageChunkEvent? get loadingProgress => _loadingProgress;

  Object? get imageError => _imageError;

  bool get invertColors => _invertColors;

  /// Whether the stream already delivered pixels or a terminal error.
  bool get hasImageResult => _imageInfo != null || _imageError != null;

  /// Called after [imageInfo] replaced the displayed pixels.
  void onImageFrame(ImageInfo imageInfo) {}

  /// Called with the stream error before the error state is displayed.
  void onImageError(Object error, StackTrace? stackTrace) {}

  void initImageStream() {
    WidgetsBinding.instance.addObserver(this);
    _scrollAwareContext = DisposableBuildContext<State<T>>(this);
  }

  void disposeImageStream() {
    assert(_imageStream != null);
    _clearPendingLoadingProgress();
    WidgetsBinding.instance.removeObserver(this);
    _stopListeningToStream();
    _completerHandle?.dispose();
    _scrollAwareContext.dispose();
    _replaceImage(info: null);
  }

  @override
  void didChangeDependencies() {
    _updateInvertColors();
    _resolveImage();

    if (TickerMode.valuesOf(context).enabled) {
      _listenToStream();
    } else {
      _stopListeningToStream(keepStreamAlive: true);
    }

    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) {
      _resolveImage();
    }
  }

  @override
  void didChangeAccessibilityFeatures() {
    super.didChangeAccessibilityFeatures();
    setState(() {
      _updateInvertColors();
    });
  }

  @override
  void reassemble() {
    _resolveImage(); // in case the image cache was flushed
    super.reassemble();
  }

  /// Clears the previous error and resolves the image again, keeping the
  /// listener attached to the current stream.
  void retryImageStream() {
    setState(() {
      _loadingProgress = null;
      _imageError = null;
    });
    _resolveImage();
  }

  /// Detaches from the current stream and resolves [ImageStreamWidget.image]
  /// again.
  void reloadImageStream() {
    _clearPendingLoadingProgress();
    _stopListeningToStream();
    _completerHandle?.dispose();
    _completerHandle = null;
    _imageStream = null;
    _imageStreamListener = null;
    setState(() {
      _replaceImage(info: null);
      _imageError = null;
      _loadingProgress = null;
    });
    _resolveImage();
    _listenToStream();
  }

  void _updateInvertColors() {
    _invertColors =
        MediaQuery.maybeInvertColorsOf(context) ??
        SemanticsBinding.instance.accessibilityFeatures.invertColors;
  }

  void _resolveImage() {
    final ScrollAwareImageProvider provider = ScrollAwareImageProvider<Object>(
      context: _scrollAwareContext,
      imageProvider: widget.image,
    );
    final ImageStream newStream = provider.resolve(
      createLocalImageConfiguration(
        context,
        size: widget.width != null && widget.height != null
            ? Size(widget.width!, widget.height!)
            : null,
      ),
    );
    _updateSourceStream(newStream);
  }

  ImageStreamListener _getListener({bool recreateListener = false}) {
    if (_imageStreamListener == null || recreateListener) {
      _imageError = null;
      _imageStreamListener = ImageStreamListener(
        _handleImageFrame,
        onChunk: _handleImageChunk,
        onError: _handleImageStreamError,
      );
    }
    return _imageStreamListener!;
  }

  void _handleImageFrame(ImageInfo imageInfo, bool synchronousCall) {
    _clearPendingLoadingProgress();
    setState(() {
      _replaceImage(info: imageInfo);
      _loadingProgress = null;
      _imageError = null;
      _frameNumber = _frameNumber == null ? 0 : _frameNumber! + 1;
      _wasSynchronouslyLoaded = _wasSynchronouslyLoaded | synchronousCall;
    });
    onImageFrame(imageInfo);
  }

  void _handleImageStreamError(Object error, StackTrace? stackTrace) {
    _clearPendingLoadingProgress();
    onImageError(error, stackTrace);
    setState(() {
      _imageError = error;
    });
  }

  void _handleImageChunk(ImageChunkEvent event) {
    final delay = loadingProgressDelay;
    if (delay == null) {
      _loadingProgress = event;
      _imageError = null;
      return;
    }
    _pendingLoadingProgress = event;
    _loadingProgressTimer ??= Timer(delay, () {
      _loadingProgressTimer = null;
      final progress = _pendingLoadingProgress;
      _pendingLoadingProgress = null;
      if (!mounted || progress == null) {
        return;
      }
      setState(() {
        _loadingProgress = progress;
        _imageError = null;
      });
    });
  }

  void _clearPendingLoadingProgress() {
    _loadingProgressTimer?.cancel();
    _loadingProgressTimer = null;
    _pendingLoadingProgress = null;
  }

  void _replaceImage({required ImageInfo? info}) {
    final ImageInfo? oldImageInfo = _imageInfo;
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => oldImageInfo?.dispose(),
    );
    _imageInfo = info;
  }

  void _updateSourceStream(ImageStream newStream) {
    if (_imageStream?.key == newStream.key) {
      return;
    }

    if (_isListeningToStream) {
      _imageStream!.removeListener(_getListener());
    }

    if (!widget.gaplessPlayback) {
      setState(() {
        _replaceImage(info: null);
      });
    }

    _clearPendingLoadingProgress();

    setState(() {
      _loadingProgress = null;
      _frameNumber = null;
      _wasSynchronouslyLoaded = false;
    });

    _imageStream = newStream;
    if (_isListeningToStream) {
      _imageStream!.addListener(_getListener());
    }
  }

  void _listenToStream() {
    if (_isListeningToStream) {
      return;
    }

    _imageStream!.addListener(_getListener());
    _completerHandle?.dispose();
    _completerHandle = null;

    _isListeningToStream = true;
  }

  /// Stops listening to the image stream, if this state object has attached a
  /// listener.
  ///
  /// If the listener from this state is the last listener on the stream, the
  /// stream will be disposed. To keep the stream alive, set `keepStreamAlive`
  /// to true, which create [ImageStreamCompleterHandle] to keep the completer
  /// alive and is compatible with the [TickerMode] being off.
  void _stopListeningToStream({bool keepStreamAlive = false}) {
    if (!_isListeningToStream) {
      return;
    }

    if (keepStreamAlive &&
        _completerHandle == null &&
        _imageStream?.completer != null) {
      _completerHandle = _imageStream!.completer!.keepAlive();
    }

    _imageStream!.removeListener(_getListener());
    _isListeningToStream = false;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<ImageStream>('stream', _imageStream));
    properties.add(DiagnosticsProperty<ImageInfo>('pixels', _imageInfo));
    properties.add(
      DiagnosticsProperty<ImageChunkEvent>('loadingProgress', _loadingProgress),
    );
    properties.add(DiagnosticsProperty<int>('frameNumber', _frameNumber));
    properties.add(
      DiagnosticsProperty<bool>(
        'wasSynchronouslyLoaded',
        _wasSynchronouslyLoaded,
      ),
    );
  }
}

class AnimatedImage extends StatefulWidget implements ImageStreamWidget {
  AnimatedImage({
    required ImageProvider image,
    super.key,
    double scale = 1.0,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.width,
    this.height,
    this.color,
    this.opacity,
    this.colorBlendMode,
    this.fit,
    this.alignment = Alignment.center,
    this.repeat = ImageRepeat.noRepeat,
    this.centerSlice,
    this.matchTextDirection = false,
    this.gaplessPlayback = false,
    this.filterQuality = FilterQuality.medium,
    this.isAntiAlias = false,
    this.part,
    this.onError,
    Map<String, String>? headers,
    int? cacheWidth,
    int? cacheHeight,
  }) : image = ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, image),
       assert(cacheWidth == null || cacheWidth > 0),
       assert(cacheHeight == null || cacheHeight > 0);

  @override
  final ImageProvider image;

  final String? semanticLabel;

  final bool excludeFromSemantics;

  @override
  final double? width;

  @override
  final double? height;

  @override
  final bool gaplessPlayback;

  final bool matchTextDirection;

  final Rect? centerSlice;

  final ImageRepeat repeat;

  final AlignmentGeometry alignment;

  final BoxFit? fit;

  final BlendMode? colorBlendMode;

  final FilterQuality filterQuality;

  final Animation<double>? opacity;

  final Color? color;

  final bool isAntiAlias;

  final ImagePart? part;

  final Function? onError;

  static void clear() => _AnimatedImageState.clear();

  @override
  State<AnimatedImage> createState() => _AnimatedImageState();
}

class _AnimatedImageState extends State<AnimatedImage>
    with WidgetsBindingObserver, ImageStreamLifecycle<AnimatedImage> {
  static final Map<int, Size> _cache = {};

  static void clear() => _cache.clear();

  @override
  void initState() {
    super.initState();
    initImageStream();
  }

  @override
  void dispose() {
    disposeImageStream();
    super.dispose();
  }

  @override
  void onImageError(Object error, StackTrace? stackTrace) {
    widget.onError?.call(error, stackTrace);
  }

  @override
  Widget build(BuildContext context) {
    Widget result;

    if (imageInfo != null) {
      if (widget.part != null) {
        result = CustomPaint(
          isComplex: true,
          painter: ImagePainter(
            image: imageInfo!.image,
            part: widget.part!,
            fit: widget.fit ?? BoxFit.cover,
          ),
          child: SizedBox(width: widget.width, height: widget.height),
        );
      } else {
        result = RawImage(
          image: imageInfo?.image,
          width: widget.width,
          height: widget.height,
          debugImageLabel: imageInfo?.debugLabel,
          scale: imageInfo?.scale ?? 1.0,
          color: widget.color,
          opacity: widget.opacity,
          colorBlendMode: widget.colorBlendMode,
          fit: BoxFit.cover,
          alignment: widget.alignment,
          repeat: widget.repeat,
          centerSlice: widget.centerSlice,
          matchTextDirection: widget.matchTextDirection,
          invertColors: invertColors,
          isAntiAlias: widget.isAntiAlias,
          filterQuality: widget.filterQuality,
        );
      }
    } else if (imageError != null) {
      result = const Center(child: Icon(Icons.error));

      if (!widget.excludeFromSemantics) {
        result = Semantics(
          container: widget.semanticLabel != null,
          image: true,
          label: widget.semanticLabel ?? '',
          child: result,
        );
      }
    } else {
      result = const Center();
    }

    return AnimatedSwitcher(
      duration: AppMotion.micro(context),
      reverseDuration: AppMotion.micro(context),
      switchInCurve: AppMotion.microCurve,
      switchOutCurve: AppMotion.reverseCurve,
      child: result,
    );
  }
}

class ImagePart {
  final double? x1;
  final double? y1;
  final double? x2;
  final double? y2;

  const ImagePart({this.x1, this.y1, this.x2, this.y2});
}

class ImagePainter extends CustomPainter {
  final ui.Image image;

  final ImagePart part;

  final BoxFit fit;

  const ImagePainter({
    required this.image,
    this.part = const ImagePart(),
    this.fit = BoxFit.cover,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Rect src = Rect.fromPoints(
      Offset(part.x1 ?? 0, part.y1 ?? 0),
      Offset(
        part.x2 ?? image.width.toDouble(),
        part.y2 ?? image.height.toDouble(),
      ),
    );
    var fitted = applyBoxFit(
      fit,
      Size(src.width, src.height),
      size,
    ).destination;
    var dst = Alignment.center.inscribe(fitted, Offset.zero & size);
    canvas.drawImageRect(image, src, dst, Paint());
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! ImagePainter ||
        oldDelegate.image != image ||
        oldDelegate.part.x1 != part.x1 ||
        oldDelegate.part.y1 != part.y1 ||
        oldDelegate.part.x2 != part.x2 ||
        oldDelegate.part.y2 != part.y2;
  }
}
