import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/search_results_list.dart';
import 'package:venera/foundation/search_history.dart';
import 'package:venera/utils/search_options.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

class SearchResultPage extends StatefulWidget {
  const SearchResultPage({
    super.key,
    required this.text,
    required this.sourceKey,
    this.options,
    this.historyEntry,
  });

  final String text;

  final String sourceKey;

  final List<String>? options;

  final SearchHistoryEntry? historyEntry;

  @override
  State<SearchResultPage> createState() => _SearchResultPageState();
}

class _SearchResultPageState extends State<SearchResultPage> {
  late SearchBarController controller;

  late TagSuggestionController suggestions;

  final focusNode = FocusNode();

  OverlayEntry? _suggestionOverlay;

  void _removeSuggestionsOverlay() {
    _suggestionOverlay?.remove();
    _suggestionOverlay = null;
  }

  void _finishSuggestionSelection() {
    suggestions.clear();
    _removeSuggestionsOverlay();
    focusNode.requestFocus();
  }

  void _acceptActiveSuggestion() {
    final value = suggestions.active;
    if (value == null) return;
    suggestions.selectTag(
      controller,
      tag: value.left,
      type: value.right,
      source: ComicSource.find(sourceKey),
    );
    _finishSuggestionSelection();
  }

  void _onSuggestionSelected(String tag, TranslationType? type) {
    suggestions.selectTag(
      controller,
      tag: tag,
      type: type,
      source: ComicSource.find(sourceKey),
    );
    _finishSuggestionSelection();
  }

  KeyEventResult _handleSuggestionKey(KeyEvent event) {
    return suggestions.handleKeyEvent(
      event,
      onAccept: _acceptActiveSuggestion,
      onDismiss: _removeSuggestionsOverlay,
      editingValue: controller.value,
    );
  }

  void _submitSearch(String text) {
    if (suggestions.active != null) {
      _acceptActiveSuggestion();
      return;
    }
    search(text);
  }

  late String sourceKey;

  late List<String> options;

  late String text;
  int _initialPage = 1;
  int _revision = 0;
  SearchHistoryEntry? _entry;

  void _remember() {
    final source = ComicSource.find(sourceKey);
    if (source?.searchPageData == null) return;
    final definitions = source!.searchPageData!.searchOptions ?? [];
    _entry = SearchHistoryEntry(
      keyword: text,
      sourceKey: sourceKey,
      sourceName: source.name,
      options: options,
      labels: searchOptionLabels(definitions, options, sourceKey),
      schema: searchOptionsSchema(definitions),
      page: _initialPage,
    );
    appdata.rememberSearch(_entry!);
  }

  void search([String? text]) {
    if (text != null && text.trim().isNotEmpty) {
      _removeSuggestionsOverlay();
      suggestions.clear();
      text = checkAutoLanguage(text);
      if (controller.text != text) {
        controller.text = text;
      }
      setState(() {
        this.text = text!;
      });
      _initialPage = 1;
      _revision++;
      _remember();
    }
  }

