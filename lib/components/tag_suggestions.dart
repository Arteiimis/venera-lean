part of 'components.dart';

/// Matches against the in-memory [TagsTranslation] tables, so suggestions never
/// wait on the network and every search surface offers the same candidates.
///
/// [query] is the word being typed, not the whole input.
List<Pair<String, TranslationType>> findTagSuggestions(
  String query, {
  int limit = 100,
}) {
  final result = <Pair<String, TranslationType>>[];
  if (query.removeAllBlank.isEmpty) {
    return result;
  }

  void find(Map<String, String> tags, TranslationType type) {
    for (final entry in tags.entries) {
      if (result.length >= limit) {
        return;
      }
      if (_tagSuggestionMatches(query, entry.key, entry.value)) {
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

/// Replaces the word(s) the user is typing with [tag], keeping a trailing space
/// so the next tag can be suggested without typing a separator first.
String insertTagSuggestion({
  required String text,
  required String tag,
  required TranslationType? type,
  required ComicSource? source,
}) {
  final words = text.split(' ');
  final lastTwo = words.length >= 2
      ? '${words[words.length - 2]} ${words[words.length - 1]}'
      : null;
  final replaced =
      lastTwo != null &&
          _tagSuggestionMatches(lastTwo, tag, tag.translateTagsToCN)
      ? text.replaceLast(lastTwo, '')
      : text.replaceLast(words.last, '');

  String insert;
  if (source?.onTagSuggestionSelected != null) {
    insert = source!.onTagSuggestionSelected!(type?.name ?? '', tag);
  } else {
    // Sites that accept tag expressions (e-hentai, exhentai) group multi-word
    // tags with double quotes; single quotes are searched literally.
    final value = tag.contains(' ') ? '"$tag"' : tag;
    insert = type == null ? value : '${type.name}:$value';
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
