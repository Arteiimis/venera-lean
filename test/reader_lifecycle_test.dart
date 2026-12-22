import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';

import 'support/reader_fixture.dart' as fixture;

void main() {
  testWidgets('reader skips onRead database work for non-favorites', (
    tester,
  ) async {
    final favorites = LocalFavoritesManager();
    var changes = 0;
    void listener() => changes++;
    favorites.addListener(listener);
    addTearDown(() => favorites.removeListener(listener));

    await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {'moveFavoriteAfterRead': 'end'},
      prepareFavorites: (manager) {
        changes = 0;
      },
    );
    expect(changes, 0);
    expect(favorites.folderNames, isEmpty);
  });

  testWidgets('reader updates a favorited local comic once after open', (
    tester,
  ) async {
    final favorites = LocalFavoritesManager();
    var changes = 0;
    void listener() => changes++;
    favorites.addListener(listener);
    addTearDown(() => favorites.removeListener(listener));

    late String initialTime;
    await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {'moveFavoriteAfterRead': 'end'},
      prepareFavorites: (manager) {
        manager.createFolder('Default');
        final item = FavoriteItem(
          id: 'reader-fixture',
          name: 'Reader fixture',
          coverPath: '1.png',
          author: '',
          type: ComicType.local,
          tags: const [],
          favoriteTime: DateTime.utc(2020),
        );
        expect(manager.addComic('Default', item, 0), isTrue);
        initialTime = item.time;
        changes = 0;
      },
    );
    expect(changes, 1);
    final updated = favorites.getFolderComics('Default').single;
    expect(updated.time, isNot(initialTime));
  });

  testWidgets('reader battery status polls slowly and updates on change', (
    tester,
  ) async {
    final channel = const MethodChannel('dev.fluttercommunity.plus/battery');
    final messenger = tester.binding.defaultBinaryMessenger;
    var levelCalls = 0;
    var level = 80;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getBatteryLevel') {
        levelCalls++;
        return level;
      }
      if (call.method == 'getBatteryState') return 'discharging';
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {'enableClockAndBatteryInfoInReader': true},
    );
    final initialCalls = levelCalls;
    expect(initialCalls, greaterThanOrEqualTo(1));
    expect(find.byIcon(Icons.battery_5_bar_sharp), findsOneWidget);

    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 5));
      expect(levelCalls, initialCalls);
    }

    level = 60;
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(levelCalls, greaterThan(initialCalls));
    expect(levelCalls, lessThan(initialCalls + 5));
    expect(find.byIcon(Icons.battery_4_bar_sharp), findsOneWidget);
  });
}
