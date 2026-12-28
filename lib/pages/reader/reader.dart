library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/comment_widgets.dart';
import 'package:venera/components/custom_slider.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/global_state.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/reader_image.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/read_later.dart';
import 'package:venera/foundation/reader_orientation.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/images.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/clipboard_image.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/image_cache_policy.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/memory.dart';
import 'package:venera/utils/opencc.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/utils/chapter_visibility.dart';
import 'package:venera/utils/chapter_order.dart';
import 'package:venera/utils/chapter_navigation.dart';
import 'package:venera/components/chapter_order_button.dart';
import 'package:venera/utils/reader_appearance.dart';
import 'package:venera/utils/reader_page_layout.dart';
import 'package:venera/utils/reader_spread_geometry.dart';
import 'package:venera/utils/volume.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

part 'scaffold.dart';

part 'images.dart';

part 'waterfall.dart';

part 'gesture.dart';

part 'comic_image.dart';

part 'loading.dart';

part 'chapters.dart';

part 'chapter_comments.dart';

part 'image_dimensions.dart';

part 'image_prefetch.dart';

extension _ReaderContext on BuildContext {
  _ReaderState get reader => findAncestorStateOfType<_ReaderState>()!;

  _ReaderScaffoldState get readerScaffold =>
      findAncestorStateOfType<_ReaderScaffoldState>()!;
}

class Reader extends StatefulWidget {
  const Reader({
    super.key,
    required this.type,
    required this.cid,
    required this.name,
    required this.chapters,
    required this.history,
    this.initialPage,
    this.initialChapter,
    this.initialChapterGroup,
    required this.author,
    required this.tags,
  });

  final ComicType type;

  final String author;

  final List<String> tags;

  final String cid;

  final String name;

  final ComicChapters? chapters;

  final int? initialPage;

  final int? initialChapter;

  final int? initialChapterGroup;

