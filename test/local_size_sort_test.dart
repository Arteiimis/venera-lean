import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/local_comics_page.dart';
import 'package:venera/utils/io.dart';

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
    tester.view.physicalSize = const Size(600, 400);
    appdata.implicitData['local_sort'] = 'name';
    appdata.implicitData['local_custom_order'] = false;

    final local = LocalManager();
    final fixtureComic = local.getComics(LocalSortType.name).single;
    final cover = File('${fixtureComic.baseDir}/1.png').readAsBytesSync();
    local.setStats(
      fixtureComic.id,
      ComicType.local,
      const DirectoryStats(bytes: 500, pages: 1, jxlPages: 0),
    );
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
        local.setStats(
          id,
          ComicType.local,
          DirectoryStats(bytes: (9 - i) * 100 << 10, pages: 1, jxlPages: 0),
        );
      }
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
