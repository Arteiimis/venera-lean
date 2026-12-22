import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/image_favorites_provider.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/io.dart' show DirectoryStats;

LocalComic _comic(
  String id,
  String directory, {
  String title = 'Comic',
  ComicChapters? chapters,
  List<String> downloadedChapters = const [],
  String cover = '001.png',
  ComicType type = ComicType.local,
}) {
  return LocalComic(
    id: id,
    title: title,
    subtitle: '',
    tags: const [],
    directory: directory,
    chapters: chapters,
    cover: cover,
    comicType: type,
    downloadedChapters: downloadedChapters,
    createdAt: DateTime.utc(2026),
  );
}

ImageFavorite _favorite(
  String comicId,
  String eid, {
  int page = 1,
  String sourceKey = 'local',
  String imageKey = 'https://example.invalid/page.png',
  int ep = 1,
}) {
  return ImageFavorite(
    page,
    imageKey,
    false,
    eid,
    comicId,
    ep,
    sourceKey,
    'Chapter',
  );
}

Future<void> _waitForBackgroundTasks() async {
  for (var i = 0; i < 300; i++) {
    if (!BackgroundTasks.instance.tasks.any((task) => task.isRunning)) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<void> _ensureDirectoryModified(
  Directory directory,
  DateTime previous,
) async {
  for (var attempt = 0; attempt < 40; attempt++) {
    if ((await directory.stat()).modified != previous) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
    final probe = File('${directory.path}/.mtime_probe')..createSync();
    probe.deleteSync();
  }
  fail('Directory modified time did not change after content update.');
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

class _TrackingFile implements File {
  _TrackingFile(this._inner, this.calls);

  final File _inner;
  final List<String> calls;

  @override
  String get path => _inner.path;

  @override
  Future<bool> exists() {
    calls.add('exists');
    return _inner.exists();
  }

  @override
  bool existsSync() {
    calls.add('existsSync');
    return _inner.existsSync();
  }

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) {
    calls.add('create');
    return _inner.create(recursive: recursive, exclusive: exclusive);
  }

  @override
  void createSync({bool recursive = false, bool exclusive = false}) {
    calls.add('createSync');
    _inner.createSync(recursive: recursive, exclusive: exclusive);
  }

  @override
  Future<Uint8List> readAsBytes() {
    calls.add('readAsBytes');
    return _inner.readAsBytes();
  }

  @override
  Uint8List readAsBytesSync() {
    calls.add('readAsBytesSync');
    return _inner.readAsBytesSync();
  }

  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) {
    calls.add('writeAsBytes');
    return _inner.writeAsBytes(bytes, mode: mode, flush: flush);
  }

  @override
  void writeAsBytesSync(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) {
    calls.add('writeAsBytesSync');
    _inner.writeAsBytesSync(bytes, mode: mode, flush: flush);
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) {
    calls.add('delete');
    return _inner.delete(recursive: recursive);
  }

  @override
  void deleteSync({bool recursive = false}) {
    calls.add('deleteSync');
    _inner.deleteSync(recursive: recursive);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected File call: ${invocation.memberName}');
}

void main() {
  late Directory root;
  late Directory library;
  final manager = LocalManager();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('local-io-cache-');
    library = Directory('${root.path}/local')..createSync(recursive: true);
    App.dataPath = root.path;
    App.cachePath = root.path;
    File('${root.path}/local_path').writeAsStringSync(library.path);
    manager.close();
    await manager.init();
    BackgroundTasks.instance.clearFinished();
  });

  tearDown(() async {
    await _waitForBackgroundTasks();
    manager.close();
    ImageFavoritesProvider.fileFactory = File.new;
    await _removeTempDir(root);
  });

  test(
    'ten chapter thumbnails query find and list the directory once',
    () async {
      final chapterDirectory = Directory('${library.path}/comic-1/ch1')
        ..createSync(recursive: true);
      for (var page = 1; page <= 10; page++) {
        File(
          '${chapterDirectory.path}/${page.toString().padLeft(3, '0')}.png',
        ).writeAsBytesSync([page]);
      }
      await manager.add(
        _comic(
          'comic-1',
          'comic-1',
          chapters: ComicChapters({'ch1': 'Chapter 1'}),
          downloadedChapters: ['ch1'],
          cover: 'ch1/001.png',
        ),
      );
      manager.debugFindQueries = 0;
      manager.debugImageDirectoryLists = 0;

      for (var page = 1; page <= 10; page++) {
        expect(
          await ImageFavoritesProvider(
            _favorite('comic-1', 'ch1', page: page),
          ).getImageFromLocal(),
          [page],
        );
      }
      expect(manager.debugFindQueries, 1);
      expect(manager.debugImageDirectoryLists, 1);

      expect(
        await manager.getImages('comic-1', ComicType.local, 1),
        hasLength(10),
      );
      expect(manager.debugFindQueries, 1);
      expect(manager.debugImageDirectoryLists, 1);
    },
  );

  test(
    'directory changes and library writes invalidate image listings',
    () async {
      final chapterDirectory = Directory('${library.path}/comic-1/ch1')
        ..createSync(recursive: true);
      File('${chapterDirectory.path}/001.png').writeAsBytesSync([1]);
      File('${chapterDirectory.path}/002.png').writeAsBytesSync([2]);
      await manager.add(
        _comic(
          'comic-1',
          'comic-1',
          chapters: ComicChapters({'ch1': 'Chapter 1'}),
          downloadedChapters: ['ch1'],
          cover: 'ch1/001.png',
        ),
      );
      manager.debugImageDirectoryLists = 0;

      expect(
        await manager.getImages('comic-1', ComicType.local, 'ch1'),
        hasLength(2),
      );
      expect(manager.debugImageDirectoryLists, 1);
      expect(
        await manager.getImages('comic-1', ComicType.local, 'ch1'),
        hasLength(2),
      );
      expect(manager.debugImageDirectoryLists, 1);

      await manager.add(
        _comic(
          'comic-1',
          'comic-1',
          title: 'Renamed',
          chapters: ComicChapters({'ch1': 'Chapter 1'}),
          downloadedChapters: ['ch1'],
          cover: 'ch1/001.png',
        ),
      );
      expect(
        await manager.getImages('comic-1', ComicType.local, 'ch1'),
        hasLength(2),
      );
      expect(manager.debugImageDirectoryLists, 2);

      final previousModified = (await chapterDirectory.stat()).modified;
      File('${chapterDirectory.path}/003.png').writeAsBytesSync([3]);
      await _ensureDirectoryModified(chapterDirectory, previousModified);
      expect(
        await manager.getImages('comic-1', ComicType.local, 'ch1'),
        hasLength(3),
      );
      expect(manager.debugImageDirectoryLists, 3);

      manager.debugImageDirectoryLists = 0;
      await chapterDirectory.delete(recursive: true);
      await expectLater(
        manager.getImages('comic-1', ComicType.local, 'ch1'),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        await ImageFavoritesProvider(
          _favorite('comic-1', 'ch1'),
        ).getImageFromLocal(),
        isNull,
      );

      manager.debugImageDirectoryLists = 0;
      Directory(chapterDirectory.path).createSync(recursive: true);
      File('${chapterDirectory.path}/004.png').writeAsBytesSync([4]);
      expect(
        await manager.getImages('comic-1', ComicType.local, 'ch1'),
        hasLength(1),
      );
      expect(manager.debugImageDirectoryLists, 1);
    },
  );

  test('find caches hits and null misses and invalidates on writes', () async {
    manager.debugFindQueries = 0;
    expect(manager.find('late', ComicType.local), isNull);
    expect(manager.find('late', ComicType.local), isNull);
    expect(manager.debugFindQueries, 1);

    await manager.add(_comic('late', 'late'));
    expect(manager.debugFindQueries, 1);
    final cached = manager.find('late', ComicType.local)!;
    expect(cached.title, 'Comic');
    expect(manager.debugFindQueries, 2);
    expect(identical(manager.find('late', ComicType.local), cached), isTrue);
    expect(manager.debugFindQueries, 2);

    await manager.add(_comic('late', 'late', title: 'Renamed'));
    expect(manager.find('late', ComicType.local)!.title, 'Renamed');
    expect(manager.debugFindQueries, 3);

    manager.setSize('late', ComicType.local, 512);
    expect(manager.find('late', ComicType.local)!.sizeBytes, 512);
    expect(manager.debugFindQueries, 4);

    manager.setStats(
      'late',
      ComicType.local,
      const DirectoryStats(bytes: 1024, pages: 4, jxlPages: 1),
    );
    final withStats = manager.find('late', ComicType.local)!;
    expect(
      (withStats.sizeBytes, withStats.pageCount, withStats.jxlPageCount),
      (1024, 4, 1),
    );
    expect(manager.debugFindQueries, 5);

    manager.invalidateMeasurements(withStats);
    final cleared = manager.find('late', ComicType.local)!;
    expect(
      (cleared.sizeBytes, cleared.pageCount, cleared.jxlPageCount),
      (null, null, null),
    );
    expect(manager.debugFindQueries, 6);

    manager.remove('late', ComicType.local);
    expect(manager.find('late', ComicType.local), isNull);
    expect(manager.debugFindQueries, 7);
    expect(manager.find('late', ComicType.local), isNull);
    expect(manager.debugFindQueries, 7);
  });

  test(
    'refresh and async delete variants keep results and invalidate caches',
    () async {
      final comicDirectory = Directory('${library.path}/refreshed')
        ..createSync(recursive: true);
      File('${comicDirectory.path}/001.png').writeAsBytesSync([1]);
      final chapter1 = Directory('${comicDirectory.path}/ch1')
        ..createSync(recursive: true);
      File('${chapter1.path}/001.png').writeAsBytesSync([1]);
      File('${chapter1.path}/002.png').writeAsBytesSync([2]);

      final first = await manager.refresh();
      expect(first.discovered, 1);
      final refreshed = manager.findByName('refreshed')!;
      manager.debugImageDirectoryLists = 0;
      expect(
        await manager.getImages(refreshed.id, refreshed.comicType, 'ch1'),
        hasLength(2),
      );
      expect(manager.debugImageDirectoryLists, 1);

      final again = await manager.refresh();
      expect(again.updated, 1);
      expect(
        await manager.getImages(refreshed.id, refreshed.comicType, 'ch1'),
        hasLength(2),
      );
      expect(manager.debugImageDirectoryLists, 2);

      final chapter2 = Directory('${comicDirectory.path}/ch2')
        ..createSync(recursive: true);
      File('${chapter2.path}/001.png').writeAsBytesSync([3]);
      await manager.refresh();
      final withTwo = manager.find(refreshed.id, refreshed.comicType)!;
      expect(withTwo.downloadedChapters, containsAll(['ch1', 'ch2']));

      await manager.deleteComicChaptersAsync(withTwo, ['ch2']);
      await _waitForBackgroundTasks();
      expect(chapter2.existsSync(), isFalse);
      expect(chapter1.existsSync(), isTrue);
      final afterChapterDelete = manager.find(
        refreshed.id,
        refreshed.comicType,
      )!;
      expect(afterChapterDelete.downloadedChapters, ['ch1']);
      expect(
        await manager.getImages(
          afterChapterDelete.id,
          afterChapterDelete.comicType,
          'ch1',
        ),
        hasLength(2),
      );

      final otherDirectory = Directory('${library.path}/other')
        ..createSync(recursive: true);
      File('${otherDirectory.path}/001.png').writeAsBytesSync([4]);
      await manager.add(_comic('other-id', 'other'));
      final other = manager.find('other-id', ComicType.local)!;
      await manager.batchDeleteComicsAsync(
        [afterChapterDelete, other],
        true,
        false,
      );
      expect(manager.find(refreshed.id, refreshed.comicType), isNull);
      expect(manager.find('other-id', ComicType.local), isNull);
      await _waitForBackgroundTasks();
      expect(otherDirectory.existsSync(), isFalse);
      expect(comicDirectory.existsSync(), isFalse);

      final singleDirectory = Directory('${library.path}/single')
        ..createSync(recursive: true);
      File('${singleDirectory.path}/001.png').writeAsBytesSync([5]);
      await manager.add(
        _comic('single-id', 'single', type: const ComicType(123)),
      );
      final single = manager.find('single-id', const ComicType(123))!;
      await manager.deleteComicAsync(single);
      await _waitForBackgroundTasks();
      expect(manager.find('single-id', const ComicType(123)), isNull);
      expect(singleDirectory.existsSync(), isFalse);
    },
  );

  test('favorite cache file checks use async file APIs', () async {
    final chapterDirectory = Directory('${library.path}/local-fav/ch1')
      ..createSync(recursive: true);
    File('${chapterDirectory.path}/001.png').writeAsBytesSync([9]);
    await manager.add(
      _comic(
        'local-fav',
        'local-fav',
        chapters: ComicChapters({'ch1': 'Chapter 1'}),
        downloadedChapters: ['ch1'],
        cover: 'ch1/001.png',
      ),
    );
    final favorite = _favorite('local-fav', 'ch1');
    final provider = ImageFavoritesProvider(favorite);
    final calls = <String>[];
    ImageFavoritesProvider.fileFactory = (path) =>
        _TrackingFile(File(path), calls);

    expect(await provider.getImageFromLocal(), [9]);
    await provider.writeToCache(Uint8List.fromList([1, 2, 3]));
    expect(await provider.readFromCache(), [1, 2, 3]);
    await provider.clearDiskCache();
    expect(await provider.readFromCache(), isNull);
    await ImageFavoritesProvider.deleteFromCache(favorite);

    expect(calls.where((call) => call.endsWith('Sync')), isEmpty);
    expect(calls, containsAll(['readAsBytes', 'exists', 'create']));
    expect(calls, containsAll(['writeAsBytes', 'delete']));
  });
}
