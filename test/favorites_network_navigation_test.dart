import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/favorites/favorites_page.dart';

import 'support/favorites_test_harness.dart';

class _FakeSource implements ComicSource {
  _FakeSource(this.key, this.favoriteData);

  @override
  final String key;

  @override
  final FavoriteData favoriteData;

  @override
  String get name => key;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _pump(
  WidgetTester tester,
  double width,
  ComicSource source,
) async {
  final harness = await setUpFavoritesHarness(
    tester,
    width: width,
    implicitData: {
      'favoritesWideSelection': {'type': 'network', 'source': source.key},
    },
    settings: {
      'favorites': [source.key],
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

ComicSource _multiFolderSource() {
  return _FakeSource(
    'ehentai-test',
    FavoriteData(
      key: 'ehentai-test',
      title: 'Ehentai',
      multiFolder: true,
      loadComic: null,
      loadNext: null,
      loadFolders: ([comicId]) async => Res({'folder-1': 'Album'}),
    ),
  );
}

void main() {
  testWidgets(
    'inline network subfolder opened from default selection has back',
    (tester) async {
      final source = _multiFolderSource();
      await _pump(tester, 1100, source);
      expect(find.text('Ehentai'), findsWidgets);
      expect(find.text('Album'), findsOneWidget);

      await tester.tap(find.text('Album'));
      await tester.pump();
      final added = find.byKey(
        const ValueKey('adaptive-detail-network:ehentai-test:folder-1'),
      );
      final translation = tester.widget<FractionalTranslation>(
        find.descendant(
          of: added,
          matching: find.byType(FractionalTranslation),
        ),
      );
      expect(translation.translation.dx, greaterThan(0));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back').hitTestable(), findsOneWidget);

      await tester.tap(find.byTooltip('Back').hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final reversed = tester
          .widget<FractionalTranslation>(
            find.descendant(
              of: added,
              matching: find.byType(FractionalTranslation),
            ),
          )
          .translation
          .dx;
      expect(reversed, greaterThan(0));
      expect(reversed, lessThan(1));
      await tester.pumpAndSettle();
      expect(find.text('Album'), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wide network folder does not carry into compact layout', (
    tester,
  ) async {
    final source = _multiFolderSource();
    await _pump(tester, 1100, source);
    expect(find.text('Album'), findsOneWidget);

    tester.view.physicalSize = const Size(400, 900);
    await tester.pumpAndSettle();
    expect(find.text('Album'), findsNothing);
    expect(find.byKey(const Key('favorites-overview-menu')), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);

    tester.view.physicalSize = const Size(1100, 900);
    await tester.pumpAndSettle();
    expect(find.text('Album'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact network subfolder keeps the folder list in the stack', (
    tester,
  ) async {
    final source = _multiFolderSource();
    await _pump(tester, 360, source);
    await tester.tap(find.text('Ehentai').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Album'), findsOneWidget);

    await tester.tap(find.text('Album'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Album'), findsOneWidget);
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Ehentai'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('first switch to favorites from another page keeps folder back', (
    tester,
  ) async {
    final source = _multiFolderSource();
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1400,
      implicitData: {
        'favoritesWideSelection': {'type': 'network', 'source': source.key},
      },
      settings: {
        'favorites': [source.key],
        'showFavoriteStatusOnTile': false,
        'showHistoryStatusOnTile': false,
      },
      sources: [source],
    );
    addTearDown(() => harness.dispose(tester));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: Scaffold(
          body: NaviPane(
            observer: NaviObserver(),
            navigatorKey: GlobalKey<NavigatorState>(),
            paneItems: [
              PaneItemEntry(
                label: 'Home',
                icon: Icons.home_outlined,
                activeIcon: Icons.home,
              ),
              PaneItemEntry(
                label: 'Favorites',
                icon: Icons.local_activity_outlined,
                activeIcon: Icons.local_activity,
              ),
            ],
            paneActions: const [],
            pageBuilder: (index) => index == 0
                ? const Center(child: Text('Home page'))
                : const FavoritesPage(),
            initialPage: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Album'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Album'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
