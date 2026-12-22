part of 'components.dart';

/// The longest names in the dictionary run to 15 words, but a user picks a
/// candidate long before that; capping the span keeps one keystroke from
/// scanning every table once per typed word.
const _maxTagSuggestionWords = 8;

/// Matches against the in-memory [TagsTranslation] tables, so suggestions never
/// wait on the network and every search surface offers the same candidates.
///
/// [text] is the whole input, not one word: the longest trailing span that
/// matches something wins, so `big b` narrows to `big breasts` instead of
/// listing every tag that starts with `b`. A leading namespace such as
/// `female:` restricts the search to that table.
List<Pair<String, TranslationType>> findTagSuggestions(
  String text, {
  int limit = 100,
}) {
  for (final span in _trailingSpans(text)) {
    final split = _splitTagNamespace(span);
    if (split.right.removeAllBlank.isEmpty) {
      continue;
    }
    final matches = _findTagMatches(split.left, split.right, limit);
    if (matches.isNotEmpty) {
      return matches;
    }
  }
  return const [];
}

/// Trailing word spans of [text], longest first.
Iterable<String> _trailingSpans(String text) sync* {
  final words = text.split(' ');
  final longest = words.length < _maxTagSuggestionWords
      ? words.length
      : _maxTagSuggestionWords;
  for (var count = longest; count >= 1; count--) {
    yield words.sublist(words.length - count).join(' ');
  }
}

List<Pair<String, TranslationType>> _findTagMatches(
  String? namespace,
  String text,
  int limit,
) {
  final result = <Pair<String, TranslationType>>[];
  final seen = <String>{};

  void find(Map<String, String> tags, TranslationType type) {
    if (namespace != null && namespace != type.name) {
      return;
    }
    for (final entry in tags.entries) {
      if (result.length >= limit) {
        return;
      }
      if (seen.contains(entry.key) ||
          !_tagSuggestionMatches(text, entry.key, entry.value)) {
        continue;
      }
      seen.add(entry.key);
      result.add(Pair(entry.key, type));
    }
  }

  find(TagsTranslation.femaleTags, TranslationType.female);
  find(TagsTranslation.maleTags, TranslationType.male);
  find(TagsTranslation.parodyTags, TranslationType.parody);
  find(TagsTranslation.characterTranslations, TranslationType.character);
  find(TagsTranslation.otherTags, TranslationType.other);
  find(TagsTranslation.mixedTags, TranslationType.mixed);
  find(TagsTranslation.locationTags, TranslationType.location);
  find(TagsTranslation.languageTranslations, TranslationType.language);
  find(TagsTranslation.artistTags, TranslationType.artist);
  find(TagsTranslation.groupTags, TranslationType.group);
  find(TagsTranslation.cosplayerTags, TranslationType.cosplayer);
  find(TagsTranslation.reclassTags, TranslationType.reclass);
  return result;
}

bool _tagSuggestionMatches(String query, String tag, String translation) {
  if (tag.startsWith(query)) {
    return true;
  }
  if (tag.contains(' ')) {
    final lastWord = tag.substring(tag.lastIndexOf(' ') + 1);
    if (lastWord.startsWith(query)) {
      return true;
    }
  }
  return translation.contains(query);
}

/// Only full names from [TranslationType] are recognised; site-specific short
/// aliases such as e-hentai's `f:` are left alone because the app cannot know
/// which source invented them.
Pair<String?, String> _splitTagNamespace(String text) {
  final index = text.indexOf(':');
  if (index > 0) {
    final namespace = text.substring(0, index).toLowerCase();
    if (TranslationType.values.any((type) => type.name == namespace)) {
      return Pair(namespace, text.substring(index + 1));
    }
  }
  return Pair(null, text);
}

/// Replaces the matched trailing span with [tag], keeping a trailing space so
/// the next tag can be suggested without typing a separator first.
///
/// A namespace the user typed by hand wins over [type]: `female:big` becomes
/// `female:"big breasts"`, not `female:female:"big breasts"`.
String insertTagSuggestion({
  required String text,
  required String tag,
  required TranslationType? type,
  required ComicSource? source,
}) {
  String? replacedSpan;
  String? typedNamespace;
  for (final span in _trailingSpans(text)) {
    final split = _splitTagNamespace(span);
    if (split.right.removeAllBlank.isEmpty) {
      continue;
    }
    final translation = type == null
        ? tag.translateTagsToCN
        : TagsTranslation.translationFor(tag, type);
    if (_tagSuggestionMatches(split.right, tag, translation)) {
      replacedSpan = span;
      typedNamespace = split.left;
      break;
    }
  }

  final replaced = replacedSpan == null
      ? text
      : text.replaceLast(replacedSpan, '');
  final namespace = typedNamespace ?? type?.name;
  String insert;
  if (source?.onTagSuggestionSelected != null) {
    insert = source!.onTagSuggestionSelected!(namespace ?? '', tag);
  } else {
    // Sites that accept tag expressions (e-hentai, exhentai) group multi-word
    // tags with double quotes; single quotes are searched literally.
    final value = tag.contains(' ') ? '"$tag"' : tag;
    insert = namespace == null ? value : '$namespace:$value';
  }
  return '$replaced$insert ';
}

