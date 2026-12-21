import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/utils/tags_translation.dart';

import 'support/favorites_test_harness.dart';
import 'support/test_translations.dart';

Comic _comic(String title) => Comic(
  title,
  'file://${Directory.current.path}/assets/app_icon.png',
  'id-$title',
  '',
  [],
  '',
  'search-test',
  null,
  null,
);

class _FakeSource implements ComicSource {
  _FakeSource(
    this.key,
    this.favoriteData, {
    this.enableTagsSuggestions = false,
  });

  @override
  final String key;

  @override
  final FavoriteData favoriteData;

  @override
  final bool enableTagsSuggestions;

  @override
  String get name => key;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _pumpNetworkFolder(WidgetTester tester, ComicSource source) async {
  final harness = await setUpFavoritesHarness(
    tester,
    width: 1100,
    implicitData: {
      'favoritesWideSelection': {'type': 'network', 'source': source.key},
    },
    settings: {
      'showFavoriteStatusOnTile': false,
      'showHistoryStatusOnTile': false,
    },
    sources: [source],
  );
  addTearDown(() => harness.dispose(tester));
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      home: const Scaffold(body: FavoritesPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    await ensureTestTranslations();
    await TagsTranslation.readData();
    appdata.settings['showFavoriteStatusOnTile'] = false;
    appdata.settings['showHistoryStatusOnTile'] = false;
  });

