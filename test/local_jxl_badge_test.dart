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
import 'package:venera/utils/translations.dart';

import 'support/reader_fixture.dart' as fixture;

void main() {
  testWidgets('local tiles badge full and partial JPEG XL comics', (
    tester,
  ) async {
    await fixture.openReader(tester, 'galleryLeftToRight');
    await tester.pumpWidget(const SizedBox());
    await fixture.settle(tester);
    appdata.implicitData['local_sort'] = 'name';
    appdata.implicitData['local_custom_order'] = false;
    appdata.settings['comicDisplayMode'] = 'detailed';
    final local = LocalManager();
    final fixtureComic = local.getComics(LocalSortType.name).single;
    final cover = File('${fixtureComic.baseDir}/1.png');
    await tester.runAsync(() async {
      for (final (id, title, pages) in [
        ('full', 'Full JXL comic', ['001.jxl', '002.jxl']),
        ('cached', 'Cached JXL comic', ['001.jxl', '002.jxl']),
        ('partial', 'Partial JXL comic', ['001.jxl', '002.png']),
        ('plain', 'Plain comic', ['001.png']),
      ]) {
        final dir = Directory('${local.path}/$id')..createSync();
        cover.copySync('${dir.path}/cover.png');
        for (final page in pages) {
          File('${dir.path}/$page').writeAsBytesSync(const []);
        }
        await local.add(
          LocalComic(
            id: id,
            title: title,
            subtitle: '',
            tags: [],
            directory: id,
            chapters: null,
            cover: 'cover.png',
            comicType: ComicType.local,
            downloadedChapters: [],
            createdAt: DateTime(2026),
          ),
        );
      }
      local.setSize('cached', ComicType.local, 123);
    });

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => WindowFrame(child!),
        home: const LocalComicsPage(),
      ),
    );
    await fixture.settle(tester);

    Finder tile(String title) =>
        find.ancestor(of: find.text(title), matching: find.byType(ComicTile));
    expect(
      find.descendant(of: tile('Full JXL comic'), matching: find.text('JXL')),
      findsOneWidget,
      reason: 'measured page counts should badge full JPEG XL comics',
    );
    expect(
      find.descendant(of: tile('Cached JXL comic'), matching: find.text('JXL')),
      findsOneWidget,
      reason: 'cached sizes without page stats must be measured again',
    );
    expect(
      find.descendant(
        of: tile('Partial JXL comic'),
        matching: find.text('Partial JXL'.tl),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile('Plain comic'), matching: find.text('JXL')),
      findsNothing,
    );
    expect(local.find('full', ComicType.local)!.jxlPageCount, 2);
    expect(local.find('cached', ComicType.local)!.jxlPageCount, 2);
    expect(local.find('partial', ComicType.local)!.jxlPageCount, 1);
    expect(local.find('plain', ComicType.local)!.jxlPageCount, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });
}
