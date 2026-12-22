import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/archive_security.dart';
import 'package:venera/utils/cbz.dart';

import 'support/test_translations.dart';

base class _RejectMainFileCreation extends IOOverrides {
  @override
  File createFile(String path) {
    throw StateError('Unexpected UI isolate file creation: $path');
  }
}

Future<File> _zip(String path, Map<String, List<int>> files) async {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(
      ArchiveFile.bytes(entry.key, Uint8List.fromList(entry.value)),
    );
  }
  return File(path)..writeAsBytesSync(ZipEncoder().encodeBytes(archive));
}

List<int> _imageBytes(int seed, [int length = 128]) =>
    List<int>.generate(length, (i) => (i * 29 + seed * 13) & 0xff);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTestTranslations);

  late Directory root;
  late Directory library;
  late LocalManager manager;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cbz-import-');
    library = Directory('${root.path}/local')..createSync();
    App.dataPath = root.path;
    App.cachePath = '${root.path}/cache';
    Directory(App.cachePath).createSync();
    File('${root.path}/local_path').writeAsStringSync(library.path);
    manager = LocalManager();
    manager.close();
    manager.downloadingTasks.clear();
    await manager.init();
  });

  tearDown(() async {
    manager.close();
    await root.delete(recursive: true);
  });

  List<String> cacheEntries() =>
      Directory(App.cachePath).listSync().map((e) => e.path).toList();

  test(
    'imports a flat CBZ off the UI isolate with ordered progress and exact layout',
    () async {
      final cover = _imageBytes(1);
      final first = _imageBytes(2);
      final second = _imageBytes(3);
      final archive = await _zip('${root.path}/flat.cbz', {
        'metadata.json': utf8.encode(
          jsonEncode({
            'title': 'Archive Title',
            'author': 'Author',
            'description': 'Description',
            'tags': ['tag-a', 'tag-b'],
          }),
        ),
        'pages/cover.png': cover,
        'pages/001.png': first,
        'pages/002.png': second,
      });
      final progress = <ArchiveProgress>[];
      final overrides = _RejectMainFileCreation();
      final comic = await IOOverrides.runWithIOOverrides<Future<LocalComic>>(
        () => CBZ.import(archive, onProgress: progress.add),
        overrides,
      );

      expect(comic.title, 'Archive Title');
      expect(comic.subtitle, 'Author');
      expect(comic.descriptionText, 'Description');
      expect(comic.tags, ['tag-a', 'tag-b']);
      expect(comic.comicType, ComicType.local);
      expect(comic.directory, 'Archive Title');
      expect(comic.cover, 'cover.png');
      expect(comic.chapters, isNull);
      expect(comic.downloadedChapters, isEmpty);

      final destination = Directory('${library.path}/Archive Title');
      expect(File('${destination.path}/cover.png').readAsBytesSync(), cover);
      expect(File('${destination.path}/1.png').readAsBytesSync(), first);
      expect(File('${destination.path}/2.png').readAsBytesSync(), second);

      final extractEvents = progress
          .where((event) => event.phase == 'extract')
          .toList();
      final copyEvents = progress
          .where((event) => event.phase == 'copy')
          .toList();
      expect(progress.map((event) => event.phase).toList(), [
        ...List.filled(extractEvents.length, 'extract'),
        ...List.filled(copyEvents.length, 'copy'),
      ]);
      expect(extractEvents.map((event) => event.completed).toList(), [
        0,
        1,
        2,
        3,
        4,
      ]);
      expect(extractEvents.every((event) => event.total == 4), isTrue);
      expect(copyEvents.map((event) => event.completed).toList(), [0, 1, 2, 3]);
      expect(copyEvents.every((event) => event.total == 3), isTrue);
      expect(cacheEntries(), isEmpty);
    },
  );

  test('imports chapter layouts from metadata.json', () async {
    final archive = await _zip('${root.path}/chapters.cbz', {
      'metadata.json': utf8.encode(
        jsonEncode({
          'title': 'Chaptered',
          'author': 'Writer',
          'chapters': [
            {'title': 'Intro', 'start': 1, 'end': 2},
            {'title': 'Ending', 'start': 3, 'end': 3},
          ],
        }),
      ),
      'cover.png': _imageBytes(10),
      '001.png': _imageBytes(11),
      '002.png': _imageBytes(12),
      '003.png': _imageBytes(13),
    });
    final comic = await CBZ.import(archive);
    expect(comic.chapters, isNotNull);
    expect(comic.chapters!.allChapters, {'0': 'Intro', '1': 'Ending'});
    expect(comic.downloadedChapters, ['0', '1']);
    final destination = Directory('${library.path}/Chaptered');
    expect(
      File('${destination.path}/cover.png').readAsBytesSync(),
      _imageBytes(10),
    );
    expect(
      File('${destination.path}/0/1.png').readAsBytesSync(),
      _imageBytes(11),
    );
    expect(
      File('${destination.path}/0/2.png').readAsBytesSync(),
      _imageBytes(12),
    );
    expect(
      File('${destination.path}/1/1.png').readAsBytesSync(),
      _imageBytes(13),
    );
    expect(File('${destination.path}/1.png').existsSync(), isFalse);
  });

  test('reads ComicInfo.xml metadata when metadata.json is absent', () async {
    final archive = await _zip('${root.path}/info.cbz', {
      'ComicInfo.xml': utf8.encode(
        '<ComicInfo><Title>From Info</Title><Writer>Info Author</Writer>'
        '<Summary>Info Summary</Summary><Genre>Drama, Mystery</Genre>'
        '</ComicInfo>',
      ),
      'cover.png': _imageBytes(20),
      '001.png': _imageBytes(21),
    });
    final comic = await CBZ.import(archive);
    expect(comic.title, 'From Info');
    expect(comic.subtitle, 'Info Author');
    expect(comic.descriptionText, 'Info Summary');
    expect(comic.tags, ['Drama', 'Mystery']);
  });

  test(
    'reports archive metadata errors and cleans the staging directory',
    () async {
      final noImages = await _zip('${root.path}/empty.cbz', {
        'metadata.json': utf8.encode(jsonEncode({'title': 'No Images'})),
      });
      await expectLater(
        CBZ.import(noImages),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('No images found in the archive'),
          ),
        ),
      );
      expect(cacheEntries(), isEmpty);
      expect(library.listSync(), isEmpty);

      final invalidChapters = await _zip('${root.path}/bad.cbz', {
        'metadata.json': utf8.encode(
          jsonEncode({
            'title': 'Bad Chapters',
            'chapters': [
              {'title': 'Bad', 'start': 1, 'end': 5},
            ],
          }),
        ),
        '001.png': _imageBytes(30),
      });
      await expectLater(
        CBZ.import(invalidChapters),
        throwsA(isA<FormatException>()),
      );
      expect(cacheEntries(), isEmpty);
      expect(library.listSync(), isEmpty);
    },
  );

  test(
    'rejects duplicate titles without touching the existing comic',
    () async {
      final archive = await _zip('${root.path}/duplicate.cbz', {
        'metadata.json': utf8.encode(jsonEncode({'title': 'Duplicate'})),
        'cover.png': _imageBytes(40),
        '001.png': _imageBytes(41),
      });
      final comic = await CBZ.import(archive);
      await manager.add(comic, comic.id);
      final marker = File('${library.path}/Duplicate/marker.txt')
        ..writeAsStringSync('keep');
      await expectLater(
        CBZ.import(archive),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('Comic with name Duplicate already exists'),
          ),
        ),
      );
      expect(marker.readAsStringSync(), 'keep');
      expect(cacheEntries(), isEmpty);
    },
  );

  test('cancellation cleans staging and destination files', () async {
    final archive = await _zip('${root.path}/cancel.cbz', {
      'metadata.json': utf8.encode(jsonEncode({'title': 'Cancelled'})),
      'cover.png': _imageBytes(50),
      for (var i = 1; i <= 8; i++) '00$i.png': _imageBytes(50 + i),
    });

    final preCancelled = ArchiveCancelToken()..cancel();
    await expectLater(
      CBZ.import(archive, cancelToken: preCancelled),
      throwsA(isA<ArchiveCancelledException>()),
    );
    expect(cacheEntries(), isEmpty);
    expect(library.listSync(), isEmpty);

    final extractToken = ArchiveCancelToken();
    await expectLater(
      CBZ.import(
        archive,
        cancelToken: extractToken,
        onProgress: (event) {
          if (event.phase == 'extract' && event.completed >= 1) {
            extractToken.cancel();
          }
        },
      ),
      throwsA(isA<ArchiveCancelledException>()),
    );
    expect(cacheEntries(), isEmpty);
    expect(library.listSync(), isEmpty);

    final copyToken = ArchiveCancelToken();
    await expectLater(
      CBZ.import(
        archive,
        cancelToken: copyToken,
        onProgress: (event) {
          if (event.phase == 'copy' && event.completed >= 1) {
            copyToken.cancel();
          }
        },
      ),
      throwsA(isA<ArchiveCancelledException>()),
    );
    expect(cacheEntries(), isEmpty);
    expect(library.listSync(), isEmpty);
  });
}
