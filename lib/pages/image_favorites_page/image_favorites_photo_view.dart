part of 'image_favorites_page.dart';

class ImageFavoritesPhotoView extends StatefulWidget {
  const ImageFavoritesPhotoView({
    super.key,
    required this.comic,
    required this.imageFavorite,
  });

  final ImageFavoritesComic comic;
  final ImageFavorite imageFavorite;

  @override
  State<ImageFavoritesPhotoView> createState() =>
      _ImageFavoritesPhotoViewState();
}

class _ImageFavoritesPhotoViewState extends State<ImageFavoritesPhotoView> {
  late PageController controller;
  Map<ImageFavorite, bool> cancelImageFavorites = {};

  var images = <ImageFavorite>[];

  int currentPage = 0;

  bool isAppBarShow = false;

  late final ValueNotifier<int> _pageNotifier;

  late final ValueNotifier<bool> _appBarNotifier;

  final _prefetchScheduler = ReaderPrefetchScheduler(
    maxConcurrentDownloads: 2,
    maxConcurrentDecodes: 1,
  );

  final _completedPrefetch = <String>{};

  bool _disposed = false;

  @override
  void initState() {
    var current = 0;
    for (var ep in widget.comic.imageFavoritesEp) {
      for (var image in ep.imageFavorites) {
        images.add(image);
        if (image == widget.imageFavorite) {
          current = images.length - 1;
        }
      }
    }
    currentPage = current;
    controller = PageController(initialPage: current);
    _pageNotifier = ValueNotifier<int>(current);
    _appBarNotifier = ValueNotifier<bool>(false);
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updatePrefetch();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _prefetchScheduler.dispose();
    _completedPrefetch.clear();
    _pageNotifier.dispose();
    _appBarNotifier.dispose();
    controller.dispose();
    super.dispose();
  }

  String _dimensionKey(ImageFavorite favorite) => ReaderImageDimensions.key(
    imageKey: favorite.imageKey,
    sourceKey: favorite.sourceKey,
    cid: favorite.id,
    eid: favorite.eid,
    page: favorite.page,
  );

  void _updatePrefetch() {
    if (_disposed || images.isEmpty) return;
    final preload =
        ((appdata.settings.getDeviceReaderSetting('preloadImageCount') as num?)
                    ?.toInt() ??
                2)
            .clamp(1, 4);
    final windowKeys = <String>{};
    final requests = <ReaderPrefetchRequest>[];
    final first = (currentPage - preload).clamp(0, images.length - 1);
    final last = (currentPage + preload).clamp(0, images.length - 1);
    for (var index = first; index <= last; index++) {
      final provider = ImageFavoritesProvider(images[index]);
      final key = provider.key;
      windowKeys.add(key);
      if (index == currentPage || _completedPrefetch.contains(key)) {
        continue;
      }
      final distance = (index - currentPage).abs();
      requests.add(
        ReaderPrefetchRequest(
          key: key,
          priority: distance,
          start: () => _startPrefetch(provider, images[index]),
        ),
      );
    }
    _completedPrefetch.removeWhere((key) => !windowKeys.contains(key));
    _prefetchScheduler.update(decodes: requests);
  }

  ReaderPrefetchJob _startPrefetch(
    ImageFavoritesProvider provider,
    ImageFavorite favorite,
  ) {
    final completer = Completer<void>();
    var finished = false;
    var cancelled = false;
    ImageStream? stream;
    ImageStreamListener? listener;
    void finish() {
      if (finished) return;
      finished = true;
      if (!completer.isCompleted) completer.complete();
    }

    void release() {
      final target = stream;
      final current = listener;
      if (target == null || current == null) return;
      try {
        target.removeListener(current);
      } catch (_) {
        // ignore: empty_catches
      }
    }

    listener = ImageStreamListener(
      (info, synchronous) {
        if (cancelled) {
          info.dispose();
          return;
        }
        ReaderImageDimensions.put(
          _dimensionKey(favorite),
          Size(info.image.width.toDouble(), info.image.height.toDouble()),
        );
        if (!_disposed) _completedPrefetch.add(provider.key);
        release();
        WidgetsBinding.instance.addPostFrameCallback((_) => info.dispose());
        finish();
      },
      onError: (Object error, StackTrace? stack) {
        if (cancelled) return;
        release();
        finish();
      },
    );
    stream = provider.resolve(createLocalImageConfiguration(context));
    stream.addListener(listener);
    return ReaderPrefetchJob(
      done: completer.future,
      cancel: () {
        if (finished) return;
        cancelled = true;
        release();
        finish();
      },
    );
  }

