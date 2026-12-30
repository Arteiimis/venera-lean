import 'package:venera/utils/search_options.dart';
import 'dart:async';
import 'dart:convert';
import 'package:venera/foundation/search_history.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/global_state.dart';
import 'package:venera/pages/aggregated_search_page.dart';
import 'package:venera/pages/search_result_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/app_links.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

import 'comic_details_page/comic_page.dart';
import 'source_empty_state.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    this.suggestionDebounceDuration = const Duration(milliseconds: 180),
  });

  final Duration suggestionDebounceDuration;

  @visibleForTesting
  static int debugBuildCount = 0;

  @visibleForTesting
  static int debugSuggestionComputeCount = 0;

  @visibleForTesting
  static void debugResetCounters() {
    debugBuildCount = 0;
    debugSuggestionComputeCount = 0;
  }

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final SearchBarController controller;

  late List<String> searchSources;

  String searchTarget = "";

  SearchPageData get currentSearchPageData =>
      ComicSource.find(searchTarget)!.searchPageData!;

  bool aggregatedSearch = false;

  var focusNode = FocusNode();

  var options = <String>[];

  void update() {
    if (mounted) setState(() {});
  }

  void search([String? text]) {
    final keyword = (text ?? controller.text).trim();
    if (keyword.isEmpty) {
      return;
    }
    if (aggregatedSearch) {
      context
          .to(() => AggregatedSearchPage(keyword: keyword))
          .then((_) => update());
    } else {
      context
          .to(
            () => SearchResultPage(
              text: keyword,
              sourceKey: searchTarget,
              options: options,
            ),
          )
          .then((_) => update());
    }
  }

  Future<void> openHistory(SearchHistoryEntry entry) async {
    if (entry.isLegacy) {
      if (searchSources.isEmpty) return;
      search(entry.keyword);
      return;
    }
    if (entry.isAggregate) {
      await context.to(() => AggregatedSearchPage(keyword: entry.keyword));
    } else {
      final source = ComicSource.find(entry.sourceKey!);
      if (source?.searchPageData == null) {
        final replacement = await showAppDialog<String>(
          context: context,
          builder: (context) => ContentDialog(
            title:
                'This search source is unavailable. Choose another source.'.tl,
            content: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final key in searchSources)
                    ListTile(
                      title: Text(ComicSource.find(key)!.name),
                      onTap: () => Navigator.pop(context, key),
                    ),
                ],
              ),
            ),
          ),
        );
        if (!mounted || replacement == null) return;
        await context.to(
          () => SearchResultPage(text: entry.keyword, sourceKey: replacement),
        );
      } else {
        await context.to(
          () => SearchResultPage(
            text: entry.keyword,
            sourceKey: entry.sourceKey!,
            options: entry.options,
            historyEntry: entry,
          ),
        );
      }
    }
    if (mounted) update();
  }

  final suggestions = TagSuggestionController();

  Timer? _suggestionDebounce;

  String? _lastSuggestionText;

  bool _suggestionsDirty = false;

  bool _wasComposing = false;

  bool _programmaticTextChange = false;

  bool canHandleUrl(String text) {
    if (!text.isURL) return false;
    for (var source in ComicSource.all()) {
      if (source.linkHandler != null) {
        var uri = Uri.parse(text);
        if (source.linkHandler!.domains.contains(uri.host)) {
          return true;
        }
      }
    }
    return false;
  }

  List<Pair<String, TranslationType>> _buildSuggestionEntries(String text) {
    SearchPage.debugSuggestionComputeCount++;
    final entries = <Pair<String, TranslationType>>[];

    if (canHandleUrl(text)) {
      entries.add(Pair("**URL**", TranslationType.other));
    } else {
      for (var comicSource in ComicSource.all()) {
        if (comicSource.idMatcher?.hasMatch(text) ?? false) {
          entries.add(Pair("**${comicSource.key}**", TranslationType.other));
        }
      }
    }

    if (ComicSource.find(searchTarget)?.enableTagsSuggestions == true) {
      entries.addAll(findTagSuggestions(text));
    }
    return entries;
  }

  void _applySuggestions(String text) {
    final entries = _buildSuggestionEntries(text);
    final wasEmpty = suggestions.isEmpty;
    final queryChanged = text != _lastSuggestionText;
    _lastSuggestionText = text;
    suggestions.setAll(entries, forceNotify: queryChanged);
    if (wasEmpty != suggestions.isEmpty) update();
  }

  void _scheduleSuggestionRefresh() {
    _suggestionDebounce?.cancel();
    _suggestionsDirty = true;
    _suggestionDebounce = Timer(widget.suggestionDebounceDuration, () {
      _suggestionDebounce = null;
      if (!mounted) return;
      if (controller.value.composing.isValid) {
        _suggestionsDirty = true;
        return;
      }
      _suggestionsDirty = false;
      _applySuggestions(controller.text);
    });
  }

  void _onSearchChanged(String text) {
    if (controller.value.composing.isValid) {
      _suggestionDebounce?.cancel();
      _suggestionDebounce = null;
      _suggestionsDirty = true;
      return;
    }
    if (!_suggestionsDirty && text == _lastSuggestionText) return;
    if (text.isEmpty) {
      _suggestionDebounce?.cancel();
      _suggestionDebounce = null;
      _suggestionsDirty = false;
      _applySuggestions(text);
      return;
    }
    _scheduleSuggestionRefresh();
  }

  void _onControllerChanged() {
    if (_programmaticTextChange) return;
    final value = controller.value;
    if (value.composing.isValid) {
      _wasComposing = true;
      _suggestionDebounce?.cancel();
      _suggestionDebounce = null;
      _suggestionsDirty = true;
      return;
    }
    final pending = _suggestionsDirty || value.text != _lastSuggestionText;
    if (!pending) return;
    if (_wasComposing) {
      _wasComposing = false;
      _suggestionDebounce?.cancel();
      _suggestionDebounce = null;
      _suggestionsDirty = false;
      _applySuggestions(value.text);
      return;
    }
    if (_suggestionDebounce == null) {
      _scheduleSuggestionRefresh();
    }
  }

  bool _flushSuggestions() {
    if (!_suggestionsDirty && _suggestionDebounce == null) return false;
    if (controller.value.composing.isValid) return false;
    _suggestionDebounce?.cancel();
    _suggestionDebounce = null;
    _suggestionsDirty = false;
    _applySuggestions(controller.text);
    return true;
  }

  void _selectTag(String tag, TranslationType? type) {
    _programmaticTextChange = true;
    try {
      suggestions.selectTag(
        controller,
        tag: tag,
        type: type,
        source: ComicSource.find(searchTarget),
      );
    } finally {
      _programmaticTextChange = false;
    }
    _suggestionDebounce?.cancel();
    _suggestionDebounce = null;
    _suggestionsDirty = false;
    _wasComposing = false;
    _lastSuggestionText = controller.text;
    suggestions.clear();
    update();
    focusNode.requestFocus();
  }

  void _activateSuggestion(Pair<String, TranslationType> value) {
    if (value.left == "**URL**") {
      final text = controller.text;
      suggestions.clear();
      update();
      handleAppLink(Uri.parse(text));
      return;
    }
    if (RegExp(r"^\*\*.*\*\*$").hasMatch(value.left)) {
      final key = value.left.substring(2, value.left.length - 2);
      if (ComicSource.find(key) == null) return;
      context.to(() => ComicPage(sourceKey: key, id: controller.text));
      return;
    }
    _selectTag(value.left, value.right);
  }

  KeyEventResult _handleSuggestionKey(KeyEvent event) {
    if (!controller.value.composing.isValid) {
      _flushSuggestions();
    }
    return suggestions.handleKeyEvent(
      event,
      onAccept: () {
        final value = suggestions.active;
        if (value != null) _activateSuggestion(value);
      },
      onDismiss: update,
      editingValue: controller.value,
    );
  }

  void _submitSearch(String text) {
    _flushSuggestions();
    final value = suggestions.active;
    if (value != null) {
      _activateSuggestion(value);
      return;
    }
    search(text);
  }

  @override
  void initState() {
    findSearchSources();
    var defaultSearchTarget = appdata.settings['defaultSearchTarget'];
    if (defaultSearchTarget == "_aggregated_") {
      aggregatedSearch = true;
    } else if (defaultSearchTarget != null &&
        searchSources.contains(defaultSearchTarget)) {
      searchTarget = defaultSearchTarget;
    }
    controller = SearchBarController(onSearch: search);
    controller.addListener(_onControllerChanged);
    appdata.settings.addListener(updateSearchSourcesIfNeeded);
    super.initState();
  }

  @override
  void dispose() {
    _suggestionDebounce?.cancel();
    controller.removeListener(_onControllerChanged);
    focusNode.dispose();
    controller.dispose();
    suggestions.dispose();
    appdata.settings.removeListener(updateSearchSourcesIfNeeded);
    super.dispose();
  }

  void findSearchSources() {
    var all = ComicSource.all()
        .where((e) => e.searchPageData != null)
        .map((e) => e.key)
        .toList();
    var settings = appdata.settings['searchSources'];
    var sources = <String>[];
    if (settings is List) {
      for (var source in settings) {
        if (all.contains(source)) {
          sources.add(source);
        }
      }
    } else {
      sources = all;
    }
    searchSources = sources;
    if (!searchSources.contains(searchTarget)) {
      searchTarget = searchSources.firstOrNull ?? "";
    }
  }

  void updateSearchSourcesIfNeeded() {
    var old = searchSources;
    findSearchSources();
    if (old.isEqualTo(searchSources)) {
      return;
    }
    setState(() {});
  }

  void manageSearchSources() {
    showPopUpWidget(App.rootContext, setSearchSourcesWidget());
  }

  @override
  Widget build(BuildContext context) {
    SearchPage.debugBuildCount++;
    if (searchSources.isEmpty) {
      return Scaffold(
        body: SmoothCustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 280,
                child: buildSourceEmptyState(
                  context: context,
                  title: "No Search Sources",
                  onManage: manageSearchSources,
                  withAppbar: true,
                ),
              ),
            ),
            _SearchHistory(openHistory),
          ],
        ),
      );
    }
    return Scaffold(
      body: SmoothCustomScrollView(slivers: buildSlivers().toList()),
    );
  }

  Iterable<Widget> buildSlivers() sync* {
    yield SliverSearchBar(
      controller: controller,
      onChanged: _onSearchChanged,
      onSubmitted: _submitSearch,
      onKeyEvent: _handleSuggestionKey,
      focusNode: focusNode,
    );
    final showSuggestions = suggestions.isNotEmpty;
    yield SliverVisibility(
      visible: showSuggestions,
      sliver: buildSuggestions(context),
    );
    yield SliverVisibility(
      visible: !showSuggestions,
      sliver: MultiSliver(
        children: [
          buildSearchTarget(),
          SliverAnimatedPaintExtent(
            duration: AppMotion.standard(context),
            curve: AppMotion.standardCurve,
            child: buildSearchOptions(),
          ),
          _SearchHistory(openHistory),
        ],
      ),
    );
  }

  Widget buildSearchTarget() {
    var sources = searchSources.map((e) => ComicSource.find(e)!).toList();
    return SliverToBoxAdapter(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.search),
              title: Text("Search in".tl),
              trailing: IconButton(
                icon: const Icon(Icons.settings),
                onPressed: manageSearchSources,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: sources.map((e) {
                return OptionChip(
                  text: e.name,
                  isSelected: searchTarget == e.key || aggregatedSearch,
                  onTap: () {
                    if (aggregatedSearch) return;
                    setState(() {
                      searchTarget = e.key;
                      useDefaultOptions();
                    });
                  },
                );
              }).toList(),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text("Aggregated Search".tl),
              leading: Checkbox(
                value: aggregatedSearch,
                onChanged: (value) {
                  setState(() {
                    aggregatedSearch = value ?? false;
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void useDefaultOptions() {
    final searchOptions = currentSearchPageData.searchOptions ?? [];
    options = defaultSearchOptions(searchOptions);
  }

  Widget buildSearchOptions() {
    if (aggregatedSearch) {
      return const SliverToBoxAdapter(child: SizedBox());
    }

    var children = <Widget>[];

    final searchOptions = currentSearchPageData.searchOptions ?? [];
    if (searchOptions.length != options.length) {
      useDefaultOptions();
    }
    if (searchOptions.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox());
    }
    for (int i = 0; i < searchOptions.length; i++) {
      final option = searchOptions[i];
      children.add(
        SearchOptionWidget(
          option: option,
          value: options[i],
          onChanged: (value) {
            options[i] = value;
            update();
          },
          sourceKey: searchTarget,
        ),
      );
    }

    return SliverToBoxAdapter(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }

  Widget buildSuggestions(BuildContext context) {
    Widget buildItem(
      BuildContext context,
      Pair<String, TranslationType> value,
      bool selected,
      VoidCallback onHover,
    ) {
      if (value.left == "**URL**") {
        return MouseRegion(
          onEnter: (_) => onHover(),
          child: ListTile(
            selected: selected,
            selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
            selectedColor: Theme.of(context).colorScheme.onSecondaryContainer,
            leading: const Icon(Icons.link),
            title: Text("Open link".tl),
            subtitle: Text(
              controller.text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
            ),
            trailing: const Icon(Icons.arrow_right),
            onTap: () => _activateSuggestion(value),
          ),
        );
      }

      if (RegExp(r"^\*\*.*\*\*$").hasMatch(value.left)) {
        var key = value.left.substring(2, value.left.length - 2);
        var comicSource = ComicSource.find(key);
        if (comicSource == null) {
          return const SizedBox();
        }
        return MouseRegion(
          onEnter: (_) => onHover(),
          child: ListTile(
            selected: selected,
            selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
            selectedColor: Theme.of(context).colorScheme.onSecondaryContainer,
            leading: const Icon(Icons.link),
            title: Text("${"Open comic".tl}: ${comicSource.name}"),
            subtitle: Text(
              controller.text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
            ),
            trailing: const Icon(Icons.arrow_right),
            onTap: () => _activateSuggestion(value),
          ),
        );
      }

      return TagSuggestionTile(
        suggestion: value,
        selected: selected,
        onHover: onHover,
        onSelected: _selectTag,
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: TagSuggestionsHeader(
            onClear: () {
              suggestions.clear();
              update();
            },
          ),
        ),
        SliverTagSuggestionList(
          controller: suggestions,
          onSelected: _selectTag,
          itemBuilder: buildItem,
        ),
      ],
    );
  }
}

class SearchOptionWidget extends StatelessWidget {
  const SearchOptionWidget({
    super.key,
    required this.option,
    required this.value,
    required this.onChanged,
    required this.sourceKey,
  });

  final SearchOptions option;

  final String value;

  final void Function(String) onChanged;

  final String sourceKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(option.label.ts(sourceKey)),
        ),
        if (option.type == 'select')
          Wrap(
            runSpacing: 8,
            spacing: 8,
            children: option.options.entries.map((e) {
              return OptionChip(
                text: e.value.ts(sourceKey),
                isSelected: value == e.key,
                onTap: () {
                  onChanged(e.key);
                },
              );
            }).toList(),
          ),
        if (option.type == 'multi-select')
          Wrap(
            runSpacing: 8,
            spacing: 8,
            children: option.options.entries.map((e) {
              return OptionChip(
                text: e.value.ts(sourceKey),
                isSelected: (jsonDecode(value) as List).contains(e.key),
                onTap: () {
                  var list = jsonDecode(value) as List;
                  if (list.contains(e.key)) {
                    list.remove(e.key);
                  } else {
                    list.add(e.key);
                  }
                  onChanged(jsonEncode(list));
                },
              );
            }).toList(),
          ),
        if (option.type == 'dropdown')
          Select(
            current: option.options[value],
            values: option.options.values.toList(),
            onTap: (index) {
              onChanged(option.options.keys.elementAt(index));
            },
            minWidth: 96,
          ),
      ],
    );
  }
}

