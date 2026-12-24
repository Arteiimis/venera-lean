part of 'reader.dart';

class _ChapterEntry {
  const _ChapterEntry({
    required this.rawIndex,
    required this.id,
    required this.title,
    required this.number,
  });

  final int rawIndex;

  final String id;

  final String title;

  final int number;
}

Object _chapterListKey(_ReaderState reader) => (
  reader.widget.chapters,
  reader.chapterOrder,
  reader.readerSetting('hideDuplicateChapters') == true,
  appdata.settings['convertTraditionalToSimplified'] == true,
);

class _ChaptersView extends StatefulWidget {
  const _ChaptersView(this.reader);

  final _ReaderState reader;

  @override
  State<_ChaptersView> createState() => _ChaptersViewState();
}

class _ChaptersViewState extends State<_ChaptersView> {
  late final ScrollController _scrollController;

  var downloaded = <String>[];

  Object? _entriesKey;

  List<_ChapterEntry> _entries = const [];

  List<_ChapterEntry> _computeEntries() {
    final chapters = widget.reader.widget.chapters!;
    final ids = chapters.ids.toList();
    final titles = chapters.titles.toList();
    final visible = widget.reader.chapterOrder.apply(
      ChapterVisibility.flat(
        chapters,
        hideDuplicates:
            widget.reader.readerSetting('hideDuplicateChapters') == true,
      ),
      titles,
    );
    return [
      for (final rawIndex in visible)
        _ChapterEntry(
          rawIndex: rawIndex,
          id: ids[rawIndex],
          title: titles[rawIndex].displayText,
          number: rawIndex + 1,
        ),
    ];
  }

  void _ensureEntries() {
    final key = _chapterListKey(widget.reader);
    if (key == _entriesKey) return;
    _entriesKey = key;
    _entries = _computeEntries();
  }

  @override
  void initState() {
    super.initState();
    _ensureEntries();
    final active = _entries.indexWhere(
      (entry) => entry.rawIndex == widget.reader.chapter - 1,
    );
    _scrollController = ScrollController(
      initialScrollOffset: ((active - 1) * 48.0 + 52).clamp(0, double.infinity),
    );
    var local = LocalManager().find(widget.reader.cid, widget.reader.type);
    if (local != null) {
      downloaded = local.downloadedChapters;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureEntries();
    final entries = _entries;
    final current = widget.reader.chapter - 1;
    return Scaffold(
      body: SmoothCustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverAppbar(
            style: AppbarStyle.shadow,
            title: Text("Chapters".tl),
            actions: [
              ChapterReadingOrderButton(
                comicId: widget.reader.cid,
                sourceKey: widget.reader.type.sourceKey,
                onChanged: () {
                  setState(() {});
                  widget.reader.update();
                },
              ),
              ChapterOrderButton(
                comicId: widget.reader.cid,
                sourceKey: widget.reader.type.sourceKey,
                onChanged: () {
                  setState(() {});
                  widget.reader.update();
                },
              ),
            ],
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final entry = entries[index];
              return _ChapterListTile(
                key: ValueKey('reader-chapter-${entry.rawIndex}'),
                onTap: () {
                  widget.reader.toChapter(entry.number);
                  Navigator.of(context).pop();
                },
                title: entry.title,
                isActive: current == entry.rawIndex,
                isDownloaded: downloaded.contains(entry.id),
              );
            }, childCount: entries.length),
          ),
        ],
      ),
    );
  }
}

class _GroupedChapterList {
  const _GroupedChapterList({
    required this.groupNames,
    required this.groupTitles,
    required this.groups,
    required this.groupStarts,
  });

  final List<String> groupNames;

  final List<String> groupTitles;

  final List<List<_ChapterEntry>> groups;

  final List<int> groupStarts;
}

class _GroupedChaptersView extends StatefulWidget {
  const _GroupedChaptersView(this.reader);

  final _ReaderState reader;

  @override
  State<_GroupedChaptersView> createState() => _GroupedChaptersViewState();
}

