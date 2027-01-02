import 'dart:collection';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/search_result_page.dart';
import 'package:venera/utils/search_options.dart';
import 'package:venera/utils/translations.dart';

/// Mirrors the e-hentai option set: three groups tall enough to overflow a
/// short window, which is how the confirm button ended up below the fold.
class Source implements ComicSource {
  @override
  String get key => 'layout-test';
  @override
  String get name => 'Layout source';

  static const categories = [
    'Misc',
    'Doujinshi',
    'Manga',
    'Artist CG',
    'Game CG',
    'Image Set',
    'Cosplay',
    'Asian Porn',
    'Non-H',
    'Western',
  ];

  @override
  SearchPageData get searchPageData => SearchPageData(
    [
      SearchOptions(
        LinkedHashMap.of({for (final c in categories) c: c}),
        'Categories',
        'multi-select',
        '',
      ),
      SearchOptions(
        LinkedHashMap.of({'': '<none>', '2': '2 stars', '5': '5 stars'}),
        'Minimum rating',
        'select',
        '',
      ),
      SearchOptions(
        LinkedHashMap.of({'zh': 'Chinese', 'en': 'English', 'ja': 'Japanese'}),
        'Language',
        'multi-select',
        '',
      ),
    ],
    (word, page, options) async => const Res(<Comic>[], subData: 10),
    null,
  );
  @override
  Map<String, Map<String, String>>? get translations => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(AppTranslation.init);
  late Directory temp;
  late Source source;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('search-settings-');
    App.dataPath = temp.path;
    appdata.settings['comicListDisplayMode'] = 'paging';
    appdata.settings['searchSources'] = ['layout-test'];
    appdata.searchRecords = [];
    appdata.searchHistory = [];
    source = Source();
    ComicSourceManager().add(source);
  });
  tearDown(() async {
    ComicSourceManager().remove(source.key);
    await temp.delete(recursive: true);
  });

  testWidgets('search settings keeps confirm above the card edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(750, 612);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          home: SearchResultPage(
            text: 'keyword',
            sourceKey: source.key,
            options: defaultSearchOptions(source.searchPageData.searchOptions!),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ContentDialog), findsOneWidget);

      final body = find
          .descendant(
            of: find.byType(ContentDialog),
            matching: find.byType(Scrollable),
          )
          .first;
      final confirm = find.descendant(
        of: find.byType(ContentDialog),
        matching: find.byType(FilledButton),
      );
      final card = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;

      // Pinned footer: the button does not scroll with the options.
      expect(
        find.descendant(of: body, matching: find.byType(FilledButton)),
        findsNothing,
      );

      final cardRect = tester.getRect(card);
      final confirmRect = tester.getRect(confirm);
      expect(cardRect.top, greaterThanOrEqualTo(24));
      expect(cardRect.bottom, lessThanOrEqualTo(612 - 24));
      expect(confirmRect.bottom, lessThanOrEqualTo(cardRect.bottom - 10));
      expect(tester.getRect(body).bottom, lessThanOrEqualTo(confirmRect.top));

      await tester.pumpWidget(const SizedBox());
    });
  });
}