  void onPop() {
    List<ImageFavorite> tempList = cancelImageFavorites.entries
        .where((e) => e.value == true)
        .map((e) => e.key)
        .toList();
    if (tempList.isNotEmpty) {
      ImageFavoriteManager().deleteImageFavorite(tempList);
      showToast(
        message: "Delete @a images".tlParams({'a': tempList.length}),
        context: context,
      );
    }
  }

  PhotoViewGalleryPageOptions _buildItem(BuildContext context, int index) {
    var image = images[index];
    return PhotoViewGalleryPageOptions(
      imageProvider: ImageFavoritesProvider(image),
      minScale: PhotoViewComputedScale.contained * 1.0,
      maxScale: PhotoViewComputedScale.covered * 10.0,
      onTapUp: (context, details, controllerValue) {
        isAppBarShow = !isAppBarShow;
        _appBarNotifier.value = isAppBarShow;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          onPop();
        }
      },
      child: Listener(
        onPointerSignal: (event) {
          if (HardwareKeyboard.instance.isControlPressed) {
            return;
          }
          if (event is PointerScrollEvent) {
            if (event.scrollDelta.dy > 0) {
              if (controller.page! >= images.length - 1) {
                return;
              }
              controller.nextPage(
                duration: AppMotion.standard(context),
                curve: AppMotion.standardCurve,
              );
            } else {
              if (controller.page! <= 0) {
                return;
              }
              controller.previousPage(
                duration: AppMotion.standard(context),
                curve: AppMotion.standardCurve,
              );
            }
          }
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: PhotoViewGallery.builder(
                backgroundDecoration: BoxDecoration(
                  color: readerBackgroundColor(
                    context,
                    widget.comic.id,
                    widget.comic.sourceKey,
                  ),
                ),
                builder: _buildItem,
                itemCount: images.length,
                loadingBuilder: (context, event) => Center(
                  child: SizedBox(
                    width: 20.0,
                    height: 20.0,
                    child: CircularProgressIndicator(
                      backgroundColor: context.colorScheme.surfaceContainerHigh,
                      value: event == null || event.expectedTotalBytes == null
                          ? null
                          : event.cumulativeBytesLoaded /
                                event.expectedTotalBytes!,
                    ),
                  ),
                ),
                pageController: controller,
                onPageChanged: (index) {
                  currentPage = index;
                  _pageNotifier.value = index;
                  _updatePrefetch();
                },
              ),
            ),
            buildPageInfo(),
            ValueListenableBuilder<bool>(
              valueListenable: _appBarNotifier,
              builder: (context, show, _) => AnimatedPositioned(
                top: show ? 0 : -(context.padding.top + 52),
                left: 0,
                right: 0,
                duration: AppMotion.standard(context),
                curve: AppMotion.standardCurve,
                child: buildAppBar(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildPageInfo() {
    return Positioned(
      height: 40,
      left: 0,
      right: 0,
      bottom: 0,
      child: Center(
        child: ValueListenableBuilder<int>(
          valueListenable: _pageNotifier,
          builder: (context, page, _) =>
              StrokedText("${page + 1}/${images.length}"),
        ),
      ),
    );
  }

  Widget buildAppBar() {
    return Material(
      color: context.colorScheme.surface.toOpacity(0.72),
      child: BlurEffect(
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: context.colorScheme.outlineVariant,
                width: 0.5,
              ),
            ),
          ),
          height: 52,
          child: Row(
            children: [
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(Icons.close),
                onPressed: () {
                  Navigator.of(context).pop();
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(widget.comic.title, style: TextStyle(fontSize: 18)),
              ),
              IconButton(icon: Icon(Icons.more_vert), onPressed: showMenu),
              const SizedBox(width: 8),
            ],
          ),
        ).paddingTop(context.padding.top),
      ),
    );
  }

  void showMenu() {
    showMenuX(context, Offset(context.width, context.padding.top), [
      MenuEntry(
        icon: Icons.image_outlined,
        text: "Save Image".tl,
        onClick: () async {
          var temp = images[currentPage];
          var imageProvider = ImageFavoritesProvider(temp);
          var data = await imageProvider.load(null, null);
          var fileType = detectFileType(data);
          var fileName = "${currentPage + 1}.${fileType.ext}";
          await saveFile(filename: fileName, data: data);
        },
      ),
      MenuEntry(
        icon: Icons.menu_book_outlined,
        text: "Read".tl,
        onClick: () async {
          var comic = widget.comic;
          var ep = images[currentPage].ep;
          var page = images[currentPage].page;
          App.rootContext.to(
            () => ReaderWithLoading(
              id: comic.id,
              sourceKey: comic.sourceKey,
              initialEp: ep,
              initialPage: page,
            ),
          );
        },
      ),
    ]);
  }
}
