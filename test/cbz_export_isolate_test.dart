import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/archive_worker.dart';
import 'package:venera/utils/cbz.dart';

import 'support/test_translations.dart';

base class _RecordingFileOverrides extends IOOverrides {
  final createdFiles = <String>[];

  @override
  File createFile(String path) {
    createdFiles.add(path);
    return super.createFile(path);
  }
}

Future<void> _recordingCompressor(String src, String dst) async {
  final entries =
      Directory(src).listSync(recursive: true).whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final output = <String, String>{};
  for (final file in entries) {
    final name = file.path.substring(src.length + 1).replaceAll('\\', '/');
    output[name] = base64Encode(file.readAsBytesSync());
  }
  File(dst).writeAsStringSync(jsonEncode(output));
}

Future<void> _failingCompressor(String src, String dst) async {
  File(dst).writeAsStringSync('partial');
  throw StateError('compressor failed');
}

List<int> _imageBytes(int seed) =>
    List<int>.generate(128, (i) => (i * 17 + seed * 23) & 0xff);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTestTranslations);

  late Directory root;
  late Directory library;
  late LocalManager manager;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cbz-export-');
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

  Future<LocalComic> addComic(String name, Map<String, List<int>> files) async {
    final directory = Directory('${library.path}/$name')..createSync();
    for (final entry in files.entries) {
      final file = File('${directory.path}/${entry.key}');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(entry.value);
    }
    await manager.refresh();
    return manager.findByName(name)!;
  }

  test('exports staged pages through a worker and cleans staging', () async {
    final page1 = _imageBytes(1);
    final page2 = _imageBytes(2);
    final cover = _imageBytes(3);
    final comic = await addComic('Exported', {
      'cover.png': cover,
      '001.png': page1,
      '002.png': page2,
    });
    final output = File('${root.path}/exported.cbz');
    final progress = <ArchiveProgress>[];
    final overrides = _RecordingFileOverrides();
    final result = await IOOverrides.runWithIOOverrides<Future<File>>(
      () => CBZ.export(
        comic,
        output.path,
        compressor: _recordingCompressor,
        onProgress: progress.add,
      ),
      overrides,
    );
    expect(result.path, output.path);
    expect(
      overrides.createdFiles.where((path) => path.contains('cbz_export')),
      isEmpty,
    );
    expect(progress.map((event) => event.phase).toList(), [
      'copy',
      'copy',
      'copy',
      'compress',
    ]);
    expect(progress.map((event) => event.completed).toList(), [1, 2, 3, 3]);
    expect(progress.every((event) => event.total == 3), isTrue);

    final archive = jsonDecode(output.readAsStringSync()) as Map;
    expect(base64Decode(archive['1.png'] as String), page1);
    expect(base64Decode(archive['2.png'] as String), page2);
    expect(base64Decode(archive['cover.png'] as String), cover);
    final metadata =
        jsonDecode(
              utf8.decode(base64Decode(archive['metadata.json'] as String)),
            )
            as Map;
    expect(metadata['title'], 'Exported');
    expect(metadata['chapters'], isNull);
    expect(
      utf8.decode(base64Decode(archive['ComicInfo.xml'] as String)),
      contains('<Title>Exported</Title>'),
    );
    expect(Directory('${App.cachePath}/cbz_export').existsSync(), isFalse);
  });

  test(
    'cancellation before compression cleans staging and keeps old output',
    () async {
      final comic = await addComic('Cancelled', {
        'cover.png': _imageBytes(10),
        '001.png': _imageBytes(11),
        '002.png': _imageBytes(12),
        '003.png': _imageBytes(13),
      });
      final output = File('${root.path}/cancelled.cbz')
        ..writeAsStringSync('old output');
      final token = ArchiveCancelToken();
      await expectLater(
        CBZ.export(
          comic,
          output.path,
          compressor: _recordingCompressor,
          cancelToken: token,
          onProgress: (event) {
            if (event.phase == 'copy' && event.completed >= 1) {
              token.cancel();
            }
          },
        ),
        throwsA(isA<ArchiveCancelledException>()),
      );
      expect(output.readAsStringSync(), 'old output');
      expect(Directory('${App.cachePath}/cbz_export').existsSync(), isFalse);
    },
  );

  test('cancellation at compression removes the output and staging', () async {
    final comic = await addComic('Cancelled Compression', {
      'cover.png': _imageBytes(15),
      '001.png': _imageBytes(16),
    });
    final output = File('${root.path}/compression-cancelled.cbz');
    final token = ArchiveCancelToken();
    await expectLater(
      CBZ.export(
        comic,
        output.path,
        compressor: _recordingCompressor,
        cancelToken: token,
        onProgress: (event) {
          if (event.phase == 'compress') token.cancel();
        },
      ),
      throwsA(isA<ArchiveCancelledException>()),
    );
    expect(output.existsSync(), isFalse);
    expect(Directory('${App.cachePath}/cbz_export').existsSync(), isFalse);
  });

  test('compression failure removes the partial output and staging', () async {
    final comic = await addComic('Failing', {
      'cover.png': _imageBytes(20),
      '001.png': _imageBytes(21),
    });
    final output = File('${root.path}/failing.cbz')
      ..writeAsStringSync('old output');
    await expectLater(
      CBZ.export(comic, output.path, compressor: _failingCompressor),
      throwsA(isA<StateError>()),
    );
    expect(output.existsSync(), isFalse);
    expect(Directory('${App.cachePath}/cbz_export').existsSync(), isFalse);
  });

  test('exports chapter ranges as flat numbered pages with metadata', () async {
    final page1 = _imageBytes(30);
    final page2 = _imageBytes(31);
    final page3 = _imageBytes(32);
    final comic = await addComic('Chaptered Export', {
      'Chapter A/001.png': page1,
      'Chapter A/002.png': page2,
      'Chapter B/001.png': page3,
    });
    final output = File('${root.path}/chapters.cbz');
    await CBZ.export(comic, output.path, compressor: _recordingCompressor);
    final archive = jsonDecode(output.readAsStringSync()) as Map;
    expect(base64Decode(archive['1.png'] as String), page1);
    expect(base64Decode(archive['2.png'] as String), page2);
    expect(base64Decode(archive['3.png'] as String), page3);
    expect(archive['cover.png'], isNotNull);
    final metadata =
        jsonDecode(
              utf8.decode(base64Decode(archive['metadata.json'] as String)),
            )
            as Map;
    final chapters = metadata['chapters'] as List;
    expect(chapters, hasLength(2));
    expect(chapters[0]['start'], 1);
    expect(chapters[0]['end'], 2);
    expect(chapters[1]['start'], 2);
    expect(chapters[1]['end'], 2);
  });
}
