part of 'favorites_page.dart';

/// Server-side search inside one network favorite source.
///
/// The scope bar switches between all favorites and a single folder without
/// leaving the page. Only reachable when the source implements
/// [FavoriteData.search] or [FavoriteData.searchNext].
class NetworkFavoritesSearchPage extends StatefulWidget {
  const NetworkFavoritesSearchPage({
    required this.data,
    required this.title,
    this.initialFolder,
    this.initialFolderLabel,
    this.folders,
    this.controller,
    super.key,
  });

  final FavoriteData data;

  final FavoritesController? controller;

  final String title;

  /// Folder id selected first, null for all favorites.
  final String? initialFolder;

  /// Shown for [initialFolder] until it can be resolved from [folders].
  final String? initialFolderLabel;

  /// Already loaded folder list, so opening the search does not fetch it again.
  final Map<String, String>? folders;

  @override
  State<NetworkFavoritesSearchPage> createState() =>
      _NetworkFavoritesSearchPageState();
}

class _NetworkFavoritesSearchPageState
    extends State<NetworkFavoritesSearchPage> {
  final textController = SearchBarController();

  final focusNode = FocusNode();

  var comicListKey = GlobalKey<ComicListState>();

  final suggestions = TagSuggestionController();

  String keyword = "";

  String? scope;

  Map<String, String> folders = {};

  int loadedComics = 0;

  bool loadedAnyPage = false;

  int request = 0;

  String? get effectiveFolder =>
      widget.data.multiFolder ? (scope ?? widget.data.allFavoritesId) : null;

  bool get supportsSuggestions =>
      ComicSource.find(widget.data.key)?.enableTagsSuggestions == true;

  @override
  void initState() {
    scope = widget.initialFolder;
    if (widget.folders != null) {
      folders = Map.of(widget.folders!);
    } else if (widget.data.multiFolder && widget.data.loadFolders != null) {
      loadFolders();
    }
    super.initState();
  }

  @override
  void dispose() {
    textController.dispose();
    focusNode.dispose();
    suggestions.dispose();
    super.dispose();
  }

  Future<void> loadFolders() async {
    final res = await widget.data.loadFolders!();
    if (!mounted) {
      return;
    }
    setState(() {
      if (!res.error) {
        folders = res.data;
      }
    });
  }

  /// Folder id to label map. A source that reports its "all" entry from
  /// [FavoriteData.loadFolders] keeps that name; otherwise a generic entry is
  /// added and passed as [FavoriteData.allFavoritesId] (or null).
  Map<String?, String> get scopeOptions {
    final all = widget.data.allFavoritesId;
    final options = <String?, String>{
      all: all != null && folders.containsKey(all) ? folders[all]! : "All".tl,
    };
    for (final entry in folders.entries) {
      if (entry.key == all) {
        continue;
      }
      options[entry.key] = entry.value;
    }
    final initial = widget.initialFolder;
    if (initial != null && !options.containsKey(initial)) {
      options[initial] = widget.initialFolderLabel ?? "Current folder".tl;
    }
    return options;
  }

  bool isScopeSelected(String? key) =>
      (scope ?? widget.data.allFavoritesId) == key;

  void selectScope(String? key) {
    if (isScopeSelected(key)) {
      return;
    }
    setState(() {
      scope = key;
      if (keyword.isNotEmpty) {
        restart();
      }
    });
  }

  void restart() {
    loadedComics = 0;
    loadedAnyPage = false;
    request++;
    comicListKey = GlobalKey<ComicListState>();
  }

  void submit([String? value]) {
    final text = (value ?? textController.text).trim();
    if (text.isEmpty) {
      return;
    }
    FocusScope.of(context).unfocus();
    suggestions.clear();
    setState(() {
      keyword = text;
      restart();
    });
  }

  void updateSuggestions(String value) {
    suggestions.find(value, enabled: supportsSuggestions);
    setState(() {});
  }

  void insertSuggestion(String tag, TranslationType? type) {
    final text = insertTagSuggestion(
      text: textController.text,
      tag: tag,
      type: type,
      source: ComicSource.find(widget.data.key),
    );
    setState(() {
      textController.text = text;
      suggestions.clear();
    });
    focusNode.requestFocus();
  }

  void _acceptActiveSuggestion() {
    final value = suggestions.active;
    if (value == null) return;
    insertSuggestion(value.left, value.right);
  }

  void _submitSuggestionOrSearch(String value) {
    if (suggestions.active != null) {
      _acceptActiveSuggestion();
      return;
    }
    submit(value);
  }

  KeyEventResult _handleSuggestionKey(KeyEvent event) {
    return suggestions.handleKeyEvent(
      event,
      onAccept: _acceptActiveSuggestion,
      onDismiss: () {
        if (mounted) setState(() {});
      },
      editingValue: textController.value,
    );
  }

  Future<Res<List<Comic>>> _record(
    int submitted,
    Future<Res<List<Comic>>> future,
  ) async {
    final res = await _markOnlineFavorites(widget.data.key, future);
    if (mounted && res.success && submitted == request) {
      setState(() {
        loadedAnyPage = true;
        loadedComics += res.data.length;
      });
    }
    return res;
  }

  Widget buildSearchBar() {
    return Appbar(
      style: context.width < changePoint
          ? AppbarStyle.shadow
          : AppbarStyle.blur,
      leading: widget.controller?.buildPageLeading(context),
      title: SearchField(
        controller: textController,
        focusNode: focusNode,
        autofocus: true,
        hintText: widget.title.isEmpty
            ? "Search".tl
            : "Search in @s".tlParams({'s': widget.title}),
        onChanged: updateSuggestions,
        onSubmitted: _submitSuggestionOrSearch,
        onKeyEvent: _handleSuggestionKey,
      ),
      actions: [
        Tooltip(
          message: "Search".tl,
          child: IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => submit(),
          ),
        ),
      ],
    );
  }

  Widget buildScopeBar() {
    final options = scopeOptions;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final entry in options.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OptionChip(
                  text: entry.value,
                  isSelected: isScopeSelected(entry.key),
                  onTap: () => selectScope(entry.key),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget buildSuggestions() {
    return Column(
      children: [
        TagSuggestionsHeader(
          onClear: () {
            setState(() {
              suggestions.clear();
            });
          },
        ),
        Expanded(
          child: TagSuggestionList(
            controller: suggestions,
            onSelected: insertSuggestion,
          ),
        ),
      ],
    );
  }

  Widget buildEmpty() {
    final allFavorites = widget.data.multiFolder && effectiveFolder == null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          allFavorites
              ? "Enter a keyword to search all favorites".tl
              : "Enter a keyword to search this folder".tl,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.colorScheme.outline),
        ),
      ),
    );
  }

  Widget buildResults() {
    final data = widget.data;
    final submitted = request;
    final folder = effectiveFolder;
    return ComicList(
      key: comicListKey,
      loadPage: data.search == null
          ? null
          : (page) => _record(submitted, data.search!(keyword, page, folder)),
      loadNext: data.search != null || data.searchNext == null
          ? null
          : (next) =>
                _record(submitted, data.searchNext!(keyword, next, folder)),
      menuBuilder: (comic) {
        return [
          MenuEntry(
            icon: Icons.delete_outline,
            text: "Remove".tl,
            onClick: () async {
              final removed = await _deleteComic(
                comic.id,
                null,
                comic.sourceKey,
                comic.favoriteId,
              );
              if (removed) {
                comicListKey.currentState?.remove(comic);
                setState(() {
                  loadedComics = max(0, loadedComics - 1);
                });
              }
            },
          ),
        ];
      },
      trailingSliver: loadedAnyPage && loadedComics == 0
          ? SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    "No results".tl,
                    style: TextStyle(color: context.colorScheme.outline),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (suggestions.isNotEmpty) {
      body = buildSuggestions();
    } else if (keyword.isEmpty) {
      body = buildEmpty();
    } else {
      body = buildResults();
    }
    return Scaffold(
      body: Column(
        children: [
          buildSearchBar(),
          if (widget.data.multiFolder) buildScopeBar(),
          Expanded(child: body),
        ],
      ),
    );
  }
}
