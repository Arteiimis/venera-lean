import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/io.dart';

LocalComic _comic(String id, String directory) => LocalComic(
  id: id,
  title: 'Comic $id',
  subtitle: '',
  tags: [],
  directory: directory,
  chapters: null,
  cover: 'cover.png',
  comicType: ComicType.local,
  downloadedChapters: [],
  createdAt: DateTime(2026),
);

void _write(Directory dir, String relativePath, int bytes) {
  final file = File('${dir.path}/$relativePath');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(List.filled(bytes, 0));
}

void main() {
  late Directory root;
  late Directory library;
  late LocalManager manager;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('venera-local-size-');
    library = Directory('${root.path}/local')..createSync();
    File('${root.path}/local_path').writeAsStringSync(library.path);
    App.dataPath = root.path;
    manager = LocalManager();
    manager.close();
    await manager.init();
  });

  tearDown(() async {
    manager.close();
    await root.delete(recursive: true);
  });

  test(
    'directorySizeIsolate sums nested files without following links',
    () async {
      final comic = Directory('${library.path}/a')..createSync();
      _write(comic, '1.bin', 100);
      _write(comic, 'ch1/2.bin', 250);
      _write(comic, 'ch1/deep/3.bin', 7);
      Directory('${library.path}/empty').createSync();
      final outside = Directory('${root.path}/outside')..createSync();
      _write(outside, 'big.bin', 5000);
      Link? link;
      try {
        link = Link('${comic.path}/linked')..createSync(outside.path);
      } on FileSystemException {
        // ignore: empty_catches
      }

      expect(await directorySizeIsolate(comic.path), 357);
      expect(await directorySizeIsolate('${library.path}/empty'), 0);
      expect(
        () => directorySizeIsolate('${library.path}/missing'),
        throwsA(isA<FileSystemException>()),
      );
      if (link != null) {
        expect(link.existsSync(), isTrue);
      }
    },
  );

  test('directory page stats mirror the reader page listing', () async {
    final comic = Directory('${library.path}/a')..createSync();
    _write(comic, '1.jpg', 10);
    _write(comic, '2.JXL', 20);
    _write(comic, 'Cover.PNG', 30);
    _write(comic, '.hidden.png', 40);
    _write(comic, 'notes.txt', 50);
    _write(comic, 'extra/nested.jxl', 60);
    _write(comic, 'ch1/1.png', 70);
    _write(comic, 'ch1/2.jxl', 80);
    _write(comic, 'ch1/cover.jpg', 90);
    _write(comic, 'ch1/sub/deep.jxl', 100);

    final flat = await directoryStatsIsolate(comic.path, [comic.path]);
    expect((flat.pages, flat.jxlPages), (2, 1));
    expect(flat.bytes, 550);

    final chaptered = await directoryStatsIsolate(comic.path, [
      '${comic.path}/ch1',
    ]);
    expect((chaptered.pages, chaptered.jxlPages), (2, 1));

    final missingChapter = await directoryStatsIsolate(comic.path, [
      '${comic.path}/missing',
    ]);
    expect((missingChapter.pages, missingChapter.jxlPages), (0, 0));
  });

  test('measured page stats persist and reset on write', () async {
    final comic = Directory('${library.path}/a')..createSync();
    _write(comic, '1.jxl', 100);
    _write(comic, '2.png', 200);
    _write(comic, 'cover.png', 50);
    await manager.add(_comic('1', 'a'));
    expect(manager.find('1', ComicType.local)!.pageCount, isNull);

    final stats = await manager.measureStats(
      manager.find('1', ComicType.local)!,
    );
    expect((stats.pages, stats.jxlPages, stats.bytes), (2, 1, 350));
    final stored = manager.find('1', ComicType.local)!;
    expect((stored.pageCount, stored.jxlPageCount), (2, 1));

    await manager.add(_comic('1', 'a'));
    final rewritten = manager.find('1', ComicType.local)!;
    expect(rewritten.pageCount, isNull);
    expect(rewritten.jxlPageCount, isNull);
  });

  test('cached size without page stats is treated as stale', () async {
    final comic = Directory('${library.path}/a')..createSync();
    _write(comic, '1.jxl', 100);
    _write(comic, '2.jxl', 200);
    await manager.add(_comic('1', 'a'));
    manager.setSize('1', ComicType.local, 300);
    final sized = manager.find('1', ComicType.local)!;
    expect(sized.sizeBytes, 300);
    expect(sized.sizeCheckedAt, isNotNull);
    expect(sized.pageCount, isNull);
    expect(sized.jxlPageCount, isNull);
    expect(LocalManager.hasFreshSize(sized), isFalse);

    final stats = await manager.measureStats(sized);
    expect((stats.pages, stats.jxlPages), (2, 2));
    final measured = manager.find('1', ComicType.local)!;
    expect((measured.pageCount, measured.jxlPageCount), (2, 2));
    expect(LocalManager.hasFreshSize(measured), isTrue);
  });

  test(
    'measured sizes persist, expire after the TTL and reset on write',
    () async {
      final comic = Directory('${library.path}/a')..createSync();
      _write(comic, '1.bin', 4096);
      await manager.add(_comic('1', 'a'));
      expect(manager.find('1', ComicType.local)!.sizeBytes, isNull);

      expect(
        await manager.measureSize(manager.find('1', ComicType.local)!),
        4096,
      );
      final stored = manager.find('1', ComicType.local)!;
      expect(stored.sizeBytes, 4096);
      final checkedAt = stored.sizeCheckedAt!;
      expect(LocalManager.hasFreshSize(stored, now: checkedAt), isTrue);
      expect(
        LocalManager.hasFreshSize(
          stored,
          now: checkedAt.add(
            LocalManager.sizeCacheTtl - const Duration(seconds: 1),
          ),
        ),
        isTrue,
      );
      expect(
        LocalManager.hasFreshSize(
          stored,
          now: checkedAt.add(LocalManager.sizeCacheTtl),
        ),
        isFalse,
      );

      await manager.add(_comic('1', 'a'));
      final rewritten = manager.find('1', ComicType.local)!;
      expect(rewritten.sizeBytes, isNull);
      expect(LocalManager.hasFreshSize(rewritten, now: checkedAt), isFalse);

      await comic.delete(recursive: true);
      await expectLater(
        manager.measureSize(rewritten),
        throwsA(isA<FileSystemException>()),
      );
      expect(manager.find('1', ComicType.local)!.sizeBytes, isNull);
    },
  );

  test(
    'size sorts rank measured comics and keep unmeasured ones last',
    () async {
      for (final id in ['1', '2', '3']) {
        Directory('${library.path}/$id').createSync();
        await manager.add(_comic(id, id));
      }
      manager.setSize('1', ComicType.local, 300);
      manager.setSize('2', ComicType.local, 100);

      List<String> ids(LocalSortType type) =>
          manager.getComics(type).map((comic) => comic.id).toList();

      expect(ids(LocalSortType.sizeDesc), ['1', '2', '3']);
      expect(ids(LocalSortType.sizeAsc), ['2', '1', '3']);

      await manager.add(_comic('1', '1'));
      expect(ids(LocalSortType.sizeDesc), ['2', '1', '3']);
      expect(ids(LocalSortType.sizeAsc), ['2', '1', '3']);
    },
  );
}