class _SearchHistory extends StatefulWidget {
  const _SearchHistory(this.search);

  final void Function(SearchHistoryEntry) search;

  @override
  State<_SearchHistory> createState() => _SearchHistoryState();
}

class _SearchHistoryState extends State<_SearchHistory> {
  bool get keywordOnly =>
      appdata.implicitData['keywordOnlySearchHistory'] == true;

  List<SearchHistoryEntry> get entries => keywordOnly
      ? appdata.searchHistory
            .map((word) => SearchHistoryEntry(keyword: word))
            .toList()
      : appdata.searchHistoryEntries;

  @override
  Widget build(BuildContext context) {
    final historyEntries = entries;
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        if (index == 0) {
          return const SizedBox(height: 16);
        }
        if (index == 1) {
          return ListTile(
            leading: const Icon(Icons.history),
            contentPadding: EdgeInsets.zero,
            title: Text("Search History".tl),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: keywordOnly
                      ? 'Switch to detailed search history'.tl
                      : 'Switch to keyword search history'.tl,
                  icon: Icon(keywordOnly ? Icons.manage_search : Icons.subject),
                  onPressed: () {
                    setState(() {
                      appdata.implicitData['keywordOnlySearchHistory'] =
                          !keywordOnly;
                    });
                    appdata.writeImplicitData();
                  },
                ),
                Flyout(
                  flyoutBuilder: (context) {
                    return FlyoutContent(
                      title: "Clear Search History".tl,
                      actions: [
                        FilledButton(
                          child: Text("Clear".tl),
                          onPressed: () {
                            appdata.clearSearchHistory();
                            context.pop();
                            setState(() {});
                          },
                        ),
                      ],
                    );
                  },
                  child: Builder(
                    builder: (context) {
                      return Tooltip(
                        message: "Clear".tl,
                        child: IconButton(
                          icon: const Icon(Icons.clear_all),
                          onPressed: () {
                            context
                                .findAncestorStateOfType<FlyoutState>()!
                                .show();
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        }
        return buildItem(historyEntries[index - 2]);
      }, childCount: 2 + historyEntries.length),
    ).sliverPaddingHorizontal(16);
  }

  Widget buildItem(SearchHistoryEntry entry) {
    final sourceName = entry.isAggregate
        ? 'Aggregated search'.tl
        : ComicSource.find(entry.sourceKey ?? '')?.name ?? entry.sourceName;
    void showMenu(Offset offset) {
      showMenuX(context, offset, [
        MenuEntry(
          icon: Icons.copy,
          text: 'Copy'.tl,
          onClick: () {
            Clipboard.setData(ClipboardData(text: entry.keyword));
          },
        ),
        MenuEntry(
          icon: Icons.delete,
          text: 'Delete'.tl,
          onClick: () {
            if (keywordOnly) {
              appdata.removeSearchHistory(entry.keyword);
            } else {
              appdata.removeSearchEntry(entry);
            }
            setState(() {});
          },
        ),
      ]);
    }

    return Builder(
      builder: (context) {
        return InkWell(
          onTap: () {
            widget.search(entry);
          },
          onLongPress: () {
            var renderBox = context.findRenderObject() as RenderBox;
            var offset = renderBox.localToGlobal(Offset.zero);
            showMenu(
              Offset(
                offset.dx + renderBox.size.width / 2 - 121,
                offset.dy + renderBox.size.height - 8,
              ),
            );
          },
          onSecondaryTapUp: (details) {
            showMenu(details.globalPosition);
          },
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: context.colorScheme.outlineVariant,
                  width: 2,
                ),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(entry.keyword, style: ts.s14),
                    if (!entry.isLegacy)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          sourceName,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    if (entry.labels.isNotEmpty)
                      Text(
                        entry.labels.join(' · '),
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall!.secondary(context),
                      ),
                    if (!entry.isLegacy && !entry.isAggregate)
                      Text(
                        'P${entry.page}',
                        style: Theme.of(
                          context,
                        ).textTheme.labelMedium!.tertiary(context),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ).paddingBottom(8).paddingHorizontal(4);
      },
    );
  }
}
