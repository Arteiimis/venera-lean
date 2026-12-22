import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';

import 'support/source_fixture.dart';
import 'support/temp_dir.dart';
import 'support/test_translations.dart';

const _coverBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

Future<Directory> _prepare(WidgetTester tester) async {
  final root = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('comic-page-perf-'),
  ))!;
  final snapshot = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(appdata.toJson())),
  );
  App.dataPath = root.path;
  App.cachePath = root.path;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => root.path,
  );
  await tester.runAsync(() async {
    File('${root.path}/local_path').writeAsStringSync('${root.path}/local');
    Directory('${root.path}/local').createSync(recursive: true);
    File('${root.path}/cover.png').writeAsBytesSync(base64Decode(_coverBase64));
    await LocalManager().init();
    await HistoryManager().init();
    await LocalFavoritesManager().init();
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() async {
      LocalManager().close();
      HistoryManager().close();
      LocalFavoritesManager().close();
      NetworkFavoriteStatusManager().reset();
    });
    appdata.restoreMemorySnapshot(snapshot);
    await deleteTempDirectory(tester, root);
  });
  return root;
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Timed out waiting for $finder');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTestTranslations);

  testWidgets('detail content appears before favorite folders finish loading', (
    tester,
  ) async {
    final root = await _prepare(tester);
    final folders = Completer<Res<Map<String, String>>>();
    var loadCalls = 0;
    var contentVisibleWhenLoading = false;
    final source = sourceFixture(
      key: 'detail-deferred',
      favoriteData: FavoriteData(
        key: 'deferred-fav',
        title: 'Deferred Favorites',
        multiFolder: true,
        loadComic: (page, [folder]) async => const Res(<Comic>[]),
        loadNext: (next, [folder]) async => const Res(<Comic>[]),
        loadFolders: ([comicId]) {
          loadCalls++;
          contentVisibleWhenLoading = find
              .text('Chapters')
              .evaluate()
              .isNotEmpty;
          return folders.future;
        },
      ),
      details: (id) async => Res(
        ComicDetails.fromJson({
          'title': 'Deferred comic',
          'cover': 'file://${root.path}/cover.png',
          'tags': <String, dynamic>{},
          'chapters': {'ep': 'Chapter'},
          'sourceKey': 'detail-deferred',
          'comicId': 'comic',
        }),
      ),
      pages: (id, ep) async => const Res(['page']),
    );
    source.data['account'] = 'ok';
    ComicSourceManager().add(source);

    await tester.pumpWidget(
      MaterialApp(
        home: ComicPage(id: 'comic', sourceKey: source.key),
      ),
    );
    await _pumpUntil(tester, find.text('Chapters'));

    expect(loadCalls, 1);
    expect(contentVisibleWhenLoading, isTrue);
    expect(find.byIcon(Icons.bookmark_outline_outlined), findsOneWidget);
    expect(find.byIcon(Icons.bookmark), findsNothing);

    folders.complete(Res({'FavA': 'FavA'}, subData: ['FavA']));
    await tester.pump();
    await tester.pump();

    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_outline_outlined), findsNothing);
  });

  testWidgets(
    'scrolling across FAB and title thresholds keeps page built once',
    (tester) async {
      final root = await _prepare(tester);
      final chapters = {for (var i = 1; i <= 80; i++) 'ep$i': 'Chapter $i'};
      final source = sourceFixture(
        key: 'detail-scroll',
        details: (id) async => Res(
          ComicDetails.fromJson({
            'title': 'Scrollable comic',
            'cover': 'file://${root.path}/cover.png',
            'tags': <String, dynamic>{},
            'chapters': chapters,
            'sourceKey': 'detail-scroll',
            'comicId': 'comic',
          }),
        ),
        pages: (id, ep) async => const Res(['page']),
      );
      ComicSourceManager().add(source);

      await tester.pumpWidget(
        MaterialApp(
          home: ComicPage(id: 'comic', sourceKey: source.key),
        ),
      );
      await _pumpUntil(tester, find.text('Chapters'));
      await tester.pump(const Duration(milliseconds: 300));

      final controller = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      expect(controller.position.maxScrollExtent, greaterThan(150));

      var scaffoldBuilds = 0;
      var sliverAppbarBuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget is Scaffold) scaffoldBuilds++;
        if (element.widget is SliverAppbar) sliverAppbarBuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);

      controller.jumpTo(40);
      await tester.pump();
      expect(find.byType(FloatingActionButton), findsOneWidget);

      controller.jumpTo(150);
      await tester.pump();
      expect(
        find.byWidgetPredicate(
          (widget) => widget is AnimatedOpacity && widget.opacity == 1.0,
        ),
        findsOneWidget,
      );

      controller.jumpTo(0);
      await tester.pump();
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(scaffoldBuilds, 0);
      expect(sliverAppbarBuilds, 0);
    },
  );
}
