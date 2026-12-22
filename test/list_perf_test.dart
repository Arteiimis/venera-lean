import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/utils/translations.dart';

Comic _comic(String id, String title, {String sourceKey = 'test'}) {
  return Comic(title, '', id, '', const [], '', sourceKey, null, null);
}

History _history(
  String id, {
  required int type,
  required String title,
  required DateTime time,
  String cover = '',
}) {
  return History.fromMap({
    'id': id,
    'type': type,
    'title': title,
    'subtitle': '',
    'cover': cover,
    'time': time.millisecondsSinceEpoch,
    'ep': 1,
    'page': 1,
  });
}

ImageFavoritesComic _imageComic(
  String id,
  String title, {
  required int timeMillis,
  required List<int> pages,
  String sourceKey = 'local',
  int? maxPage,
}) {
  final images = [
    for (final page in pages)
      ImageFavorite(
        page,
        'key-$id-$page',
        false,
        '1',
        id,
        1,
        sourceKey,
        'Chapter',
      ),
  ];
  return ImageFavoritesComic(
    id,
    [ImageFavoritesEp('1', 1, images, 'Chapter', maxPage ?? pages.length)],
    title,
    sourceKey,
    const ['tag'],
    const [],
    DateTime.fromMillisecondsSinceEpoch(timeMillis),
    'author',
    const <String, dynamic>{},
    '',
    maxPage ?? pages.length,
  );
}

class _HistoryManager with ChangeNotifier implements HistoryManager {
  _HistoryManager(this.records);

  final List<History> records;

  int allReads = 0;

  @override
  List<History> getAll() {
    allReads++;
    return List.of(records);
  }

  @override
  void remove(String id, ComicType type) {
    records.removeWhere((h) => h.id == id && h.type == type);
    notifyListeners();
  }

  @override
  void batchDeleteHistories(List<ComicID> histories) {
    for (final id in histories) {
      records.removeWhere((h) => h.id == id.id && h.type == id.type);
    }
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingHistoryManager extends HistoryManager {
  _CountingHistoryManager() : super.create();

  int allReads = 0;

  @override
  List<History> getAll() {
    allReads++;
    return super.getAll();
  }
}

class _StateProbe extends StatefulWidget {
  const _StateProbe({required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<_StateProbe> createState() => _StateProbeState();
}

class _StateProbeState extends State<_StateProbe> {
  @override
  Widget build(BuildContext context) => widget.child;
}

Future<void> _drainImageRetries(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
}

Future<void> _removeTempDir(Directory root) async {
  for (var i = 0; i < 20; i++) {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
  root.deleteSync(recursive: true);
}

Future<void> _initLocalImages(
  WidgetTester tester,
  Directory root,
  Iterable<String> ids,
) async {
  App.cachePath = root.path;
  final local = LocalManager();
  final directory = Directory('${root.path}/local/shared')
    ..createSync(recursive: true);
  final png = (await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const ui.Rect.fromLTWH(0, 0, 2, 2),
      ui.Paint()..color = const ui.Color(0xffff9800),
    );
    final image = await recorder.endRecording().toImage(2, 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }))!;
  for (var i = 1; i <= 5; i++) {
    File('${directory.path}/$i.png').writeAsBytesSync(png);
  }
  await tester.runAsync(() async {
    await local.init();
    for (final id in ids) {
      await local.add(
        LocalComic(
          id: id,
          title: id,
          subtitle: '',
          tags: const [],
          directory: 'shared',
          chapters: null,
          cover: '1.png',
          comicType: ComicType.local,
          downloadedChapters: const [],
          createdAt: DateTime(2026),
        ),
      );
    }
  });
  addTearDown(local.close);
}

Future<Directory> _initImageFavoritesDb(WidgetTester tester) async {
  final root = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('list-perf-'),
  ))!;
  App.dataPath = root.path;
  addTearDown(() async {
    await tester.runAsync(() async {
      HistoryManager().close();
      LocalManager().close();
      await _removeTempDir(root);
    });
  });
  await tester.runAsync(() => HistoryManager().init());
  await _initLocalImages(tester, root, const ['a', 'b', 'c', 'd']);
  return root;
}

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  late dynamic previousBlocked;
  late dynamic previousShowHistory;
  late dynamic previousShowFavorite;
  late dynamic previousShowOnlineFavorite;
  late dynamic previousSort;
  late dynamic previousTimeFilter;
  late dynamic previousNumberFilter;