class TagSuggestionController extends ChangeNotifier {
  final List<Pair<String, TranslationType>> suggestions = [];

  int _activeIndex = -1;

  int _scrollRequest = 0;

  int get activeIndex => _activeIndex;

  int get scrollRequest => _scrollRequest;

  bool get isEmpty => suggestions.isEmpty;

  bool get isNotEmpty => suggestions.isNotEmpty;

  Pair<String, TranslationType>? get active =>
      _activeIndex >= 0 && _activeIndex < suggestions.length
      ? suggestions[_activeIndex]
      : null;

  void find(String text, {required bool enabled, int limit = 100}) {
    suggestions
      ..clear()
      ..addAll(enabled ? findTagSuggestions(text, limit: limit) : const []);
    _activeIndex = -1;
    notifyListeners();
  }

  void setAll(Iterable<Pair<String, TranslationType>> values) {
    suggestions
      ..clear()
      ..addAll(values);
    _activeIndex = -1;
    notifyListeners();
  }

  void clear() {
    if (suggestions.isEmpty && _activeIndex == -1) return;
    suggestions.clear();
    _activeIndex = -1;
    notifyListeners();
  }

  void setActive(int index) {
    if (index < -1 || index >= suggestions.length) return;
    if (_activeIndex == index) return;
    _activeIndex = index;
    notifyListeners();
  }

  void move(int delta) {
    if (suggestions.isEmpty) return;
    final next = delta > 0
        ? (_activeIndex < 0 ? 0 : (_activeIndex + 1) % suggestions.length)
        : (_activeIndex < 0
              ? suggestions.length - 1
              : (_activeIndex - 1 + suggestions.length) % suggestions.length);
    _activeIndex = next;
    _scrollRequest++;
    notifyListeners();
  }

  void selectTag(
    SearchBarController controller, {
    required String tag,
    required TranslationType? type,
    ComicSource? source,
  }) {
    controller.text = insertTagSuggestion(
      text: controller.text,
      tag: tag,
      type: type,
      source: source,
    );
  }

  void acceptTag(SearchBarController controller, {ComicSource? source}) {
    final value = active;
    if (value == null) return;
    selectTag(controller, tag: value.left, type: value.right, source: source);
  }

  KeyEventResult handleKeyEvent(
    KeyEvent event, {
    required VoidCallback onAccept,
    VoidCallback? onDismiss,
    TextEditingValue? editingValue,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (editingValue?.composing.isValid ?? false) {
      return KeyEventResult.ignored;
    }
    if (suggestions.isEmpty) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      move(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      if (active == null) move(1);
      onAccept();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      clear();
      onDismiss?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

typedef TagSuggestionItemBuilder =
    Widget Function(
      BuildContext context,
      Pair<String, TranslationType> suggestion,
      bool selected,
      VoidCallback onHover,
    );

mixin _TagSuggestionScrollMixin<T extends StatefulWidget> on State<T> {
  TagSuggestionController get suggestions;

  final _itemKeys = <int, GlobalKey>{};

  int _lastScrollRequest = 0;

  void startSuggestionScroll() {
    _lastScrollRequest = suggestions.scrollRequest;
    suggestions.addListener(_onSuggestionsChanged);
  }

  void stopSuggestionScroll() {
    suggestions.removeListener(_onSuggestionsChanged);
  }

  GlobalKey keyFor(int index) => _itemKeys.putIfAbsent(index, GlobalKey.new);

  void _onSuggestionsChanged() {
    if (!mounted) return;
    final active = suggestions.activeIndex;
    if (suggestions.isEmpty) {
      _itemKeys.clear();
    }
    if (suggestions.scrollRequest != _lastScrollRequest) {
      _lastScrollRequest = suggestions.scrollRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final context = _itemKeys[active]?.currentContext;
        if (context != null) {
          Scrollable.ensureVisible(context, alignment: 0.5);
        }
      });
    }
    setState(() {});
  }
}

Widget _defaultSuggestionItem(
  BuildContext context,
  Pair<String, TranslationType> suggestion,
  bool selected,
  VoidCallback onHover,
  void Function(String tag, TranslationType? type) onSelected,
) {
  return TagSuggestionTile(
    suggestion: suggestion,
    selected: selected,
    onHover: onHover,
    onSelected: onSelected,
  );
}

class TagSuggestionList extends StatefulWidget {
  const TagSuggestionList({
    super.key,
    required this.controller,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.itemBuilder,
  });

  final TagSuggestionController controller;

  final void Function(String tag, TranslationType? type) onSelected;

  final EdgeInsetsGeometry padding;

  final TagSuggestionItemBuilder? itemBuilder;

  @override
  State<TagSuggestionList> createState() => _TagSuggestionListState();
}

class _TagSuggestionListState extends State<TagSuggestionList>
    with _TagSuggestionScrollMixin {
  @override
  TagSuggestionController get suggestions => widget.controller;

  @override
  void initState() {
    super.initState();
    startSuggestionScroll();
  }

  @override
  void didUpdateWidget(covariant TagSuggestionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      stopSuggestionScroll();
      startSuggestionScroll();
    }
  }

  @override
  void dispose() {
    stopSuggestionScroll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListView.builder(
      padding: widget.padding,
      itemCount: controller.suggestions.length,
      itemBuilder: (context, index) {
        final suggestion = controller.suggestions[index];
        final selected = index == controller.activeIndex;
        void onHover() => controller.setActive(index);
        final item =
            widget.itemBuilder?.call(context, suggestion, selected, onHover) ??
            _defaultSuggestionItem(
              context,
              suggestion,
              selected,
              onHover,
              widget.onSelected,
            );
        return KeyedSubtree(key: keyFor(index), child: item);
      },
    );
  }
}

class SliverTagSuggestionList extends StatefulWidget {
  const SliverTagSuggestionList({
    super.key,
    required this.controller,
    required this.onSelected,
    this.itemBuilder,
  });

