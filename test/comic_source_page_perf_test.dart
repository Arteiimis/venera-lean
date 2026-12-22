import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_library.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/comic_source_page/source_editor_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

import 'support/temp_dir.dart';

class _FakeSync extends Fake implements DataSync {
  @override
  Future<Res<bool>> uploadData({bool force = false}) async => const Res(true);
}

class _ProbeAccount implements AccountConfig {
  _ProbeAccount(this.infoItems);

  @override
  final List<AccountInfoItem> infoItems;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ProbeSource implements ComicSource {
  _ProbeSource({
    required this.key,
    required this.name,
    this.version = '1.0.0',
    this.settings,
    this.account,
    Map<String, dynamic>? data,
  }) : data = data ?? {};

  @override
  final String key;
  @override
  final String name;
  @override
  final String version;
  @override
  final String url = '';
  @override
  final String filePath = '';
  @override
  final Map<String, Map<String, dynamic>>? settings;
  @override
  final AccountConfig? account;
  @override
  final Map<String, dynamic> data;

  @override
  bool get isLogged => data['account'] != null;

  @override
  Map<String, Map<String, dynamic>>? getSettingsDynamic() => settings;

  @override
  Future<void> saveData() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

_ProbeSource _source(
  String key, {
  String? name,
  Map<String, Map<String, dynamic>>? settings,
  List<AccountInfoItem>? accountItems,
  String version = '1.0.0',
}) {
  return _ProbeSource(
    key: key,
    name: name ?? key,
    version: version,
    settings: settings,
    account: accountItems == null ? null : _ProbeAccount(accountItems),
    data: accountItems == null ? {} : {'account': 'ok'},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Map<String, dynamic> previousSnapshot;
  DataSync? previousSync;

  setUpAll(AppTranslation.init);

  setUp(() async {
    previousSnapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())) as Map<String, dynamic>,
    );
    previousSync = DataSync.instance;
    DataSync.instance = _FakeSync();
    root = await Directory.systemTemp.createTemp('comic-source-page-');
    App.dataPath = root.path;
  });

  tearDown(() async {
    appdata.restoreMemorySnapshot(previousSnapshot);
    DataSync.instance = previousSync;
    await deleteEventually(root);
  });

  void trackKeys(List<String> keys) {
    addTearDown(() {
      final manager = ComicSourceManager();
      for (final key in keys) {
        manager.finishUpdate(key);
        manager.remove(key);
      }
      manager.setAvailableUpdates({});
    });
  }

