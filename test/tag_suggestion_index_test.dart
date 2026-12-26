import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/global_state.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

const _maxReferenceWords = 8;

Iterable<String> _trailingSpans(String text) sync* {
  final words = text.split(' ');
  final longest = words.length < _maxReferenceWords
      ? words.length
      : _maxReferenceWords;
  for (var count = longest; count >= 1; count--) {
    yield words.sublist(words.length - count).join(' ');
  }
}

Pair<String?, String> _splitNamespace(String text) {
  final index = text.indexOf(':');
  if (index > 0) {
    final namespace = text.substring(0, index).toLowerCase();
    if (TranslationType.values.any((type) => type.name == namespace)) {
      return Pair(namespace, text.substring(index + 1));
    }
  }
  return Pair(null, text);
}

bool _matches(String query, String tag, String translation) {
  if (tag.startsWith(query)) return true;
  if (tag.contains(' ')) {
    final lastWord = tag.substring(tag.lastIndexOf(' ') + 1);
    if (lastWord.startsWith(query)) return true;
  }
  return translation.contains(query);
}

List<Pair<String, TranslationType>> _referenceFindMatches(
  String? namespace,
  String text,
  int limit,
) {
  final result = <Pair<String, TranslationType>>[];
  final seen = <String>{};
  void find(Map<String, String> tags, TranslationType type) {
    if (namespace != null && namespace != type.name) return;
    for (final entry in tags.entries) {
      if (result.length >= limit) return;
      if (seen.contains(entry.key) || !_matches(text, entry.key, entry.value)) {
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

List<Pair<String, TranslationType>> _referenceFindTagSuggestions(
  String text, {
  int limit = 100,
}) {
  for (final span in _trailingSpans(text)) {
    final split = _splitNamespace(span);
    if (split.right.removeAllBlank.isEmpty) continue;
    final matches = _referenceFindMatches(split.left, split.right, limit);
    if (matches.isNotEmpty) return matches;
  }
  return const [];
}

void _expectSame(String query, {int limit = 100}) {
  final actual = findTagSuggestions(query, limit: limit);
  final expected = _referenceFindTagSuggestions(query, limit: limit);
  expect(actual.length, expected.length, reason: 'query="$query" limit=$limit');
  for (var i = 0; i < expected.length; i++) {
    expect(actual[i].left, expected[i].left, reason: 'query="$query" $i');
    expect(actual[i].right, expected[i].right, reason: 'query="$query" $i');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
    await TagsTranslation.readData();
  });

  test('indexed suggestions match the linear reference', () {
    final queries = [
      'big b',
      'big bre',
      'big breasts',
      'female:big b',
      'male:big bre',
      'female:巨乳',
      'artist:关谷麻美',
      '关谷麻美',
      'zzz b',
      'reclass:douj',
      'location:bea',
      'language:chin',
      'rows:big',
      'female:',
      'female: ',
      ' ',
      'a',
      'the',
      'Guilty',
      'guilty',
      'POP',
      'pop',
      'Guilty+',
      '3D',
      '3d',
      '🌠',
      'a b c d e f g h i j',
      '1 2 3 4 5 6 7 8 9',
      'big b foo',
    ];
    for (final query in queries) {
      _expectSame(query);
    }
    for (final limit in [1, 5, 17, 100]) {
      _expectSame('a', limit: limit);
      _expectSame('female:big', limit: limit);
      _expectSame('关', limit: limit);
    }
  });

  test('derived prefixes, last words and translations match the reference', () {
    final tables = {
      TranslationType.female: TagsTranslation.femaleTags,
      TranslationType.male: TagsTranslation.maleTags,
      TranslationType.mixed: TagsTranslation.mixedTags,
      TranslationType.location: TagsTranslation.locationTags,
      TranslationType.language: TagsTranslation.languageTranslations,
      TranslationType.other: TagsTranslation.otherTags,
      TranslationType.group: TagsTranslation.groupTags,
      TranslationType.artist: TagsTranslation.artistTags,
      TranslationType.cosplayer: TagsTranslation.cosplayerTags,
      TranslationType.parody: TagsTranslation.parodyTags,
      TranslationType.character: TagsTranslation.characterTranslations,
      TranslationType.reclass: TagsTranslation.reclassTags,
    };
    for (final entry in tables.entries) {
      final samples = entry.value.entries.take(2).toList();
      for (final sample in samples) {
        final tag = sample.key;
        final prefix = tag.substring(0, tag.length < 4 ? tag.length : 4);
        _expectSame('${entry.key.name}:$prefix', limit: 25);
        if (tag.contains(' ')) {
          final last = tag.substring(tag.lastIndexOf(' ') + 1);
          final lastPrefix = last.substring(
            0,
            last.length < 3 ? last.length : 3,
          );
          _expectSame('${entry.key.name}:$lastPrefix', limit: 25);
        }
        final translation = sample.value;
        if (translation.length >= 2) {
          final excerpt = translation.substring(0, 2);
          _expectSame('${entry.key.name}:$excerpt', limit: 25);
        }
      }
    }
  });

  test('reloaded translation tables invalidate the index', () async {
    _expectSame('female:big b');
    final builds = tagSuggestionIndexBuilds;
    _expectSame('female:big b');
    expect(tagSuggestionIndexBuilds, builds);
    await TagsTranslation.readData();
    _expectSame('female:big b');
    expect(tagSuggestionIndexBuilds, builds + 1);
    _expectSame('Guilty');
    expect(tagSuggestionIndexBuilds, builds + 1);
  });
}