  final TagSuggestionController controller;

  final void Function(String tag, TranslationType? type) onSelected;

  final TagSuggestionItemBuilder? itemBuilder;

  @override
  State<SliverTagSuggestionList> createState() =>
      _SliverTagSuggestionListState();
}

class _SliverTagSuggestionListState extends State<SliverTagSuggestionList>
    with _TagSuggestionScrollMixin {
  @override
  TagSuggestionController get suggestions => widget.controller;

  @override
  void initState() {
    super.initState();
    startSuggestionScroll();
  }

  @override
  void didUpdateWidget(covariant SliverTagSuggestionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      stopSuggestionScroll();
      startSuggestionScroll();
    }
  }

  @override
  void dispose() {
    stopSuggestionScroll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final suggestion = controller.suggestions[index];
        final selected = index == controller.activeIndex;
        void onHover() => controller.setActive(index);
        final item =
            widget.itemBuilder?.call(context, suggestion, selected, onHover) ??
            _defaultSuggestionItem(
              context,
              suggestion,
              selected,
              onHover,
              widget.onSelected,
            );
        return KeyedSubtree(key: keyFor(index), child: item);
      }, childCount: controller.suggestions.length),
    );
  }
}

class TagSuggestionTile extends StatelessWidget {
  const TagSuggestionTile({
    super.key,
    required this.suggestion,
    required this.onSelected,
    this.selected = false,
    this.onHover,
  });

  final Pair<String, TranslationType> suggestion;

  final void Function(String tag, TranslationType? type) onSelected;

  final bool selected;

  final VoidCallback? onHover;

  @override
  Widget build(BuildContext context) {
    final showMethod = context.contentSize == ContentSize.compact;
    final showTranslation = App.locale.languageCode == 'zh';
    final translation = TagsTranslation.translationTagWithNamespace(
      suggestion.left,
      suggestion.right.name,
    );
    return MouseRegion(
      onEnter: (_) => onHover?.call(),
      child: ListTile(
        selected: selected,
        selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
        selectedColor: Theme.of(context).colorScheme.onSecondaryContainer,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(child: Text(suggestion.left, maxLines: 2)),
            if (!showMethod) const SizedBox(width: 12),
            if (!showMethod && showTranslation)
              Text(
                translation,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
          ],
        ),
        subtitle: showMethod && showTranslation ? Text(translation) : null,
        trailing: Text(
          suggestion.right.name,
          style: const TextStyle(fontSize: 13).secondary(context),
        ),
        onTap: () => onSelected(suggestion.left, suggestion.right),
      ),
    );
  }
}

class TagSuggestionsHeader extends StatelessWidget {
  const TagSuggestionsHeader({super.key, required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.hub_outlined),
      title: Text("Suggestions".tl),
      trailing: Tooltip(
        message: "Clear".tl,
        child: IconButton(
          icon: const Icon(Icons.clear_all),
          onPressed: onClear,
        ),
      ),
    );
  }
}
