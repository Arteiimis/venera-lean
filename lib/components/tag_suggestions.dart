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
  return _TagSuggestionIndex.current.query(namespace, text, limit);
}

class _TagRecord {
  const _TagRecord(this.tag, this.translation, this.type, this.lastWord);

  final String tag;
  final String translation;
  final TranslationType type;
  final String? lastWord;
}

@visibleForTesting
int tagSuggestionIndexBuilds = 0;

class _TagSuggestionIndex {
  _TagSuggestionIndex._(this._tables, this._records) {
    _tagOrder = List<int>.generate(_records.length, (i) => i)
      ..sort((a, b) {
        final byTag = _records[a].tag.compareTo(_records[b].tag);
        return byTag != 0 ? byTag : a.compareTo(b);
      });
    _lastWordOrder =
        [
          for (var i = 0; i < _records.length; i++)
            if (_records[i].lastWord != null) i,
        ]..sort((a, b) {
          final byWord = _records[a].lastWord!.compareTo(_records[b].lastWord!);
          return byWord != 0 ? byWord : a.compareTo(b);
        });
    for (var i = 0; i < _records.length; i++) {
      final seenUnits = <int>{};
      for (final unit in _records[i].translation.codeUnits) {
        if (seenUnits.add(unit)) {
          (_translationPostings[unit] ??= <int>[]).add(i);
        }
      }
    }
  }

  static const _types = [
    TranslationType.female,
    TranslationType.male,
    TranslationType.parody,
    TranslationType.character,
    TranslationType.other,
    TranslationType.mixed,
    TranslationType.location,
    TranslationType.language,
    TranslationType.artist,
    TranslationType.group,
    TranslationType.cosplayer,
    TranslationType.reclass,
  ];

  static _TagSuggestionIndex? _cached;

  static _TagSuggestionIndex get current {
    final tables = [
      TagsTranslation.femaleTags,
      TagsTranslation.maleTags,
      TagsTranslation.parodyTags,
      TagsTranslation.characterTranslations,
      TagsTranslation.otherTags,
      TagsTranslation.mixedTags,
      TagsTranslation.locationTags,
      TagsTranslation.languageTranslations,
      TagsTranslation.artistTags,
      TagsTranslation.groupTags,
      TagsTranslation.cosplayerTags,
      TagsTranslation.reclassTags,
    ];
    final cached = _cached;
    if (cached != null && _sameTables(cached._tables, tables)) {
      return cached;
    }
    return _cached = _build(tables);
  }

