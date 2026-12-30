import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/image_favorites_provider.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/image_favorites_page/type.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/utils/reader_appearance.dart';

part "image_favorites_item.dart";

part "image_favorites_photo_view.dart";

class ImageFavoritesPage extends StatefulWidget {
  const ImageFavoritesPage({super.key, this.initialKeyword});

  final String? initialKeyword;

  static const searchDebounce = Duration(milliseconds: 200);

  @override
  State<ImageFavoritesPage> createState() => _ImageFavoritesPageState();
}

Key imageFavoritesItemKey(ImageFavoritesComic comic) =>
    ValueKey('${comic.sourceKey}\u0000${comic.id}');

class _ImageFavoritesSelection {
  final _selected = <ImageFavorite>{};
  final _notifiers = <ImageFavorite, ValueNotifier<bool>>{};
  final selectedCount = ValueNotifier<int>(0);

  bool get isEmpty => _selected.isEmpty;

  Iterable<ImageFavorite> get selected => _selected;

  ValueListenable<bool> listenableOf(ImageFavorite image) {
    return _notifiers.putIfAbsent(
      image,
      () => ValueNotifier<bool>(_selected.contains(image)),
    );
  }

  void toggle(ImageFavorite image) {
    final selected = !_selected.contains(image);
    if (selected) {
      _selected.add(image);
    } else {
      _selected.remove(image);
    }
    _notifiers[image]?.value = selected;
    selectedCount.value = _selected.length;
  }

  void selectAll(Iterable<ImageFavorite> images) {
    for (final image in images) {
      if (_selected.add(image)) {
        _notifiers[image]?.value = true;
      }
    }
    selectedCount.value = _selected.length;
  }

  void clear() {
    if (_selected.isEmpty) return;
    for (final image in _selected) {
      _notifiers[image]?.value = false;
    }
    _selected.clear();
    selectedCount.value = 0;
  }

  void dispose() {
    for (final notifier in _notifiers.values) {
      notifier.dispose();
    }
    _notifiers.clear();
    selectedCount.dispose();
  }
}

class _ImageFavoritesPageState extends State<ImageFavoritesPage> {
  late ImageFavoriteSortType sortType;
  late TimeRange timeFilterSelect;
  late int numFilterSelect;

  List<ImageFavoritesComic> comics = [];

  List<ImageFavoritesComic> _sourceComics = [];

  Timer? _searchDebounceTimer;

  TextRange _lastComposing = TextRange.empty;

  late final controller = SearchBarController(
    currentText: widget.initialKeyword ?? "",
  );

  String get keyword => controller.text;

  bool searchMode = false;

  bool multiSelectMode = false;

  final selection = _ImageFavoritesSelection();

  void update() {
    if (mounted) {
      setState(() {});
    }
  }

  void _cancelSearchDebounce() {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
  }

  void _loadComics() {
    final manager = ImageFavoriteManager();
    _sourceComics = searchMode ? manager.search(keyword) : manager.getAll();
    _applySortAndFilter();
  }

  void updateImageFavorites() {
    _cancelSearchDebounce();
    _loadComics();
    update();
  }

  void sortImageFavorites() {
    _applySortAndFilter();
    update();
  }

  void _applySortAndFilter() {
    comics = _sourceComics.where((ele) {
      bool isFilter = true;
      if (timeFilterSelect != TimeRange.all) {
        isFilter = timeFilterSelect.contains(ele.time);
      }
      if (numFilterSelect != numFilterList[0]) {
        isFilter = ele.images.length > numFilterSelect;
      }
      return isFilter;
    }).toList();
    switch (sortType) {
      case ImageFavoriteSortType.title:
        comics.sort((a, b) => a.title.compareTo(b.title));
      case ImageFavoriteSortType.timeAsc:
        comics.sort((a, b) => a.time.compareTo(b.time));
      case ImageFavoriteSortType.timeDesc:
        comics.sort((a, b) => b.time.compareTo(a.time));
      case ImageFavoriteSortType.maxFavorites:
        comics.sort((a, b) => b.images.length.compareTo(a.images.length));
      case ImageFavoriteSortType.favoritesCompareComicPages:
        comics.sort((a, b) {
          double tempA = a.images.length / a.maxPageFromEp;
          double tempB = b.images.length / b.maxPageFromEp;
          return tempB.compareTo(tempA);
        });
    }
  }

