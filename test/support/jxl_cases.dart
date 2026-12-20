import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZipDecoder, getCrc32;
import 'package:flutter_test/flutter_test.dart';
import 'package:jxl_native/jxl_native.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/cbz.dart';
import 'package:venera/utils/translations.dart';

import 'test_translations.dart';

/// A deterministic RGBA PNG that does not compress to a tiny file, so lossy
/// JPEG XL is visibly smaller than the source even on a test image.
Uint8List pngBytes(int width, int height, int seed) {
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      rgba[i] = (x * 7 + y * 13 + seed) & 0xFF;
      rgba[i + 1] = ((x * 3) ^ (y * 5 + seed)) & 0xFF;
      rgba[i + 2] = ((x + y) * 11 + seed) & 0xFF;
      rgba[i + 3] = 255;
    }
  }
  final result = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final typeBytes = type.codeUnits;
    final length = ByteData(4)..setUint32(0, data.length);
    final crc = ByteData(4)..setUint32(0, getCrc32(data, getCrc32(typeBytes)));
    result
      ..add(length.buffer.asUint8List())
      ..add(typeBytes)
      ..add(data)
      ..add(crc.buffer.asUint8List());
  }

  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  chunk('IHDR', header.buffer.asUint8List());
  final stride = width * 4;
  final scanlines = Uint8List((stride + 1) * height);
  for (var y = 0; y < height; y++) {
    scanlines.setRange(
      y * (stride + 1) + 1,
      (y + 1) * (stride + 1),
      rgba,
      y * stride,
    );
  }
  chunk('IDAT', ZLibEncoder().convert(scanlines));
  chunk('IEND', const []);
  return result.takeBytes();
}

Future<Directory> createJxlWorkspace() async {
  await ensureTestTranslations();
  final root = await Directory.systemTemp.createTemp('venera-jxl-');
  App.dataPath = root.path;
  final cache = Directory('${root.path}/cache')..createSync();
  App.cachePath = cache.path;
  final local = Directory('${root.path}/local')..createSync();
  File('${root.path}/local_path').writeAsStringSync(local.path);
  LocalManager().close();
  await LocalManager().init();
  return root;
}

Future<void> disposeJxlWorkspace(Directory root) async {
  LocalManager().close();
  try {
    await root.delete(recursive: true);
  } on FileSystemException {
    // The directory can stay briefly locked by the SQLite handle on Windows.
  }
}

