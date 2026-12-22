import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/background_tasks.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/utils/translations.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  @override
  void initState() {
    _reloadHistory();
    comics = _filteredHistory();
    _seenEventSequence = HistoryManager.eventSequence;
    HistoryManager().addListener(onUpdate);
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (route == null || route.isCurrent);
    _visible = visible;
    if (visible && _historyDirty) {
      _historyDirty = false;
      _syncHistory(notify: false);
    }
  }

  @override
  void dispose() {
    HistoryManager().removeListener(onUpdate);
    scrollController.dispose();
    searchController.dispose();
    super.dispose();
  }

  int _seenEventSequence = 0;
  bool _visible = false;
  bool _historyDirty = false;

  void onUpdate() {
    if (!_visible) {
      _historyDirty = true;
      return;
    }
    _syncHistory();
  }

  void _syncHistory({bool notify = true}) {
    if (!mounted) return;
    final sequence = HistoryManager.eventSequence;
    if (sequence == _seenEventSequence) {
      _fullReload(notify: notify);
      return;
    }
    final events = HistoryManager.eventsAfter(_seenEventSequence);
    _seenEventSequence = sequence;
    if (events == null) {
      _fullReload(notify: notify);
      return;
    }
    if (events.isEmpty) return;
    void apply() {
      if (events.any((event) => event.reset)) {
        _all = [];
        _searchText = [];
        _index.clear();
      } else {
        for (final event in events) {
          _applyHistoryChanges(event.changes);
        }
      }
      comics = _filteredHistory();
      _pruneSelection();
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
  }

  void _fullReload({bool notify = true}) {
    void apply() {
      _seenEventSequence = HistoryManager.eventSequence;
      _reloadHistory();
      comics = _filteredHistory();
      _pruneSelection();
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
  }

  void _pruneSelection() {
    if (multiSelectMode) {
      selectedComics.removeWhere((comic, _) => !comics.contains(comic));
      if (selectedComics.isEmpty) {
        multiSelectMode = false;
      }
    }
  }

  void _applyHistoryChanges(List<HistoryChange> changes) {
    if (changes.isEmpty) return;
    final latest = <(String, int), History?>{};
    for (final change in changes) {
      latest[(change.id, change.type.value)] = change.history;
    }
    final removals = <(String, int)>{
      for (final entry in latest.entries)
        if (entry.value == null) entry.key,
    };
    if (removals.isNotEmpty) {
      final all = <History>[];
      final text = <String>[];
      for (var i = 0; i < _all.length; i++) {
        if (!removals.contains((_all[i].id, _all[i].type.value))) {
          all.add(_all[i]);
          text.add(_searchText[i]);
        }
      }
      _all = all;
      _searchText = text;
      _reindex();
    }
    for (final history in latest.values) {
      if (history != null) _upsertHistory(history);
    }
  }

  void _upsertHistory(History history) {
    final key = (history.id, history.type.value);
    final existing = _index[key];
    final time = history.time.millisecondsSinceEpoch;
    if (existing != null) {
      final previous = existing > 0
          ? _all[existing - 1].time.millisecondsSinceEpoch
          : null;
      final next = existing + 1 < _all.length
          ? _all[existing + 1].time.millisecondsSinceEpoch
          : null;
      if ((previous == null || previous >= time) &&
          (next == null || time >= next)) {
        _all[existing] = history;
        _searchText[existing] = history.searchableText;
        return;
      }
      _all.removeAt(existing);
      _searchText.removeAt(existing);
      _index.remove(key);
      _reindexFrom(existing);
    }
    var low = 0;
    var high = _all.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_all[mid].time.millisecondsSinceEpoch >= time) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    _all.insert(low, history);
    _searchText.insert(low, history.searchableText);
    _reindexFrom(low);
  }

  void _reindex() {
    _index.clear();
    _reindexFrom(0);
  }

  void _reindexFrom(int start) {
    for (var i = start; i < _all.length; i++) {
      _index[(_all[i].id, _all[i].type.value)] = i;
    }
  }

  final scrollController = ScrollController();
  final gridKey = GlobalKey();

  String? _dragDate() {
    final grid = gridKey.currentContext?.findRenderObject();
    final visible = _visibleComics();
    if (grid is! RenderSliverGrid || visible.isEmpty) return null;
    final layout = grid.gridDelegate.getLayout(grid.constraints);
    final offset = grid.constraints.scrollOffset + grid.constraints.overlap;
    final index = layout.getMinChildIndexForScrollOffset(
      offset.clamp(0.0, double.infinity),
    );
    return _dragDates[index.clamp(0, _dragDates.length - 1)];
  }

  final _blockedFilter = BlockedComicFilter<History>();
  List<History>? _dragComics;
  List<String> _dragDates = const [];

  List<History> _visibleComics() {
    final visible = _blockedFilter.apply(comics);
    if (!identical(visible, _dragComics)) {
      _dragComics = visible;
      _dragDates = [
        for (final comic in visible) comic.lastReadTime.split(' ').first,
      ];
    }
    return visible;
  }

  /// Decoded history in displayed order, kept so typing only filters in memory.
  /// Re-reading it is a full table sort plus a decode of every row.
  List<History> _all = [];

  final _index = <(String, int), int>{};

  /// Lowercased search text per entry of [_all], built once per list change.
  List<String> _searchText = [];

  var comics = <History>[];
  var controller = FlyoutController();
  final searchController = SearchBarController();
  String query = '';

  void _reloadHistory() {
    _all = HistoryManager().getAll();
    _searchText = [for (final comic in _all) comic.searchableText];
    _reindex();
  }

  List<History> _filteredHistory() {
    final words = query.trim().toLowerCase().split(RegExp(r'\s+'));
    return [
      for (var i = 0; i < _all.length; i++)
        if (words.every(_searchText[i].contains)) _all[i],
    ];
  }

  void _search(String value) {
    setState(() {
      query = value;
      comics = _filteredHistory();
      selectedComics.clear();
      multiSelectMode = false;
    });
  }

  bool multiSelectMode = false;
  Map<History, bool> selectedComics = {};

  void _exitMultiSelect() {
    setState(() {
      multiSelectMode = false;
      selectedComics.clear();
    });
  }

  void selectAll() {
    setState(() {
      selectedComics = comics.asMap().map((k, v) => MapEntry(v, true));
    });
  }

  void deSelect() {
    setState(() {
      selectedComics.clear();
    });
  }

  void invertSelection() {
    setState(() {
      comics.asMap().forEach((k, v) {
        selectedComics[v] = !selectedComics.putIfAbsent(v, () => false);
      });
      selectedComics.removeWhere((k, v) => !v);
    });
  }

  void _removeHistory(History comic) {
    if (comic.sourceKey.startsWith("Unknown")) {
      HistoryManager().remove(
        comic.id,
        ComicType(int.parse(comic.sourceKey.split(':')[1])),
      );
    } else if (comic.sourceKey == 'local') {
      HistoryManager().remove(comic.id, ComicType.local);
    } else {
      HistoryManager().remove(comic.id, ComicType(comic.sourceKey.hashCode));
    }
  }

  void _refreshHistory(History comic) {
    final key = 'history-refresh:${comic.type.value}:${comic.id}';
    final result = BackgroundTasks.instance.run<void>(
      key,
      '${'Refresh Info'.tl}: ${comic.title}',
      (task) async {
        task.update(completed: 0, total: 1);
        if (comic.type == ComicType.local) {
          task.update(
            completed: 1,
            message: 'Local comics do not need refreshing'.tl,
          );
          return;
        }
        await HistoryManager().refreshHistoryInfo(
          comic,
          isCancelled: () => task.cancelRequested,
          onError: (reason) => task.addError('${comic.title}: $reason'),
        );
        if (!task.cancelRequested) task.update(completed: 1);
      },
      cancellable: true,
    );
    showBackgroundTask(context, BackgroundTasks.instance.latest(key)!);
    unawaited(
      result.catchError((Object error, StackTrace stack) {
        Log.error('History refresh', error, stack);
      }),
    );
  }

  void _refreshAllHistories() {
    const key = 'history-refresh:all';
    final result = BackgroundTasks.instance.run<void>(
      key,
      'Refresh All Histories'.tl,
      (task) async {
        await for (final progress in HistoryManager().refreshAllHistoriesStream(
          isCancelled: () => task.cancelRequested,
          onError: (history, reason) =>
              task.addError('${history.title}: $reason'),
        )) {
          task.update(
            completed: progress.current,
            total: progress.total,
            message: 'Success @success · Failed @failed · Skipped @skipped'
                .tlParams({
                  'success': progress.success,
                  'failed': progress.failed,
                  'skipped': progress.skipped,
                }),
          );
        }
      },
      cancellable: true,
    );
    showBackgroundTask(context, BackgroundTasks.instance.latest(key)!);
    unawaited(
      result.catchError((Object error, StackTrace stack) {
        Log.error('History refresh', error, stack);
      }),
    );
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
      IconButton(
        icon: const Icon(Icons.flip),
        tooltip: "Invert Selection".tl,
        onPressed: invertSelection,
      ),
      IconButton(
        icon: const Icon(Icons.delete),
        tooltip: "Delete".tl,
        onPressed: selectedComics.isEmpty
            ? null
            : () {
                final comicsToDelete = List<History>.from(selectedComics.keys);
                _exitMultiSelect();

                HistoryManager().batchDeleteHistories(
                  comicsToDelete
                      .map((comic) => ComicID(comic.type, comic.id))
                      .toList(),
                );
              },
      ),
    ];

    List<Widget> normalActions = [
      IconButton(
        icon: const Icon(Icons.refresh),
        tooltip: 'Refresh All Histories'.tl,
        onPressed: _refreshAllHistories,
      ),
      IconButton(
        icon: const Icon(Icons.checklist),
        tooltip: multiSelectMode ? "Exit Multi-Select".tl : "Multi-Select".tl,
        onPressed: () {
          setState(() {
            multiSelectMode = !multiSelectMode;
          });
        },
      ),
      Tooltip(
        message: 'Clear History'.tl,
        child: Flyout(
          controller: controller,
          flyoutBuilder: (context) {
            return FlyoutContent(
              title: 'Clear History'.tl,
              content: Text('Are you sure you want to clear your history?'.tl),
              actions: [
                Button.outlined(
                  onPressed: () {
                    HistoryManager().clearUnfavoritedHistory();
                    context.pop();
                  },
                  child: Text('Clear Unfavorited'.tl),
                ),
                const SizedBox(width: 4),
                Button.filled(
                  color: context.colorScheme.error,
                  onPressed: () {
                    HistoryManager().clearHistory();
                    context.pop();
                  },
                  child: Text('Clear'.tl),
                ),
              ],
            );
          },
          child: IconButton(
            icon: const Icon(Icons.clear_all),
            onPressed: () {
              controller.show();
            },
          ),
        ),
      ),
    ];

    return PopScope(
      canPop: !multiSelectMode,
      onPopInvokedWithResult: (didPop, result) {
        if (multiSelectMode) {
          _exitMultiSelect();
        }
      },
      child: Scaffold(
        body: AppScrollBar(
          controller: scrollController,
          topPadding: MediaQuery.paddingOf(context).top + 104,
          dragLabelBuilder: _dragDate,
          child: SmoothCustomScrollView(
            controller: scrollController,
            slivers: [
              SliverAppbar(
                leading: Tooltip(
                  message: multiSelectMode ? "Cancel".tl : "Back".tl,
                  child: IconButton(
                    onPressed: () {
                      if (multiSelectMode) {
                        _exitMultiSelect();
                      } else {
                        context.pop();
                      }
                    },
                    icon: multiSelectMode
                        ? const Icon(Icons.close)
                        : const Icon(Icons.arrow_back),
                  ),
                ),
                title: multiSelectMode
                    ? Text(selectedComics.length.toString())
                    : Text('History'.tl),
                actions: multiSelectMode ? selectActions : normalActions,
              ),
              SliverSearchBar(
                controller: searchController,
                onChanged: _search,
                embedded: true,
              ),
              SliverGridComics(
                key: gridKey,
                comics: _visibleComics(),
                applyBlockedWordsFilter: false,
                selections: selectedComics,
                onLongPressed: null,
                onTap: multiSelectMode
                    ? (c) {
                        setState(() {
                          if (selectedComics.containsKey(c as History)) {
                            selectedComics.remove(c);
                          } else {
                            selectedComics[c] = true;
                          }
                          if (selectedComics.isEmpty) {
                            multiSelectMode = false;
                          }
                        });
                      }
                    : null,
                badgeBuilder: (c) {
                  return ComicSource.find(c.sourceKey)?.name;
                },
                menuBuilder: (c) {
                  return [
                    MenuEntry(
                      icon: Icons.refresh,
                      text: 'Refresh Info'.tl,
                      onClick: () {
                        _refreshHistory(c as History);
                      },
                    ),
                    MenuEntry(
                      icon: Icons.remove,
                      text: 'Remove'.tl,
                      color: context.colorScheme.error,
                      onClick: () {
                        _removeHistory(c as History);
                      },
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String getDescription(History h) {
    var res = "";
    if (h.ep >= 1) {
      res += "Chapter @ep".tlParams({"ep": h.ep});
    }
    if (h.page >= 1) {
      if (h.ep >= 1) {
        res += " - ";
      }
      res += "Page @page".tlParams({"page": h.page});
    }
    return res;
  }
}