  final History history;

  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader>
    with _ReaderLocation, _ReaderWindow, _VolumeListener, _ImagePerPageHandler {
  @override
  final ValueNotifier<int> pageChangeNotifier = ValueNotifier(0);

  @override
  final ValueNotifier<int> pageAnimationNotifier = ValueNotifier(0);

  @override
  final ValueNotifier<int> chromeChangeNotifier = ValueNotifier(0);

  @override
  final ValueNotifier<int> layoutChangeNotifier = ValueNotifier(0);

  final ValueNotifier<int> whiteRefreshOverlayNotifier = ValueNotifier(0);

  final ValueNotifier<int> autoPageTurnIndicatorNotifier = ValueNotifier(0);

  OverlayEntry? _overlayEntry;

  /// Page turns and animation start/end must not rebuild this overlay entry;
  /// only chapter, mode, and settings changes mark it dirty.
  @override
  void update() {
    if (!mounted) return;
    _checkImagesPerPageChange();
    _overlayEntry?.markNeedsBuild();
  }

  dynamic readerSetting(String key) =>
      appdata.settings.getReaderSetting(cid, type.sourceKey, key);

  bool get waterfallEnabled =>
      mode == ReaderMode.continuousTopToBottom &&
      appdata.settings.getReaderSetting(
            cid,
            type.sourceKey,
            'readerWaterfall',
          ) ==
          true;

  @override
  bool turnPage({required bool forward}) {
    if (isLoading) return false;
    final controller = _imageViewController;
    if (controller is _WaterfallModeState) {
      return controller.scrollWithinPage(forward: forward);
    }
    if (controller is _ContinuousModeState) {
      if (forward && controller.isAtChapterEnd) {
        return !isLastChapterOfGroup && toNextChapter();
      }
      if (!forward && controller.isAtChapterStart) {
        return !isFirstChapterOfGroup && toPrevChapter(toLastPage: true);
      }
      return controller.scrollWithinPage(forward: forward);
    }
    if (forward) {
      return toNextPage() || (!isLastChapterOfGroup && toNextChapter());
    }
    return toPrevPage() ||
        (!isFirstChapterOfGroup && toPrevChapter(toLastPage: true));
  }

  /// The maximum page number for images only (excluding chapter comments page).
  /// This is used for display purposes and history recording.
  @override
  int get maxPage {
    return imageLayout.pageCount;
  }

  bool get canShiftImages =>
      !isLoading &&
      !isPageAnimating &&
      !isOnChapterCommentsPage &&
      imagesPerPage > 1 &&
      images?.isNotEmpty == true;

  Future<void> reloadVisibleImages() async {
    final states = switch (_imageViewController) {
      _GalleryModeState controller => controller.imageStates,
      _ContinuousModeState controller => controller.imageStates,
      _ => <State<ComicImage>>{},
    };
    final box = context.findRenderObject() as RenderBox;
    final viewport = box.localToGlobal(Offset.zero) & box.size;
    for (final state in states.toList()) {
      if (!state.mounted) continue;
      final imageBox = state.context.findRenderObject() as RenderBox;
      if (!viewport.overlaps(
        imageBox.localToGlobal(Offset.zero) & imageBox.size,
      )) {
        continue;
      }
      try {
        await (state as _ComicImageState).reload();
      } catch (error, stack) {
        Log.error('Reload Image', error, stack);
        if (mounted) context.showMessage(message: error.toString());
      }
    }
  }

  bool shiftImage(int delta) {
    if (!canShiftImages) return false;
    final start = imageLayout.range(page).$1;
    final target = (start + delta).clamp(0, images!.length - 1);
    if (target == start) return false;
    final previousOffset = imageGroupingOffset;
    if (start == 0 && delta > 0 && imageLayout.firstPageCount < imagesPerPage) {
      imageGroupingOffset++;
      page = 1;
      update();
      return true;
    }
    imageGroupingOffset = imageLayout.offsetForStart(target);
    if (target == 0 && imageLayout.singleCover) {
      imageGroupingOffset = previousOffset + 1;
    }
    if (twoPageSpread) imageGroupingAnchor = target;
    if (previousOffset == imageGroupingOffset && !twoPageSpread) {
      return toPage(imageLayout.pageForImage(target + 1), animate: false);
    }
    page = imageLayout.pageForImage(target + 1);
    update();
    return true;
  }

  /// Ctrl + arrow: step one image when the screen shows several, otherwise
  /// fall back to a normal page turn so the key keeps advancing the chapter.
  /// A page turn that is still animating is dropped first: its finish callback
  /// compares [_navigationId], so a quick second press steps from the screen
  /// that is visible now instead of doing nothing.
  bool stepImage({required bool forward}) {
    if (imagesPerPage > 1 &&
        !isLoading &&
        !isOnChapterCommentsPage &&
        images?.isNotEmpty == true) {
      if (isPageAnimating) {
        // Stop the landing turn on the controller first: the step below rebuilds
        // the gallery, and a still running animation would otherwise report its
        // page afterwards and undo the step.
        _imageViewController?.toPage(page);
        _navigationId++;
        _animationCount = 0;
        _pendingPage = null;
        pageAnimationNotifier.value++;
      }
      if (shiftImage(forward ? 1 : -1)) return true;
    }
    return turnPage(forward: forward);
  }

  @override
  int get totalPages {
    var pages = maxPage;
    if (_shouldShowChapterCommentsAtEnd) pages++;
    return pages;
  }

  @override
  bool get isOnChapterCommentsPage {
    return _shouldShowChapterCommentsAtEnd && _page > maxPage;
  }

  bool get _shouldShowChapterCommentsAtEnd {
    if (mode != ReaderMode.galleryLeftToRight &&
        mode != ReaderMode.galleryRightToLeft) {
      return false;
    }
    if (widget.chapters == null) return false;
    var source = ComicSource.find(type.sourceKey);
    if (source?.chapterCommentsLoader == null) return false;
    return appdata.settings.getReaderSetting(
              cid,
              type.sourceKey,
              'showChapterComments',
            ) ==
            true &&
        appdata.settings.getReaderSetting(
              cid,
              type.sourceKey,
              'showChapterCommentsAtEnd',
            ) ==
            true;
  }

  @override
  ComicType get type => widget.type;

  @override
  String get cid => widget.cid;

  String get eid => widget.chapters?.ids.elementAtOrNull(chapter - 1) ?? '0';

  @override
  List<String>? images;

  final spreadImageSizes = <int, Size>{};
  final _spreadOverrides = <int, String>{};

  @override
  int spreadLayoutRevision = 0;

  int? _initialSpreadImage;

  String get _spreadSettingsKey => jsonEncode([type.sourceKey, cid, eid]);

  @override
  Set<int> get standaloneSpreadImages {
    final result = <int>{
      for (final entry in spreadImageSizes.entries)
        if (isWideReaderImage(entry.value)) entry.key,
    };
    for (final entry in _spreadOverrides.entries) {
      if (entry.value == 'spread') result.add(entry.key);
      if (entry.value == 'page') result.remove(entry.key);
    }
    return result;
  }

  @override
  Set<int> get joinedSpreadPairs => {
    for (final entry in _spreadOverrides.entries)
      if (entry.value == 'pair') entry.key,
  };

  @visibleForTesting
  Set<String> get debugPrefetchDecodeKeys {
    final controller = _imageViewController;
    if (controller is _ContinuousModeState) {
      return {
        ...controller._pagePrefetcher._completedDecodes,
        ...controller._pagePrefetcher.scheduler.scheduledDecodeKeys,
      };
    }
    if (controller is _GalleryModeState) {
      return {
        ...controller._pagePrefetcher._completedDecodes,
        ...controller._pagePrefetcher.scheduler.scheduledDecodeKeys,
      };
    }
    return const {};
  }

  /// Called once for a freshly loaded chapter, before constructing its gallery.
  void prepareSpreadLayout() {
    spreadImageSizes.clear();
    _spreadOverrides.clear();
    final saved = appdata.settings['readerSpreadOverrides'];
    final chapterSettings = saved is Map ? saved[_spreadSettingsKey] : null;
    if (chapterSettings is Map) {
      for (final entry in chapterSettings.entries) {
        final index = int.tryParse(entry.key.toString());
        final kind = entry.value;
        if (index != null &&
            index >= 0 &&
            index < images!.length &&
            (kind == 'pair' || kind == 'spread' || kind == 'page')) {
          _spreadOverrides[index] = kind as String;
        }
      }
    }
    spreadLayoutRevision++;
    _page = imageLayout.pageForImage(_initialSpreadImage ?? 1);
    _initialSpreadImage = null;
  }

  bool applySpreadImageSizes(Map<int, Size> sizes) {
    final oldStandalone = standaloneSpreadImages;
    final wasComments = isOnChapterCommentsPage;
    final image = imageLayout.range(page).$1 + 1;
    spreadImageSizes.addAll(sizes);
    final standaloneChanged = !setEquals(oldStandalone, standaloneSpreadImages);
    if (standaloneChanged) {
      spreadLayoutRevision++;
      _page = wasComments ? maxPage + 1 : imageLayout.pageForImage(image);
    }
    layoutChangeNotifier.value++;
    return standaloneChanged;
  }

  void setSpreadOverride(String? kind, {int? imageIndex}) {
    if (!twoPageSpread || !canShiftImages) return;
    final (start, end) = imageLayout.range(page);
    if (kind == 'pair' && end - start != 2) return;
    final target = imageIndex ?? start;
    if (target < start || target >= end) return;
    if (kind != null && kind != 'pair' && kind != 'page' && kind != 'spread') {
      return;
    }
    if (kind == null) {
      for (var index = start; index < end; index++) {
        _spreadOverrides.remove(index);
      }
    } else {
      _spreadOverrides.remove(target);
      if (_spreadOverrides[target - 1] == 'pair') {
        _spreadOverrides.remove(target - 1);
      }
    }
    if (kind == 'pair') {
      if (_spreadOverrides[start - 1] == 'pair') {
        _spreadOverrides.remove(start - 1);
      }
      _spreadOverrides.remove(start + 1);
    }
    if (kind != null) _spreadOverrides[kind == 'pair' ? start : target] = kind;
    final saved = appdata.settings['readerSpreadOverrides'];
    final all = saved is Map
        ? Map<String, dynamic>.from(saved)
        : <String, dynamic>{};
    if (_spreadOverrides.isEmpty) {
      all.remove(_spreadSettingsKey);
    } else {
      all[_spreadSettingsKey] = {
        for (final entry in _spreadOverrides.entries)
          entry.key.toString(): entry.value,
      };
    }
    appdata.settings['readerSpreadOverrides'] = all;
    unawaited(appdata.saveData());
    spreadLayoutRevision++;
    _page = imageLayout.pageForImage(start + 1);
    updateHistory();
    update();
  }

  @override
  late ReaderMode mode;

  @override
  bool get isPortrait =>
      MediaQuery.orientationOf(context) == Orientation.portrait;

  History? history;

  @override
  bool isLoading = false;

  bool _showWhiteRefreshOverlay = false;
  Timer? _whiteRefreshOverlayTimer;
  bool _whiteRefreshOverlayReady = false;
  bool _isScrubbingSlider = false;

  void _setScrubbing(bool scrubbing) {
    if (_isScrubbingSlider == scrubbing) return;
    _isScrubbingSlider = scrubbing;
    final controller = _imageViewController;
    if (controller is _GalleryModeState) {
      scrubbing
          ? controller._pagePrefetcher.suspend()
          : controller._pagePrefetcher.resume();
    } else if (controller is _ContinuousModeState) {
      scrubbing
          ? controller._pagePrefetcher.suspend()
          : controller._pagePrefetcher.resume();
    }
  }

  bool _markedComplete = false;
  bool _autoPageTurnIndicatorVisible = false;
  Timer? _autoPageTurnIndicatorTimer;

  var focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    mode = ReaderMode.fromKey(
      appdata.settings.getReaderSetting(cid, type.sourceKey, 'readerMode'),
    );
    page = widget.initialPage ?? 1;
    if (page < 1) {
      page = 1;
    }
    chapter = widget.initialChapter ?? 1;
    if (chapter < 1) {
      chapter = 1;
    }
    if (widget.initialChapterGroup != null) {
      for (int i = 0; i < (widget.initialChapterGroup! - 1); i++) {
        chapter += widget.chapters!.getGroupByIndex(i).length;
      }
    }
    if (widget.initialPage != null) {
      page = widget.initialPage!;
      if (page < 1) {
        page = 1;
      }
    }
    history = widget.history;
    _initialSpreadImage = widget.initialPage ?? 1;
    if (!appdata.settings.getReaderSetting(
      cid,
      type.sourceKey,
      'showSystemStatusBar',
    )) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    }
    if (appdata.settings.getReaderSetting(
      cid,
      type.sourceKey,
      'enableTurnPageByVolumeKey',
    )) {
      handleVolumeEvent();
    }
    setImageCacheSize();
    Future.delayed(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      final favorites = LocalFavoritesManager();
      if (favorites.isExist(cid, type)) {
        favorites.onRead(cid, type);
      }
    });
  }

  bool _isInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isInitialized) {
      initImagesPerPage(widget.initialPage ?? 1);
      _isInitialized = true;
    } else {
      _checkImagesPerPageChange();
    }
    initReaderWindow();
    if (!_whiteRefreshOverlayReady) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _whiteRefreshOverlayReady = true;
      });
    }
  }

  void setImageCacheSize() {
    var availableRAM = getFreePhysicalMemorySize();
    if (availableRAM == null) return;
    final maxImageCacheSize = readerImageCacheSessionLimit(
      PaintingBinding.instance.imageCache.maximumSizeBytes,
      availableRAM,
    );
    Log.info(
      "Reader",
      "Detect available RAM: $availableRAM, set image cache size to $maxImageCacheSize",
    );
    PaintingBinding.instance.imageCache.maximumSizeBytes = maxImageCacheSize;
  }

  @override
  void dispose() {
    if (isFullscreen) {
      fullscreen();
    }
    autoPageTurningTimer?.cancel();
    autoPageTurningTimer = null;
    _autoPageTurnIndicatorTimer?.cancel();
    _autoPageTurnIndicatorTimer = null;
    _whiteRefreshOverlayTimer?.cancel();
    _whiteRefreshOverlayTimer = null;
    if (_updateHistoryTimer?.isActive ?? false) {
      _updateHistoryTimer!.cancel();
      _updateHistoryTimer = null;
      if (history != null) {
        HistoryManager().addHistoryAsync(history!);
      }
    }
    focusNode.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    stopVolumeEvent();
    Future.microtask(() {
      DataSync().onDataChanged();
    });
    disposeReaderWindow();
    pageChangeNotifier.dispose();
    pageAnimationNotifier.dispose();
    chromeChangeNotifier.dispose();
    layoutChangeNotifier.dispose();
    whiteRefreshOverlayNotifier.dispose();
    autoPageTurnIndicatorNotifier.dispose();
    super.dispose();
  }

  void _markReadLaterComplete() {
    if (_markedComplete ||
        appdata.settings.getReaderSetting(
              cid,
              type.sourceKey,
              'removeReadLaterOnComplete',
            ) !=
            true ||
        isOnChapterCommentsPage ||
        images == null ||
        images!.isEmpty ||
        page < maxPage ||
        chapter != chapterSequence.lastChapter(widget.chapters)) {
      return;
    }
    _markedComplete = true;
    ReadLaterManager().remove(cid, type);
  }

  @override
  Widget build(BuildContext context) {
    _checkImagesPerPageChange();
    _overlayEntry ??= OverlayEntry(builder: _buildReaderOverlay);
    return KeyboardListener(
      focusNode: focusNode,
      autofocus: true,
      onKeyEvent: onKeyEvent,
      child: Overlay(initialEntries: [_overlayEntry!]),
    );
  }

  Widget _buildReaderOverlay(BuildContext context) {
    return Stack(
      children: [
        _ReaderScaffold(
          child: _ReaderGestureDetector(
            child: _ReaderImages(
              key: Key(
                waterfallEnabled
                    ? 'waterfall-$_chapterSession'
                    : chapter.toString(),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<int>(
              valueListenable: whiteRefreshOverlayNotifier,
              builder: (context, _, _) => AnimatedOpacity(
                opacity: _showWhiteRefreshOverlay ? 1 : 0,
                duration: const Duration(milliseconds: 40),
                curve: Curves.linear,
                child: const ColoredBox(color: Colors.white),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: ValueListenableBuilder<int>(
                valueListenable: autoPageTurnIndicatorNotifier,
                builder: (context, _, _) => AnimatedOpacity(
                  key: const ValueKey('auto-page-turn-indicator'),
                  opacity: _autoPageTurnIndicatorVisible ? 1 : 0,
                  duration: AppMotion.micro(context),
                  curve: AppMotion.microCurve,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      autoPageTurningTimer == null
                          ? Icons.play_arrow
                          : Icons.pause,
                      size: 40,
                      color: Colors.white,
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

  void onKeyEvent(KeyEvent event) {
    if (isTextInputFocused()) return;
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.space) {
      toggleAutoPageTurning();
      return;
    }
    if (event.logicalKey == LogicalKeyboardKey.f12 && event is KeyUpEvent) {
      fullscreen();
    }
    _imageViewController?.handleKeyEvent(event);
  }

  void toggleAutoPageTurning() {
    autoPageTurning(cid, type);
    _autoPageTurnIndicatorTimer?.cancel();
    _autoPageTurnIndicatorVisible = true;
    autoPageTurnIndicatorNotifier.value++;
    chromeChangeNotifier.value++;
    _autoPageTurnIndicatorTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      _autoPageTurnIndicatorVisible = false;
      autoPageTurnIndicatorNotifier.value++;
    });
  }

  @override
  int get maxChapter => widget.chapters?.length ?? 1;

  @override
  void onPageChanged() {
    if (_autoPageTurnTarget != page) {
      _autoPageTurnTarget = null;
      _restartAutoPageTurning();
    }
    flashWhiteScreenOnPageTurn();
    updateHistory();
    _markReadLaterComplete();
  }

  void flashWhiteScreenOnPageTurn() {
    if (!_whiteRefreshOverlayReady || _isScrubbingSlider) {
      return;
    }
    if (mode.isContinuous) {
      return;
    }
    if (appdata.settings.getReaderSetting(
          cid,
          type.sourceKey,
          'flashWhiteScreenOnPageTurn',
        ) !=
        true) {
      return;
    }
    _whiteRefreshOverlayTimer?.cancel();
    if (!_showWhiteRefreshOverlay) {
      _showWhiteRefreshOverlay = true;
      whiteRefreshOverlayNotifier.value++;
    }
    _whiteRefreshOverlayTimer = Timer(const Duration(milliseconds: 90), () {
      if (!mounted) {
        return;
      }
      _showWhiteRefreshOverlay = false;
      whiteRefreshOverlayNotifier.value++;
    });
  }

  /// Prevent multiple history updates in a short time.
  /// `HistoryManager().addHistoryAsync` is a high-cost operation because it creates a new isolate.
  Timer? _updateHistoryTimer;

  void updateHistory() {
    if (history != null) {
      if (page >= maxPage) {
        history!.page = images?.length ?? 1;
      } else {
        history!.page = imageLayout.range(page).$1 + 1;
      }
      history!.maxPage = images?.length ?? 1;
      if (widget.chapters?.isGrouped ?? false) {
        int g = 0;
        int c = chapter;
        while (c > widget.chapters!.getGroupByIndex(g).length) {
          c -= widget.chapters!.getGroupByIndex(g).length;
          g++;
        }
        history!.readEpisode.add('${g + 1}-$c');
        history!.ep = c;
        history!.group = g + 1;
      } else {
        history!.readEpisode.add(chapter.toString());
        history!.ep = chapter;
      }
      history!.time = DateTime.now();
      _updateHistoryTimer?.cancel();
      _updateHistoryTimer = Timer(const Duration(seconds: 1), () {
        HistoryManager().addHistoryAsync(history!);
        _updateHistoryTimer = null;
      });
    }
  }

  ChapterOrder get chapterOrder => ChapterOrder.forComic(cid, type.sourceKey);

  ChapterNavigation? _chapterNavigation;
  int? _chapterNavigationIndex;

  ChapterReadingOrder get chapterReadingOrder =>
      ChapterReadingOrder.forComic(cid, type.sourceKey);

  String get _chapterGroupKey {
    final chapters = widget.chapters;
    final first = chapters == null
        ? 1
        : ChapterNavigation.groupRange(chapters, chapter).$1;
    return '$cid@${type.sourceKey}@$first';
  }

  ChapterSequence get chapterSequence {
    final order = chapterReadingOrder;
    final learned = appdata.settings['detectedChapterReadingOrder'];
    return ChapterSequence(
      descending:
          order == ChapterReadingOrder.reverse ||
          order == ChapterReadingOrder.automatic &&
              learned is Map &&
              learned[_chapterGroupKey] == true,
    );
  }

  void resolveChapterNavigation() {
    _chapterNavigationIndex = chapter;
    _chapterNavigation = ChapterNavigation.fromCache(widget.chapters, chapter);
    final descending = _chapterNavigation?.descendingFrom(chapter);
    if (descending == null) return;
    final saved = appdata.settings['detectedChapterReadingOrder'];
    if (saved is Map && saved[_chapterGroupKey] == descending) return;
    appdata.settings['detectedChapterReadingOrder'] = <String, dynamic>{
      if (saved is Map) ...Map<String, dynamic>.from(saved),
      _chapterGroupKey: descending,
    };
    appdata.saveData();
  }

  int? adjacentChapter({required bool forward}) {
    if (chapterReadingOrder == ChapterReadingOrder.automatic &&
        _chapterNavigationIndex == chapter &&
        _chapterNavigation != null) {
      return forward ? _chapterNavigation!.next : _chapterNavigation!.previous;
    }
    return chapterSequence.adjacent(widget.chapters, chapter, forward: forward);
  }

  bool get isFirstChapterOfGroup => adjacentChapter(forward: false) == null;
  bool get isLastChapterOfGroup => adjacentChapter(forward: true) == null;

  @override
  bool toNextChapter() {
    final target = adjacentChapter(forward: true);
    return target != null && toChapter(target);
  }

  @override
  bool toPrevChapter({bool toLastPage = false}) {
    final target = adjacentChapter(forward: false);
    return target != null && toChapter(target, toLastPage: toLastPage);
  }

  Size get size {
    var renderBox = context.findRenderObject() as RenderBox;
    return renderBox.size;
  }
}

abstract mixin class _ImagePerPageHandler {
  int imageGroupingOffset = 0;
  int? imageGroupingAnchor;

  Set<int> get standaloneSpreadImages;
  Set<int> get joinedSpreadPairs;
  int get spreadLayoutRevision;

  void resetImageGrouping() {
    imageGroupingOffset = 0;
    imageGroupingAnchor = null;
  }

  Object? _imageLayoutKey;
  ReaderPageLayout? _cachedImageLayout;

  ReaderPageLayout _layoutFor(int count, bool cover, bool spread) =>
      ReaderPageLayout(
        imageCount: images?.length ?? 0,
        imagesPerPage: count,
        singleCover: cover,
        offset: imageGroupingOffset,
        standaloneImages: spread ? standaloneSpreadImages : const {},
        joinedPairs: spread ? joinedSpreadPairs : const {},
        anchor: spread ? imageGroupingAnchor : null,
      );

  ReaderPageLayout get imageLayout {
    final key = (
      images,
      imagesPerPage,
      showSingleImageOnFirstPage(),
      imageGroupingOffset,
      imageGroupingAnchor,
      twoPageSpread,
      spreadLayoutRevision,
    );
    if (key != _imageLayoutKey) {
      _imageLayoutKey = key;
      _cachedImageLayout = _layoutFor(
        imagesPerPage,
        showSingleImageOnFirstPage(),
        twoPageSpread,
      );
    }
    return _cachedImageLayout!;
  }

  late int _lastImagesPerPage;

  late bool _lastOrientation;

  late bool _lastSingleImageOnFirstPage;
  late bool _lastTwoPageSpread;

  bool _wasOnCommentsPage = false;

  bool get isPortrait;

  int get page;

  set page(int value);

  ReaderMode get mode;

  String get cid;

  ComicType get type;

  bool get isOnChapterCommentsPage;

  int get maxPage;

  List<String>? get images;

  void initImagesPerPage(int initialPage) {
    _lastImagesPerPage = imagesPerPage;
    _lastSingleImageOnFirstPage = showSingleImageOnFirstPage();
    _lastTwoPageSpread = twoPageSpread;
    _lastOrientation = isPortrait;
    _wasOnCommentsPage = false;
    if (imagesPerPage != 1) {
      if (showSingleImageOnFirstPage()) {
        page = ((initialPage - 1) / imagesPerPage).ceil() + 1;
      } else {
        page = (initialPage / imagesPerPage).ceil();
      }
    }
  }

  bool showSingleImageOnFirstPage() => appdata.settings.getReaderSetting(
    cid,
    type.sourceKey,
    'showSingleImageOnFirstPage',
  );

  bool get twoPageSpread =>
      (mode == ReaderMode.galleryLeftToRight ||
          mode == ReaderMode.galleryRightToLeft) &&
      appdata.settings.getReaderSetting(
            cid,
            type.sourceKey,
            'readerTwoPageSpread',
          ) ==
          true;

  int get imagesPerPage {
    if (mode.isContinuous) return 1;
    if (twoPageSpread) return 2;
    if (isPortrait) {
      return appdata.settings.getReaderSetting(
            cid,
            type.sourceKey,
            'readerScreenPicNumberForPortrait',
          ) ??
          1;
    } else {
      return appdata.settings.getReaderSetting(
            cid,
            type.sourceKey,
            'readerScreenPicNumberForLandscape',
          ) ??
          1;
    }
  }

  int _calcMaxPage(int imagesPerPageValue, bool singleImageOnFirstPage) {
    return _layoutFor(
      imagesPerPageValue,
      singleImageOnFirstPage,
      _lastTwoPageSpread,
    ).pageCount;
  }

  void _checkImagesPerPageChange() {
    int currentImagesPerPage = imagesPerPage;
    bool currentOrientation = isPortrait;

    if (_lastImagesPerPage != currentImagesPerPage ||
        _lastTwoPageSpread != twoPageSpread ||
        _lastOrientation != currentOrientation ||
        _lastSingleImageOnFirstPage != showSingleImageOnFirstPage()) {
      // Calculate old maxPage using old imagesPerPage to correctly determine
      // if we were on the comments page before the orientation change
      int oldMaxPage = _calcMaxPage(
        _lastImagesPerPage,
        _lastSingleImageOnFirstPage,
      );
      _wasOnCommentsPage = page > oldMaxPage;

      _adjustPageForImagesPerPageChange(
        _lastImagesPerPage,
        currentImagesPerPage,
      );
      _lastImagesPerPage = currentImagesPerPage;
      _lastOrientation = currentOrientation;
      _lastSingleImageOnFirstPage = showSingleImageOnFirstPage();
      _lastTwoPageSpread = twoPageSpread;
    }
  }

  void _adjustPageForImagesPerPageChange(
    int oldImagesPerPage,
    int newImagesPerPage,
  ) {
    final previousImageIndex =
        _layoutFor(
          oldImagesPerPage,
          _lastSingleImageOnFirstPage,
          _lastTwoPageSpread,
        ).range(page).$1 +
        1;
    if (oldImagesPerPage != newImagesPerPage ||
        _lastTwoPageSpread != twoPageSpread ||
        _lastSingleImageOnFirstPage != showSingleImageOnFirstPage()) {
      resetImageGrouping();
    }
    int newPage = imageLayout.pageForImage(previousImageIndex);

    newPage = newPage.clamp(1, maxPage);

    if (_wasOnCommentsPage) {
      page = maxPage + 1;
    } else {
      page = newPage;
    }
  }
}

abstract mixin class _VolumeListener {
  bool turnPage({required bool forward});

  VolumeListener? volumeListener;

  void onDown() {
    turnPage(forward: true);
  }

  void onUp() {
    turnPage(forward: false);
  }

  void handleVolumeEvent() {
    if (!App.isAndroid) {
      return;
    }
    if (volumeListener != null) {
      volumeListener?.cancel();
    }
    volumeListener = VolumeListener(onDown: onDown, onUp: onUp)..listen();
  }

  void stopVolumeEvent() {
    if (volumeListener != null) {
      volumeListener?.cancel();
      volumeListener = null;
    }
  }
}

abstract mixin class _ReaderLocation {
  void resetImageGrouping();
  int _page = 1;
  int? _pendingPage;

  bool _jumpToLastPageOnLoad = false;
  bool _alignContinuousChapterEnd = false;

  int get page => _page;

  set page(int value) {
    _page = value;
    onPageChanged();
  }

  int chapter = 1;
  int _chapterSession = 0;

  int get maxPage;

  int get totalPages;

  int get maxChapter;

  bool get isLoading;

  String get cid;

  ComicType get type;

  void update();

  ValueNotifier<int> get pageChangeNotifier;

  ValueNotifier<int> get pageAnimationNotifier;

  ValueNotifier<int> get chromeChangeNotifier;

  ValueNotifier<int> get layoutChangeNotifier;

  bool enablePageAnimation(String cid, ComicType type) => appdata.settings
      .getReaderSetting(cid, type.sourceKey, 'enablePageAnimation');

  _ImageViewController? _imageViewController;

  void onPageChanged();

  void setPage(int page) {
    if (_animationCount > 0 && _pendingPage != null && page != _pendingPage) {
      return;
    }
    this.page = page;
  }

  bool _validatePage(int page) {
    return page >= 1 && page <= totalPages;
  }

  bool toNextPage() {
    return toPage((_pendingPage ?? page) + 1);
  }

  bool toPrevPage() {
    return toPage((_pendingPage ?? page) - 1);
  }

  int _animationCount = 0;
  int _navigationId = 0;

  bool toPage(int page, {bool animate = true}) {
    if (_validatePage(page)) {
      if (page == (_pendingPage ?? this.page) &&
          page != 1 &&
          page != totalPages) {
        return false;
      }
      final navigationId = ++_navigationId;
      // Interrupt an earlier transition with a jump instead of overlapping it.
      final hasAnimation =
          animate && _animationCount == 0 && enablePageAnimation(cid, type);
      if (hasAnimation) {
        _pendingPage = page;
        _animationCount = 1;
        pageAnimationNotifier.value++;
        void finishAnimation() {
          if (navigationId != _navigationId) return;
          _animationCount = 0;
          _pendingPage = null;
          pageAnimationNotifier.value++;
        }

        _imageViewController!
            .animateToPage(page)
            .then(
              (_) {
                finishAnimation();
              },
              onError: (Object error, StackTrace stack) {
                finishAnimation();
                Log.error('Reader navigation', error, stack);
              },
            );
      } else {
        _animationCount = 0;
        _pendingPage = null;
        this.page = page;
        pageChangeNotifier.value++;
        pageAnimationNotifier.value++;
        _imageViewController!.toPage(page);
      }
      return true;
    }
    return false;
  }

  bool get isPageAnimating => _animationCount > 0;

  bool _validateChapter(int chapter) {
    return chapter >= 1 && chapter <= maxChapter;
  }

  bool toNextChapter() {
    return toChapter(chapter + 1);
  }

  bool toPrevChapter({bool toLastPage = false}) {
    return toChapter(chapter - 1, toLastPage: toLastPage);
  }

  bool toChapter(int c, {bool toLastPage = false}) {
    if (_validateChapter(c) && !isLoading) {
      _chapterSession++;
      chapter = c;
      resetImageGrouping();
      page = 1;
      _jumpToLastPageOnLoad = toLastPage;
      update();
      return true;
    }
    return false;
  }

  Timer? autoPageTurningTimer;
  // A programmatic page assignment and the page view callback may both report
  // the same landing page, so keep the target until a different page is seen.
  int? _autoPageTurnTarget;

  void autoPageTurning(String cid, ComicType type) {
    if (autoPageTurningTimer != null) {
      autoPageTurningTimer!.cancel();
      autoPageTurningTimer = null;
      _autoPageTurnTarget = null;
    } else {
      _startAutoPageTurning();
    }
  }

  void _startAutoPageTurning() {
    autoPageTurningTimer?.cancel();
    int interval = appdata.settings.getReaderSetting(
      cid,
      type.sourceKey,
      'autoPageTurningInterval',
    );
    autoPageTurningTimer = Timer.periodic(Duration(seconds: interval), (_) {
      if (page == maxPage) {
        autoPageTurningTimer!.cancel();
        autoPageTurningTimer = null;
        chromeChangeNotifier.value++;
      }
      _autoPageTurnTarget = (_pendingPage ?? page) + 1;
      if (!toNextPage() || autoPageTurningTimer == null) {
        _autoPageTurnTarget = null;
      }
    });
  }

  void _restartAutoPageTurning() {
    if (autoPageTurningTimer == null) return;
    _startAutoPageTurning();
  }
}

/// True when a focused text input, such as a chapter comment field, owns the
/// keyboard. Reader shortcuts must stay dormant while the user is typing.
bool isTextInputFocused() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context != null &&
      context.findAncestorWidgetOfExactType<EditableText>() != null;
}

mixin class _ReaderWindow {
  bool isFullscreen = false;

  late WindowFrameController windowFrame;

  bool _isInit = false;

  void initReaderWindow() {
    if (!App.isDesktop || _isInit) return;
    windowFrame = WindowFrame.of(App.rootContext);
    windowFrame.addCloseListener(onWindowClose);
    _isInit = true;
  }

  void fullscreen() {
    if (!App.isDesktop) return;
    var window = currentWindow;
    if (window == null) return;
    // Hiding the window around the switch exposes an unpainted surface until
    // the next Flutter frame, which flashes white when leaving fullscreen; the
    // native fullscreen transition already restores placement and repaints.
    window.isFullScreen = !isFullscreen;
    isFullscreen = !isFullscreen;
    WindowFrame.of(App.rootContext).setWindowFrame(!isFullscreen);
  }

  bool onWindowClose() {
    if (Navigator.of(App.rootContext).canPop()) {
      Navigator.of(App.rootContext).pop();
      return false;
    } else {
      return true;
    }
  }

  void disposeReaderWindow() {
    if (!App.isDesktop) return;
    windowFrame.removeCloseListener(onWindowClose);
  }
}

enum ReaderMode {
  galleryLeftToRight('galleryLeftToRight'),
  galleryRightToLeft('galleryRightToLeft'),
  galleryTopToBottom('galleryTopToBottom'),
  continuousTopToBottom('continuousTopToBottom'),
  continuousLeftToRight('continuousLeftToRight'),
  continuousRightToLeft('continuousRightToLeft');

  final String key;

  bool get isGallery => key.startsWith('gallery');

  bool get isContinuous => key.startsWith('continuous');

  const ReaderMode(this.key);

  static ReaderMode fromKey(String key) {
    for (var mode in values) {
      if (mode.key == key) {
        return mode;
      }
    }
    return galleryLeftToRight;
  }
}

abstract interface class _ImageViewController {
  void toPage(int page);

  Future<void> animateToPage(int page);

  void handleDoubleTap(Offset location);

  void handleLongPressDown(Offset location);

  void handleLongPressUp(Offset location);

  void handleKeyEvent(KeyEvent event);

  bool handleOnTap(Offset location);

  Future<Uint8List?> getImageByOffset(Offset offset);

  String? getImageKeyByOffset(Offset offset);
}
