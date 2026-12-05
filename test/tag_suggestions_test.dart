import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/utils/tags_translation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(TagsTranslation.readData);

  test('multi-word tags are grouped with double quotes', () {
    expect(
      insertTagSuggestion(
        text: 'big bre',
        tag: 'big breasts',
        type: TranslationType.female,
        source: null,
      ),
      'female:"big breasts" ',
    );
  });

  test('single-word tags are inserted as is', () {
    expect(
      insertTagSuggestion(
        text: 'glasses',
        tag: 'glasses',
        type: TranslationType.other,
        source: null,
      ),
      'other:glasses ',
    );
  });

  test('only the word being typed is replaced', () {
    expect(
      insertTagSuggestion(
        text: 'language:chinese big bre',
        tag: 'big breasts',
        type: TranslationType.female,
        source: null,
      ),
      'language:chinese female:"big breasts" ',
    );
  });

  test('a tag typed without a namespace keeps its prefix', () {
    expect(
      insertTagSuggestion(
        text: 'lake',
        tag: 'lake',
        type: TranslationType.other,
        source: null,
      ),
      'other:lake ',
    );
  });

  test('a typed namespace still offers candidates', () {
    final matches = findTagSuggestions('female:big b');
    expect(matches, isNotEmpty);
    expect(matches.any((match) => match.left == 'big breasts'), isTrue);
  });

  test('a typed namespace only searches its own table', () {
    final matches = findTagSuggestions('male:big bre');
    expect(matches, isNotEmpty);
    expect(
      matches.every((match) => match.right == TranslationType.male),
      isTrue,
    );
  });

  test('a typed namespace matches translated tag names', () {
    final matches = findTagSuggestions('female:巨乳');
    expect(matches.any((match) => match.left == 'big breasts'), isTrue);
  });

  test('an unknown prefix is searched as plain text', () {
    expect(findTagSuggestions('rows:big'), isEmpty);
  });

  test('a reclass namespace searches its own table', () {
    final matches = findTagSuggestions('reclass:douj');
    expect(matches, isNotEmpty);
    expect(matches.first.left, 'doujinshi');
    expect(matches.first.right, TranslationType.reclass);
  });

  test('a location namespace searches its own table', () {
    final matches = findTagSuggestions('location:bea');
    expect(matches, isNotEmpty);
    expect(matches.first.left, 'beach');
    expect(matches.first.right, TranslationType.location);
  });

  test('location tags translate', () {
    expect(
      TagsTranslation.translationTagWithNamespace('beach', 'location'),
      '沙滩',
    );
    expect('beach'.translateTagsToCN, '沙滩');
  });

  test('a multi-word prefix narrows the candidates', () {
    final matches = findTagSuggestions('big b');
    expect(matches, isNotEmpty);
    expect(matches.any((match) => match.left == 'big breasts'), isTrue);
    expect(matches.every((match) => match.left.startsWith('big b')), isTrue);
  });

  test('a span without matches falls back to its last word', () {
    final matches = findTagSuggestions('zzz b');
    expect(matches, isNotEmpty);
    expect(matches.any((match) => match.left == 'big breasts'), isTrue);
  });

  test('a typed namespace replaces the word instead of nesting', () {
    expect(
      insertTagSuggestion(
        text: 'female:big',
        tag: 'big breasts',
        type: TranslationType.female,
        source: null,
      ),
      'female:"big breasts" ',
    );
  });

  test('a typed namespace is dropped with the two-word prefix', () {
    expect(
      insertTagSuggestion(
        text: 'female:big bre',
        tag: 'big breasts',
        type: TranslationType.female,
        source: null,
      ),
      'female:"big breasts" ',
    );
  });

  test('a multi-word candidate replaces the whole typed span', () {
    expect(
      insertTagSuggestion(
        text: 'big b',
        tag: 'big breasts',
        type: TranslationType.female,
        source: null,
      ),
      'female:"big breasts" ',
    );
  });

  test('a three-word candidate replaces the whole typed span', () {
    expect(
      insertTagSuggestion(
        text: 'fate grand o',
        tag: 'fate grand order',
        type: TranslationType.parody,
        source: null,
      ),
      'parody:"fate grand order" ',
    );
  });
}
