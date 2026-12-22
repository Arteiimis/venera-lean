import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

class _SuggestionSource implements ComicSource {
  @override
  String get key => 'search-suggest-test';

  @override
  String get name => 'Suggest Source';

  @override
  bool get enableTagsSuggestions => true;

  @override
  RegExp? get idMatcher => null;

  @override
  LinkHandler? get linkHandler => null;

  @override
  TagSuggestionSelectFunc? get onTagSuggestionSelected => null;

  @override
  SearchPageData get searchPageData => const SearchPageData([], null, null);

  @override
  Map<String, Map<String, String>>? get translations => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
    await TagsTranslation.readData();
  });

  final source = _SuggestionSource();

  setUp(() {
    ComicSourceManager().add(source);
    appdata.settings['searchSources'] = [source.key];
    appdata.settings['defaultSearchTarget'] = source.key;
    appdata.settings['blockedCommentWords'] = [];
    SearchPage.debugResetCounters();
  });

  tearDown(() {
    ComicSourceManager().remove(source.key);
    appdata.settings['searchSources'] = [];
    appdata.settings['defaultSearchTarget'] = null;
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SearchPage(
          suggestionDebounceDuration: Duration(milliseconds: 180),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> disposePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  List<TagSuggestionTile> suggestionTiles(WidgetTester tester) {
    return tester
        .widgetList<TagSuggestionTile>(find.byType(TagSuggestionTile))
        .toList();
  }

  testWidgets('typing refreshes suggestions only after the debounce', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(SearchPage.debugSuggestionComputeCount, 0);
    expect(find.byType(TagSuggestionTile), findsNothing);

    await tester.enterText(find.byType(TextField), 'big');
    await tester.pump(const Duration(milliseconds: 100));
    expect(SearchPage.debugSuggestionComputeCount, 0);
    expect(find.byType(TagSuggestionTile), findsNothing);

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump(const Duration(milliseconds: 100));
    expect(SearchPage.debugSuggestionComputeCount, 0);

    await tester.pump(const Duration(milliseconds: 100));
    expect(SearchPage.debugSuggestionComputeCount, 1);
    final tiles = suggestionTiles(tester);
    expect(tiles, isNotEmpty);
    expect(tiles.any((tile) => tile.suggestion.left == 'big breasts'), isTrue);

    final buildsAfterSuggestions = SearchPage.debugBuildCount;
    final computesAfterSuggestions = SearchPage.debugSuggestionComputeCount;
    await tester.pump(const Duration(milliseconds: 300));
    expect(SearchPage.debugBuildCount, buildsAfterSuggestions);
    expect(SearchPage.debugSuggestionComputeCount, computesAfterSuggestions);
    await disposePage(tester);
  });

  testWidgets(
    'composing never queries and commit queries the latest text once',
    (tester) async {
      await pumpPage(tester);
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      final buildsAtStart = SearchPage.debugBuildCount;

      controller.value = const TextEditingValue(
        text: 'big',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(SearchPage.debugSuggestionComputeCount, 0);
      expect(SearchPage.debugBuildCount, buildsAtStart);
      expect(find.byType(TagSuggestionTile), findsNothing);

      controller.value = const TextEditingValue(
        text: 'big b',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(SearchPage.debugSuggestionComputeCount, 0);
      expect(SearchPage.debugBuildCount, buildsAtStart);
      expect(find.byType(TagSuggestionTile), findsNothing);

      controller.value = const TextEditingValue(
        text: 'big b',
        selection: TextSelection.collapsed(offset: 5),
      );
      await tester.pump();
      expect(SearchPage.debugSuggestionComputeCount, 1);
      expect(
        suggestionTiles(
          tester,
        ).any((tile) => tile.suggestion.left == 'big breasts'),
        isTrue,
      );
      final buildsAfterCommit = SearchPage.debugBuildCount;
      final computesAfterCommit = SearchPage.debugSuggestionComputeCount;
      await tester.pump(const Duration(milliseconds: 300));
      expect(SearchPage.debugBuildCount, buildsAfterCommit);
      expect(SearchPage.debugSuggestionComputeCount, computesAfterCommit);

      // Committing the same text again recomputes at most once and does not
      // rebuild the page because the visible suggestions did not change.
      controller.value = const TextEditingValue(
        text: 'big b',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(SearchPage.debugSuggestionComputeCount, computesAfterCommit);
      controller.value = const TextEditingValue(
        text: 'big b',
        selection: TextSelection.collapsed(offset: 5),
      );
      await tester.pump();
      expect(SearchPage.debugSuggestionComputeCount, computesAfterCommit + 1);
      expect(SearchPage.debugBuildCount, buildsAfterCommit);
      await disposePage(tester);
    },
  );

  testWidgets('keyboard navigation still accepts and dismisses suggestions', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump(const Duration(milliseconds: 200));
    final tiles = suggestionTiles(tester);
    expect(tiles, isNotEmpty);
    final first = tiles.first.suggestion;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    expect(
      controller.text,
      insertTagSuggestion(
        text: 'big b',
        tag: first.left,
        type: first.right,
        source: null,
      ),
    );
    expect(find.byType(TagSuggestionTile), findsNothing);

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(TagSuggestionTile), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(TagSuggestionTile), findsNothing);
    expect(controller.text, 'big b');
    await disposePage(tester);
  });

  testWidgets('clearing the field hides suggestions immediately', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(TagSuggestionTile), findsWidgets);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    expect(find.byType(TagSuggestionTile), findsNothing);
    await disposePage(tester);
  });
}