class _GroupedChaptersViewState extends State<_GroupedChaptersView>
    with SingleTickerProviderStateMixin {
  ComicChapters get chapters => widget.reader.widget.chapters!;

  late final TabController tabController;

  late final ScrollController _scrollController;

  late final ValueNotifier<int> _tabIndex;

  late final String initialGroupName;

  Object? _groupsKey;

  _GroupedChapterList? _grouped;

  var downloaded = <String>[];

  _GroupedChapterList _computeGroups() {
    final chapters = widget.reader.widget.chapters!;
    final groupNames = chapters.groups.toList();
    final visibleGroups = ChapterVisibility.grouped(
      chapters,
      hideDuplicates:
          widget.reader.readerSetting('hideDuplicateChapters') == true,
    );
    final groups = <List<_ChapterEntry>>[];
    final starts = <int>[];
    var offset = 0;
    for (var i = 0; i < groupNames.length; i++) {
      final group = chapters.getGroup(groupNames[i]);
      final ids = group.keys.toList();
      final titles = group.values.toList();
      final order = widget.reader.chapterOrder.apply(visibleGroups[i], titles);
      starts.add(offset);
      groups.add([
        for (final localIndex in order)
          _ChapterEntry(
            rawIndex: offset + localIndex,
            id: ids[localIndex],
            title: titles[localIndex].displayText,
            number: offset + localIndex + 1,
          ),
      ]);
      offset += group.length;
    }
    return _GroupedChapterList(
      groupNames: groupNames,
      groupTitles: [for (final name in groupNames) name.displayText],
      groups: groups,
      groupStarts: starts,
    );
  }

  void _ensureGroups() {
    final key = _chapterListKey(widget.reader);
    if (key == _groupsKey) return;
    _groupsKey = key;
    _grouped = _computeGroups();
  }

  @override
  void initState() {
    super.initState();
    _ensureGroups();
    final data = _grouped!;
    var groupIndex = 0;
    final current = widget.reader.chapter - 1;
    for (var i = 0; i < data.groupStarts.length; i++) {
      final start = data.groupStarts[i];
      final end = i + 1 < data.groupStarts.length
          ? data.groupStarts[i + 1]
          : chapters.length;
      if (current >= start && current < end) {
        groupIndex = i;
        break;
      }
    }
    if (data.groupNames.isEmpty) {
      groupIndex = 0;
    }
    tabController = TabController(
      length: data.groupNames.length,
      vsync: this,
      initialIndex: groupIndex,
    );
    _tabIndex = ValueNotifier<int>(groupIndex);
    tabController.addListener(_onTabChanged);
    initialGroupName = data.groupNames.isEmpty
        ? ''
        : data.groupNames[groupIndex];
    final groupEntries = data.groups.isEmpty
        ? const <_ChapterEntry>[]
        : data.groups[groupIndex];
    final activeIndex = groupEntries.indexWhere(
      (entry) => entry.rawIndex == current,
    );
    _scrollController = ScrollController(
      initialScrollOffset: (activeIndex * 48.0).clamp(0, double.infinity),
    );
    var local = LocalManager().find(widget.reader.cid, widget.reader.type);
    if (local != null) {
      downloaded = local.downloadedChapters;
    }
  }

  void _onTabChanged() {
    if (!mounted) return;
    final index = tabController.index;
    if (_tabIndex.value != index) {
      _tabIndex.value = index;
    }
  }

  @override
  void dispose() {
    tabController.removeListener(_onTabChanged);
    tabController.dispose();
    _tabIndex.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureGroups();
    final data = _grouped!;
    return Column(
      children: [
        Appbar(
          title: Text("Chapters".tl),
          actions: [
            ChapterReadingOrderButton(
              comicId: widget.reader.cid,
              sourceKey: widget.reader.type.sourceKey,
              onChanged: () {
                setState(() {});
                widget.reader.update();
              },
            ),
            ChapterOrderButton(
              comicId: widget.reader.cid,
              sourceKey: widget.reader.type.sourceKey,
              onChanged: () {
                setState(() {});
                widget.reader.update();
              },
            ),
          ],
        ),
        AppTabBar(
          controller: tabController,
          tabs: [for (final title in data.groupTitles) Tab(text: title)],
        ),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: _tabIndex,
            builder: (context, index, _) => _buildGroup(data, index),
          ),
        ),
      ],
    );
  }

  Widget _buildGroup(_GroupedChapterList data, int index) {
    if (index < 0 || index >= data.groups.length) {
      return const SizedBox.shrink();
    }
    final entries = data.groups[index];
    final groupName = data.groupNames[index];
    return SmoothCustomScrollView(
      controller: initialGroupName == groupName ? _scrollController : null,
      slivers: [
        SliverList(
          delegate: SliverChildBuilderDelegate((context, i) {
            final entry = entries[i];
            return _ChapterListTile(
              key: ValueKey('reader-chapter-${entry.rawIndex}'),
              onTap: () {
                widget.reader.toChapter(entry.number);
                context.pop();
              },
              title: entry.title,
              isActive: widget.reader.chapter == entry.number,
              isDownloaded: downloaded.contains(entry.id),
            );
          }, childCount: entries.length),
        ),
      ],
    );
  }
}

class _ChapterListTile extends StatelessWidget {
  const _ChapterListTile({
    super.key,
    required this.title,
    required this.isActive,
    required this.isDownloaded,
    required this.onTap,
  });

  final String title;

  final bool isActive;

  final bool isDownloaded;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: isActive
                  ? context.colorScheme.primary
                  : Colors.transparent,
              width: 4,
            ),
          ),
        ),
        child: Row(
          children: [
            Text(
              title,
              style: isActive
                  ? ts.withColor(context.colorScheme.primary).bold.s16
                  : ts.s16,
            ),
            const Spacer(),
            if (isDownloaded)
              Icon(
                Icons.download_done_rounded,
                color: context.colorScheme.secondary,
              ),
          ],
        ),
      ),
    );
  }
}
