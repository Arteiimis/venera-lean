part of 'comic_page.dart';

class _ComicChapters extends StatelessWidget {
  const _ComicChapters({this.history, required this.groupedMode});

  final History? history;

  final bool groupedMode;

  @override
  Widget build(BuildContext context) {
    return groupedMode
        ? _GroupedComicChapters(history)
        : _NormalComicChapters(history);
  }
}

class _ChapterTileData {
  const _ChapterTileData({
    required this.id,
    required this.title,
    required this.chapterIndex,
    required this.visited,
  });

  final String id;
  final String title;
  final int chapterIndex;
  final bool visited;
}

class _GroupedChapterData {
  const _GroupedChapterData({
    required this.tiles,
    required this.groupOffsets,
    required this.groupLengths,
    required this.groupNames,
  });

  final List<List<_ChapterTileData>> tiles;
  final List<int> groupOffsets;
  final List<int> groupLengths;
  final List<String> groupNames;
}

class _NormalComicChapters extends StatefulWidget {
  const _NormalComicChapters(this.history);

  final History? history;

  @override
  State<_NormalComicChapters> createState() => _NormalComicChaptersState();
}

class _NormalComicChaptersState extends State<_NormalComicChapters> {
  late _ComicPageState state;

  bool showAll = false;

  late History? history;

  late ComicChapters chapters;

  Object? _dataKey;
  List<_ChapterTileData> _data = const [];
  Object? _sliverKey;
  Widget? _sliver;

  @override
  void initState() {
    super.initState();
    history = widget.history;
  }

  @override
  void didChangeDependencies() {
    state = context.findAncestorStateOfType<_ComicPageState>()!;
    chapters = state.comic.chapters!;
    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(covariant _NormalComicChapters oldWidget) {
    super.didUpdateWidget(oldWidget);
    history = widget.history;
  }

  List<_ChapterTileData> _tileData() {
    final order = ChapterOrder.forComic(
      state.widget.id,
      state.widget.sourceKey,
    );
    final hideDuplicates =
        appdata.settings.getReaderSetting(
          state.widget.id,
          state.widget.sourceKey,
          'hideDuplicateChapters',
        ) ==
        true;
    final readEpisode = history?.readEpisode;
    final key = (
      chapters,
      order,
      hideDuplicates,
      history,
      readEpisode,
      readEpisode?.length,
      appdata.settings['convertTraditionalToSimplified'] == true,
    );
    if (key == _dataKey) return _data;
    final ids = chapters.ids.toList();
    final titles = chapters.titles.toList();
    final visible = order.apply(
      ChapterVisibility.flat(chapters, hideDuplicates: hideDuplicates),
      titles,
    );
    _data = [
      for (final rawIndex in visible)
        _ChapterTileData(
          id: ids[rawIndex],
          title: titles[rawIndex].displayText,
          chapterIndex: rawIndex,
          visited: readEpisode?.contains(rawIndex + 1) ?? false,
        ),
    ];
    _dataKey = key;
    return _data;
  }

  Widget _buildSliver(double crossAxisExtent) {
    final data = _tileData();
    final sliverKey = (data, showAll, crossAxisExtent);
    final cached = _sliver;
    if (cached != null && _sliverKey == sliverKey) return cached;
    int length = data.length;
    bool canShowAll = showAll;
    if (!showAll) {
      final width = crossAxisExtent - 16;
      var crossItems = width ~/ 200;
      if (width % 200 != 0) crossItems += 1;
      length = math.min(length, crossItems * 8);
      if (length == data.length) canShowAll = true;
    }
    final sliver = SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: ListTile(
            title: Text("Chapters".tl),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChapterReadingOrderButton(
                  comicId: state.widget.id,
                  sourceKey: state.widget.sourceKey,
                  onChanged: () => setState(() {}),
                ),
                ChapterOrderButton(
                  comicId: state.widget.id,
                  sourceKey: state.widget.sourceKey,
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
          ),
        ),
        SliverGrid(
          delegate: SliverChildBuilderDelegate(childCount: length, (
            context,
            i,
          ) {
            final tile = data[i];
            return Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
              child: Material(
                color: context.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: () => state.read(tile.chapterIndex + 1),
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Center(
                      child: Text(
                        tile.title,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tile.visited
                              ? context.colorScheme.outline
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
          gridDelegate: const SliverGridDelegateWithFixedHeight(
            maxCrossAxisExtent: 250,
            itemHeight: 48,
          ),
        ).sliverPadding(const EdgeInsets.symmetric(horizontal: 8)),
        if (!canShowAll)
          SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.center,
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_drop_down),
                onPressed: () {
                  setState(() {
                    showAll = true;
                  });
                },
                label: Text("${"Show all".tl} (${chapters.length})"),
              ).paddingTop(12),
            ),
          ),
        const SliverToBoxAdapter(child: Divider()),
      ],
    );
    _sliverKey = sliverKey;
    _sliver = sliver;
    return sliver;
  }

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constrains) {
        return _buildSliver(constrains.crossAxisExtent);
      },
    );
  }
}

class _GroupedComicChapters extends StatefulWidget {
  const _GroupedComicChapters(this.history);

  final History? history;

  @override
  State<_GroupedComicChapters> createState() => _GroupedComicChaptersState();
}