  void _onSearchChanged(String value) {
    _scheduleSearch();
  }

  void _scheduleSearch() {
    _cancelSearchDebounce();
    if (controller.value.composing.isValid) {
      return;
    }
    _searchDebounceTimer = Timer(ImageFavoritesPage.searchDebounce, () {
      _searchDebounceTimer = null;
      if (!mounted || !searchMode) return;
      updateImageFavorites();
    });
  }

  void _onControllerChanged() {
    final composing = controller.value.composing;
    final wasComposing = _lastComposing.isValid;
    _lastComposing = composing;
    if (searchMode && wasComposing && !composing.isValid) {
      _scheduleSearch();
    }
  }

  @override
  void initState() {
    if (widget.initialKeyword != null) {
      searchMode = true;
    }
    sortType =
        ImageFavoriteSortType.values.firstWhereOrNull(
          (e) => e.value == appdata.implicitData["image_favorites_sort"],
        ) ??
        ImageFavoriteSortType.title;
    timeFilterSelect = TimeRange.fromString(
      appdata.implicitData["image_favorites_time_filter"],
    );
    numFilterSelect =
        appdata.implicitData["image_favorites_number_filter"] ??
        numFilterList[0];
    _lastComposing = controller.value.composing;
    controller.addListener(_onControllerChanged);
    _loadComics();
    ImageFavoriteManager().addListener(updateImageFavorites);
    super.initState();
  }

  @override
  void dispose() {
    _cancelSearchDebounce();
    ImageFavoriteManager().removeListener(updateImageFavorites);
    controller.removeListener(_onControllerChanged);
    controller.dispose();
    scrollController.dispose();
    selection.dispose();
    super.dispose();
  }

  void _exitMultiSelect() {
    selection.clear();
    setState(() {
      multiSelectMode = false;
    });
  }

  Widget buildMultiSelectMenu() {
    return MenuButton(
      entries: [
        MenuEntry(
          icon: Icons.delete_outline,
          text: "Delete".tl,
          onClick: () {
            ImageFavoriteManager().deleteImageFavorite(selection.selected);
            _exitMultiSelect();
          },
        ),
      ],
    );
  }

  var scrollController = ScrollController();

  void selectAll() {
    selection.selectAll([for (final comic in comics) ...comic.images]);
  }

  void deSelect() {
    selection.clear();
  }