  setUp(() {
    previousBlocked = appdata.settings['blockedWords'];
    previousShowHistory = appdata.settings['showHistoryStatusOnTile'];
    previousShowFavorite = appdata.settings['showFavoriteStatusOnTile'];
    previousShowOnlineFavorite =
        appdata.settings['showOnlineFavoriteStatusOnTile'];
    previousSort = appdata.implicitData['image_favorites_sort'];
    previousTimeFilter = appdata.implicitData['image_favorites_time_filter'];
    previousNumberFilter =
        appdata.implicitData['image_favorites_number_filter'];
    appdata.settings['blockedWords'] = <String>[];
    appdata.settings['showHistoryStatusOnTile'] = false;
    appdata.settings['showFavoriteStatusOnTile'] = false;
    appdata.settings['showOnlineFavoriteStatusOnTile'] = false;
    appdata.implicitData['image_favorites_sort'] = 'Time Asc';
    appdata.implicitData['image_favorites_time_filter'] = 'null:0';
    appdata.implicitData['image_favorites_number_filter'] = 0;
    addTearDown(() {
      appdata.settings['blockedWords'] = previousBlocked;
      appdata.settings['showHistoryStatusOnTile'] = previousShowHistory;
      appdata.settings['showFavoriteStatusOnTile'] = previousShowFavorite;
      appdata.settings['showOnlineFavoriteStatusOnTile'] =
          previousShowOnlineFavorite;
      appdata.implicitData['image_favorites_sort'] = previousSort;
      appdata.implicitData['image_favorites_time_filter'] = previousTimeFilter;
      appdata.implicitData['image_favorites_number_filter'] =
          previousNumberFilter;
    });
  });

  test('blocked filter skips scanning without words and caches by source', () {
    final source = [_comic('1', 'alpha'), _comic('2', 'beta')];
    final filter = BlockedComicFilter<Comic>();
    var checks = 0;
    String? matcher(Comic comic, List<String> words) {
      checks++;
      return words.any(comic.title.contains) ? comic.title : null;
    }

    expect(identical(filter.apply(source, matcher: matcher), source), isTrue);
    expect(checks, 0);

    appdata.settings['blockedWords'] = <String>['beta'];
    final filtered = filter.apply(source, matcher: matcher);
    expect(checks, 2);
    expect(filtered.map((e) => e.id), ['1']);
    expect(identical(filter.apply(source, matcher: matcher), filtered), isTrue);
    expect(checks, 2);

    (appdata.settings['blockedWords'] as List).add('alpha');
    expect(filter.apply(source, matcher: matcher), isEmpty);
    expect(checks, 4);
  });

  test('comic identity keys include type and source', () {
    final sameIdType0 = _history(
      'same',
      type: 0,
      title: 'a',
      time: DateTime(2026),
    );
    final sameIdType1 = _history(
      'same',
      type: 1,
      title: 'a',
      time: DateTime(2026),
    );
    final otherSource = Comic(
      'a',
      '',
      'same',
      '',
      const [],
      '',
      'other',
      null,
      null,
    );
    expect(comicIdentityKey(sameIdType0), isNot(comicIdentityKey(sameIdType1)));
    expect(comicIdentityKey(sameIdType0), isNot(comicIdentityKey(otherSource)));
  });