void registerJxlTests({bool device = false}) {
  void run(String name, Future<void> Function() body) {
    if (device) {
      testWidgets(name, (tester) async {
        await tester.runAsync(body);
      }, skip: !jxlSupported);
    } else {
      test(name, body, skip: !jxlSupported);
    }
  }

  run('transcodes a comic folder and refreshes the library entry', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/sample')..createSync();
      final first = pngBytes(256, 256, 10);
      final second = pngBytes(256, 256, 120);
      File('${comicDir.path}/001.png').writeAsBytesSync(first);
      File('${comicDir.path}/002.png').writeAsBytesSync(second);
      File('${comicDir.path}/cover.png').writeAsBytesSync(first);
      await LocalManager().refresh();
      final comic = LocalManager().findByName('sample')!;
      expect(comic.cover, 'cover.png');
      final progress = <(int, int)>[];
      final result = await JxlTranscodeService.transcodeComic(
        comic,
        onProgress: (done, total) => progress.add((done, total)),
      );
      expect(result.converted, 2);
      expect(result.failed, 0);
      expect(result.skipped, 0);
      expect(result.cancelled, isFalse);
      expect(result.originalBytes, first.length + second.length);
      expect(result.compressedBytes, lessThan(result.originalBytes));
      expect(progress.first, (0, 2));
      expect(progress.last, (2, 2));
      expect(File('${comicDir.path}/001.png').existsSync(), isFalse);
      expect(File('${comicDir.path}/002.png').existsSync(), isFalse);
      expect(File('${comicDir.path}/001.jxl').existsSync(), isTrue);
      expect(File('${comicDir.path}/002.jxl').existsSync(), isTrue);
      expect(File('${comicDir.path}/cover.png').existsSync(), isTrue);
      final image = decodeJxl(
        File('${comicDir.path}/001.jxl').readAsBytesSync(),
      );
      expect((image.width, image.height), (256, 256));
      final stored = LocalManager().find(comic.id, comic.comicType)!;
      expect(stored.cover, 'cover.png');
      expect(stored.sizeBytes, isNull);
      expect(stored.pageCount, isNull);
      expect(stored.jxlPageCount, isNull);
      final measured = await LocalManager().measureStats(stored);
      expect((measured.pages, measured.jxlPages), (2, 2));
      final listed = await LocalManager().getImages(
        comic.id,
        comic.comicType,
        1,
      );
      expect(listed.map((url) => url.split(RegExp(r'[\\/]')).last).toList(), [
        '001.jxl',
        '002.jxl',
      ]);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('cancels between pages and keeps the rest untouched', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/partial')..createSync();
      for (var i = 1; i <= 3; i++) {
        File(
          '${comicDir.path}/00$i.png',
        ).writeAsBytesSync(pngBytes(128, 128, i * 40));
      }
      await LocalManager().refresh();
      final comic = LocalManager().findByName('partial')!;
      var cancelled = false;
      final result = await JxlTranscodeService.transcodeComic(
        comic,
        isCancelled: () => cancelled,
        onProgress: (done, total) {
          if (done == 1) cancelled = true;
        },
      );
      expect(result.cancelled, isTrue);
      expect(result.converted, 1);
      expect(File('${comicDir.path}/001.jxl').existsSync(), isTrue);
      expect(File('${comicDir.path}/001.png').existsSync(), isFalse);
      expect(File('${comicDir.path}/002.png').existsSync(), isTrue);
      expect(File('${comicDir.path}/002.jxl').existsSync(), isFalse);
      expect(File('${comicDir.path}/003.png').existsSync(), isTrue);
      final stored = LocalManager().find(comic.id, comic.comicType)!;
      expect(stored.cover, '001.jxl');
      final measured = await LocalManager().measureStats(stored);
      expect((measured.pages, measured.jxlPages), (3, 1));
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('skips pages that are already JPEG XL', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/mixed')..createSync();
      final fixture = File('test/fixtures/tiny.jxl').readAsBytesSync();
      File('${comicDir.path}/001.jxl').writeAsBytesSync(fixture);
      File('${comicDir.path}/002.png').writeAsBytesSync(pngBytes(64, 64, 5));
      await LocalManager().refresh();
      final comic = LocalManager().findByName('mixed')!;
      final result = await JxlTranscodeService.transcodeComic(comic);
      expect(result.skipped, 1);
      expect(result.converted, 1);
      expect(result.failed, 0);
      expect(File('${comicDir.path}/001.jxl').readAsBytesSync(), fixture);
      expect(File('${comicDir.path}/002.jxl').existsSync(), isTrue);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('skips animated pages instead of flattening them', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/animated')..createSync();
      File('${comicDir.path}/001.png').writeAsBytesSync(pngBytes(64, 64, 7));
      final animated = File('test/fixtures/tiny-anim.webp');
      final copy = animated.copySync('${comicDir.path}/002.webp');
      await LocalManager().refresh();
      final comic = LocalManager().findByName('animated')!;
      final result = await JxlTranscodeService.transcodeComic(comic);
      expect(result.converted, 1);
      expect(result.skipped, 1);
      expect(result.failed, 0);
      expect(File('${comicDir.path}/001.jxl').existsSync(), isTrue);
      expect(File('${comicDir.path}/002.webp').existsSync(), isTrue);
      expect(
        File('${comicDir.path}/002.webp').readAsBytesSync(),
        copy.readAsBytesSync(),
      );
      expect(File('${comicDir.path}/002.jxl').existsSync(), isFalse);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('leaves a page alone when JPEG XL would not be smaller', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/unchanged')..createSync();
      final source = File('test/fixtures/tiny-static.webp').readAsBytesSync();
      File('${comicDir.path}/001.webp').writeAsBytesSync(source);
      await LocalManager().refresh();
      final comic = LocalManager().findByName('unchanged')!;
      final result = await JxlTranscodeService.transcodeComic(comic);
      expect(result.converted, 0);
      expect(result.skipped, 1);
      expect(result.failed, 0);
      expect(result.savedBytes, 0);
      expect(File('${comicDir.path}/001.webp').readAsBytesSync(), source);
      expect(File('${comicDir.path}/001.jxl').existsSync(), isFalse);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('reports a page whose target name is already taken', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/conflict')..createSync();
      final fixture = File('test/fixtures/tiny.jxl').readAsBytesSync();
      File('${comicDir.path}/001.jxl').writeAsBytesSync(fixture);
      File('${comicDir.path}/002.png').writeAsBytesSync(pngBytes(64, 64, 9));
      File('${comicDir.path}/002.jxl').writeAsBytesSync(fixture);
      await LocalManager().refresh();
      final comic = LocalManager().findByName('conflict')!;
      final result = await JxlTranscodeService.transcodeComic(comic);
      expect(result.converted, 0);
      expect(result.skipped, 2);
      expect(result.failed, 1);
      expect(result.errors.single, contains('002.png'));
      expect(File('${comicDir.path}/002.png').existsSync(), isTrue);
      expect(File('${comicDir.path}/002.jxl').readAsBytesSync(), fixture);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('runs as a background task', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/queued')..createSync();
      File('${comicDir.path}/001.png').writeAsBytesSync(pngBytes(128, 128, 3));
      await LocalManager().refresh();
      final comic = LocalManager().findByName('queued')!;
      final result = await JxlTranscodeService.transcodeInBackground(comic);
      expect(result!.converted, 1);
      final task = BackgroundTasks.instance.latest(
        'jxl-transcode:${comic.comicType.value}:${comic.id}',
      );
      expect(task, isNotNull);
      expect(task!.status, BackgroundTaskStatus.completed);
      expect(task.title, contains(comic.title));
      expect(task.total, 1);
      expect(task.completed, 1);
      expect(task.message, isNotEmpty);
      expect(task.message, isNot(contains('Compressing to JPEG XL')));
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('auto compresses when the setting is on', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/automatic')..createSync();
      File('${comicDir.path}/001.png').writeAsBytesSync(pngBytes(128, 128, 21));
      await LocalManager().refresh();
      final comic = LocalManager().findByName('automatic')!;
      final previous = appdata.settings[JxlTranscodeService.settingKey];
      appdata.settings[JxlTranscodeService.settingKey] = true;
      try {
        await JxlTranscodeService.autoTranscode(comic);
      } finally {
        appdata.settings[JxlTranscodeService.settingKey] = previous;
      }
      expect(File('${comicDir.path}/001.jxl').existsSync(), isTrue);
      expect(File('${comicDir.path}/001.png').existsSync(), isFalse);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('one-off conversion overrides the disabled setting', () async {
    final root = await createJxlWorkspace();
    try {
      final comicDir = Directory('${root.path}/local/oneoff')..createSync();
      File('${comicDir.path}/001.png').writeAsBytesSync(pngBytes(128, 128, 22));
      await LocalManager().refresh();
      final comic = LocalManager().findByName('oneoff')!;
      final previous = appdata.settings[JxlTranscodeService.settingKey];
      appdata.settings[JxlTranscodeService.settingKey] = false;
      try {
        await JxlTranscodeService.autoTranscode(comic, enabled: true);
      } finally {
        appdata.settings[JxlTranscodeService.settingKey] = previous;
      }
      expect(File('${comicDir.path}/001.jxl').existsSync(), isTrue);
      expect(File('${comicDir.path}/001.png').existsSync(), isFalse);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  run('compresses multiple comics in one background task', () async {
    final root = await createJxlWorkspace();
    try {
      for (final name in ['batch-a', 'batch-b']) {
        final dir = Directory('${root.path}/local/$name')..createSync();
        File('${dir.path}/001.png').writeAsBytesSync(pngBytes(128, 128, 23));
      }
      await LocalManager().refresh();
      final result = await JxlTranscodeService.transcodeComicsInBackground([
        LocalManager().findByName('batch-a')!,
        LocalManager().findByName('batch-b')!,
      ]);
      expect(result!.converted, 2);
      expect(result.failed, 0);
      expect(File('${root.path}/local/batch-a/001.jxl').existsSync(), isTrue);
      expect(File('${root.path}/local/batch-b/001.jxl').existsSync(), isTrue);
      final task = BackgroundTasks.instance.tasks.firstWhere(
        (task) =>
            task.title == 'Compressing to JPEG XL'.tl &&
            task.status == BackgroundTaskStatus.completed,
      );
      expect(task.errors, isEmpty);
      expect(task.message, isNotEmpty);
    } finally {
      await disposeJxlWorkspace(root);
    }
  });

  if (device) {
    run('exports a JPEG XL comic to CBZ with PNG pages', () async {
      final root = await createJxlWorkspace();
      try {
        final comicDir = Directory('${root.path}/local/exported')..createSync();
        final fixture = File('test/fixtures/tiny.jxl').readAsBytesSync();
        File('${comicDir.path}/001.jxl').writeAsBytesSync(fixture);
        File('${comicDir.path}/002.jxl').writeAsBytesSync(fixture);
        await LocalManager().refresh();
        final comic = LocalManager().findByName('exported')!;
        final output = File('${root.path}/out.cbz');
        await CBZ.export(comic, output.path);
        final archive = ZipDecoder().decodeBytes(output.readAsBytesSync());
        final names = archive.files.map((file) => file.name).toList();
        expect(names, containsAll(['1.png', '2.png', 'cover.png']));
        expect(names.any((name) => name.endsWith('.jxl')), isFalse);
        final page = archive.find('1.png')!.readBytes()!;
        expect(page.sublist(0, 4), [137, 80, 78, 71]);
        expect(
          utf8.decode(archive.find('metadata.json')!.readBytes()!),
          contains('exported'),
        );
      } finally {
        await disposeJxlWorkspace(root);
      }
    });
  }
}
