import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/global_state.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await AppTranslation.init();
    await TagsTranslation.readData();
  });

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

  test('a candidate matched by translation replaces the typed name', () {
    final matches = findTagSuggestions('关谷麻美');
    expect(matches.any((match) => match.left == 'sekiya asami'), isTrue);
    expect(
      insertTagSuggestion(
        text: '关谷麻美',
        tag: 'sekiya asami',
        type: TranslationType.artist,
        source: null,
      ),
      'artist:"sekiya asami" ',
    );
  });

  test('a translated candidate keeps a typed namespace', () {
    expect(
      insertTagSuggestion(
        text: 'artist:关谷麻美',
        tag: 'sekiya asami',
        type: TranslationType.artist,
        source: null,
      ),
      'artist:"sekiya asami" ',
    );
  });

  test('every translation type reads its own table', () {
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
      final sample = entry.value.entries.first;
      expect(
        TagsTranslation.translationFor(sample.key, entry.key),
        sample.value,
      );
    }
  });

  test('hover highlight does not request scrolling', () {
    final controller = TagSuggestionController();
    addTearDown(controller.dispose);
    controller.setAll([
      Pair('first', TranslationType.other),
      Pair('second', TranslationType.other),
    ]);
    final initial = controller.scrollRequest;
    controller.setActive(1);
    expect(controller.scrollRequest, initial);
    controller.move(1);
    expect(controller.scrollRequest, initial + 1);
  });

  test('keyboard navigation is ignored while composing', () {
    final controller = TagSuggestionController();
    addTearDown(controller.dispose);
    controller.setAll([Pair('first', TranslationType.other)]);
    final result = controller.handleKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.arrowDown,
        logicalKey: LogicalKeyboardKey.arrowDown,
        timeStamp: Duration.zero,
      ),
      onAccept: () {},
      editingValue: const TextEditingValue(
        text: 'first',
        composing: TextRange(start: 0, end: 5),
      ),
    );
    expect(result, KeyEventResult.ignored);
    expect(controller.activeIndex, -1);
  });

  testWidgets('arrow keys move through suggestions and enter accepts', (
    tester,
  ) async {
    final textController = SearchBarController();
    final suggestions = TagSuggestionController();
    addTearDown(() {
      textController.dispose();
      suggestions.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SearchField(
                controller: textController,
                onChanged: (value) => suggestions.find(value, enabled: true),
                onSubmitted: (_) {
                  if (suggestions.active == null) return;
                  suggestions.acceptTag(textController);
                  suggestions.clear();
                },
                onKeyEvent: (event) => suggestions.handleKeyEvent(
                  event,
                  onAccept: () {
                    suggestions.acceptTag(textController);
                    suggestions.clear();
                  },
                ),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: suggestions,
                  builder: (context, _) => ListView.builder(
                    itemCount: suggestions.suggestions.length + 1,
                    itemBuilder: (context, index) =>
                        index == suggestions.activeIndex
                        ? Text('active:${suggestions.suggestions[index].left}')
                        : Text('item:$index'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump();
    expect(suggestions.suggestions.length, greaterThan(1));
    expect(suggestions.activeIndex, -1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(suggestions.activeIndex, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(suggestions.activeIndex, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(suggestions.activeIndex, 0);

    final selected = suggestions.suggestions[0];
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(
      textController.text,
      insertTagSuggestion(
        text: 'big b',
        tag: selected.left,
        type: selected.right,
        source: null,
      ),
    );
    expect(textController.selection.baseOffset, textController.text.length);
    expect(suggestions.isEmpty, isTrue);
  });

  testWidgets('submit uses active suggestion only when one is selected', (
    tester,
  ) async {
    final textController = SearchBarController();
    final suggestions = TagSuggestionController();
    final submitted = <String>[];
    addTearDown(() {
      textController.dispose();
      suggestions.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchField(
            controller: textController,
            onChanged: (value) => suggestions.find(value, enabled: true),
            onSubmitted: (value) {
              if (suggestions.active != null) {
                suggestions.acceptTag(textController);
                suggestions.clear();
                return;
              }
              submitted.add(value);
            },
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump();
    expect(suggestions.isNotEmpty, isTrue);
    expect(suggestions.activeIndex, -1);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(submitted, ['big b']);
    expect(textController.text, 'big b');
  });

  testWidgets('escape dismisses suggestions without clearing the field', (
    tester,
  ) async {
    final textController = SearchBarController();
    final suggestions = TagSuggestionController();
    var dismissed = false;
    addTearDown(() {
      textController.dispose();
      suggestions.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchField(
            controller: textController,
            onChanged: (value) => suggestions.find(value, enabled: true),
            onKeyEvent: (event) => suggestions.handleKeyEvent(
              event,
              onAccept: () {},
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'big bre');
    await tester.pump();
    expect(suggestions.isNotEmpty, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(suggestions.isEmpty, isTrue);
    expect(dismissed, isTrue);
    expect(textController.text, 'big bre');
  });

  testWidgets('sliver search bar forwards suggestion keys', (tester) async {
    final textController = SearchBarController();
    final suggestions = TagSuggestionController();
    addTearDown(() {
      textController.dispose();
      suggestions.dispose();
    });
    KeyEventResult onKey(KeyEvent event) => suggestions.handleKeyEvent(
      event,
      onAccept: () {
        suggestions.acceptTag(textController);
        suggestions.clear();
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverSearchBar(
                controller: textController,
                onChanged: (value) => suggestions.find(value, enabled: true),
                onSubmitted: (_) {
                  if (suggestions.active == null) return;
                  suggestions.acceptTag(textController);
                  suggestions.clear();
                },
                onKeyEvent: onKey,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump();
    final first = suggestions.suggestions.first;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(suggestions.activeIndex, 0);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(
      textController.text,
      insertTagSuggestion(
        text: 'big b',
        tag: first.left,
        type: first.right,
        source: null,
      ),
    );
  });

  testWidgets('app search bar forwards suggestion keys', (tester) async {
    final textController = SearchBarController();
    final suggestions = TagSuggestionController();
    addTearDown(() {
      textController.dispose();
      suggestions.dispose();
    });
    KeyEventResult onKey(KeyEvent event) => suggestions.handleKeyEvent(
      event,
      onAccept: () {
        suggestions.acceptTag(textController);
        suggestions.clear();
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AppSearchBar(
                controller: textController,
                onChanged: (value) => suggestions.find(value, enabled: true),
                onSubmitted: (_) {
                  if (suggestions.active == null) return;
                  suggestions.acceptTag(textController);
                  suggestions.clear();
                },
                onKeyEvent: onKey,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump();
    final first = suggestions.suggestions.first;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(suggestions.activeIndex, 0);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(
      textController.text,
      insertTagSuggestion(
        text: 'big b',
        tag: first.left,
        type: first.right,
        source: null,
      ),
    );
  });
}
