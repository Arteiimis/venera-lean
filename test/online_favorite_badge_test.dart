import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/network_favorite_status.dart';

import 'support/test_translations.dart';

Comic _comic(String id) => Comic(
  'Comic $id',
  'file://${Directory.current.path}/assets/app_icon.png',
  id,
  '',
  const [],
  '',
  'online-source',
  null,
  null,
);

Widget _host(Comic comic, {required bool showOnline}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 180,
        height: 140,
        child: ComicTile(comic: comic, showOnlineFavoriteStatus: showOnline),
      ),
    ),
  ),
);

void main() {
  setUp(() async {
    await ensureTestTranslations();
    appdata.settings['comicDisplayMode'] = 'brief';
    appdata.settings['showFavoriteStatusOnTile'] = false;
    appdata.settings['showOnlineFavoriteStatusOnTile'] = true;
    appdata.settings['showHistoryStatusOnTile'] = false;
    NetworkFavoriteStatusManager().reset();
  });

  testWidgets('online favorite badge shows at the cover top-right', (
    tester,
  ) async {
    NetworkFavoriteStatusManager().setFavorite(
      'online-source',
      'comic-1',
      true,
    );
    await tester.pumpWidget(_host(_comic('comic-1'), showOnline: true));
    await tester.pump();

    final badge = find.byKey(const ValueKey('online_favorite_badge'));
    expect(badge, findsOneWidget);
    final tileRect = tester.getRect(find.byType(ComicTile));
    final badgeRect = tester.getRect(badge);
    expect(badgeRect.top, lessThan(tileRect.top + 24));
    expect(badgeRect.right, greaterThan(tileRect.right - 24));
  });

  testWidgets('online favorite badge updates without rebuilding the page', (
    tester,
  ) async {
    final manager = NetworkFavoriteStatusManager();
    await tester.pumpWidget(_host(_comic('comic-2'), showOnline: true));
    await tester.pump();
    expect(find.byKey(const ValueKey('online_favorite_badge')), findsNothing);

    manager.setFavorite('online-source', 'comic-2', true);
    await tester.pump();
    expect(find.byKey(const ValueKey('online_favorite_badge')), findsOneWidget);

    manager.setFavorite('online-source', 'comic-2', false);
    await tester.pump();
    expect(find.byKey(const ValueKey('online_favorite_badge')), findsNothing);
  });

  testWidgets('online favorite badge respects the page flag and setting', (
    tester,
  ) async {
    NetworkFavoriteStatusManager().setFavorite(
      'online-source',
      'comic-3',
      true,
    );
    await tester.pumpWidget(_host(_comic('comic-3'), showOnline: false));
    await tester.pump();
    expect(find.byKey(const ValueKey('online_favorite_badge')), findsNothing);

    await tester.pumpWidget(_host(_comic('comic-3'), showOnline: true));
    await tester.pump();
    expect(find.byKey(const ValueKey('online_favorite_badge')), findsOneWidget);

    appdata.settings['showOnlineFavoriteStatusOnTile'] = false;
    await tester.pumpWidget(_host(_comic('comic-3'), showOnline: true));
    await tester.pump();
    expect(find.byKey(const ValueKey('online_favorite_badge')), findsNothing);
  });

  testWidgets('local and online favorites share one badge', (tester) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('online-favorite-badge-'),
    ))!;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    App.cachePath = root.path;
    App.dataPath = root.path;
    final localFavorites = LocalFavoritesManager();
    localFavorites.close();
    await tester.runAsync(localFavorites.init);
    localFavorites.createFolder('Folder');
    localFavorites.addComic(
      'Folder',
      FavoriteItem(
        id: 'comic-4',
        name: 'Comic 4',
        coverPath: '',
        author: '',
        type: ComicType('online-source'.hashCode),
        tags: [],
      ),
    );
    addTearDown(() async {
      localFavorites.close();
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      try {
        await root.delete(recursive: true);
      } catch (_) {
        // ignore: empty_catches
      }
    });
    NetworkFavoriteStatusManager().setFavorite(
      'online-source',
      'comic-4',
      true,
    );
    appdata.settings['showFavoriteStatusOnTile'] = true;
    await tester.pumpWidget(_host(_comic('comic-4'), showOnline: true));
    await tester.pump();

    expect(find.byKey(const ValueKey('local_favorite_badge')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('online_favorite_marker')),
      findsOneWidget,
    );
  });

  testWidgets('detailed mode keeps the badge on the cover top-right', (
    tester,
  ) async {
    appdata.settings['comicDisplayMode'] = 'detailed';
    NetworkFavoriteStatusManager().setFavorite(
      'online-source',
      'comic-5',
      true,
    );
    await tester.pumpWidget(_host(_comic('comic-5'), showOnline: true));
    await tester.pump();

    final badge = find.byKey(const ValueKey('online_favorite_badge'));
    expect(badge, findsOneWidget);
    final tileRect = tester.getRect(find.byType(ComicTile));
    final badgeRect = tester.getRect(badge);
    expect(badgeRect.left, lessThan(tileRect.center.dx));
  });

  test('passive cache persists and reloads', () async {
    final dir = await Directory.systemTemp.createTemp('online-favorites-');
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } catch (_) {
        // ignore: empty_catches
      }
    });
    final path = '${dir.path}/cache.json';
    final manager = NetworkFavoriteStatusManager();
    manager.init(path);
    manager.markFavorites('online-source', ['comic-6']);
    expect(manager.isFavorite('online-source', 'comic-6'), isTrue);
    await manager.pendingSave;

    manager.init(path);
    expect(manager.isFavorite('online-source', 'comic-6'), isTrue);

    manager.clearSource('online-source');
    await manager.pendingSave;
    manager.init(path);
    expect(manager.isFavorite('online-source', 'comic-6'), isFalse);
    manager.reset();
  });
}
