part of 'reader.dart';

class _ReaderScaffold extends StatefulWidget {
  const _ReaderScaffold({required this.child});

  final Widget child;

  @override
  State<_ReaderScaffold> createState() => _ReaderScaffoldState();
}

class _ReaderScaffoldState extends State<_ReaderScaffold>
    with SingleTickerProviderStateMixin {
  bool _isOpen = false;

  late final AnimationController _toolbarController;
  late final CurvedAnimation _toolbarSlide;
  late final Animation<Offset> _topBarSlide;
  late final Animation<Offset> _bottomBarSlide;
  final _toolbarMounted = ValueNotifier<bool>(false);
  final _openNotifier = ValueNotifier<bool>(false);
  bool _toolbarSettled = true;

  double get bottomBarHeight => kBottomBarHeight;

  static const kTopBarHeight = 56.0;

  static const kBottomBarHeight = 105.0;

  bool get isOpen => _isOpen;

  bool get isReversed =>
      context.reader.mode == ReaderMode.galleryRightToLeft ||
      context.reader.mode == ReaderMode.continuousRightToLeft;

  Color? _nightOverlay(BuildContext context) {
    final mode = appdata.settings.getReaderSetting(
      context.reader.cid,
      context.reader.type.sourceKey,
      'readerNightMode',
    );
    if (mode == null || mode == 'none') return null;
    final intensity =
        (appdata.settings.getReaderSetting(
                  context.reader.cid,
                  context.reader.type.sourceKey,
                  'readerNightModeIntensity',
                )
                as num?)
            ?.toDouble()
            .clamp(0.0, 0.8) ??
        0.25;
    final color = switch (mode) {
      'warm' => Colors.orange,
      'red' => Colors.red,
      _ => Colors.black,
    };
    return color.withValues(alpha: intensity);
  }

  int showFloatingButtonValue = 0;

  var lastValue = 0;

  final _floatingButtonRevision = ValueNotifier<int>(0);

  _ReaderGestureDetectorState? _gestureDetectorState;

  void setFloatingButton(int value) {
    lastValue = showFloatingButtonValue;
    if (value == 0) {
      if (showFloatingButtonValue != 0) {
        showFloatingButtonValue = 0;
        _floatingButtonRevision.value++;
      }
    }
    if (value == 1 && showFloatingButtonValue == 0) {
      showFloatingButtonValue = 1;
      _floatingButtonRevision.value++;
    } else if (value == -1 && showFloatingButtonValue == 0) {
      showFloatingButtonValue = -1;
      _floatingButtonRevision.value++;
    }
  }

  _DragListener? _imageFavoriteDragListener;

  void addDragListener() async {
    if (!mounted) return;
    final readerMode = context.reader.mode;

    if (appdata.settings.getReaderSetting(
          context.reader.cid,
          context.reader.type.sourceKey,
          'quickCollectImage',
        ) ==
        'Swipe') {
      if (_imageFavoriteDragListener == null) {
        double distance = 0;
        _imageFavoriteDragListener = _DragListener(
          onMove: (offset) {
            switch (readerMode) {
              case ReaderMode.continuousTopToBottom:
              case ReaderMode.galleryTopToBottom:
                distance += offset.dx;
              case ReaderMode.continuousLeftToRight:
              case ReaderMode.galleryLeftToRight:
              case ReaderMode.galleryRightToLeft:
              case ReaderMode.continuousRightToLeft:
                distance += offset.dy;
            }
          },
          onEnd: () {
            if (distance.abs() > 150) {
              addImageFavorite();
            }
            distance = 0;
          },
        );
      }
      _gestureDetectorState!.addDragListener(_imageFavoriteDragListener!);
    } else if (_imageFavoriteDragListener != null) {
      _gestureDetectorState!.removeDragListener(_imageFavoriteDragListener!);
    }
  }

  @override
  void initState() {
    sliderFocus.canRequestFocus = false;
    sliderFocus.addListener(() {
      if (sliderFocus.hasFocus) {
        sliderFocus.nextFocus();
      }
    });
    super.initState();
    _toolbarController = AnimationController(
      vsync: this,
      duration: AppMotion.standardDuration,
    )..addStatusListener(_handleToolbarStatus);
    _toolbarSlide = CurvedAnimation(
      parent: _toolbarController,
      curve: AppMotion.standardCurve,
    );
    _topBarSlide = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(_toolbarSlide);
    _bottomBarSlide = Tween<Offset>(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(_toolbarSlide);
    Future.delayed(const Duration(milliseconds: 200), addDragListener);
  }

  bool _orientationInitialized = false;
  bool _restoreOrientationOnExit = false;
  bool _rememberOrientation = false;
  bool? _entryWasPortrait;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _toolbarController.duration = AppMotion.standard(context);
    if (_orientationInitialized || !App.isAndroid) return;
    _orientationInitialized = true;
    _entryWasPortrait =
        MediaQuery.orientationOf(context) == Orientation.portrait;
    _restoreOrientationOnExit = ReaderOrientationMemory.restoresOnExit;
    _rememberOrientation = ReaderOrientationMemory.remembersOrientation;
    if (_rememberOrientation) {
      rotation = ReaderOrientationMemory.modeFor(
        comicId: context.reader.cid,
        sourceKey: context.reader.type.sourceKey,
      );
      unawaited(ReaderOrientationSystem.apply(rotation));
    }
  }

  @override
  void dispose() {
    sliderFocus.dispose();
    _scrubGeneration++;
    _sliderPreviewPage.dispose();
    _floatingButtonRevision.dispose();
    _toolbarSlide.dispose();
    _toolbarController.dispose();
    _toolbarMounted.dispose();
    _openNotifier.dispose();
    if (_restoreOrientationOnExit && _entryWasPortrait != null) {
      unawaited(
        ReaderOrientationSystem.restore(wasPortrait: _entryWasPortrait!),
      );
    }
    super.dispose();
  }

  void _handleToolbarStatus(AnimationStatus status) {
    if (_isOpen
        ? status == AnimationStatus.completed
        : status == AnimationStatus.dismissed) {
      _settleToolbar();
    }
  }

  void _settleToolbar() {
    if (_toolbarSettled) return;
    _toolbarSettled = true;
    if (_isOpen) return;
    _toolbarMounted.value = false;
    final showSystemStatusBar = mounted
        ? appdata.settings.getReaderSetting(
                context.reader.cid,
                context.reader.type.sourceKey,
                'showSystemStatusBar',
              ) ==
              true
        : appdata.settings['showSystemStatusBar'] == true;
    if (!showSystemStatusBar) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void openOrClose() {
    final next = !_isOpen;
    _isOpen = next;
    _toolbarSettled = false;
    if (next) {
      _toolbarMounted.value = true;
      // The bars' safe-area padding follows the live system-bar insets, so
      // restoring system bars after the slide finishes shifts the bar by a
      // status/nav-bar height; request it while the bar is still off-screen.
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _openNotifier.value = next;
    final duration = AppMotion.standard(context);
    _toolbarController.stop();
    final target = next ? 1.0 : 0.0;
    if (duration == Duration.zero || _toolbarController.value == target) {
      _toolbarController.value = target;
      _settleToolbar();
    } else if (target < _toolbarController.value) {
      _toolbarController.animateBack(
        target,
        duration: duration,
        curve: Curves.linear,
      );
    } else {
      _toolbarController.animateTo(
        target,
        duration: duration,
        curve: Curves.linear,
      );
    }
  }

  ReaderOrientationMode rotation = ReaderOrientationMode.automatic;

  void update() {
    if (!mounted) return;
    context.reader.pageChangeNotifier.value++;
    context.reader.chromeChangeNotifier.value++;
  }

  void notifyPageChanged() {
    if (!mounted) return;
    context.reader.pageChangeNotifier.value++;
  }

  void updateOrientationBehavior() {
    setState(() {
      _restoreOrientationOnExit = ReaderOrientationMemory.restoresOnExit;
      _rememberOrientation = ReaderOrientationMemory.remembersOrientation;
    });
    if (_rememberOrientation) {
      ReaderOrientationMemory.remember(
        comicId: context.reader.cid,
        sourceKey: context.reader.type.sourceKey,
        mode: rotation,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOnChapterCommentsPage = context.reader.isOnChapterCommentsPage;
    final showStatusInfo =
        appdata.settings.getReaderSetting(
          context.reader.cid,
          context.reader.type.sourceKey,
          'enableClockAndBatteryInfoInReader',
        ) ==
        true;
    return Stack(
      children: [
        Positioned.fill(
          child: ValueListenableBuilder<int>(
            valueListenable: context.reader.pageAnimationNotifier,
            builder: (context, _, _) => AbsorbPointer(
              absorbing: context.reader.isPageAnimating,
              child: ColoredBox(
                color: readerBackgroundColor(
                  context,
                  context.reader.cid,
                  context.reader.type.sourceKey,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
        if (_nightOverlay(context) != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(color: _nightOverlay(context)!),
            ),
          ),
        if (appdata.settings.getReaderSetting(
                  context.reader.cid,
                  context.reader.type.sourceKey,
                  'showPageNumberInReader',
                ) ==
                true &&
            !isOnChapterCommentsPage)
          buildPageInfoText(),
        if (showStatusInfo && !isOnChapterCommentsPage) buildStatusInfo(),
        ValueListenableBuilder<int>(
          valueListenable: _floatingButtonRevision,
          builder: (context, _, _) => AnimatedPositioned(
            duration: AppMotion.standard(context),
            curve: AppMotion.standardCurve,
            right: 16,
            bottom: showFloatingButtonValue == 0 ? -58 : 36,
            child: buildEpChangeButton(),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: kTopBarHeight + context.padding.top,
          child: SlideTransition(
            position: _topBarSlide,
            child: RepaintBoundary(
              child: ValueListenableBuilder<bool>(
                valueListenable: _toolbarMounted,
                builder: (_, mounted, _) => ValueListenableBuilder<int>(
                  valueListenable: context.reader.chromeChangeNotifier,
                  builder: (_, _, _) => ExcludeSemantics(
                    excluding: !mounted,
                    child: buildTop(blur: mounted),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SlideTransition(
            position: _bottomBarSlide,
            child: RepaintBoundary(
              child: ValueListenableBuilder<bool>(
                valueListenable: _toolbarMounted,
                builder: (_, mounted, _) => ValueListenableBuilder<bool>(
                  valueListenable: _openNotifier,
                  builder: (_, _, _) => ListenableBuilder(
                    listenable: Listenable.merge([
                      context.reader.pageChangeNotifier,
                      context.reader.chromeChangeNotifier,
                      context.reader.pageAnimationNotifier,
                    ]),
                    builder: (_, _) => ExcludeSemantics(
                      excluding: !mounted,
                      child: buildBottom(blur: mounted),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget buildTop({required bool blur}) {
    final epName = context.reader.widget.chapters?.titles.elementAtOrNull(
      context.reader.chapter - 1,
    );

    return BlurEffect(
      blur: blur ? 15 : 0,
      child: Container(
        padding: EdgeInsets.only(top: context.padding.top),
        decoration: BoxDecoration(
          color: context.colorScheme.surface.toOpacity(0.92),
          border: Border(
            bottom: BorderSide(color: Colors.grey.toOpacity(0.5), width: 0.5),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: context.padding.left,
            right: context.padding.right,
          ),
          child: Row(
            children: [
              const SizedBox(width: 8),
              const BackButton(),
              const SizedBox(width: 8),
              Expanded(
                child: epName == null
                    ? Text(
                        context.reader.widget.name.displayText,
                        style: ts.s18,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            context.reader.widget.name.displayText,
                            style: ts.s16,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            epName.displayText,
                            style: ts.s12.secondary(context),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 8),
              if (shouldShowChapterComments())
                Tooltip(
                  message: "Chapter Comments".tl,
                  child: IconButton(
                    icon: const Icon(Icons.comment),
                    onPressed: openChapterComments,
                  ),
                ),
              IconButton(
                tooltip: 'Reload'.tl,
                icon: const Icon(Icons.refresh),
                onPressed: context.reader.isLoading
                    ? null
                    : () async {
                        await context.reader.reloadVisibleImages();
                      },
              ),
              Tooltip(
                message: "Settings".tl,
                child: IconButton(
                  icon: const Icon(Icons.settings),
                  onPressed: openSetting,
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  bool isLiked() {
    return ImageFavoriteManager().has(
      context.reader.cid,
      context.reader.type.sourceKey,
      context.reader.eid,
      context.reader.page,
      context.reader.chapter,
    );
  }

  void addImageFavorite() async {
    try {
      String id = context.reader.cid;
      int ep = context.reader.chapter;
      String eid = context.reader.eid;
      String title = context.reader.history!.title;
      String subTitle = context.reader.history!.subtitle;
      int maxPage = context.reader.images!.length;
      int? page = await selectImage();
      if (page == null) return;
      page += 1;
      String sourceKey = context.reader.type.sourceKey;
      String imageKey = context.reader.images![page - 1];
      List<String> tags = context.reader.widget.tags;
      String author = context.reader.widget.author;

      var epName =
          context.reader.widget.chapters?.titles.elementAtOrNull(
            context.reader.chapter - 1,
          ) ??
          "E${context.reader.chapter}";
      var translatedTags = tags.map((e) => e.translateTagsToCN).toList();

      if (isLiked()) {
        if (page == firstPage) {
          showToast(
            message: "The cover cannot be uncollected here".tl,
            context: context,
          );
          return;
        }
        ImageFavoriteManager().deleteImageFavorite([
          ImageFavorite(page, imageKey, null, eid, id, ep, sourceKey, epName),
        ]);
        showToast(
          message: "Uncollected the image".tl,
          context: context,
          seconds: 1,
        );
      } else {
        var imageFavoritesComic =
            ImageFavoriteManager().find(id, sourceKey) ??
            ImageFavoritesComic(
              id,
              [],
              title,
              sourceKey,
              tags,
              translatedTags,
              DateTime.now(),
              author,
              {},
              subTitle,
              maxPage,
            );
        ImageFavorite imageFavorite = ImageFavorite(
          page,
          imageKey,
          null,
          eid,
          id,
          ep,
          sourceKey,
          epName,
        );
        ImageFavoritesEp? imageFavoritesEp = imageFavoritesComic
            .imageFavoritesEp
            .firstWhereOrNull((e) {
              return e.ep == ep;
            });
        if (imageFavoritesEp == null) {
          if (page != firstPage) {
            var copy = imageFavorite.copyWith(
              page: firstPage,
              isAutoFavorite: true,
              imageKey: context.reader.images![0],
            );
            imageFavoritesEp = ImageFavoritesEp(
              eid,
              ep,
              [copy, imageFavorite],
              epName,
              maxPage,
            );
          } else {
            imageFavoritesEp = ImageFavoritesEp(
              eid,
              ep,
              [imageFavorite],
              epName,
              maxPage,
            );
          }
          imageFavoritesComic.imageFavoritesEp.add(imageFavoritesEp);
        } else {
          if (imageFavoritesEp.eid != eid) {
            if (imageFavoritesEp.eid == "") {
              imageFavoritesEp.eid = eid;
            } else {
              // 避免多章节漫画源的章节顺序发生变化, 如果情况比较多, 做一个以eid为准更新ep的功能
              showToast(
                message:
                    "The chapter order of the comic may have changed, temporarily not supported for collection"
                        .tl,
                context: context,
              );
              return;
            }
          }
          imageFavoritesEp.imageFavorites.add(imageFavorite);
        }

        ImageFavoriteManager().addOrUpdateOrDelete(imageFavoritesComic);
        showToast(
          message: "Successfully collected".tl,
          context: context,
          seconds: 1,
        );
      }
      update();
    } catch (e, stackTrace) {
      Log.error("Image Favorite", e, stackTrace);
      showToast(message: e.toString(), context: context, seconds: 1);
    }
  }

  Widget buildBottom({required bool blur}) {
    final displayPage = context.reader.page.clamp(1, context.reader.maxPage);
    var text = "E${context.reader.chapter} : P$displayPage";
    if (context.reader.widget.chapters == null) {
      text = "P$displayPage";
    }

    final buttons = [
      if (context.reader.twoPageSpread)
        PopupMenuButton<String>(
          popUpAnimationStyle: AppMotion.standardStyleFor(context),
          key: const Key('reader-spread-options'),
          tooltip: 'Spread layout'.tl,
          icon: const Icon(Icons.menu_book_outlined),
          enabled: context.reader.canShiftImages,
          onSelected: (value) {
            final parts = value.split(':');
            context.reader.setSpreadOverride(
              parts.first == 'auto' ? null : parts.first,
              imageIndex: parts.length > 1 ? int.tryParse(parts[1]) : null,
            );
            update();
          },
          itemBuilder: (context) {
            final (start, end) = this.context.reader.imageLayout.range(
              this.context.reader.page,
            );
            return [
              if (end - start == 2)
                CheckedPopupMenuItem<String>(
                  value: 'pair',
                  checked: this.context.reader.joinedSpreadPairs.contains(
                    start,
                  ),
                  child: Text('Keep these pages as a spread'.tl),
                ),
              for (var index = start; index < end; index++) ...[
                PopupMenuItem(
                  value: 'spread:$index',
                  child: Text(
                    'P${index + 1}: ${"Show image across both pages".tl}',
                  ),
                ),
                PopupMenuItem(
                  value: 'page:$index',
                  child: Text('P${index + 1}: ${"Treat image as one page".tl}'),
                ),
              ],
              PopupMenuItem(
                value: 'auto',
                child: Text('Reset spread layout'.tl),
              ),
            ];
          },
        ),
      if (context.reader.imagesPerPage > 1) ...[
        IconButton(
          key: const Key('reader-previous-image'),
          tooltip: 'Previous image'.tl,
          icon: Icon(
            context.reader.mode == ReaderMode.galleryTopToBottom
                ? Icons.arrow_upward
                : isReversed
                ? Icons.arrow_forward
                : Icons.arrow_back,
          ),
          onPressed:
              context.reader.canShiftImages &&
                  context.reader.imageLayout.range(context.reader.page).$1 > 0
              ? () {
                  context.reader.shiftImage(-1);
                }
              : null,
        ),
        IconButton(
          key: const Key('reader-next-image'),
          tooltip: 'Next image'.tl,
          icon: Icon(
            context.reader.mode == ReaderMode.galleryTopToBottom
                ? Icons.arrow_downward
                : isReversed
                ? Icons.arrow_back
                : Icons.arrow_forward,
          ),
          onPressed:
              context.reader.canShiftImages &&
                  context.reader.imageLayout.range(context.reader.page).$1 <
                      context.reader.images!.length - 1
              ? () {
                  context.reader.shiftImage(1);
                }
              : null,
        ),
      ],
      Tooltip(
        message: "Collect the image".tl,
        child: IconButton(
          icon: Icon(isLiked() ? Icons.favorite : Icons.favorite_border),
          onPressed: addImageFavorite,
        ),
      ),
      if (App.isDesktop)
        Tooltip(
          message: "${"Full Screen".tl}(F12)",
          child: IconButton(
            icon: const Icon(Icons.fullscreen),
            onPressed: () {
              context.reader.fullscreen();
            },
          ),
        ),
      if (App.isAndroid)
        Tooltip(
          message: "Screen Rotation".tl,
          child: IconButton(
            icon: () {
              return switch (rotation) {
                ReaderOrientationMode.automatic => const Icon(
                  Icons.screen_rotation,
                ),
                ReaderOrientationMode.portrait => const Icon(
                  Icons.screen_lock_portrait,
                ),
                ReaderOrientationMode.landscape => const Icon(
                  Icons.screen_lock_landscape,
                ),
              };
            }.call(),
            onPressed: () {
              setState(() {
                rotation = rotation.next;
              });
              unawaited(ReaderOrientationSystem.apply(rotation));
              if (_rememberOrientation) {
                ReaderOrientationMemory.remember(
                  comicId: context.reader.cid,
                  sourceKey: context.reader.type.sourceKey,
                  mode: rotation,
                );
              }
            },
          ),
        ),
      Tooltip(
        message: "Auto Page Turning".tl,
        child: IconButton(
          icon: context.reader.autoPageTurningTimer != null
              ? const Icon(Icons.timer)
              : const Icon(Icons.timer_sharp),
          onPressed: () {
            context.reader.toggleAutoPageTurning();
            update();
          },
        ),
      ),
      if (context.reader.widget.chapters != null)
        Tooltip(
          message: "Chapters".tl,
          child: IconButton(
            icon: const Icon(Icons.library_books),
            onPressed: openChapterDrawer,
          ),
        ),
      Tooltip(
        message: "Save Image".tl,
        child: IconButton(
          icon: const Icon(Icons.download),
          onPressed: saveCurrentImage,
        ),
      ),
      Tooltip(
        message: "Share".tl,
        child: IconButton(icon: const Icon(Icons.share), onPressed: share),
      ),
    ];

    Widget child = SizedBox(
      height: bottomBarHeight,
      child: Column(
        children: [
          const SizedBox(height: 8),
          Row(
            children: [
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: () => !isReversed
                    ? !context.reader.isFirstChapterOfGroup
                          ? context.reader.toPrevChapter()
                          : context.reader.toPage(1)
                    : !context.reader.isLastChapterOfGroup
                    ? context.reader.toNextChapter()
                    : context.reader.toPage(context.reader.maxPage),
                icon: const Icon(Icons.first_page),
              ),
              SizedBox(
                width: 58,
                child: ValueListenableBuilder<int?>(
                  valueListenable: _sliderPreviewPage,
                  builder: (context, preview, _) => Text(
                    "${preview ?? displayPage}/${context.reader.maxPage}",
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              Expanded(child: buildSlider()),
              IconButton.filledTonal(
                onPressed: () => !isReversed
                    ? !context.reader.isLastChapterOfGroup
                          ? context.reader.toNextChapter()
                          : context.reader.toPage(context.reader.maxPage)
                    : !context.reader.isFirstChapterOfGroup
                    ? context.reader.toPrevChapter()
                    : context.reader.toPage(1),
                icon: const Icon(Icons.last_page),
              ),
              const SizedBox(width: 8),
            ],
          ),
          LayoutBuilder(
            builder: (context, constrains) {
              final small = (constrains.maxWidth - buttons.length * 50) < 120;
              final row = Row(
                mainAxisSize: small ? MainAxisSize.min : MainAxisSize.max,
                children: [
                  if (!small)
                    Container(
                      height: 24,
                      padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(child: Text(text)),
                    ).paddingLeft(16),
                  if (!small) const Spacer(),
                  for (var button in buttons)
                    if (!small) button.paddingHorizontal(4) else button,
                  if (!small) const SizedBox(width: 4),
                ],
              );
              return small
                  ? SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: row,
                    )
                  : row;
            },
          ),
        ],
      ),
    );

    return BlurEffect(
      blur: blur ? 15 : 0,
      child: Container(
        decoration: BoxDecoration(
          color: context.colorScheme.surface.toOpacity(0.92),
          border: isOpen
              ? Border(
                  top: BorderSide(
                    color: Colors.grey.toOpacity(0.5),
                    width: 0.5,
                  ),
                )
              : null,
        ),
        padding: EdgeInsets.only(bottom: context.padding.bottom),
        child: Padding(
          padding: EdgeInsets.only(
            left: context.padding.left,
            right: context.padding.right,
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }

  var sliderFocus = FocusNode();
  final _sliderPreviewPage = ValueNotifier<int?>(null);
  // Local pages decode before switching and serial decode itself coalesces
  // rapid targets; remote pages keep a minimum gap between jumps.
  static const _scrubJumpInterval = Duration(milliseconds: 90);
  int _scrubGeneration = 0;
  bool _scrubActive = false;
  bool _scrubFinishing = false;
  bool _scrubBusy = false;
  int? _scrubDesiredPage;
  int? _scrubOriginPage;

  bool _isLocalPage(int page) {
    final reader = context.reader;
    final images = reader.images;
    if (images == null || page < 1 || page > reader.maxPage) return false;
    final (start, end) = reader.imageLayout.range(page);
    if (start >= end) return false;
    for (var index = start; index < end; index++) {
      if (index < 0 || index >= images.length) return false;
      if (!images[index].startsWith('file://')) return false;
    }
    return true;
  }

  Future<void> _precachePage(
    int page,
    List<String> images,
    ReaderPageLayout layout,
  ) async {
    final reader = context.reader;
    final (start, end) = layout.range(page);
    final futures = <Future<void>>[];
    for (var index = start; index < end && index < images.length; index++) {
      futures.add(
        precacheImage(
          _readerImageProvider(reader, images[index], index + 1),
          context,
          onError: (Object error, StackTrace? stackTrace) {},
        ),
      );
    }
    await Future.wait(futures);
  }

  void _onSliderChanged(double page) {
    final target = page.round();
    if (!_scrubActive || _scrubFinishing) {
      _scrubOriginPage = context.reader.page;
    }
    _sliderPreviewPage.value = target;
    _scrubFinishing = false;
    _scrubActive = true;
    context.reader._setScrubbing(true);
    if (target == _scrubDesiredPage) return;
    _scrubDesiredPage = target;
    if (!_scrubBusy && target != context.reader.page) {
      unawaited(_runScrubJump(_scrubGeneration));
    }
  }

  Future<void> _runScrubJump(int generation) async {
    if (_scrubBusy) return;
    _scrubBusy = true;
    try {
      while (mounted && generation == _scrubGeneration && _scrubActive) {
        final target = _scrubDesiredPage;
        if (target == null || target == context.reader.page) {
          if (_scrubFinishing) _endScrub();
          return;
        }
        final reader = context.reader;
        final chapter = reader.chapter;
        final images = reader.images;
        final layout = reader.imageLayout;
        final local = images != null && _isLocalPage(target);
        if (local) {
          await _precachePage(target, images, layout);
          if (!mounted || generation != _scrubGeneration || !_scrubActive) {
            return;
          }
          if (reader.chapter != chapter ||
              !identical(reader.images, images) ||
              !identical(reader.imageLayout, layout)) {
            continue;
          }
          if (_scrubDesiredPage != target) continue;
          if (target == reader.page) continue;
        }
        if (_scrubDesiredPage != target) continue;
        reader.toPage(target, animate: false);
        if (_scrubFinishing) {
          _endScrub();
          return;
        }
        if (local) continue;
        await Future<void>.delayed(_scrubJumpInterval);
      }
    } finally {
      if (generation == _scrubGeneration) _scrubBusy = false;
    }
  }

  void _endScrub() {
    _scrubActive = false;
    _scrubFinishing = false;
    _scrubDesiredPage = null;
    _scrubOriginPage = null;
    _scrubGeneration++;
    _scrubBusy = false;
    if (mounted) context.reader._setScrubbing(false);
  }

  void _onSliderChangeEnd(double page) {
    _sliderPreviewPage.value = null;
    final target = page.round();
    _scrubDesiredPage = target;
    _scrubFinishing = true;
    if (target == context.reader.page) {
      _endScrub();
      return;
    }
    _scrubActive = true;
    context.reader._setScrubbing(true);
    if (!_scrubBusy) {
      unawaited(_runScrubJump(_scrubGeneration));
    }
  }

  void _onSliderChangeCancel() {
    _sliderPreviewPage.value = null;
    final origin = _scrubOriginPage;
    if (_scrubActive && origin != null && origin != context.reader.page) {
      _onSliderChangeEnd(origin.toDouble());
      return;
    }
    _endScrub();
  }

  Widget buildSlider() {
    final displayPage = context.reader.page.clamp(1, context.reader.maxPage);
    return CustomSlider(
      focusNode: sliderFocus,
      value: displayPage.toDouble(),
      min: 1,
      max: context.reader.maxPage.clamp(displayPage, 1 << 16).toDouble(),
      reversed: isReversed,
      divisions: (context.reader.maxPage - 1).clamp(2, 1 << 16),
      onChanged: _onSliderChanged,
      onChangeEnd: _onSliderChangeEnd,
      onChangeCancel: _onSliderChangeCancel,
    );
  }

  Widget buildPageInfoText() {
    var epName =
        context.reader.widget.chapters?.titles.elementAtOrNull(
          context.reader.chapter - 1,
        ) ??
        "E${context.reader.chapter}";
    epName = epName.displayText;
    if (epName.length > 8) {
      epName = "${epName.substring(0, 8)}...";
    }
    return Positioned(
      bottom: 13,
      left: 25,
      child: ValueListenableBuilder<int>(
        valueListenable: context.reader.pageChangeNotifier,
        builder: (context, _, _) => ValueListenableBuilder<int?>(
          valueListenable: _sliderPreviewPage,
          builder: (context, preview, _) {
            final displayPage = context.reader.page.clamp(
              1,
              context.reader.maxPage,
            );
            final page = preview ?? displayPage;
            final text = context.reader.widget.chapters != null
                ? "$epName : $page/${context.reader.maxPage}"
                : "$page/${context.reader.maxPage}";
            return StrokedText(text);
          },
        ),
      ),
    );
  }

  Widget buildStatusInfo() {
    return Positioned(
      bottom: 13,
      right: 25,
      child: Row(
        children: [_ClockWidget(), const SizedBox(width: 10), _BatteryWidget()],
      ),
    );
  }

  void openChapterDrawer() {
    _openSideBar(
      context.reader.widget.chapters!.isGrouped
          ? _GroupedChaptersView(context.reader)
          : _ChaptersView(context.reader),
      width: 400,
    );
  }

  void saveCurrentImage() async {
    var result = await selectImageToData();
    if (result == null) {
      return;
    }
    var (imageIndex, data) = result;
    var fileType = detectFileType(data);
    var filename =
        "${context.reader.widget.name}_EP${context.reader.chapter}_P${imageIndex + 1}${fileType.ext}";
    saveFile(data: data, filename: filename);
  }

  void share() async {
    var result = await selectImageToData();
    if (result == null) {
      return;
    }
    var (imageIndex, data) = result;
    var fileType = detectFileType(data);
    var filename =
        "${context.reader.widget.name}_EP${context.reader.chapter}_P${imageIndex + 1}${fileType.ext}";
    Share.shareFile(data: data, filename: filename, mime: fileType.mime);
  }

  void openSetting() {
    _openSideBar(
      ReaderSettings(
        comicId: context.reader.cid,
        comicSource: context.reader.type.sourceKey,
        onChanged: (key) {
          if (key == "readerMode") {
            context.reader.mode = ReaderMode.fromKey(
              appdata.settings.getReaderSetting(
                context.reader.cid,
                context.reader.type.sourceKey,
                key,
              ),
            );
          }
          if (key == "enableTurnPageByVolumeKey") {
            if (appdata.settings.getReaderSetting(
              context.reader.cid,
              context.reader.type.sourceKey,
              key,
            )) {
              context.reader.handleVolumeEvent();
            } else {
              context.reader.stopVolumeEvent();
            }
          }
          if (key == "quickCollectImage") {
            addDragListener();
          }
          if (key == ReaderOrientationMemory.behaviorSettingKey) {
            updateOrientationBehavior();
          }
          if (key == "showChapterComments" ||
              key == "showChapterCommentsAtEnd") {
            update();
          }
          context.reader.update();
        },
      ),
      width: 400,
    );
  }

  void _openSideBar(Widget widget, {double width = 400}) {
    _gestureDetectorState?.ignoreNextTap();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showSideBar(
        context,
        widget,
        width: width,
        dismissible: true,
      ).whenComplete(() {
        _gestureDetectorState?.clearIgnoreNextTap();
      });
    });
  }

  bool shouldShowChapterComments() {
    if (context.reader.widget.chapters == null) return false;

    var showChapterComments = appdata.settings.getReaderSetting(
      context.reader.cid,
      context.reader.type.sourceKey,
      'showChapterComments',
    );
    if (showChapterComments != true) return false;

    var source = ComicSource.find(context.reader.type.sourceKey);
    if (source == null || source.chapterCommentsLoader == null) return false;

    return true;
  }

  void openChapterComments() {
    var source = ComicSource.find(context.reader.type.sourceKey);
    if (source == null) return;

    var chapters = context.reader.widget.chapters;
    if (chapters == null) return;

    var chapterIndex = context.reader.chapter - 1;
    var epId = chapters.ids.elementAt(chapterIndex);
    var chapterTitle = chapters.titles.elementAt(chapterIndex);

    showSideBar(
      context,
      ChapterCommentsPage(
        comicId: context.reader.cid,
        epId: epId,
        source: source,
        comicTitle: context.reader.widget.name,
        chapterTitle: chapterTitle,
      ),
    );
  }

  Widget buildEpChangeButton() {
    final extraWidth = context.padding.left + context.padding.right;
    if (context.reader.widget.chapters == null) return const SizedBox();
    switch (showFloatingButtonValue) {
      case 0:
        return Container(
          width: 58 + extraWidth,
          height: 58,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(
            lastValue == 1
                ? Icons.arrow_forward_ios
                : Icons.arrow_back_ios_outlined,
            size: 24,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        );
      case -1:
      case 1:
        return SizedBox(
          width: 58 + extraWidth,
          height: 58,
          child: Material(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
            elevation: 2,
            child: InkWell(
              onTap: () {
                if (showFloatingButtonValue == 1) {
                  context.reader.toNextChapter();
                } else if (showFloatingButtonValue == -1) {
                  context.reader.toPrevChapter();
                }
                setFloatingButton(0);
              },
              borderRadius: BorderRadius.circular(16),
              child: Center(
                child: Icon(
                  _getArrowIcon(isReversed, showFloatingButtonValue),
                  size: 24,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
        );
    }
    return const SizedBox();
  }

  IconData _getArrowIcon(bool reversed, int value) {
    if (reversed) {
      return value == 1
          ? Icons.arrow_back_ios_outlined
          : Icons.arrow_forward_ios;
    } else {
      return value == 1
          ? Icons.arrow_forward_ios
          : Icons.arrow_back_ios_outlined;
    }
  }

  /// If there is only one image on screen, return it.
  ///
  /// If there are multiple images on screen,
  /// show an overlay to let the user select an image.
  ///
  /// The return value is the index of the selected image.
  Future<int?> selectImage() async {
    var reader = context.reader;
    var imageViewController = context.reader._imageViewController;

    bool needsSelection = false;
    int? singleImageIndex;

    if (imageViewController is _GalleryModeState) {
      var range = imageViewController.getCurrentPageImageRange();
      if (range != null) {
        var (startIndex, endIndex) = range;
        int actualImageCount = endIndex - startIndex;
        if (actualImageCount == 1) {
          needsSelection = false;
          singleImageIndex = startIndex;
        } else {
          needsSelection = true;
        }
      }
    } else if (imageViewController is _ContinuousModeState) {
      needsSelection = false;
      singleImageIndex = reader.page - 1;
    }

    if (!needsSelection && singleImageIndex != null) {
      return singleImageIndex;
    } else {
      var location = await _showSelectImageOverlay();
      if (location == null) {
        return null;
      }
      var imageKey = imageViewController!.getImageKeyByOffset(location);
      if (imageKey == null) {
        return null;
      }
      return reader.images!.indexOf(imageKey);
    }
  }

  Future<(int, Uint8List)?> selectImageToData() async {
    var i = await selectImage();
    if (i == null) {
      return null;
    }
    var imageKey = context.reader.images![i];
    Uint8List data;
    if (imageKey.startsWith("file://")) {
      data = await File(imageKey.substring(7)).readAsBytes();
    } else {
      final cached = await CacheManager().readCache(
        "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
      );
      if (cached == null) return null;
      data = cached;
    }
    return (i, data);
  }

  Future<Offset?> _showSelectImageOverlay() {
    if (_isOpen) {
      openOrClose();
    }

    var completer = Completer<Offset?>();

    var overlay = Overlay.of(context);
    OverlayEntry? entry;
    entry = OverlayEntry(
      builder: (context) {
        return Positioned.fill(
          child: _SelectImageOverlayContent(
            onTap: (offset) {
              completer.complete(offset);
              entry!.remove();
            },
            onDispose: () {
              if (!completer.isCompleted) {
                completer.complete(null);
              }
            },
          ),
        );
      },
    );
    overlay.insert(entry);

    return completer.future;
  }
}

class _BatteryWidget extends StatefulWidget {
  @override
  _BatteryWidgetState createState() => _BatteryWidgetState();
}

class _BatteryWidgetState extends State<_BatteryWidget> {
  late Battery _battery;
  late int _batteryLevel = 100;
  Timer? _timer;
  bool _hasBattery = false;
  BatteryState state = BatteryState.unknown;

  @override
  void initState() {
    super.initState();
    _battery = Battery();
    _checkBatteryAvailability();
  }

  void _checkBatteryAvailability() async {
    try {
      final level = await _battery.batteryLevel;
      final batteryState = await _battery.batteryState;
      if (!mounted) return;
      _batteryLevel = level;
      state = batteryState;
      if (_batteryLevel > 0 && state != BatteryState.unknown) {
        setState(() {
          _hasBattery = true;
        });
        // Battery level changes on a scale of tens of seconds; polling the
        // platform channel every second kept a channel wake-up running for the
        // entire reading session even when nothing changed.
        _timer = Timer.periodic(const Duration(seconds: 30), (timer) {
          if (!mounted) return;
          _battery.batteryLevel.then((level) {
            if (!mounted || _batteryLevel == level) return;
            setState(() {
              _batteryLevel = level;
            });
          }, onError: (Object _) {});
        });
      }
    } catch (_) {
      // ignore
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasBattery) {
      return const SizedBox.shrink();
    }
    return _batteryInfo(_batteryLevel);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _batteryInfo(int batteryLevel) {
    IconData batteryIcon;
    Color batteryColor = context.colorScheme.onSurface;

    if (state == BatteryState.charging) {
      batteryIcon = Icons.battery_charging_full;
    } else if (batteryLevel >= 96) {
      batteryIcon = Icons.battery_full_sharp;
    } else if (batteryLevel >= 84) {
      batteryIcon = Icons.battery_6_bar_sharp;
    } else if (batteryLevel >= 72) {
      batteryIcon = Icons.battery_5_bar_sharp;
    } else if (batteryLevel >= 60) {
      batteryIcon = Icons.battery_4_bar_sharp;
    } else if (batteryLevel >= 48) {
      batteryIcon = Icons.battery_3_bar_sharp;
    } else if (batteryLevel >= 36) {
      batteryIcon = Icons.battery_2_bar_sharp;
    } else if (batteryLevel >= 24) {
      batteryIcon = Icons.battery_1_bar_sharp;
    } else if (batteryLevel >= 12) {
      batteryIcon = Icons.battery_0_bar_sharp;
    } else {
      batteryIcon = Icons.battery_alert_sharp;
      batteryColor = Colors.red;
    }

    return Row(
      children: [
        Icon(
          batteryIcon,
          size: 16,
          color: batteryColor,
          shadows: List.generate(9, (index) {
            if (index == 4) {
              return null;
            }
            double offsetX = (index % 3 - 1) * 0.8;
            double offsetY = ((index / 3).floor() - 1) * 0.8;
            return Shadow(
              color: context.colorScheme.onInverseSurface,
              offset: Offset(offsetX, offsetY),
            );
          }).whereType<Shadow>().toList(),
        ),
        StrokedText('$batteryLevel%'),
      ],
    );
  }
}

class _ClockWidget extends StatefulWidget {
  @override
  _ClockWidgetState createState() => _ClockWidgetState();
}

class _ClockWidgetState extends State<_ClockWidget> {
  late String _currentTime;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _currentTime = _getCurrentTime();
    _scheduleMinuteTick();
  }

  void _scheduleMinuteTick() {
    final now = DateTime.now();
    final untilNextMinute = Duration(
      seconds: 60 - now.second,
      milliseconds: -now.millisecond,
    );
    _timer = Timer(untilNextMinute, () {
      if (!mounted) return;
      final time = _getCurrentTime();
      if (_currentTime != time) {
        setState(() {
          _currentTime = time;
        });
      }
      _scheduleMinuteTick();
    });
  }

  String _getCurrentTime() {
    final now = DateTime.now();
    return "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StrokedText(_currentTime);
  }
}

class _SelectImageOverlayContent extends StatefulWidget {
  const _SelectImageOverlayContent({
    required this.onTap,
    required this.onDispose,
  });

  final void Function(Offset) onTap;

  final void Function() onDispose;

  @override
  State<_SelectImageOverlayContent> createState() =>
      _SelectImageOverlayContentState();
}

class _SelectImageOverlayContentState
    extends State<_SelectImageOverlayContent> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        widget.onTap(details.globalPosition);
      },
      child: Container(
        color: Colors.black.withAlpha(50),
        child: Align(
          alignment: Alignment(0, -0.8),
          child: Container(
            width: 232,
            height: 42,
            decoration: BoxDecoration(
              color: context.colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                const SizedBox(width: 8),
                const Icon(Icons.info_outline),
                const SizedBox(width: 16),
                Text(
                  "Click to select an image".tl,
                  style: TextStyle(
                    fontSize: 16,
                    color: context.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
