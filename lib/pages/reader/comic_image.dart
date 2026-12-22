part of 'reader.dart';

class ComicImage extends StatefulWidget implements ImageStreamWidget {
  ComicImage({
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
    Map<String, String>? headers,
    int? cacheWidth,
    int? cacheHeight,
    this.onInit,
    this.onDispose,
    this.onImageReady,
    this.onImageSize,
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

  final void Function(State<ComicImage> state)? onInit;

  final void Function(State<ComicImage> state)? onDispose;

  final VoidCallback? onImageReady;
  final ValueChanged<Size>? onImageSize;

  static void clear() => _ComicImageState.clear();

  @override
  State<ComicImage> createState() => _ComicImageState();
}

class _ComicImageState extends State<ComicImage>
    with WidgetsBindingObserver, ImageStreamLifecycle<ComicImage> {
  static final Map<String, Size> _cache = {};

  static void clear() => _cache.clear();

  static ReaderImageProvider? _readerProvider(ImageProvider image) {
    var original = image;
    while (original is ResizeImage) {
      original = original.imageProvider;
    }
    return original is ReaderImageProvider ? original : null;
  }

  static String _cacheKey(ImageProvider image) {
    final reader = _readerProvider(image);
    if (reader != null) return ReaderImageDimensions.keyFor(reader);
    return '${image.runtimeType}@${image.hashCode}';
  }

  static void _storeSize(ImageProvider image, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final key = _cacheKey(image);
    if (_readerProvider(image) != null) {
      ReaderImageDimensions.put(key, size);
    } else {
      _cache[key] = size;
    }
  }

  static Size? _knownSize(ImageProvider image) {
    final key = _cacheKey(image);
    if (_readerProvider(image) != null) {
      return ReaderImageDimensions.get(key);
    }
    return _cache[key];
  }

  Future<void> reload() async {
    final provider = widget.image;
    ImageProvider original = provider;
    while (original is ResizeImage) {
      original = original.imageProvider;
    }
    if (original is ReaderImageProvider &&
        !original.imageKey.startsWith('file://')) {
      await ImageDownloader.invalidateComicImage(
        original.imageKey,
        original.sourceKey,
        original.cid,
        original.eid,
      );
    }
    await provider.evict();
    if (!identical(provider, original)) await original.evict();
    if (!mounted) return;
    reloadImageStream();
  }

  /// Chunk progress is throttled so the spinner does not rebuild for every
  /// network chunk of a large page.
  @override
  Duration? get loadingProgressDelay => const Duration(milliseconds: 100);

  @override
  void initState() {
    super.initState();
    initImageStream();
    widget.onInit?.call(this);
  }

  @override
  void dispose() {
    disposeImageStream();
    widget.onDispose?.call(this);
    super.dispose();
  }

  @override
  void onImageFrame(ImageInfo imageInfo) {
    final size = Size(
      imageInfo.image.width.toDouble(),
      imageInfo.image.height.toDouble(),
    );
    _storeSize(widget.image, size);
    widget.onImageReady?.call();
    widget.onImageSize?.call(size);
  }

  bool containsPoint(Offset point) {
    if (!mounted) {
      return false;
    }
    var renderBox = context.findRenderObject() as RenderBox;
    var localPoint = renderBox.globalToLocal(point);
    return renderBox.paintBounds.contains(localPoint);
  }

  @override
  Widget build(BuildContext context) {
    if (imageError != null) {
      return SizedBox(
        height: widget.height == null ? 300 : null,
        width: widget.width == null ? 300 : null,
        child: Center(
          child: SizedBox(
            height: 300,
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: Text(imageError.toString(), maxLines: 3),
                  ),
                ),
                const SizedBox(height: 4),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Listener(
                    onPointerDown: (details) {
                      GlobalState.find<_ReaderGestureDetectorState>()
                          .ignoreNextTap();
                      retryImageStream();
                    },
                    child: SizedBox(
                      width: 84,
                      height: 36,
                      child: Center(
                        child: Text(
                          "Retry".tl,
                          style: TextStyle(color: Colors.blue),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constrains) {
        var width = widget.width;
        var height = widget.height;

        if (imageInfo != null) {
          _storeSize(
            widget.image,
            Size(
              imageInfo!.image.width.toDouble(),
              imageInfo!.image.height.toDouble(),
            ),
          );
        }

        Size? cacheSize = _knownSize(widget.image);
        if (cacheSize != null) {
          if (width == double.infinity) {
            width = constrains.maxWidth;
            height = width * cacheSize.height / cacheSize.width;
          } else if (height == double.infinity) {
            height = constrains.maxHeight;
            width = height * cacheSize.width / cacheSize.height;
          }
        } else {
          if (width == double.infinity) {
            width = constrains.maxWidth;
            height = 300;
          } else if (height == double.infinity) {
            height = constrains.maxHeight;
            width = 300;
          }
        }

        if (imageInfo != null) {
          Widget result = RawImage(
            // Do not clone the image, because RawImage is a stateless wrapper.
            // The image will be disposed by this state object when it is not needed
            // anymore, such as when it is unmounted or when the image stream pushes
            // a new image.
            image: imageInfo?.image,
            debugImageLabel: imageInfo?.debugLabel,
            width: width,
            height: height,
            scale: imageInfo?.scale ?? 1.0,
            color: widget.color,
            opacity: widget.opacity,
            colorBlendMode: widget.colorBlendMode,
            fit: widget.fit,
            alignment: widget.alignment,
            repeat: widget.repeat,
            centerSlice: widget.centerSlice,
            matchTextDirection: widget.matchTextDirection,
            invertColors: invertColors,
            isAntiAlias: widget.isAntiAlias,
            filterQuality: widget.filterQuality,
          );

          if (!widget.excludeFromSemantics) {
            result = Semantics(
              container: widget.semanticLabel != null,
              image: true,
              label: widget.semanticLabel ?? '',
              child: result,
            );
          }
          result = SizedBox(
            width: width,
            height: height,
            child: Center(child: result),
          );
          return result;
        } else {
          return SizedBox(
            width: width,
            height: height,
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  backgroundColor: context.colorScheme.surfaceContainer,
                  value:
                      (loadingProgress != null &&
                          loadingProgress!.expectedTotalBytes != null &&
                          loadingProgress!.expectedTotalBytes! != 0)
                      ? loadingProgress!.cumulativeBytesLoaded /
                            loadingProgress!.expectedTotalBytes!
                      : 0,
                ),
              ),
            ),
          );
        }
      },
    );
  }
}