  testWidgets('grid keeps tile state when items are filtered or reordered', (
    tester,
  ) async {
    final a = _comic('a', 'Alpha');
    final b = _comic('b', 'Beta');
    final c = _comic('c', 'Gamma');
    final states = <String, State>{};

    Future<void> pumpGrid(List<Comic> comics) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverGridComics(
                  comics: comics,
                  tileWrapper: (context, index, tile) {
                    final id = comics[index].id;
                    return _StateProbe(
                      id: id,
                      child: SizedBox(width: 80, height: 120, child: Text(id)),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      for (final element in find.byType(_StateProbe).evaluate()) {
        final probe = element.widget as _StateProbe;
        states[probe.id] = (element as StatefulElement).state;
      }
    }

    await pumpGrid([a, b, c]);
    final stateA = states['a'];
    final stateC = states['c'];
    expect(stateA, isNotNull);
    expect(stateC, isNotNull);

    await pumpGrid([c, a]);
    expect(identical(states['a'], stateA), isTrue);
    expect(identical(states['c'], stateC), isTrue);
    expect(tester.takeException(), isNull);
    await _drainImageRetries(tester);
  });

  testWidgets('history search and drag label use the same blocked filter', (
    tester,
  ) async {
    _useTallView(tester);
    final records = <History>[
      _history(
        'blocked-first',
        type: 0,
        title: 'blocked fixture',
        time: DateTime(2026, 9, 1, 12),
        cover: '1.png',
      ),
      for (var i = 0; i < 40; i++)
        _history(
          'visible-$i',
          type: 0,
          title: 'visible $i',
          time: DateTime(2026, 10, 1 + (i % 28), 12),
          cover: '1.png',
        ),
    ];
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('list-perf-history-'),
    ))!;
    App.dataPath = root.path;
    addTearDown(() async {
      await tester.runAsync(() async {
        LocalManager().close();
        await _removeTempDir(root);
      });
    });
    await _initLocalImages(tester, root, [
      'blocked-first',
      for (var i = 0; i < 40; i++) 'visible-$i',
    ]);
    final previousHistory = HistoryManager.cache;
    final fake = _HistoryManager(records);
    HistoryManager.cache = fake;
    appdata.settings['blockedWords'] = <String>['blocked'];
    addTearDown(() {
      HistoryManager.cache = previousHistory;
    });

    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    await tester.pumpAndSettle();
    expect(find.text('blocked fixture'), findsNothing);
    expect(find.text('visible 0'), findsOneWidget);

    final handle = find.byIcon(Icons.arrow_drop_down);
    expect(handle, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await tester.pump();
    expect(find.text('2026-10-01'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    await _drainImageRetries(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('image favorites decode once per revision and search in memory', (
    tester,
  ) async {
    await _initImageFavoritesDb(tester);
    final manager = ImageFavoriteManager();
    manager.addOrUpdateOrDelete(
      _imageComic('a', 'Alpha', timeMillis: 300, pages: [2]),
      false,
    );
    manager.addOrUpdateOrDelete(
      _imageComic('b', 'Beta', timeMillis: 100, pages: [2, 3]),
      false,
    );
    final base = manager.fullTableLoads;

    final all = manager.getAll();
    expect(all.length, 2);
    expect(manager.fullTableLoads - base, 1);
    expect(manager.getAll().length, 2);
    expect(manager.fullTableLoads - base, 1);
    expect(manager.search('ALP').map((e) => e.id), ['a']);
    expect(manager.search('author').length, 2);
    expect(manager.fullTableLoads - base, 1);

    manager.addOrUpdateOrDelete(
      _imageComic('c', 'Gamma', timeMillis: 200, pages: [2]),
      false,
    );
    expect(manager.fullTableLoads - base, 1);
    expect(manager.getAll().length, 3);
    expect(manager.fullTableLoads - base, 2);
    expect(manager.getAll().length, 3);
    expect(manager.fullTableLoads - base, 2);
  });

  testWidgets('image favorites rows keep state and content across updates', (
    tester,
  ) async {
    _useTallView(tester);
    await _initImageFavoritesDb(tester);
    final manager = ImageFavoriteManager();
    manager.addOrUpdateOrDelete(
      _imageComic('a', 'A title', timeMillis: 300, pages: [2]),
      false,
    );
    manager.addOrUpdateOrDelete(
      _imageComic('b', 'B title', timeMillis: 100, pages: [2, 3]),
      false,
    );
    manager.addOrUpdateOrDelete(
      _imageComic('c', 'C title', timeMillis: 200, pages: [2]),
      false,
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ImageFavoritesPage())),
    );
    await tester.pumpAndSettle();

    double topOf(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(topOf('B title'), lessThan(topOf('C title')));
    expect(topOf('C title'), lessThan(topOf('A title')));

    final keyA = imageFavoritesItemKey(
      _imageComic('a', 'A title', timeMillis: 300, pages: [2]),
    );
    final keyB = imageFavoritesItemKey(
      _imageComic('b', 'B title', timeMillis: 100, pages: [2, 3]),
    );
    final keyC = imageFavoritesItemKey(
      _imageComic('c', 'C title', timeMillis: 200, pages: [2]),
    );
    final stateA = tester.state(find.byKey(keyA));
    final stateB = tester.state(find.byKey(keyB));
    final stateC = tester.state(find.byKey(keyC));

    manager.addOrUpdateOrDelete(
      _imageComic('b', 'B title', timeMillis: 100, pages: [2, 3, 4]),
    );
    await tester.pumpAndSettle();
    expect(identical(tester.state(find.byKey(keyA)), stateA), isTrue);
    expect(identical(tester.state(find.byKey(keyB)), stateB), isTrue);
    expect(identical(tester.state(find.byKey(keyC)), stateC), isTrue);
    expect(find.text('3/3'), findsOneWidget);
    expect(
      ((tester.state(find.byKey(keyB)) as dynamic).imageFavorites as List)
          .length,
      3,
    );

    manager.addOrUpdateOrDelete(
      _imageComic('d', 'D title', timeMillis: 50, pages: [2]),
    );
    await tester.pumpAndSettle();
    expect(topOf('D title'), lessThan(topOf('B title')));
    expect(topOf('B title'), lessThan(topOf('C title')));
    expect(identical(tester.state(find.byKey(keyA)), stateA), isTrue);
    expect(identical(tester.state(find.byKey(keyB)), stateB), isTrue);
    expect(identical(tester.state(find.byKey(keyC)), stateC), isTrue);
    expect(find.text('3/3'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _drainImageRetries(tester);
  });

  testWidgets('image favorites search debounces and does not query per key', (
    tester,
  ) async {
    _useTallView(tester);
    await _initImageFavoritesDb(tester);
    final manager = ImageFavoriteManager();
    manager.addOrUpdateOrDelete(
      _imageComic('a', 'Alpha title', timeMillis: 100, pages: []),
      false,
    );
    manager.addOrUpdateOrDelete(
      _imageComic('b', 'Beta title', timeMillis: 200, pages: []),
      false,
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ImageFavoritesPage())),
    );
    await tester.pumpAndSettle();
    final base = manager.fullTableLoads;

    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Al');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.enterText(find.byType(TextField), 'Alp');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Alpha title'), findsOneWidget);
    expect(find.text('Beta title'), findsOneWidget);
    expect(manager.fullTableLoads, base);

    await tester.pump(ImageFavoritesPage.searchDebounce);
    expect(find.text('Alpha title'), findsOneWidget);
    expect(find.text('Beta title'), findsNothing);
    expect(manager.fullTableLoads, base);

    final beforeUpdate = manager.fullTableLoads;
    manager.addOrUpdateOrDelete(
      _imageComic('c', 'Alpine title', timeMillis: 300, pages: []),
    );
    await tester.pumpAndSettle();
    expect(manager.fullTableLoads - beforeUpdate, 1);
    expect(find.text('Alpine title'), findsOneWidget);
    expect(find.text('Beta title'), findsNothing);
    await _drainImageRetries(tester);
  });

  testWidgets('image favorites search waits for IME composition to finish', (
    tester,
  ) async {
    _useTallView(tester);
    await _initImageFavoritesDb(tester);
    final manager = ImageFavoriteManager();
    manager.addOrUpdateOrDelete(
      _imageComic('a', 'Alpha title', timeMillis: 100, pages: []),
      false,
    );
    manager.addOrUpdateOrDelete(
      _imageComic('b', 'Beta title', timeMillis: 200, pages: []),
      false,
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ImageFavoritesPage())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();
    final base = manager.fullTableLoads;

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'Al',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Alpha title'), findsOneWidget);
    expect(find.text('Beta title'), findsOneWidget);
    expect(manager.fullTableLoads, base);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'Al',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump(ImageFavoritesPage.searchDebounce);
    expect(find.text('Alpha title'), findsOneWidget);
    expect(find.text('Beta title'), findsNothing);
    await _drainImageRetries(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden history page skips reloads until it is visible again', (
    tester,
  ) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('list-perf-history-hidden-'),
    ))!;
    App.dataPath = root.path;
    await _initLocalImages(tester, root, const [
      'first',
      'second',
      'third',
      'updated',
    ]);
    final previousHistory = HistoryManager.cache;
    final visible = ValueNotifier(true);
    final fake = _HistoryManager([
      _history(
        'first',
        type: ComicType.local.value,
        title: 'First row',
        time: DateTime(2026, 10, 2),
        cover: '1.png',
      ),
      _history(
        'second',
        type: ComicType.local.value,
        title: 'Second row',
        time: DateTime(2026, 10, 1),
        cover: '1.png',
      ),
    ]);
    HistoryManager.cache = fake;
    addTearDown(() async {
      HistoryManager.cache = previousHistory;
      visible.dispose();
      await tester.runAsync(() async {
        LocalManager().close();
        await _removeTempDir(root);
      });
    });

    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
          child: const HistoryPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('First row'), findsOneWidget);
    final reads = fake.allReads;

    visible.value = false;
    await tester.pump();
    fake.records.removeAt(0);
    fake.records.add(
      _history(
        'third',
        type: ComicType.local.value,
        title: 'Third row',
        time: DateTime(2026, 10, 3),
        cover: '1.png',
      ),
    );
    fake.notifyListeners();
    fake.notifyListeners();
    await tester.pump();
    expect(fake.allReads, reads);
    expect(find.text('Third row'), findsNothing);

    visible.value = true;
    await tester.pumpAndSettle();
    expect(fake.allReads, reads + 1);
    expect(find.text('First row'), findsNothing);
    expect(find.text('Third row'), findsOneWidget);
    await _drainImageRetries(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('history page applies incremental events without rereading', (
    tester,
  ) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('list-perf-history-events-'),
    ))!;
    App.dataPath = root.path;
    final previousHistory = HistoryManager.cache;
    final manager = _CountingHistoryManager();
    HistoryManager.cache = manager;
    await tester.runAsync(() async {
      await manager.init();
    });
    await _initLocalImages(tester, root, const ['seed', 'new', 'updated']);
    final type = ComicType.local.value;
    manager.addHistory(
      _history(
        'seed',
        type: type,
        title: 'Seed row',
        time: DateTime(2026, 9, 1),
        cover: '1.png',
      ),
    );
    addTearDown(() async {
      HistoryManager.cache = previousHistory;
      await tester.runAsync(() async {
        manager.close();
        LocalManager().close();
        await _removeTempDir(root);
      });
    });

    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    await tester.pumpAndSettle();
    expect(manager.allReads, 1);
    expect(find.text('Seed row'), findsOneWidget);

    manager.addHistory(
      _history(
        'new',
        type: type,
        title: 'Fresh row',
        time: DateTime(2026, 10, 1),
        cover: '1.png',
      ),
    );
    await tester.pumpAndSettle();
    expect(manager.allReads, 1);
    expect(find.text('Fresh row'), findsOneWidget);

    manager.addHistory(
      _history(
        'new',
        type: type,
        title: 'Updated row',
        time: DateTime(2026, 10, 2),
        cover: '1.png',
      ),
    );
    await tester.pumpAndSettle();
    expect(manager.allReads, 1);
    expect(find.text('Fresh row'), findsNothing);
    expect(find.text('Updated row'), findsOneWidget);

    await tester.runAsync(() async {
      manager.remove('new', ComicType.local);
    });
    await tester.pumpAndSettle();
    expect(manager.allReads, 1);
    expect(find.text('Updated row'), findsNothing);
    expect(find.text('Seed row'), findsOneWidget);
    await _drainImageRetries(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('grid does not listen to history while tile badges are off', (
    tester,
  ) async {
    final previousHistory = HistoryManager.cache;
    final fake = _HistoryManager([]);
    HistoryManager.cache = fake;
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      final widget = element.widget;
      if (widget is SliverGridComics || widget is _StateProbe) builds++;
    };
    addTearDown(() {
      debugOnRebuildDirtyWidget = previous;
      HistoryManager.cache = previousHistory;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverGridComics(
                comics: [_comic('a', 'Alpha')],
                tileWrapper: (context, index, tile) =>
                    const _StateProbe(id: 'a', child: SizedBox()),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    builds = 0;
    fake.notifyListeners();
    fake.notifyListeners();
    await tester.pump();
    expect(builds, 0);
    await tester.pumpWidget(const SizedBox());
    await _drainImageRetries(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tile history badge updates without rebuilding grid or tile', (
    tester,
  ) async {
    await _initImageFavoritesDb(tester);
    _useTallView(tester);
    final type = ComicType('local'.hashCode);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      final widget = element.widget;
      if (widget is SliverGridComics || widget is ComicTile) builds++;
    };
    addTearDown(() {
      debugOnRebuildDirtyWidget = previous;
    });
    appdata.settings['showHistoryStatusOnTile'] = true;
    HistoryManager().addHistory(
      _history(
        'a',
        type: type.value,
        title: 'Alpha',
        time: DateTime(2026, 9, 1),
        cover: '1.png',
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverGridComics(
                comics: [
                  Comic('Alpha', '', 'a', '1.png', [], '', 'local', null, null),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    dynamic badgePainter() {
      for (final widget in tester.widgetList<CustomPaint>(
        find.byType(CustomPaint),
      )) {
        final painter = widget.painter;
        if (painter != null &&
            painter.runtimeType.toString().contains('ReadingHistoryPainter')) {
          return painter;
        }
      }
      return null;
    }

    expect(badgePainter()?.page, 1);
    builds = 0;
    HistoryManager().addHistory(
      _history(
        'a',
        type: type.value,
        title: 'Alpha',
        time: DateTime(2026, 9, 1),
        cover: '1.png',
      )..page = 7,
    );
    await tester.pump();
    expect(builds, 0);
    expect(badgePainter()?.page, 7);
    expect(HistoryManager().badgeListenable('a', type).value?.page, 7);
    await _drainImageRetries(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('image favorites selection only rebuilds the tapped thumbnail', (
    tester,
  ) async {
    _useTallView(tester);
    await _initImageFavoritesDb(tester);
    final manager = ImageFavoriteManager();
    manager.addOrUpdateOrDelete(
      _imageComic('a', 'Alpha title', timeMillis: 300, pages: [2, 3]),
      false,
    );
    manager.addOrUpdateOrDelete(
      _imageComic('b', 'Beta title', timeMillis: 100, pages: [2]),
      false,
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ImageFavoritesPage())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pumpAndSettle();

    var pageBuilds = 0;
    var itemBuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      final widget = element.widget;
      if (widget is ImageFavoritesPage) pageBuilds++;
      if (widget.runtimeType.toString() == '_ImageFavoritesItem') {
        itemBuilds++;
      }
    };
    addTearDown(() {
      debugOnRebuildDirtyWidget = previous;
    });

    await tester.tap(find.byType(AnimatedImage).first);
    await tester.pump();
    expect(pageBuilds, 0);
    expect(itemBuilds, 0);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byType(AnimatedImage).first);
    await tester.pump();
    expect(pageBuilds, greaterThan(0));
    expect(find.text('1'), findsNothing);
    await _drainImageRetries(tester);
    expect(tester.takeException(), isNull);
  });
}