  static bool _sameTables(
    List<Map<String, String>> a,
    List<Map<String, String>> b,
  ) {
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i]) || a[i].length != b[i].length) {
        return false;
      }
    }
    return true;
  }

  static _TagSuggestionIndex _build(List<Map<String, String>> tables) {
    tagSuggestionIndexBuilds++;
    final records = <_TagRecord>[];
    for (var i = 0; i < tables.length; i++) {
      final type = _types[i];
      for (final entry in tables[i].entries) {
        final tag = entry.key;
        final lastWord = tag.contains(' ')
            ? tag.substring(tag.lastIndexOf(' ') + 1)
            : null;
        records.add(_TagRecord(tag, entry.value, type, lastWord));
      }
    }
    return _TagSuggestionIndex._(tables, records);
  }

  final List<Map<String, String>> _tables;
  final List<_TagRecord> _records;
  late final List<int> _tagOrder;
  late final List<int> _lastWordOrder;
  final _translationPostings = <int, List<int>>{};

  List<Pair<String, TranslationType>> query(
    String? namespace,
    String text,
    int limit,
  ) {
    if (limit <= 0 || text.isEmpty) return const [];
    final candidates = <int>{};
    _addPrefixMatches(candidates, text, _tagOrder, (r) => r.tag);
    _addPrefixMatches(
      candidates,
      text,
      _lastWordOrder,
      (r) => r.lastWord ?? '',
    );
    final posting = _shortestPosting(text);
    if (posting != null) {
      for (final index in posting) {
        if (_records[index].translation.contains(text)) {
          candidates.add(index);
        }
      }
    }
    if (candidates.isEmpty) return const [];
    final ordered = candidates.toList()..sort();
    final result = <Pair<String, TranslationType>>[];
    final seen = <String>{};
    for (final index in ordered) {
      final record = _records[index];
      if (namespace != null && record.type.name != namespace) continue;
      if (seen.contains(record.tag)) continue;
      if (!_tagSuggestionMatches(text, record.tag, record.translation)) {
        continue;
      }
      seen.add(record.tag);
      result.add(Pair(record.tag, record.type));
      if (result.length >= limit) break;
    }
    return result;
  }

  List<int>? _shortestPosting(String text) {
    List<int>? shortest;
    for (final unit in text.codeUnits) {
      final posting = _translationPostings[unit];
      if (posting == null) return null;
      if (shortest == null || posting.length < shortest.length) {
        shortest = posting;
      }
    }
    return shortest;
  }

  void _addPrefixMatches(
    Set<int> out,
    String text,
    List<int> order,
    String Function(_TagRecord) field,
  ) {
    var lo = 0;
    var hi = order.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (field(_records[order[mid]]).compareTo(text) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < order.length; i++) {
      final index = order[i];
      if (!field(_records[index]).startsWith(text)) break;
      out.add(index);
    }
  }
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

  bool setAll(
    Iterable<Pair<String, TranslationType>> values, {
    bool forceNotify = false,
  }) {
    final next = values is List<Pair<String, TranslationType>>
        ? values
        : values.toList(growable: false);
    var sameItems = next.length == suggestions.length;
    if (sameItems) {
      for (var i = 0; i < next.length; i++) {
        if (!_sameSuggestion(next[i], suggestions[i])) {
          sameItems = false;
          break;
        }
      }
    }
    if (sameItems) {
      final hadActive = _activeIndex != -1;
      if (hadActive) _activeIndex = -1;
      if (forceNotify || hadActive) notifyListeners();
      return false;
    }
    suggestions
      ..clear()
      ..addAll(next);
    _activeIndex = -1;
    notifyListeners();
    return true;
  }

  static bool _sameSuggestion(
    Pair<String, TranslationType> a,
    Pair<String, TranslationType> b,
  ) {
    return a.left == b.left && a.right == b.right;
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

  final _itemKeys = <String, GlobalKey>{};

  int _lastScrollRequest = 0;

  static String _itemKey(Pair<String, TranslationType> suggestion) =>
      '${suggestion.right.name}\u0000${suggestion.left}';

  void startSuggestionScroll() {
    _lastScrollRequest = suggestions.scrollRequest;
    suggestions.addListener(_onSuggestionsChanged);
  }

  void stopSuggestionScroll() {
    suggestions.removeListener(_onSuggestionsChanged);
  }

  GlobalKey keyFor(int index) {
    final key = _itemKey(suggestions.suggestions[index]);
    return _itemKeys.putIfAbsent(key, GlobalKey.new);
  }

  int? indexOfKey(Key key) {
    String? itemKey;
    for (final entry in _itemKeys.entries) {
      if (entry.value == key) {
        itemKey = entry.key;
        break;
      }
    }
    if (itemKey == null) return null;
    final list = suggestions.suggestions;
    for (var i = 0; i < list.length; i++) {
      if (_itemKey(list[i]) == itemKey) return i;
    }
    return null;
  }

  void _onSuggestionsChanged() {
    if (!mounted) return;
    final active = suggestions.activeIndex;
    if (suggestions.isEmpty) {
      _itemKeys.clear();
    } else {
      final alive = {
        for (final suggestion in suggestions.suggestions) _itemKey(suggestion),
      };
      _itemKeys.removeWhere((key, _) => !alive.contains(key));
    }
    if (suggestions.scrollRequest != _lastScrollRequest) {
      _lastScrollRequest = suggestions.scrollRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final list = suggestions.suggestions;
        if (active < 0 || active >= list.length) return;
        final context = _itemKeys[_itemKey(list[active])]?.currentContext;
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
      findChildIndexCallback: (key) => indexOfKey(key),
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
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final suggestion = controller.suggestions[index];
          final selected = index == controller.activeIndex;
          void onHover() => controller.setActive(index);
          final item =
              widget.itemBuilder?.call(
                context,
                suggestion,
                selected,
                onHover,
              ) ??
              _defaultSuggestionItem(
                context,
                suggestion,
                selected,
                onHover,
                widget.onSelected,
              );
          return KeyedSubtree(key: keyFor(index), child: item);
        },
        childCount: controller.suggestions.length,
        findChildIndexCallback: (key) => indexOfKey(key),
      ),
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