  void onChanged(String s) {
    if (ComicSource.find(sourceKey)?.enableTagsSuggestions != true) {
      return;
    }
    suggestions.find(s, enabled: true);
    if (suggestions.isEmpty) {
      _removeSuggestionsOverlay();
      return;
    }
    if (_suggestionOverlay != null) {
      return;
    }
    _suggestionOverlay = OverlayEntry(
      builder: (context) {
        return Positioned(
          top: context.padding.top + 56,
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            child: _SuggestionsOverlay(
              suggestions: suggestions,
              onSelected: _onSuggestionSelected,
              onClear: () {
                suggestions.clear();
                _removeSuggestionsOverlay();
              },
            ),
          ),
        );
      },
    );
    Overlay.of(context).insert(_suggestionOverlay!);
  }

  @override
  void dispose() {
    final overlay = _suggestionOverlay;
    _suggestionOverlay = null;
    Future.microtask(() {
      overlay?.remove();
      suggestions.dispose();
    });
    controller.dispose();
    focusNode.dispose();
    unawaited(appdata.flushSearchProgress());
    super.dispose();
  }

  String checkAutoLanguage(String text) {
    var setting = appdata.settings["autoAddLanguageFilter"] ?? 'none';
    if (setting == 'none') {
      return text;
    }
    var searchSource = sourceKey;
    const enabledSources = ['nhentai', 'ehentai'];
    if (!enabledSources.contains(searchSource)) {
      return text;
    }
    if (!text.contains('language:')) {
      return '$text language:$setting';
    }
    return text;
  }

  @override
  void initState() {
    sourceKey = widget.sourceKey;
    text = widget.historyEntry == null
        ? checkAutoLanguage(widget.text)
        : widget.text;
    controller = SearchBarController(currentText: text, onSearch: search);
    options = List.of(widget.options ?? const []);
    _initialPage = widget.historyEntry?.page ?? 1;
    final changed = validateOptions();
    if (changed && widget.historyEntry != null) {
      _initialPage = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.showMessage(
            message:
                'Search options have changed. Using current defaults from page 1.'
                    .tl,
          );
        }
      });
    }
    _remember();
    suggestions = TagSuggestionController();
    super.initState();
  }

  bool validateOptions() {
    final source = ComicSource.find(sourceKey);
    if (source?.searchPageData == null) return false;
    final definitions = source!.searchPageData!.searchOptions ?? [];
    final valid = validatedSearchOptions(definitions, options);
    final changed =
        valid == null ||
        (widget.historyEntry != null &&
            widget.historyEntry!.schema != searchOptionsSchema(definitions));
    options = changed ? defaultSearchOptions(definitions) : valid;
    return changed;
  }

  @override
  Widget build(BuildContext context) {
    final source = ComicSource.find(sourceKey);
    if (source?.searchPageData == null) {
      return Scaffold(
        appBar: AppBar(title: Text(text)),
        body: Center(
          child: Text(
            'This search source is unavailable. Choose another source.'.tl,
          ),
        ),
      );
    }
    final keyword = text;
    final selectedOptions = List<String>.of(options);
    final identity = _entry!.identity;
    return Scaffold(
      body: SearchResultsList(
        key: ValueKey((text, options.join('\u0000'), sourceKey, _revision)),
        initialPage: _initialPage,
        onVisiblePage: (page) => appdata.updateSearchPage(identity, page),
        header: AppSearchBar(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          onSubmitted: _submitSearch,
          onKeyEvent: _handleSuggestionKey,
          action: buildAction(),
        ),
        loadPage: source!.searchPageData!.loadPage == null
            ? null
            : (page) => source.searchPageData!.loadPage!(
                keyword,
                page,
                selectedOptions,
              ),
        loadNext: source.searchPageData!.loadNext == null
            ? null
            : (next) => source.searchPageData!.loadNext!(
                keyword,
                next,
                selectedOptions,
              ),
      ),
    );
  }

  Widget buildAction() {
    return Tooltip(
      message: "Settings".tl,
      child: IconButton(
        icon: const Icon(Icons.tune),
        onPressed: () async {
          _removeSuggestionsOverlay();
          suggestions.clear();

          var previousOptions = List<String>.from(options);
          var previousSourceKey = sourceKey;
          await showAppDialog(
            context: context,
            useRootNavigator: true,
            builder: (context) {
              return _SearchSettingsDialog(state: this);
            },
          );
          if (!previousOptions.isEqualTo(options) ||
              previousSourceKey != sourceKey) {
            if (!mounted) return;
            text = checkAutoLanguage(controller.text);
            if (controller.text != text) {
              controller.text = text;
            }
            _removeSuggestionsOverlay();
            suggestions.clear();
            options =
                validatedSearchOptions(
                  ComicSource.find(sourceKey)!.searchPageData!.searchOptions ??
                      [],
                  options,
                ) ??
                defaultSearchOptions(
                  ComicSource.find(sourceKey)!.searchPageData!.searchOptions ??
                      [],
                );
            _initialPage = 1;
            _revision++;
            _remember();
            setState(() {});
          }
        },
      ),
    );
  }
}

class _SuggestionsOverlay extends StatelessWidget {
  const _SuggestionsOverlay({
    required this.suggestions,
    required this.onSelected,
    required this.onClear,
  });

  final TagSuggestionController suggestions;

  final void Function(String tag, TranslationType? type) onSelected;

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TagSuggestionsHeader(onClear: onClear),
        Expanded(
          child: TagSuggestionList(
            controller: suggestions,
            onSelected: onSelected,
          ),
        ),
      ],
    );
  }
}

class _SearchSettingsDialog extends StatefulWidget {
  const _SearchSettingsDialog({required this.state});

  final _SearchResultPageState state;

  @override
  State<_SearchSettingsDialog> createState() => _SearchSettingsDialogState();
}

class _SearchSettingsDialogState extends State<_SearchSettingsDialog> {
  late String searchTarget;

  late List<String> options;

  @override
  void initState() {
    searchTarget = widget.state.sourceKey;
    options = List.of(widget.state.options);
    super.initState();
  }

  void onChanged() {
    widget.state.sourceKey = searchTarget;
    widget.state.options = options;
  }

  @override
  Widget build(BuildContext context) {
    var sources = ComicSource.all();
    var enabled = appdata.settings['searchSources'] as List;
    sources.removeWhere((e) {
      return !enabled.contains(e.key);
    });
    return ContentDialog(
      title: "Settings".tl,
      content: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text("Search in".tl),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: sources.map((e) {
              return OptionChip(
                text: e.name.tl,
                isSelected: searchTarget == e.key,
                onTap: () {
                  setState(() {
                    searchTarget = e.key;
                    options.clear();
                    final searchOptions =
                        ComicSource.find(
                          searchTarget,
                        )!.searchPageData!.searchOptions ??
                        <SearchOptions>[];
                    options = defaultSearchOptions(searchOptions);
                  });
                },
              );
            }).toList(),
          ).fixWidth(double.infinity).paddingHorizontal(16),
          buildSearchOptions(),
        ],
      ).fixWidth(double.infinity).paddingBottom(8),
      actions: [
        FilledButton(
          child: Text("Confirm".tl),
          onPressed: () {
            onChanged();
            context.pop();
          },
        ),
      ],
    );
  }

  Widget buildSearchOptions() {
    var children = <Widget>[];

    final searchOptions =
        ComicSource.find(searchTarget)!.searchPageData!.searchOptions ??
        <SearchOptions>[];
    if (searchOptions.length != options.length) {
      options = defaultSearchOptions(searchOptions);
    }
    if (searchOptions.isEmpty) {
      return const SizedBox();
    }
    for (int i = 0; i < searchOptions.length; i++) {
      final option = searchOptions[i];
      children.add(
        SearchOptionWidget(
          option: option,
          value: options[i],
          onChanged: (value) {
            setState(() {
              options[i] = value;
            });
          },
          sourceKey: searchTarget,
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}