class _GroupedComicChaptersState extends State<_GroupedComicChapters>
    with SingleTickerProviderStateMixin {
  late _ComicPageState state;

  bool showAll = false;

  late History? history;

  late ComicChapters chapters;

  late TabController tabController;

  late int index;

  Object? _dataKey;
  _GroupedChapterData? _data;
  Object? _sliverKey;
  Widget? _sliver;

  @override
  void initState() {
    super.initState();
    history = widget.history;
    if (history?.group != null) {
      index = history!.group! - 1;
    } else {
      index = 0;
    }
  }

  @override
  void didChangeDependencies() {
    state = context.findAncestorStateOfType<_ComicPageState>()!;
    chapters = state.comic.chapters!;
    tabController = TabController(
      initialIndex: index,
      length: chapters.groupCount,
      vsync: this,
    );
    tabController.addListener(onTabChange);
    super.didChangeDependencies();
  }

  void onTabChange() {
    if (index != tabController.index) {
      setState(() {
        index = tabController.index;
      });
    }
  }

  @override
  void didUpdateWidget(covariant _GroupedComicChapters oldWidget) {
    super.didUpdateWidget(oldWidget);
    history = widget.history;
  }

  _GroupedChapterData _tileData() {
    final order = ChapterOrder.forComic(
      state.widget.id,
      state.widget.sourceKey,
    );
    final hideDuplicates =
        appdata.settings.getReaderSetting(
          state.widget.id,
          state.widget.sourceKey,
          'hideDuplicateChapters',
        ) ==
        true;
    final readEpisode = history?.readEpisode;
    final key = (
      chapters,
      order,
      hideDuplicates,
      history,
      readEpisode,
      readEpisode?.length,
      appdata.settings['convertTraditionalToSimplified'] == true,
    );
    final cached = _data;
    if (cached != null && key == _dataKey) return cached;
    final groupNames = chapters.groups.toList();
    final groups = [for (final name in groupNames) chapters.getGroup(name)];
    final visible = ChapterVisibility.grouped(
      chapters,
      hideDuplicates: hideDuplicates,
    );
    final tiles = <List<_ChapterTileData>>[];
    final groupOffsets = <int>[];
    final groupLengths = <int>[];
    var offset = 0;
    for (var groupIndex = 0; groupIndex < groups.length; groupIndex++) {
      final group = groups[groupIndex];
      final ids = group.keys.toList();
      final titles = group.values.toList();
      groupOffsets.add(offset);
      groupLengths.add(ids.length);
      final ordered = order.apply(visible[groupIndex], titles);
      tiles.add([
        for (final localIndex in ordered)
          _ChapterTileData(
            id: ids[localIndex],
            title: titles[localIndex].displayText,
            chapterIndex: offset + localIndex,
            visited:
                readEpisode?.contains('${groupIndex + 1}-${localIndex + 1}') ==
                    true ||
                readEpisode?.contains('${offset + localIndex + 1}') == true,
          ),
      ]);
      offset += ids.length;
    }
    final data = _GroupedChapterData(
      tiles: tiles,
      groupOffsets: groupOffsets,
      groupLengths: groupLengths,
      groupNames: [for (final name in groupNames) name.displayText],
    );
    _data = data;
    _dataKey = key;
    return data;
  }

  Widget _buildSliver(double crossAxisExtent) {
    final data = _tileData();
    final sliverKey = (data, tabController, index, showAll, crossAxisExtent);
    final cached = _sliver;
    if (cached != null && _sliverKey == sliverKey) return cached;
    final groupTiles = data.tiles[index];
    int length = groupTiles.length;
    bool canShowAll = showAll;
    if (!showAll) {
      final width = crossAxisExtent - 16;
      var crossItems = width ~/ 200;
      if (width % 200 != 0) crossItems += 1;
      length = math.min(length, crossItems * 8);
      if (length == groupTiles.length) canShowAll = true;
    }
    final sliver = SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: ListTile(
            title: Text("Chapters".tl),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChapterReadingOrderButton(
                  comicId: state.widget.id,
                  sourceKey: state.widget.sourceKey,
                  onChanged: () => setState(() {}),
                ),
                ChapterOrderButton(
                  comicId: state.widget.id,
                  sourceKey: state.widget.sourceKey,
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: AppTabBar(
            withUnderLine: false,
            controller: tabController,
            tabs: data.groupNames.map((e) => Tab(text: e)).toList(),
          ),
        ),
        SliverPadding(padding: const EdgeInsets.only(top: 8)),
        SliverGrid(
          delegate: SliverChildBuilderDelegate(childCount: length, (
            context,
            i,
          ) {
            final tile = groupTiles[i];
            return Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
              child: Material(
                color: context.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: () => state.read(tile.chapterIndex + 1),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Center(
                      child: Text(
                        tile.title,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tile.visited
                              ? context.colorScheme.outline
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
          gridDelegate: const SliverGridDelegateWithFixedHeight(
            maxCrossAxisExtent: 250,
            itemHeight: 48,
          ),
        ).sliverPadding(const EdgeInsets.symmetric(horizontal: 8)),
        if (!canShowAll)
          SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.center,
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_drop_down),
                onPressed: () {
                  setState(() {
                    showAll = true;
                  });
                },
                label: Text("${"Show all".tl} (${data.groupLengths[index]})"),
              ).paddingTop(12),
            ),
          ),
        const SliverToBoxAdapter(child: Divider()),
      ],
    );
    _sliverKey = sliverKey;
    _sliver = sliver;
    return sliver;
  }

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constrains) {
        return _buildSliver(constrains.crossAxisExtent);
      },
    );
  }
}