  void addSelected(ImageFavorite i) {
    selection.toggle(i);
    final shouldMultiSelect = !selection.isEmpty;
    if (multiSelectMode != shouldMultiSelect) {
      setState(() {
        multiSelectMode = shouldMultiSelect;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> selectActions = [
      IconButton(
        icon: const Icon(Icons.select_all),
        tooltip: "Select All".tl,
        onPressed: selectAll,
      ),
      IconButton(
        icon: const Icon(Icons.deselect),
        tooltip: "Deselect".tl,
        onPressed: deSelect,
      ),
      buildMultiSelectMenu(),
    ];

    Map<Key, int>? indexByKey;
    var scrollWidget = SmoothCustomScrollView(
      controller: scrollController,
      slivers: [
        if (!searchMode && !multiSelectMode)
          SliverAppbar(
            title: Text("Image Favorites".tl),
            actions: [
              Tooltip(
                message: "Search".tl,
                child: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: () {
                    setState(() {
                      searchMode = true;
                    });
                  },
                ),
              ),
              Tooltip(
                message: "Sort".tl,
                child: IconButton(
                  isSelected:
                      timeFilterSelect != TimeRange.all ||
                      numFilterSelect != numFilterList[0],
                  icon: const Icon(Icons.sort_rounded),
                  onPressed: sort,
                ),
              ),
              Tooltip(
                message: multiSelectMode
                    ? "Exit Multi-Select".tl
                    : "Multi-Select".tl,
                child: IconButton(
                  icon: const Icon(Icons.checklist),
                  onPressed: () {
                    setState(() {
                      multiSelectMode = !multiSelectMode;
                    });
                  },
                ),
              ),
            ],
          )
        else if (multiSelectMode)
          SliverAppbar(
            leading: Tooltip(
              message: "Cancel".tl,
              child: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _exitMultiSelect,
              ),
            ),
            title: ValueListenableBuilder<int>(
              valueListenable: selection.selectedCount,
              builder: (context, count, _) => Text(count.toString()),
            ),
            actions: selectActions,
          )
        else if (searchMode)
          SliverAppbar(
            leading: Tooltip(
              message: "Cancel".tl,
              child: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() {
                    searchMode = false;
                    controller.clear();
                    _cancelSearchDebounce();
                    _loadComics();
                  });
                },
              ),
            ),
            title: SearchField(
              autofocus: true,
              controller: controller,
              onChanged: _onSearchChanged,
            ),
          ),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final comic = comics[index];
              return _ImageFavoritesItem(
                key: imageFavoritesItemKey(comic),
                imageFavoritesComic: comic,
                selection: selection,
                addSelected: addSelected,
                multiSelectMode: multiSelectMode,
                finalImageFavoritesComicList: comics,
              );
            },
            childCount: comics.length,
            findChildIndexCallback: (key) {
              indexByKey ??= {
                for (var i = 0; i < comics.length; i++)
                  imageFavoritesItemKey(comics[i]): i,
              };
              return indexByKey![key];
            },
          ),
        ),
        SliverPadding(padding: EdgeInsets.only(top: context.padding.bottom)),
      ],
    );
    Widget body = Scrollbar(
      controller: scrollController,
      thickness: App.isDesktop ? 8 : 12,
      radius: const Radius.circular(8),
      interactive: true,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: context.contentSize == ContentSize.compact
            ? scrollWidget
            : scrollWidget.paddingHorizontal(8),
      ),
    );
    return PopScope(
      canPop: !multiSelectMode && !searchMode,
      onPopInvokedWithResult: (didPop, result) {
        if (multiSelectMode) {
          _exitMultiSelect();
        } else if (searchMode) {
          searchMode = false;
          controller.clear();
          _cancelSearchDebounce();
          _loadComics();
          update();
        }
      },
      child: body,
    );
  }

  void sort() {
    showAppDialog(
      context: context,
      builder: (context) {
        return _ImageFavoritesDialog(
          initSortType: sortType,
          initTimeFilterSelect: timeFilterSelect,
          initNumFilterSelect: numFilterSelect,
          updateConfig: (sortType, timeFilter, numFilter) {
            setState(() {
              this.sortType = sortType;
              timeFilterSelect = timeFilter;
              numFilterSelect = numFilter;
            });
            sortImageFavorites();
          },
        );
      },
    );
  }
}

class _ImageFavoritesDialog extends StatefulWidget {
  const _ImageFavoritesDialog({
    required this.initSortType,
    required this.initTimeFilterSelect,
    required this.initNumFilterSelect,
    required this.updateConfig,
  });

  final ImageFavoriteSortType initSortType;
  final TimeRange initTimeFilterSelect;
  final int initNumFilterSelect;
  final Function updateConfig;

  @override
  State<_ImageFavoritesDialog> createState() => _ImageFavoritesDialogState();
}

class _ImageFavoritesDialogState extends State<_ImageFavoritesDialog> {
  List<String> optionTypes = ['Sort', 'Filter'];
  late var sortType = widget.initSortType;
  late var numFilter = widget.initNumFilterSelect;
  late TimeRangeType timeRangeType;
  DateTime? start;
  DateTime? end;

