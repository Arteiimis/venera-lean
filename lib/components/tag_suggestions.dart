part of 'components.dart';

/// Matches against the in-memory [TagsTranslation] tables, so suggestions never
/// wait on the network and every search surface offers the same candidates.
///
/// [query] is the word being typed, not the whole input. A leading namespace
/// such as `female:` restricts the search to that table instead of hiding
/// every candidate.
List<Pair<String, TranslationType>> findTagSuggestions(
  String query, {
  int limit = 100,
}) {
  final result = <Pair<String, TranslationType>>[];
  final split = _splitTagNamespace(query);
  final namespace = split.left;
  final text = split.right;
  if (text.removeAllBlank.isEmpty) {
    return result;
  }

  void find(Map<String, String> tags, TranslationType type) {
    if (namespace != null && namespace != type.name) {
      return;
    }
    for (final entry in tags.entries) {
      if (result.length >= limit) {
        return;
      }
      if (_tagSuggestionMatches(text, entry.key, entry.value)) {
        result.add(Pair(entry.key, type));
      }
    }
  }

  find(TagsTranslation.femaleTags, TranslationType.female);
  find(TagsTranslation.maleTags, TranslationType.male);
  find(TagsTranslation.parodyTags, TranslationType.parody);
  find(TagsTranslation.characterTranslations, TranslationType.character);
  find(TagsTranslation.otherTags, TranslationType.other);
  find(TagsTranslation.mixedTags, TranslationType.mixed);
  find(TagsTranslation.languageTranslations, TranslationType.language);
  find(TagsTranslation.artistTags, TranslationType.artist);
  find(TagsTranslation.groupTags, TranslationType.group);
  find(TagsTranslation.cosplayerTags, TranslationType.cosplayer);
  find(TagsTranslation.reclassTags, TranslationType.reclass);
  return result;
}

bool _tagSuggestionMatches(String query, String tag, String translation) {
  if (tag.length >= query.length && tag.substring(0, query.length) == query) {
    return true;
  }
  if (tag.contains(' ')) {
    final lastWord = tag.split(' ').last;
    if (lastWord.length >= query.length &&
        lastWord.substring(0, query.length) == query) {
      return true;
    }
  }
  return translation.length >= query.length && translation.contains(query);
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

/// The span a suggestion should match. Usually the word being typed, but a
/// namespace typed before a space stays attached: `female:big b` keeps its
/// prefix instead of degrading to `b` and searching every table.
String tagSuggestionQuery(String text) {
  final words = text.split(' ');
  final last = words.last;
  if (words.length >= 2 && _splitTagNamespace(last).left == null) {
    final previous = words[words.length - 2];
    if (_splitTagNamespace(previous).left != null) {
      return '$previous $last';
    }
  }
  return last;
}

/// Replaces the word(s) the user is typing with [tag], keeping a trailing space
/// so the next tag can be suggested without typing a separator first.
///
/// A namespace the user typed by hand wins over [type]: `female:big` becomes
/// `female:"big breasts"`, not `female:female:"big breasts"`.
String insertTagSuggestion({
  required String text,
  required String tag,
  required TranslationType? type,
  required ComicSource? source,
}) {
  final words = text.split(' ');
  final lastWord = words.last;
  final typedNamespace = _splitTagNamespace(lastWord).left;

  String replaced;
  if (words.length >= 2) {
    final lastTwo = '${words[words.length - 2]} $lastWord';
    if (_tagSuggestionMatches(
      _splitTagNamespace(lastTwo).right,
      tag,
      tag.translateTagsToCN,
    )) {
      replaced = text.replaceLast(lastTwo, '');
    } else {
      replaced = text.replaceLast(lastWord, '');
    }
  } else {
    replaced = text.replaceLast(lastWord, '');
  }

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

class TagSuggestionTile extends StatelessWidget {
  const TagSuggestionTile({
    super.key,
    required this.suggestion,
    required this.onSelected,
  });

  final Pair<String, TranslationType> suggestion;

  final void Function(String tag, TranslationType? type) onSelected;

  @override
  Widget build(BuildContext context) {
    final showMethod = MediaQuery.of(context).size.width < 600;
    final showTranslation = App.locale.languageCode == 'zh';
    final translation = TagsTranslation.translationTagWithNamespace(
      suggestion.left,
      suggestion.right.name,
    );
    return ListTile(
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
