import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' hide ArchiveLimitException;
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/archive_security.dart';

base class _RejectMainFileIo extends IOOverrides {
  @override
  File createFile(String path) {
    throw StateError('Unexpected UI isolate file creation: $path');
  }

  @override
  Directory createDirectory(String path) {
    throw StateError('Unexpected UI isolate directory creation: $path');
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

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('archive-isolate-');
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test(
    'inspect and extraction run off the UI isolate with ordered progress',
    () async {
      final first = List<int>.generate(64, (i) => i);
      final second = List<int>.generate(1024, (i) => (i * 7) & 0xff);
      final archive = await _zip('${root.path}/sample.zip', {
        'a.txt': first,
        'dir/b.bin': second,
        'c.txt': [1, 2, 3],
      });
      final output = Directory('${root.path}/out');
      final progress = <ArchiveProgress>[];
      final overrides = _RejectMainFileIo();
      await IOOverrides.runWithIOOverrides<Future<void>>(() async {
        final inspection = await ArchiveSecurity.inspect(archive);
        expect(inspection.entries, 3);
        expect(inspection.totalBytes, first.length + second.length + 3);
        await ArchiveSecurity.extract(
          archive,
          output,
          onProgress: progress.add,
        );
      }, overrides);
      expect(progress.every((event) => event.phase == 'extract'), isTrue);
      expect(progress.map((event) => event.completed).toList(), [0, 1, 2, 3]);
      expect(progress.every((event) => event.total == 3), isTrue);
      expect(progress.skip(1).map((event) => event.entry).toSet(), {
        'a.txt',
        'dir/b.bin',
        'c.txt',
      });
      expect(File('${output.path}/a.txt').readAsBytesSync(), first);
      expect(File('${output.path}/dir/b.bin').readAsBytesSync(), second);
      expect(File('${output.path}/c.txt').readAsBytesSync(), [1, 2, 3]);
    },
  );

  test('archive limits still throw typed errors from the worker', () async {
    final archive = await _zip('${root.path}/sizes.zip', {
      'a.bin': List<int>.filled(2048, 1),
    });
    await expectLater(
      ArchiveSecurity.extractZip(
        archive,
        Directory('${root.path}/out'),
        limits: const ArchiveLimits(
          maxTotalBytes: 1024,
          maxSingleFileBytes: 4096,
          maxArchiveBytes: 1024 * 1024,
        ),
      ),
      throwsA(
        isA<ArchiveLimitException>().having(
          (error) => error.kind,
          'kind',
          ArchiveLimitKind.totalExpanded,
        ),
      ),
    );
    expect(Directory('${root.path}/out').existsSync(), isFalse);
  });

  test(
    'cancellation stops extraction and completes with cancel error',
    () async {
      final archive = await _zip('${root.path}/cancel.zip', {
        for (var i = 0; i < 16; i++) 'p$i.bin': List<int>.filled(1024, i),
      });
      final output = Directory('${root.path}/cancel-out');
      final token = ArchiveCancelToken();
      final progress = <ArchiveProgress>[];
      await expectLater(
        ArchiveSecurity.extract(
          archive,
          output,
          cancelToken: token,
          onProgress: (event) {
            progress.add(event);
            if (event.completed >= 1) token.cancel();
          },
        ),
        throwsA(isA<ArchiveCancelledException>()),
      );
      expect(progress, isNotEmpty);
      await output.delete(recursive: true);
      expect(output.existsSync(), isFalse);

      final preCancelled = ArchiveCancelToken()..cancel();
      await expectLater(
        ArchiveSecurity.extract(
          archive,
          Directory('${root.path}/never'),
          cancelToken: preCancelled,
        ),
        throwsA(isA<ArchiveCancelledException>()),
      );
      expect(Directory('${root.path}/never').existsSync(), isFalse);
    },
  );
}
