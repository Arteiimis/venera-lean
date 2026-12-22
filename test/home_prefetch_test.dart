import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/home_prefetch.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/read_later.dart';
import 'package:venera/pages/home_page.dart';

import 'support/test_translations.dart';

History _history(int i) => History.fromMap({
  'id': 'history-$i',
  'type': 123,
  'title': 'History $i',
  'subtitle': '',
  'cover': '',
  'time': 1700000000000 + i,
  'ep': 1,
  'page': 1,
  'readEpisode': <String>[],
  'max_page': 10,
});

LocalComic _localComic(int i) => LocalComic(
  id: 'local-$i',
  title: 'Local $i',
  subtitle: '',
  tags: const [],
  directory: '',
  chapters: null,
  cover: '',
  comicType: const ComicType(123),
  downloadedChapters: const [],
  createdAt: DateTime(2026),
);

ReadLaterComic _readLater(int i) => ReadLaterComic(
  id: 'later-$i',
  title: 'Later $i',
  subtitle: '',
  tags: const [],
  cover: '',
  description: '',
  sourceKey: 'Unknown:123',
  type: const ComicType(123),
);

FavoriteItem _favorite(String id, {String name = ''}) => FavoriteItem(
  id: id,
  name: name.isEmpty ? 'Favorite $id' : name,
  coverPath: '',
  author: '',
  type: const ComicType(123),
  tags: const [],
);

ImageFavoritesComputed _computed(int count) => ImageFavoritesComputed(
  [TextWithCount('tag-$count', 1)],
  const [],
  const [],
  count,
);

class _FakeHistoryManager with ChangeNotifier implements HistoryManager {
  _FakeHistoryManager(this.recent, {this.isInitialized = true, this.total});

  List<History> recent;
  int? total;
  @override
  bool isInitialized;
  int getRecentCalls = 0;
  int countCalls = 0;

  @override
  List<History> getRecent() {
    getRecentCalls++;
    return List.of(recent);
  }

  @override
  int count() {
    countCalls++;
    return total ?? recent.length;
  }