  @override
  void initState() {
    super.initState();
    timeRangeType = switch (widget.initTimeFilterSelect) {
      TimeRange.all => TimeRangeType.all,
      TimeRange.lastWeek => TimeRangeType.lastWeek,
      TimeRange.lastMonth => TimeRangeType.lastMonth,
      TimeRange.lastHalfYear => TimeRangeType.lastHalfYear,
      TimeRange.lastYear => TimeRangeType.lastYear,
      _ => TimeRangeType.custom,
    };
    if (timeRangeType == TimeRangeType.custom) {
      end = widget.initTimeFilterSelect.end;
      start = end!.subtract(widget.initTimeFilterSelect.duration);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget tabBar = Material(
      borderRadius: BorderRadius.circular(8),
      child: AppTabBar(
        key: PageStorageKey(optionTypes),
        tabs: optionTypes.map((e) => Tab(text: e.tl, key: Key(e))).toList(),
      ),
    ).paddingHorizontal(16).paddingTop(12);
    return ContentDialog(
      title: "Sort & Filter".tl,
      content: DefaultTabController(
        length: 2,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            tabBar,
            TabViewBody(
              children: [
                RadioGroup<ImageFavoriteSortType>(
                  groupValue: sortType,
                  onChanged: (v) {
                    setState(() {
                      sortType = v ?? sortType;
                    });
                  },
                  child: Column(
                    children: ImageFavoriteSortType.values
                        .map(
                          (e) => RadioListTile<ImageFavoriteSortType>(
                            title: Text(e.value.tl),
                            value: e,
                          ),
                        )
                        .toList(),
                  ),
                ),
                Column(
                  children: [
                    ListTile(
                      title: Text("Time Filter".tl),
                      trailing: Select(
                        current: timeRangeType.value.tl,
                        values: TimeRangeType.values
                            .map((e) => e.value.tl)
                            .toList(),
                        minWidth: 64,
                        onTap: (index) {
                          setState(() {
                            timeRangeType = TimeRangeType.values[index];
                          });
                        },
                      ),
                    ),
                    if (timeRangeType == TimeRangeType.custom)
                      Column(
                        children: [
                          ListTile(
                            title: Text("Start Time".tl),
                            trailing: TextButton(
                              onPressed: () async {
                                final date = await showDatePicker(
                                  context: context,
                                  initialDate: start ?? DateTime.now(),
                                  firstDate: DateTime(2000),
                                  lastDate: end ?? DateTime.now(),
                                );
                                if (date != null) {
                                  setState(() {
                                    start = date;
                                  });
                                }
                              },
                              child: Text(
                                start == null
                                    ? "Select Date".tl
                                    : DateFormat("yyyy-MM-dd").format(start!),
                              ),
                            ),
                          ),
                          ListTile(
                            title: Text("End Time".tl),
                            trailing: TextButton(
                              onPressed: () async {
                                final date = await showDatePicker(
                                  context: context,
                                  initialDate: end ?? DateTime.now(),
                                  firstDate: start ?? DateTime(2000),
                                  lastDate: DateTime.now(),
                                );
                                if (date != null) {
                                  setState(() {
                                    end = date;
                                  });
                                }
                              },
                              child: Text(
                                end == null
                                    ? "Select Date".tl
                                    : DateFormat("yyyy-MM-dd").format(end!),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ListTile(
                      title: Text("Image Favorites Greater Than".tl),
                      trailing: Select(
                        current: numFilter.toString(),
                        values: numFilterList.map((e) => e.toString()).toList(),
                        minWidth: 64,
                        onTap: (index) {
                          setState(() {
                            numFilter = numFilterList[index];
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () {
            appdata.implicitData["image_favorites_sort"] = sortType.value;
            TimeRange timeRange;
            if (timeRangeType == TimeRangeType.custom) {
              timeRange = TimeRange(
                end: end,
                duration: end!.difference(start!),
              );
            } else {
              timeRange = switch (timeRangeType) {
                TimeRangeType.all => TimeRange.all,
                TimeRangeType.lastWeek => TimeRange.lastWeek,
                TimeRangeType.lastMonth => TimeRange.lastMonth,
                TimeRangeType.lastHalfYear => TimeRange.lastHalfYear,
                TimeRangeType.lastYear => TimeRange.lastYear,
                _ => TimeRange.all,
              };
            }
            appdata.implicitData["image_favorites_time_filter"] = timeRange
                .toString();
            appdata.implicitData["image_favorites_number_filter"] = numFilter;
            appdata.writeImplicitData();
            if (mounted) {
              Navigator.pop(context);
              widget.updateConfig(sortType, timeRange, numFilter);
            }
          },
          child: Text("Confirm".tl),
        ),
      ],
    );
  }
}