  testWidgets('source search fills the results and receives the folder', (
    tester,
  ) async {
    final calls = <String>[];
    final data = FavoriteData(
      key: 'search-test',
      title: 'Search source',
      multiFolder: true,
      loadComic: null,
      loadNext: null,
      search: (keyword, page, [folder]) async {
        calls.add('$keyword|$page|$folder');
        return Res([_comic('Result $keyword')], subData: 1);
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(
          data: data,
          initialFolder: 'folder-1',
          initialFolderLabel: 'Folder',
          title: 'Folder',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Enter a keyword to search this folder'), findsOneWidget);
    expect(calls, isEmpty);

    await tester.enterText(find.byType(TextField), 'dragon');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(calls, ['dragon|1|folder-1']);
    expect(find.text('Result dragon'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard selects a tag suggestion and replaces the query', (
    tester,
  ) async {
    final calls = <String>[];
    final source = _FakeSource(
      'search-test',
      FavoriteData(
        key: 'search-test',
        title: 'Search source',
        multiFolder: false,
        loadComic: null,
        loadNext: null,
        search: (keyword, page, [folder]) async {
          calls.add(keyword);
          return Res([_comic('Result')], subData: 1);
        },
      ),
      enableTagsSuggestions: true,
    );
    final data = source.favoriteData;
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      sources: [source],
    );
    addTearDown(() => harness.dispose(tester));

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(data: data, title: 'Source'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump();
    final first = findTagSuggestions('big b').first;
    expect(find.byType(TagSuggestionTile), findsWidgets);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      tester
          .widget<TagSuggestionTile>(find.byType(TagSuggestionTile).first)
          .selected,
      isTrue,
    );

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      insertTagSuggestion(
        text: 'big b',
        tag: first.left,
        type: first.right,
        source: source,
      ),
    );

    expect(calls, isEmpty);
    expect(find.text('Enter a keyword to search this folder'), findsOneWidget);
  });

  testWidgets('submit searches when no suggestion is active', (tester) async {
    final calls = <String>[];
    final source = _FakeSource(
      'search-test',
      FavoriteData(
        key: 'search-test',
        title: 'Search source',
        multiFolder: false,
        loadComic: null,
        loadNext: null,
        search: (keyword, page, [folder]) async {
          calls.add(keyword);
          return Res(const <Comic>[], subData: 1);
        },
      ),
      enableTagsSuggestions: true,
    );
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      sources: [source],
    );
    addTearDown(() => harness.dispose(tester));

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(
          data: source.favoriteData,
          title: 'Source',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'big b');
    await tester.pump();
    expect(find.byType(TagSuggestionTile), findsWidgets);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(calls, ['big b']);
  });

  testWidgets('an empty result page reports that nothing matched', (
    tester,
  ) async {
    final data = FavoriteData(
      key: 'search-test',
      title: 'Search source',
      multiFolder: false,
      loadComic: null,
      loadNext: null,
      search: (keyword, page, [folder]) async =>
          Res(const <Comic>[], subData: 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(data: data, title: 'Source'),
      ),
    );
    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('No results'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a source that only implements searchNext still searches', (
    tester,
  ) async {
    final calls = <String>[];
    final data = FavoriteData(
      key: 'search-test',
      title: 'Search source',
      multiFolder: false,
      loadComic: null,
      loadNext: null,
      searchNext: (keyword, next, [folder]) async {
        calls.add('$keyword|$next|$folder');
        return Res([_comic('Cursor $keyword')]);
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(data: data, title: 'Source'),
      ),
    );
    await tester.enterText(find.byType(TextField), 'cursor');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(calls, ['cursor|null|null']);
    expect(find.text('Cursor cursor'), findsOneWidget);
  });

  testWidgets('a folder shows search only when the source implements it', (
    tester,
  ) async {
    final source = _FakeSource(
      'search-source',
      FavoriteData(
        key: 'search-source',
        title: 'Search source',
        multiFolder: false,
        loadComic: (page, [folder]) async =>
            Res([_comic('Folder comic')], subData: 1),
        loadNext: null,
        search: (keyword, page, [folder]) async =>
            Res([_comic('Search $keyword')], subData: 1),
      ),
    );
    await _pumpNetworkFolder(tester, source);

    expect(find.text('Folder comic'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    expect(find.text('Enter a keyword to search this folder'), findsOneWidget);
  });

  testWidgets('a folder without source search has no search action', (
    tester,
  ) async {
    final source = _FakeSource(
      'plain-source',
      FavoriteData(
        key: 'plain-source',
        title: 'Plain source',
        multiFolder: false,
        loadComic: (page, [folder]) async =>
            Res([_comic('Plain comic')], subData: 1),
        loadNext: null,
      ),
    );
    await _pumpNetworkFolder(tester, source);

    expect(find.text('Plain comic'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsNothing);
  });

  testWidgets('a long source folder name is ellipsized', (tester) async {
    const longName =
        'A very long network favorite folder name that does not fit in the tile';
    final source = _FakeSource(
      'folder-name-source',
      FavoriteData(
        key: 'folder-name-source',
        title: 'Folder source',
        multiFolder: true,
        loadComic: null,
        loadNext: null,
        loadFolders: ([comicId]) async => Res({'folder-id': longName}),
      ),
    );
    await _pumpNetworkFolder(tester, source);

    final text = tester.widget<Text>(find.text(longName));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(find.text(longName)).height, lessThan(30));
  });

  testWidgets('a multi-folder source searches all favorites from its list', (
    tester,
  ) async {
    final calls = <String>[];
    final source = _FakeSource(
      'multi-source',
      FavoriteData(
        key: 'multi-source',
        title: 'Multi source',
        multiFolder: true,
        loadComic: null,
        loadNext: null,
        loadFolders: ([comicId]) async => Res({'folder-1': 'Favorites'}),
        searchNext: (keyword, next, [folder]) async {
          calls.add('$keyword|$next|$folder');
          return Res([_comic('Root $keyword')]);
        },
      ),
    );
    await _pumpNetworkFolder(tester, source);

    expect(find.text('Favorites'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();

    expect(find.text('All'), findsNWidgets(2));
    expect(
      find.text('Enter a keyword to search all favorites'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'dragon');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(calls, ['dragon|null|null']);
    expect(find.text('Root dragon'), findsOneWidget);
  });

  testWidgets('all favorites uses the declared folder id', (tester) async {
    final calls = <String>[];
    final data = FavoriteData(
      key: 'all-source',
      title: 'All source',
      multiFolder: true,
      loadComic: null,
      loadNext: null,
      allFavoritesId: '-1',
      searchNext: (keyword, next, [folder]) async {
        calls.add('$keyword|$folder');
        return Res([_comic('All $keyword')]);
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(
          data: data,
          title: 'All',
          folders: {'-1': 'All', 'folder-1': 'Favorites'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'dragon');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(calls, ['dragon|-1']);
  });

  testWidgets('the scope bar switches between all favorites and a folder', (
    tester,
  ) async {
    final calls = <String>[];
    final data = FavoriteData(
      key: 'scope-source',
      title: 'Scope source',
      multiFolder: true,
      loadComic: null,
      loadNext: null,
      searchNext: (keyword, next, [folder]) async {
        calls.add('$keyword|$folder');
        return Res([_comic('Scope $keyword')]);
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(
          data: data,
          title: 'Scope',
          folders: {'folder-1': 'Favorites', 'folder-2': 'Reading'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'dragon');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(calls, ['dragon|null']);

    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(calls, ['dragon|null', 'dragon|folder-1']);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(calls, ['dragon|null', 'dragon|folder-1', 'dragon|null']);
  });

  testWidgets('a single-folder source has no scope bar', (tester) async {
    final data = FavoriteData(
      key: 'single-source',
      title: 'Single source',
      multiFolder: false,
      loadComic: null,
      loadNext: null,
      search: (keyword, page, [folder]) async =>
          Res(const <Comic>[], subData: 1),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(data: data, title: 'Single'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('All'), findsNothing);
  });

  testWidgets('tag suggestions insert without starting a search', (
    tester,
  ) async {
    final calls = <String>[];
    final source = _FakeSource(
      'suggestion-source',
      FavoriteData(
        key: 'suggestion-source',
        title: 'Suggestion source',
        multiFolder: false,
        loadComic: null,
        loadNext: null,
        search: (keyword, page, [folder]) async {
          calls.add('$keyword|$page|$folder');
          return Res([_comic('Suggestion $keyword')]);
        },
      ),
      enableTagsSuggestions: true,
    );
    ComicSourceManager().add(source);
    addTearDown(() => ComicSourceManager().remove(source.key));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(
          data: source.favoriteData,
          title: 'Suggestion',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'big bre');
    await tester.pumpAndSettle();

    expect(find.text('Suggestions'), findsOneWidget);
    expect(find.text('big breasts'), findsOneWidget);

    await tester.tap(find.text('big breasts'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'female:"big breasts" ');
    expect(calls, isEmpty);
  });

  testWidgets('tag suggestions stay hidden when the source disables them', (
    tester,
  ) async {
    final source = _FakeSource(
      'plain-suggestion-source',
      FavoriteData(
        key: 'plain-suggestion-source',
        title: 'Plain suggestion source',
        multiFolder: false,
        loadComic: null,
        loadNext: null,
        search: (keyword, page, [folder]) async =>
            Res(const <Comic>[], subData: 1),
      ),
    );
    ComicSourceManager().add(source);
    addTearDown(() => ComicSourceManager().remove(source.key));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(
          data: source.favoriteData,
          title: 'Plain',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'big bre');
    await tester.pumpAndSettle();

    expect(find.text('Suggestions'), findsNothing);
  });

  testWidgets('a typed namespace keeps suggesting in the favorite search', (
    tester,
  ) async {
    final source = _FakeSource(
      'namespace-suggestion-source',
      FavoriteData(
        key: 'namespace-suggestion-source',
        title: 'Namespace suggestion source',
        multiFolder: false,
        loadComic: null,
        loadNext: null,
        search: (keyword, page, [folder]) async =>
            Res(const <Comic>[], subData: 1),
      ),
      enableTagsSuggestions: true,
    );
    ComicSourceManager().add(source);
    addTearDown(() => ComicSourceManager().remove(source.key));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: NetworkFavoritesSearchPage(
          data: source.favoriteData,
          title: 'Namespace',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'female:big b');
    await tester.pumpAndSettle();

    expect(find.text('Suggestions'), findsOneWidget);
    expect(find.text('big breasts'), findsOneWidget);

    await tester.tap(find.text('big breasts'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'female:"big breasts" ');
  });

  testWidgets('compact network stack pops search, folder and source cleanly', (
    tester,
  ) async {
    final source = _FakeSource(
      'stack-source',
      FavoriteData(
        key: 'stack-source',
        title: 'Stack source',
        multiFolder: true,
        loadComic: (page, [folder]) async =>
            Res([_comic('Sub comic $folder')], subData: 1),
        loadNext: null,
        loadFolders: ([comicId]) async => Res({'folder-1': 'Folder One'}),
        search: (keyword, page, [folder]) async {
          return Res([_comic('Found $keyword')], subData: 1);
        },
      ),
    );
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      settings: {
        'favorites': [source.key],
        'showFavoriteStatusOnTile': false,
        'showHistoryStatusOnTile': false,
      },
      sources: [source],
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          home: const Scaffold(body: FavoritesPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsNothing);

      await tester.tap(find.text('Stack source').last);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.tap(find.text('Folder One').last);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsNWidgets(2));

      await tester.tap(find.byTooltip('Search').last);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byTooltip('Back'), findsNWidgets(3));
      await tester.enterText(find.byType(TextField), 'dragon');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Found dragon'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('Back'), findsNWidgets(2));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.text('Local'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });
}
