import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/download.dart';
import 'package:venera/utils/translations.dart';

class _Source implements ComicSource {
  @override
  String get key => 'replace-test';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _taskJson({
  required String path,
  required Map<String, dynamic> images,
  List<String> published = const [],
}) => {
  'type': 'ImagesDownloadTask',
  'source': 'replace-test',
  'comicId': 'comic',
  'comic': {
    'title': 'Replace',
    'cover': '',
    'tags': <String, dynamic>{},
    'chapters': {'1': 'One'},
    'sourceKey': 'replace-test',
    'comicId': 'comic',
  },
  'path': path,
  'cover': 'file://$path/cover.jpg',
  'images': images,
  'downloadedCount': 0,
  'totalCount': 1,
  'index': 0,
  'chapter': 0,
  'replace': true,
  'published': published,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  late Directory root;
  late Directory comicDir;
  late LocalManager manager;
  late ComicType comicType;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('replace-download-');
    final library = Directory('${root.path}/local')..createSync();
    App.dataPath = root.path;
    File('${root.path}/local_path').writeAsStringSync(library.path);
    manager = LocalManager();
    manager.close();
    await manager.init();
    ComicSourceManager().add(_Source());
    comicType = ComicType('replace-test'.hashCode);
    comicDir = Directory('${library.path}/comic')..createSync();
  });

  tearDown(() async {
    manager.close();
    await root.delete(recursive: true);
  });

  test('a re-download publishes staged chapters over the old copy', () async {
    final oldChapter = Directory('${comicDir.path}/1')..createSync();
    File('${oldChapter.path}/0.jpg').writeAsBytesSync([1]);
    File('${oldChapter.path}/1.jpg').writeAsBytesSync([2]);
    await manager.add(
      LocalComic(
        id: 'comic',
        title: 'Replace',
        subtitle: '',
        tags: [],
        directory: 'comic',
        chapters: ComicChapters({'1': 'One'}),
        cover: 'cover.jpg',
        comicType: comicType,
        downloadedChapters: ['1'],
        createdAt: DateTime(2026),
      ),
    );
    // A task interrupted after downloading the new pages but before the swap:
    // resume must publish them, not download the chapter again.
    final staging = Directory('${comicDir.path}/.redownload/1')
      ..createSync(recursive: true);
    File('${staging.path}/0.jpg').writeAsBytesSync([7, 8, 9]);

    final task = ImagesDownloadTask.fromJson(
      _taskJson(
        path: comicDir.path,
        images: {
          '1': ['page-0'],
        },
      ),
    )!;
    task.resume();
    await task.settled.timeout(const Duration(seconds: 5));

    expect(task.isError, isFalse);
    expect(Directory('${comicDir.path}/.redownload').existsSync(), isFalse);
    final chapter = Directory('${comicDir.path}/1');
    expect(File('${chapter.path}/0.jpg').readAsBytesSync(), [7, 8, 9]);
    // The old extra page is gone with the directory it lived in.
    expect(File('${chapter.path}/1.jpg').existsSync(), isFalse);
    expect(manager.find('comic', comicType)!.downloadedChapters, ['1']);
    task.dispose();
  });

  test('cancelling a re-download keeps the published copy', () async {
    final oldChapter = Directory('${comicDir.path}/1')..createSync();
    File('${oldChapter.path}/0.jpg').writeAsBytesSync([1]);
    await manager.add(
      LocalComic(
        id: 'comic',
        title: 'Replace',
        subtitle: '',
        tags: [],
        directory: 'comic',
        chapters: ComicChapters({'1': 'One'}),
        cover: 'cover.jpg',
        comicType: comicType,
        downloadedChapters: ['1'],
        createdAt: DateTime(2026),
      ),
    );
    final staging = Directory('${comicDir.path}/.redownload/1')
      ..createSync(recursive: true);
    File('${staging.path}/0.jpg').writeAsBytesSync([7]);

    final task = ImagesDownloadTask.fromJson(
      _taskJson(
        path: comicDir.path,
        images: {
          '1': ['page-0'],
        },
      ),
    )!;
    task.cancel();
    // cancel() runs its cleanup without a future; wait for the staging dir.
    for (var i = 0; i < 50; i++) {
      if (!Directory('${comicDir.path}/.redownload').existsSync()) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await manager.saveCurrentDownloadingTasks();

    expect(Directory('${comicDir.path}/.redownload').existsSync(), isFalse);
    expect(File('${oldChapter.path}/0.jpg').readAsBytesSync(), [1]);
    task.dispose();
  });

  test('a published chapter is skipped on resume', () async {
    final chapter = Directory('${comicDir.path}/1')..createSync();
    File('${chapter.path}/0.jpg').writeAsBytesSync([7]);
    await manager.add(
      LocalComic(
        id: 'comic',
        title: 'Replace',
        subtitle: '',
        tags: [],
        directory: 'comic',
        chapters: ComicChapters({'1': 'One'}),
        cover: 'cover.jpg',
        comicType: comicType,
        downloadedChapters: ['1'],
        createdAt: DateTime(2026),
      ),
    );

    final task = ImagesDownloadTask.fromJson(
      _taskJson(
        path: comicDir.path,
        images: {
          '1': ['page-0'],
        },
        published: ['1'],
      ),
    )!;
    task.resume();
    await task.settled.timeout(const Duration(seconds: 5));

    expect(task.isError, isFalse);
    // A resume that already published the chapter does not touch the files.
    expect(File('${chapter.path}/0.jpg').readAsBytesSync(), [7]);
    task.dispose();
  });

  test('an archive re-download replaces the whole comic directory', () async {
    // TestWidgetsFlutterBinding replaces HttpClient with a stub that answers
    // every request with 400; this test needs the local server.
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    App.cachePath = '${root.path}/cache';
    File('${comicDir.path}/0.jpg').writeAsBytesSync([1]);
    File('${comicDir.path}/old-extra.jpg').writeAsBytesSync([2]);
    await manager.add(
      LocalComic(
        id: 'comic',
        title: 'Replace',
        subtitle: '',
        tags: [],
        directory: 'comic',
        chapters: null,
        cover: '0.jpg',
        comicType: comicType,
        downloadedChapters: [],
        createdAt: DateTime(2026),
      ),
    );

    final archive = Archive()
      ..addFile(ArchiveFile.bytes('0.png', [7, 8, 9]))
      ..addFile(ArchiveFile.bytes('cover.png', [6]));
    final zipBytes = Uint8List.fromList(ZipEncoder().encodeBytes(archive));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final served = () async {
      await for (final request in server) {
        request.response.headers.contentLength = zipBytes.length;
        if (request.method == 'HEAD') {
          await request.response.close();
        } else {
          request.response.add(zipBytes);
          await request.response.close();
        }
      }
    }();

    try {
      final comic = ComicDetails.fromJson({
        'title': 'Replace',
        'cover': '',
        'tags': <String, dynamic>{},
        'sourceKey': 'replace-test',
        'comicId': 'comic',
      });
      final task = ArchiveDownloadTask(
        'http://127.0.0.1:${server.port}/archive.zip',
        comic,
        replace: true,
      );
      task.resume();
      await task.settled.timeout(const Duration(seconds: 15));

      expect(task.isError, isFalse);
      expect(File('${comicDir.path}/0.png').readAsBytesSync(), [7, 8, 9]);
      expect(File('${comicDir.path}/cover.png').existsSync(), isTrue);
      expect(File('${comicDir.path}/0.jpg').existsSync(), isFalse);
      expect(File('${comicDir.path}/old-extra.jpg').existsSync(), isFalse);
      expect(manager.find('comic', comicType)!.cover, 'cover.png');
      // No swap leftovers in the library.
      final names = Directory(
        '${root.path}/local',
      ).listSync().map((e) => e.path.split(RegExp(r'[\\/]')).last).toList();
      expect(names, ['comic']);
      task.dispose();
    } finally {
      await server.close(force: true);
      await served;
      HttpOverrides.global = previousOverrides;
    }
  });
}
