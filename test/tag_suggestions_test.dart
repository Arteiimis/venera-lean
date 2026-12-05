import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/utils/tags_translation.dart';

void main() {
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
}