  testWidgets(
    'collapsed source does not build settings, account children, or check tile',
    (tester) async {
      var accountBuilds = 0;
      final source = _source(
        'collapse-probe',
        name: 'Collapse Probe',
        settings: {
          'mode': {
            'type': 'switch',
            'title': 'Probe Setting',
            'default': false,
          },
        },
        accountItems: [
          AccountInfoItem(
            title: 'Probe Account',
            builder: (context) {
              accountBuilds++;
              return const SizedBox(height: 8);
            },
          ),
        ],
      );
      ComicSourceManager().add(source);
      trackKeys(['collapse-probe']);

      await tester.pumpWidget(const MaterialApp(home: ComicSourcePage()));
      await tester.pumpAndSettle();

      expect(find.text('Probe Setting'), findsOneWidget);
      expect(find.text('Check readability'), findsOneWidget);
      final expandedBuilds = accountBuilds;
      expect(expandedBuilds, greaterThan(0));

      await tester.tap(find.text('Collapse Probe'));
      await tester.pump();

      expect(find.text('Probe Setting'), findsNothing);
      expect(find.text('Check readability'), findsNothing);
      expect(accountBuilds, expandedBuilds);

      await tester.tap(find.text('Collapse Probe'));
      await tester.pump();

      expect(find.text('Probe Setting'), findsOneWidget);
      expect(find.text('Check readability'), findsOneWidget);
      expect(accountBuilds, expandedBuilds + 1);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'source update state and update candidates rebuild only the affected source',
    (tester) async {
      var buildsA = 0;
      var buildsB = 0;
      final sourceA = _source(
        'rebuild-a',
        name: 'Rebuild A',
        accountItems: [
          AccountInfoItem(
            title: 'A',
            builder: (context) {
              buildsA++;
              return const SizedBox(height: 8);
            },
          ),
        ],
      );
      final sourceB = _source(
        'rebuild-b',
        name: 'Rebuild B',
        accountItems: [
          AccountInfoItem(
            title: 'B',
            builder: (context) {
              buildsB++;
              return const SizedBox(height: 8);
            },
          ),
        ],
      );
      final manager = ComicSourceManager();
      manager.add(sourceA);
      manager.add(sourceB);
      trackKeys([sourceA.key, sourceB.key, 'rebuild-c']);
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: ComicSourcePage()));
      await tester.pumpAndSettle();
      final initialA = buildsA;
      final initialB = buildsB;

      manager.notifyStateChange();
      await tester.pump();
      expect(buildsA, initialA);
      expect(buildsB, initialB);

      manager.setUpdateState(sourceA.key, ComicSourceUpdateState.downloading);
      await tester.pump();
      expect(buildsA, initialA + 1);
      expect(buildsB, initialB);

      manager.setAvailableUpdates({sourceA.key: '2.0.0'});
      await tester.pump();
      expect(buildsA, initialA + 2);
      expect(buildsB, initialB);
      expect(find.text('New Version'), findsOneWidget);

      manager.add(_source('rebuild-c', name: 'Rebuild C'));
      await tester.pump();
      expect(buildsA, initialA + 2);
      expect(buildsB, initialB);
      expect(find.text('Rebuild C'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'source reorder dialog saves once on confirm and skips unchanged order',
    (tester) async {
      final sourceA = _source('order-a', name: 'Order A');
      final sourceB = _source('order-b', name: 'Order B');
      final manager = ComicSourceManager();
      manager.add(sourceA);
      manager.add(sourceB);
      trackKeys([sourceA.key, sourceB.key]);

      await tester.pumpWidget(const MaterialApp(home: ComicSourcePage()));
      await tester.pumpAndSettle();
      appdata.debugSaveCallCount = 0;

      await tester.tap(find.byTooltip('Reorder'));
      await tester.pumpAndSettle();
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.onReorderItem!(0, 1);
      await tester.pump();
      expect(appdata.debugSaveCallCount, 0);

      await tester.tap(find.text('Confirm'));
      await tester.pump();
      expect(appdata.debugSaveCallCount, 1);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(() => appdata.flushPendingWrites());
      await tester.pumpAndSettle();
      expect(manager.all().map((source) => source.key), ['order-b', 'order-a']);

      appdata.debugSaveCallCount = 0;
      await tester.tap(find.byTooltip('Reorder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(appdata.debugSaveCallCount, 0);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('library reorder persists the final order once after debounce', (
    tester,
  ) async {
    appdata.settings['comicSourceLibraries'] = [
      ComicSourceLibrary(
        id: 'a',
        name: 'Library A',
        url: 'https://example.invalid/a.json',
        priority: 0,
      ).toJson(),
      ComicSourceLibrary(
        id: 'b',
        name: 'Library B',
        url: 'https://example.invalid/b.json',
        priority: 1,
      ).toJson(),
      ComicSourceLibrary(
        id: 'c',
        name: 'Library C',
        url: 'https://example.invalid/c.json',
        priority: 2,
      ).toJson(),
    ];

    await tester.pumpWidget(const MaterialApp(home: SourceLibrariesPage()));
    await tester.pumpAndSettle();
    appdata.debugSaveCallCount = 0;

    var list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(0, 1);
    await tester.pump();
    list.onReorderItem!(2, 0);
    await tester.pump();
    expect(appdata.debugSaveCallCount, 0);
    expect(ComicSourceLibraryManager.all().map((library) => library.id), [
      'a',
      'b',
      'c',
    ]);

    await tester.pump(const Duration(milliseconds: 249));
    expect(appdata.debugSaveCallCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(appdata.debugSaveCallCount, 1);
    expect(ComicSourceLibraryManager.all().map((library) => library.id), [
      'c',
      'b',
      'a',
    ]);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.runAsync(() => appdata.flushPendingWrites());
    await tester.pump();

    list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorderItem!(0, 1);
    await tester.pump();
    list.onReorderItem!(0, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(appdata.debugSaveCallCount, 1);
    expect(ComicSourceLibraryManager.all().map((library) => library.id), [
      'c',
      'b',
      'a',
    ]);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('editor loads and saves asynchronously before leaving', (
    tester,
  ) async {
    final read = Completer<String>();
    final write = Completer<void>();
    var reads = 0;
    var writes = 0;
    var exits = 0;
    String? written;
    final editor = ComicSourceEditorPage(
      '/virtual/source.js',
      () => exits++,
      readFile: () {
        reads++;
        return read.future;
      },
      writeFile: (content) {
        writes++;
        written = content;
        return write.future;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => editor)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(reads, 1);
    expect(find.byType(CodeEditor), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(exits, 0);

    read.complete('const a = 1;');
    await tester.pumpAndSettle();
    expect(find.byType(CodeEditor), findsOneWidget);
    expect(find.text('open'), findsNothing);

    await tester.enterText(find.byType(TextField), 'const a = 2;');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    expect(writes, 1);
    expect(written, 'const a = 2;');
    expect(exits, 0);
    expect(find.byType(ComicSourceEditorPage), findsOneWidget);

    write.complete();
    await tester.pumpAndSettle();
    expect(exits, 1);
    expect(find.byType(ComicSourceEditorPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('editor back during loading does not write the file', (
    tester,
  ) async {
    final read = Completer<String>();
    var writes = 0;
    var exits = 0;
    final editor = ComicSourceEditorPage(
      '/virtual/source.js',
      () => exits++,
      readFile: () => read.future,
      writeFile: (content) async {
        writes++;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => editor)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(writes, 0);
    expect(exits, 1);
    expect(find.byType(ComicSourceEditorPage), findsNothing);
  });
}
