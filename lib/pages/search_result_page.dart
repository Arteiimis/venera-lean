import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/search_results_list.dart';
import 'package:venera/foundation/search_history.dart';
import 'package:venera/utils/search_options.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/global_state.dart';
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

  OverlayEntry? get suggestionOverlay => suggestionsController.entry;

  late _SuggestionsController suggestionsController;

  void search([String? text]) {
    if (text != null && text.trim().isNotEmpty) {
      if (suggestionsController.entry != null) {
        suggestionsController.remove();
      }
      text = checkAutoLanguage(text);
      setState(() {
        this.text = text!;
      });
      _initialPage = 1;
      _revision++;
      _remember();
      controller.currentText = text;
    }
  }

  void onChanged(String s) {
    if (ComicSource.find(sourceKey)?.enableTagsSuggestions != true) {
      return;
    }
    suggestionsController.findSuggestions();
    if (suggestionOverlay != null) {
      if (suggestionsController.suggestions.isEmpty) {
        suggestionsController.remove();
      } else {
        suggestionsController.updateWidget();
      }
    } else if (suggestionsController.suggestions.isNotEmpty) {
      suggestionsController.entry = OverlayEntry(
        builder: (context) {
          return Positioned(
            top: context.padding.top + 56,
            left: 0,
            right: 0,
            bottom: 0,
            child: Material(
              child: _Suggestions(controller: suggestionsController),
            ),
          );
        },
      );
      Overlay.of(context).insert(suggestionOverlay!);
    }
  }

  @override
  void dispose() {
    Future.microtask(() {
      suggestionsController.remove();
    });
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
    suggestionsController = _SuggestionsController(controller, sourceKey);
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
          onChanged: onChanged,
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
          if (suggestionOverlay != null) {
            suggestionsController.remove();
          }

          var previousOptions = List<String>.from(options);
          var previousSourceKey = sourceKey;
          await showDialog(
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
            controller.currentText = text;
            suggestionsController = _SuggestionsController(
              controller,
              sourceKey,
            );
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

class _SuggestionsController {
  _SuggestionsState? _state;

  final SearchBarController controller;

  final String sourceKey;

  OverlayEntry? entry;

  void updateWidget() {
    _state?.update();
  }

  void remove() {
    entry?.remove();
    entry = null;
  }

  var suggestions = <Pair<String, TranslationType>>[];

  void findSuggestions() {
    suggestions
      ..clear()
      ..addAll(findTagSuggestions(tagSuggestionQuery(controller.text)));
  }

  _SuggestionsController(this.controller, this.sourceKey);
}

class _Suggestions extends StatefulWidget {
  const _Suggestions({required this.controller});

  final _SuggestionsController controller;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  void update() {
    setState(() {});
  }

  @override
  void initState() {
    widget.controller._state = this;
    super.initState();
  }

  @override
  void didUpdateWidget(covariant _Suggestions oldWidget) {
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._state = null;
      widget.controller._state = this;
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  Widget build(BuildContext context) {
    return buildSuggestions(context);
  }

  Widget buildSuggestions(BuildContext context) {
    Widget buildItem(Pair<String, TranslationType> value) {
      return TagSuggestionTile(suggestion: value, onSelected: onSelected);
    }

    return Column(
      children: [
        TagSuggestionsHeader(
          onClear: () {
            widget.controller.suggestions.clear();
            widget.controller.remove();
          },
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: widget.controller.suggestions.length,
            itemBuilder: (context, index) =>
                buildItem(widget.controller.suggestions[index]),
          ),
        ),
      ],
    );
  }

  void onSelected(String text, TranslationType? type) {
    final controller = widget.controller.controller;
    controller.text = insertTagSuggestion(
      text: controller.text,
      tag: text,
      type: type,
      source: ComicSource.find(widget.controller.sourceKey),
    );
    widget.controller.suggestions.clear();
    widget.controller.remove();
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
          const SizedBox(height: 24),
          FilledButton(
            child: Text("Confirm".tl),
            onPressed: () {
              onChanged();
              context.pop();
            },
          ),
        ],
      ).fixWidth(double.infinity),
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
