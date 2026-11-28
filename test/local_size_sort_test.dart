import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/local_comics_page.dart';

import 'support/reader_fixture.dart' as fixture;

void main() {
  testWidgets(
    'the local page sorts by storage and measures the comics it lacks',
    (tester) async {
      await fixture.openReader(tester, 'galleryLeftToRight');
      await tester.pumpWidget(const SizedBox());
      await fixture.settle(tester);
      appdata.implicitData['local_sort'] = 'name';
      appdata.implicitData['local_custom_order'] = false;
      final local = LocalManager();
      final fixtureComic = local.getComics(LocalSortType.name).single;
      final cover = File('${fixtureComic.baseDir}/1.png').readAsBytesSync();
      await tester.runAsync(() async {
        // The fixture comic is about 30 KB of PNG pages, so one comic below it
        // and one above pin the expected order whatever the PNG size is.
        for (final (id, title, payload) in [
          ('small', 'Small comic', 16),
          ('large', 'Large comic', 1 << 20),
        ]) {
          final dir = Directory('${local.path}/$id')..createSync();
          File('${dir.path}/1.png').writeAsBytesSync(cover);
          File(
            '${dir.path}/pages.bin',
          ).writeAsBytesSync(List.filled(payload, 0));
          await local.add(
            LocalComic(
              id: id,
              title: title,
              subtitle: '',
              tags: [],
              directory: id,
              chapters: null,
              cover: '1.png',
              comicType: ComicType.local,
              downloadedChapters: [],
              createdAt: DateTime(2026),
            ),
          );
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => WindowFrame(child!),
          home: const LocalComicsPage(),
        ),
      );
      await fixture.settle(tester);

      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Size Desc'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await fixture.settle(tester);

      List<String> titles() => tester
          .widgetList<ComicTile>(find.byType(ComicTile))
          .map((tile) => tile.comic.title)
          .toList();

      expect(titles(), ['Large comic', 'Reader fixture', 'Small comic']);
      // The pass finished, so the progress row above the grid is gone.
      expect(find.byType(LinearProgressIndicator), findsNothing);
      for (final comic in local.getComics(LocalSortType.sizeDesc)) {
        expect(comic.sizeBytes, isNotNull);
      }
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      await fixture.settle(tester);
    },
  );

  testWidgets('a size sort measures comics that were never on screen', (
    tester,
  ) async {
    await fixture.openReader(tester, 'galleryLeftToRight');
    await tester.pumpWidget(const SizedBox());
    await fixture.settle(tester);
    // One column, so most of the library is never built during the first
    // sort and their sizes stay unknown until the size sort asks for them.
    tester.view.physicalSize = const Size(600, 400);
    // The previous test left its own sort behind; this one starts on name.
    appdata.implicitData['local_sort'] = 'name';
    appdata.implicitData['local_custom_order'] = false;

    final local = LocalManager();
    final fixtureComic = local.getComics(LocalSortType.name).single;
    final cover = File('${fixtureComic.baseDir}/1.png').readAsBytesSync();
    local.setSize(fixtureComic.id, ComicType.local, 500);
    await tester.runAsync(() async {
      for (var i = 1; i <= 8; i++) {
        final id = 't$i';
        final dir = Directory('${local.path}/$id')..createSync();
        File('${dir.path}/1.png').writeAsBytesSync(cover);
        await local.add(
          LocalComic(
            id: id,
            title: 'Title $i',
            subtitle: '',
            tags: [],
            directory: id,
            chapters: null,
            cover: '1.png',
            comicType: ComicType.local,
            downloadedChapters: [],
            createdAt: DateTime(2026),
          ),
        );
        local.setSize(id, ComicType.local, (9 - i) * 100 << 10);
      }
      // Sorts last by name, so the first page never builds it.
      final huge = Directory('${local.path}/huge')..createSync();
      File('${huge.path}/1.png').writeAsBytesSync(cover);
      File('${huge.path}/pages.bin').writeAsBytesSync(List.filled(1 << 20, 0));
      await local.add(
        LocalComic(
          id: 'huge',
          title: 'A huge comic',
          subtitle: '',
          tags: [],
          directory: 'huge',
          chapters: null,
          cover: '1.png',
          comicType: ComicType.local,
          downloadedChapters: [],
          createdAt: DateTime(2026),
        ),
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => WindowFrame(child!),
        home: const LocalComicsPage(),
      ),
    );
    await fixture.settle(tester);
    expect(find.text('A huge comic'), findsNothing);
    expect(local.find('huge', ComicType.local)!.sizeBytes, isNull);

    // Tall enough for the sort dialog's confirm button, still only a few rows
    // of the grid.
    tester.view.physicalSize = const Size(600, 800);
    await tester.pumpAndSettle();
    expect(find.text('A huge comic'), findsNothing);
    expect(local.find('huge', ComicType.local)!.sizeBytes, isNull);
    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Size Desc'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await fixture.settle(tester);
    await fixture.settle(tester);

    final titles = tester
        .widgetList<ComicTile>(find.byType(ComicTile))
        .map((tile) => tile.comic.title)
        .toList();
    expect(titles.take(3), ['A huge comic', 'Title 1', 'Title 2']);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    // The pass, not a tile, measured it: only a known size could have moved
    // it to the top of the list.
    expect(
      local.find('huge', ComicType.local)!.sizeBytes,
      greaterThan(1 << 20),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });
}