  void fire() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLocalManager with ChangeNotifier implements LocalManager {
  _FakeLocalManager(this.recent, {this.total});

  List<LocalComic> recent;
  int? total;
  @override
  bool isInitialized = true;
  int getRecentCalls = 0;
  int countCalls = 0;

  @override
  List<LocalComic> getRecent() {
    getRecentCalls++;
    return List.of(recent);
  }

  @override
  int get count {
    countCalls++;
    return total ?? recent.length;
  }

  void fire() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeReadLaterManager with ChangeNotifier implements ReadLaterManager {
  _FakeReadLaterManager(this.comics);

  List<ReadLaterComic> comics;
  @override
  bool isInitialized = true;
  int getAllCalls = 0;

  @override
  List<ReadLaterComic> getAll({String keyword = ''}) {
    getAllCalls++;
    return List.of(comics);
  }

  void fire() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFavoritesManager
    with ChangeNotifier
    implements LocalFavoritesManager {
  _FakeFavoritesManager(
    Map<String, List<FavoriteItem>> folders, {
    this.isInitialized = true,
  }) : folders = {
         for (final entry in folders.entries) entry.key: List.of(entry.value),
       };

  final Map<String, List<FavoriteItem>> folders;
  @override
  bool isInitialized;
  int existsCalls = 0;
  final Map<String, int> previewCalls = {};
  final Map<String, ValueNotifier<int>> _revisions = {};

  @override
  List<String> get folderNames => folders.keys.toList();

  @override
  bool existsFolder(String name) {
    existsCalls++;
    return folders.containsKey(name);
  }

  @override
  ValueListenable<int> folderRevision(String folder) =>
      _revisions.putIfAbsent(folder, () => ValueNotifier<int>(0));

  @override
  List<FavoriteItem> getFolderPreview(
    String folder, {
    int limit = LocalFavoritesManager.defaultFolderPreviewLimit,
  }) {
    previewCalls[folder] = (previewCalls[folder] ?? 0) + 1;
    return (folders[folder] ?? const <FavoriteItem>[]).take(limit).toList();
  }

  @override
  List<FavoriteItem> getFolderComics(String folder) {
    previewCalls[folder] = (previewCalls[folder] ?? 0) + 1;
    return List.of(folders[folder] ?? const <FavoriteItem>[]);
  }

  void mutateFolder(String folder, List<FavoriteItem> comics) {
    folders[folder] = List.of(comics);
    final revision = _revisions[folder]!;
    revision.value = revision.value + 1;
    notifyListeners();
  }

  void removeFolder(String folder) {
    folders.remove(folder);
    final revision = _revisions[folder]!;
    revision.value = revision.value + 1;
    notifyListeners();
  }

  void setReady(bool ready) {
    isInitialized = ready;
    notifyListeners();
  }

  void fire() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LegacyFavoritesManager
    with ChangeNotifier
    implements LocalFavoritesManager {
  _LegacyFavoritesManager(this.folders);

  final Map<String, List<FavoriteItem>> folders;
  final Map<String, int> previewCalls = {};

  @override
  List<String> get folderNames => folders.keys.toList();

  @override
  bool existsFolder(String name) => folders.containsKey(name);

  @override
  List<FavoriteItem> getFolderComics(String folder) {
    previewCalls[folder] = (previewCalls[folder] ?? 0) + 1;
    return List.of(folders[folder] ?? const <FavoriteItem>[]);
  }

  void fire() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeImageFavoritesManager
    with ChangeNotifier
    implements ImageFavoriteManager {
  void fire() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HomeHarness {
  _HomeHarness({
    required this.history,
    required this.local,
    required this.readLater,
    required this.favorites,
    required this.imageFavorites,
  });

  late final HomePrefetchStore store;
  final _FakeHistoryManager history;
  final _FakeLocalManager local;
  final _FakeReadLaterManager readLater;
  final _FakeFavoritesManager favorites;
  final _FakeImageFavoritesManager imageFavorites;
  int imageLoaderCalls = 0;
}

_HomeHarness _harness({
  List<History>? history,
  int? historyTotal,
  bool historyReady = true,
  List<LocalComic>? local,
  int? localTotal,
  List<ReadLaterComic>? readLater,
  Map<String, List<FavoriteItem>>? folders,
  bool favoritesReady = true,
  Future<ImageFavoritesComputed> Function()? imageLoader,
}) {
  final historyManager = _FakeHistoryManager(
    history ?? [_history(0)],
    isInitialized: historyReady,
    total: historyTotal,
  );
  final localManager = _FakeLocalManager(
    local ?? [_localComic(0)],
    total: localTotal,
  );
  final readLaterManager = _FakeReadLaterManager(readLater ?? [_readLater(0)]);
  final favoritesManager = _FakeFavoritesManager(
    folders ?? const {},
    isInitialized: favoritesReady,
  );
  final imageManager = _FakeImageFavoritesManager();
  final harness = _HomeHarness(
    history: historyManager,
    local: localManager,
    readLater: readLaterManager,
    favorites: favoritesManager,
    imageFavorites: imageManager,
  );
  final loader = imageLoader ?? () async => _computed(55);
  harness.store = HomePrefetchStore(
    history: historyManager,
    local: localManager,
    readLater: readLaterManager,
    favorites: favoritesManager,
    imageFavorites: imageManager,
    computeImageFavorites: () {
      harness.imageLoaderCalls++;
      return loader();
    },
  );
  return harness;
}

Map<String, dynamic> _layout({
  List<String> visible = const [],
  List<String> folders = const [],
  bool compact = false,
}) {
  final layout = HomeLayout.fromJson(null);
  for (final folder in folders) {
    layout.addFolder(folder);
  }
  layout.hidden.addAll(
    HomeLayout.titles.keys.where((id) => !visible.contains(id)),
  );
  layout.compact = compact;
  return layout.toJson();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory testRoot;
  setUpAll(() async {
    await ensureTestTranslations();
    testRoot = Directory.systemTemp.createTempSync('venera-home-prefetch-');
    App.dataPath = testRoot.path;
    App.cachePath = testRoot.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => testRoot.path,
        );
  });
  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    if (testRoot.existsSync()) {
      testRoot.deleteSync(recursive: true);
    }
  });

  late Map<String, dynamic> settingsSnapshot;
  late Map<String, dynamic> implicitSnapshot;

  setUp(() {
    settingsSnapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    implicitSnapshot = Map<String, dynamic>.from(appdata.implicitData);
    appdata.settings['webdav'] = <String>[];
    appdata.settings['homeLayout'] = _layout(
      visible: const ['history', 'readLater', 'local', 'images'],
    );
  });

  tearDown(() {
    appdata.restoreMemorySnapshot(settingsSnapshot);
    appdata.implicitData
      ..clear()
      ..addAll(implicitSnapshot);
  });

  testWidgets(
    'home renders placeholders then loads bounded merged snapshots once',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final folders = <String, List<FavoriteItem>>{
        'Album': const [],
        for (var i = 0; i < 40; i++) 'Unused $i': const [],
      };
      final harness = _harness(
        history: List.generate(20, _history),
        historyTotal: 777,
        local: const [],
        localTotal: 999,
        readLater: const [],
        folders: folders,
      );
      addTearDown(harness.store.dispose);
      appdata.settings['homeLayout'] = _layout(
        visible: const ['readLater', 'local', 'images'],
        folders: const ['Album'],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: HomePage(prefetch: harness.store)),
        ),
      );

      expect(harness.history.getRecentCalls, 0);
      expect(harness.history.countCalls, 0);
      expect(harness.local.getRecentCalls, 0);
      expect(harness.local.countCalls, 0);
      expect(harness.readLater.getAllCalls, 0);
      expect(harness.imageLoaderCalls, 0);
      expect(harness.favorites.existsCalls, 0);
      expect(harness.favorites.previewCalls, isEmpty);
      expect(find.text('History'), findsNothing);
      expect(find.text('Local'), findsOneWidget);
      expect(find.text('Image Favorites'), findsOneWidget);
      expect(find.text('Album'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(find.text('777'), findsNothing);
      expect(find.text('55'), findsNothing);
      expect(find.text('No comics'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pump();

      expect(harness.history.getRecentCalls, 0);
      expect(harness.history.countCalls, 0);
      expect(harness.local.getRecentCalls, 1);
      expect(harness.local.countCalls, 0);
      expect(harness.readLater.getAllCalls, 1);
      expect(harness.imageLoaderCalls, 1);
      expect(harness.favorites.existsCalls, 1);
      expect(harness.favorites.previewCalls, {'Album': 1});
      final totalQueries =
          harness.local.getRecentCalls +
          harness.local.countCalls +
          harness.readLater.getAllCalls +
          harness.imageLoaderCalls +
          harness.favorites.existsCalls +
          harness.favorites.previewCalls.values.fold<int>(
            0,
            (sum, value) => sum + value,
          );
      expect(totalQueries, lessThanOrEqualTo(8));
      expect(harness.store.history.value, isNull);
      expect(harness.store.local.value!.count, 0);
      expect(harness.store.readLater.value, isEmpty);
      expect(harness.store.imageFavorites.value!.count, 55);
      expect(harness.store.watchFolder('Album').value!.exists, isTrue);
      expect(harness.store.watchFolder('Album').value!.comics, isEmpty);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('777'), findsNothing);
      expect(find.text('55'), findsOneWidget);
      expect(find.text('No comics'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pump();
      expect(harness.local.getRecentCalls, 1);
      expect(harness.favorites.previewCalls, {'Album': 1});

      appdata.settings['homeLayout'] = _layout(
        visible: const ['readLater', 'local', 'images'],
        folders: const ['Album'],
        compact: true,
      );
      await tester.pump();
      expect(harness.local.getRecentCalls, 1);
      expect(harness.readLater.getAllCalls, 1);
      expect(harness.imageLoaderCalls, 1);
      expect(harness.favorites.previewCalls, {'Album': 1});
      harness.store.start();
      await tester.pump();
      expect(harness.local.getRecentCalls, 1);
      expect(harness.imageLoaderCalls, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('prefetch derives count from short recent and coalesces fires', (
    tester,
  ) async {
    final full = _harness(
      history: List.generate(20, _history),
      historyTotal: 777,
      local: List.generate(20, _localComic),
      localTotal: 888,
    );
    addTearDown(full.store.dispose);
    full.store.start();
    full.store.watchHistory();
    full.store.watchLocal();

    final harness = _harness(
      history: List.generate(3, _history),
      historyTotal: 999,
      local: List.generate(4, _localComic),
      localTotal: 999,
    );
    addTearDown(harness.store.dispose);
    harness.store.start();
    harness.store.watchHistory();
    harness.store.watchLocal();
    expect(harness.history.getRecentCalls, 0);
    await tester.pump();

    expect(harness.history.getRecentCalls, 1);
    expect(harness.history.countCalls, 0);
    expect(harness.store.history.value!.count, 3);
    expect(harness.local.getRecentCalls, 1);
    expect(harness.local.countCalls, 0);
    expect(harness.store.local.value!.count, 4);
    expect(full.history.getRecentCalls, 1);
    expect(full.history.countCalls, 1);
    expect(full.store.history.value!.count, 777);
    expect(full.local.getRecentCalls, 1);
    expect(full.local.countCalls, 1);
    expect(full.store.local.value!.count, 888);

    harness.history.fire();
    harness.history.fire();
    await tester.pump();
    expect(harness.history.getRecentCalls, 2);
    expect(harness.history.countCalls, 0);
    expect(harness.store.history.value!.count, 3);
    expect(full.history.getRecentCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('folder notification refreshes only that folder preview', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = _harness(folders: {'A': const [], 'B': const []});
    addTearDown(harness.store.dispose);
    appdata.settings['homeLayout'] = _layout(folders: const ['A', 'B']);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomePage(prefetch: harness.store)),
      ),
    );
    await tester.pump();
    expect(harness.favorites.previewCalls, {'A': 1, 'B': 1});
    expect(harness.store.watchFolder('A').value!.exists, isTrue);
    expect(harness.store.watchFolder('B').value!.exists, isTrue);
    expect(find.text('No comics'), findsNWidgets(2));

    var homeBuilds = 0;
    final previousHook = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previousHook?.call(element, builtOnce);
      if (element.widget is ContentLayout) homeBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previousHook);

    final historyCalls = harness.history.getRecentCalls;
    final imageCalls = harness.imageLoaderCalls;
    final existsCalls = harness.favorites.existsCalls;
    harness.favorites.removeFolder('A');
    await tester.pump();

    expect(harness.favorites.existsCalls, existsCalls + 1);
    expect(harness.favorites.previewCalls, {'A': 1, 'B': 1});
    expect(harness.store.watchFolder('A').value!.exists, isFalse);
    expect(harness.store.watchFolder('B').value!.exists, isTrue);
    expect(find.text('Favorite folder unavailable'), findsOneWidget);
    expect(find.text('No comics'), findsOneWidget);
    expect(harness.history.getRecentCalls, historyCalls);
    expect(harness.imageLoaderCalls, imageCalls);
    expect(homeBuilds, 0);

    harness.history.recent = [_history(5)];
    harness.history.total = 888;
    harness.history.fire();
    harness.history.fire();
    await tester.pump();
    expect(harness.history.getRecentCalls, 0);
    expect(harness.favorites.previewCalls, {'A': 1, 'B': 1});
    expect(homeBuilds, 0);

    final existsAfterHistory = harness.favorites.existsCalls;
    appdata.settings['autoPageTurningInterval'] = 7;
    await tester.pump();
    expect(homeBuilds, 0);
    expect(harness.favorites.existsCalls, existsAfterHistory);

    appdata.settings['homeLayout'] = _layout(
      folders: const ['A', 'B'],
      compact: true,
    );
    await tester.pump();
    expect(homeBuilds, greaterThan(0));
    expect(harness.favorites.previewCalls, {'A': 1, 'B': 1});
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('unready favorites shows placeholder and refreshes once ready', (
    tester,
  ) async {
    final harness = _harness(
      folders: {'Album': const []},
      favoritesReady: false,
    );
    addTearDown(harness.store.dispose);
    appdata.settings['homeLayout'] = _layout(folders: const ['Album']);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomePage(prefetch: harness.store)),
      ),
    );
    await tester.pump();
    expect(find.text('Album'), findsOneWidget);
    expect(find.text('Favorite folder unavailable'), findsNothing);
    expect(find.text('No comics'), findsNothing);
    expect(harness.favorites.previewCalls, isEmpty);
    expect(harness.store.watchFolder('Album').value, isNull);
    expect(tester.takeException(), isNull);

    harness.favorites.setReady(true);
    await tester.pump();
    expect(harness.favorites.previewCalls, {'Album': 1});
    expect(find.text('Favorite folder unavailable'), findsNothing);
    expect(find.text('No comics'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_right), findsOneWidget);
    expect(harness.store.watchFolder('Album').value!.exists, isTrue);
    expect(tester.takeException(), isNull);

    await tester.pump();
    expect(harness.favorites.previewCalls, {'Album': 1});
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('unready history keeps image stats safe then refreshes once', (
    tester,
  ) async {
    final harness = _harness(historyReady: false);
    addTearDown(harness.store.dispose);
    appdata.settings['homeLayout'] = _layout(visible: const ['images']);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomePage(prefetch: harness.store)),
      ),
    );
    await tester.pump();
    expect(find.text('Image Favorites'), findsOneWidget);
    expect(find.text('55'), findsNothing);
    expect(harness.imageLoaderCalls, 0);
    expect(harness.store.imageFavorites.value, isNull);
    expect(tester.takeException(), isNull);

    harness.history.isInitialized = true;
    harness.history.fire();
    await tester.pump();
    expect(harness.imageLoaderCalls, 1);
    expect(find.text('55'), findsOneWidget);
    expect(harness.store.imageFavorites.value!.count, 55);

    await tester.pump();
    expect(harness.imageLoaderCalls, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('concurrent image prefetch collapses into one trailing reload', (
    tester,
  ) async {
    final completers = <Completer<ImageFavoritesComputed>>[];
    final harness = _harness(
      imageLoader: () {
        final completer = Completer<ImageFavoritesComputed>();
        completers.add(completer);
        return completer.future;
      },
    );
    addTearDown(harness.store.dispose);
    harness.store.watchImageFavorites();
    await tester.pump();

    expect(harness.imageLoaderCalls, 1);
    expect(completers, hasLength(1));

    harness.imageFavorites.fire();
    harness.imageFavorites.fire();
    await tester.pump();
    expect(harness.imageLoaderCalls, 1);

    completers[0].complete(_computed(1));
    await tester.pump();
    expect(harness.store.imageFavorites.value!.count, 1);
    expect(harness.imageLoaderCalls, 1);
    expect(completers, hasLength(1));

    await tester.pump();
    expect(harness.imageLoaderCalls, 2);
    expect(completers, hasLength(2));

    completers[1].complete(_computed(2));
    await tester.pump();
    expect(harness.store.imageFavorites.value!.count, 2);
    await tester.pump();
    expect(harness.imageLoaderCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('older favorites test doubles keep working through fallback', (
    tester,
  ) async {
    final legacy = _LegacyFavoritesManager({
      'Album': List.generate(15, (i) => _favorite('comic-$i')),
    });
    final history = _FakeHistoryManager([_history(0)]);
    final local = _FakeLocalManager([_localComic(0)]);
    final readLater = _FakeReadLaterManager([_readLater(0)]);
    final imageFavorites = _FakeImageFavoritesManager();
    final store = HomePrefetchStore(
      history: history,
      local: local,
      readLater: readLater,
      favorites: legacy,
      imageFavorites: imageFavorites,
      computeImageFavorites: () async => _computed(1),
    );
    addTearDown(store.dispose);
    store.watchFolder('Album');
    expect(legacy.previewCalls, isEmpty);
    await tester.pump();
    expect(legacy.previewCalls, {'Album': 1});
    expect(store.watchFolder('Album').value!.comics, hasLength(10));
    expect(tester.takeException(), isNull);

    legacy.fire();
    await tester.pump();
    expect(legacy.previewCalls, {'Album': 2});
    expect(tester.takeException(), isNull);
  });

  test(
    'favorites manager revisions, preview limit, and cache are per folder',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'venera-home-favorites-',
      );
      App.dataPath = directory.path;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => directory.path);
      final manager = LocalFavoritesManager();
      addTearDown(() async {
        manager.close();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });
      manager.close();
      await manager.init();
      manager.createFolder('A');
      manager.createFolder('B');

      var revA = 0;
      var revB = 0;
      manager.folderRevision('A').addListener(() => revA++);
      manager.folderRevision('B').addListener(() => revB++);

      final items = List.generate(14, (i) => _favorite('a-$i', name: 'A $i'));
      manager.addComics('A', items);
      expect(revA, 1);
      expect(revB, 0);

      final preview = manager.getFolderPreview('A', limit: 5);
      expect(preview, hasLength(5));
      expect(preview.map((e) => e.id), ['a-0', 'a-1', 'a-2', 'a-3', 'a-4']);
      expect(
        identical(manager.getFolderPreview('A', limit: 5), preview),
        isTrue,
      );

      manager.addComic('B', _favorite('b-0'));
      expect(revA, 1);
      expect(revB, 1);

      manager.deleteComicWithId('A', 'a-0', items.first.type);
      expect(revA, 2);
      expect(revB, 1);
      final refreshed = manager.getFolderPreview('A', limit: 5);
      expect(identical(refreshed, preview), isFalse);
      expect(refreshed.first.id, 'a-1');

      final db = sqlite3.open('${directory.path}/local_favorite.db');
      final indexes = db
          .select(
            "select name from sqlite_master where type = 'index' and name like 'idx_favorites_order_%';",
          )
          .map((row) => row['name'] as String)
          .toList();
      expect(indexes, hasLength(2));
      db.close();

      manager.createFolder('Deferred');
      manager.close();
      var notifications = 0;
      manager.addListener(() => notifications++);
      var deferredRevision = 0;
      manager.folderRevision('Deferred').addListener(() {
        deferredRevision++;
      });
      await manager.initForStartup();
      expect(manager.isInitialized, isTrue);
      expect(notifications, 1);
      expect(deferredRevision, 1);
      expect(manager.folderComics('Deferred'), 0);
    },
  );
}
