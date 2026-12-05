import 'dart:io';
import 'dart:typed_data';

// The archive package exports its own ArchiveLimitException.
import 'package:archive/archive.dart' hide ArchiveLimitException;
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/archive_security.dart';

Future<File> _zip(
  String path,
  Iterable<ArchiveFile> files, {
  int level = 1,
}) async {
  final archive = Archive();
  for (final file in files) {
    archive.addFile(file);
  }
  final output = File(path);
  output.writeAsBytesSync(ZipEncoder().encodeBytes(archive, level: level));
  return output;
}

void main() {
  test(
    'extracts a sparse ZIP larger than 512 MiB without whole-file reads',
    () async {
      final root = await Directory.systemTemp.createTemp('large-stream-zip-');
      try {
        final archive = Archive()
          ..addFile(ArchiveFile.bytes('page.txt', [1, 2, 3]));
        final bytes = Uint8List.fromList(ZipEncoder().encodeBytes(archive));
        final view = ByteData.sublistView(bytes);
        final end = bytes.length - 22;
        final central = view.getUint32(end + 16, Endian.little);
        const prefix = 513 * 1024 * 1024;
        view.setUint32(central + 42, prefix, Endian.little);
        view.setUint32(end + 16, central + prefix, Endian.little);
        final input = File('${root.path}/large.zip');
        final handle = await input.open(mode: FileMode.write);
        await handle.setPosition(prefix);
        await handle.writeFrom(bytes);
        await handle.close();
        final output = Directory('${root.path}/out');
        await ArchiveSecurity.extractZip(input, output);
        expect(await File('${output.path}/page.txt').readAsBytes(), [1, 2, 3]);
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  test('rejects unsafe ZIP entry names', () async {
    final directory = await Directory.systemTemp.createTemp('venera-archive-');
    for (final name in ['../escape.txt', '/absolute.txt', r'C:\absolute.txt']) {
      expect(
        () => ArchiveSecurity.safeTarget('${directory.path}/output', name),
        throwsA(isA<FormatException>()),
      );
    }
    await directory.delete(recursive: true);
  });

  test('rejects an unsafe compression ratio before extraction', () async {
    final directory = await Directory.systemTemp.createTemp('venera-archive-');
    final archive = await _zip('${directory.path}/bomb.zip', [
      ArchiveFile.bytes('large.bin', List<int>.filled(32 * 1024 * 1024, 0)),
    ], level: 9);
    await expectLater(
      ArchiveSecurity.extract(archive, Directory('${directory.path}/out')),
      throwsA(isA<FormatException>()),
    );
    await directory.delete(recursive: true);
  });

  test('inspection reports header sizes without extracting', () async {
    final directory = await Directory.systemTemp.createTemp('venera-archive-');
    final archive = await _zip('${directory.path}/inspect.zip', [
      ArchiveFile.bytes('a.bin', List<int>.filled(1024, 1)),
      ArchiveFile.bytes('b.bin', List<int>.filled(2048, 2)),
    ], level: 0);
    final inspection = await ArchiveSecurity.inspect(archive);
    expect(inspection.entries, 2);
    expect(inspection.totalBytes, 3072);
    expect(inspection.largestEntryBytes, 2048);
    expect(inspection.archiveBytes, archive.lengthSync());
    expect(inspection.violation(ArchiveLimits.defaults), isNull);
    // Planning an extraction must not touch the output directory.
    expect(Directory('${directory.path}/out').existsSync(), isFalse);
    await directory.delete(recursive: true);
  });

  test('custom limits report a confirmable exception', () async {
    final directory = await Directory.systemTemp.createTemp('venera-archive-');
    final archive = await _zip('${directory.path}/sizes.zip', [
      ArchiveFile.bytes('a.bin', List<int>.filled(1024, 1)),
      ArchiveFile.bytes('b.bin', List<int>.filled(2048, 2)),
    ], level: 0);
    const limits = ArchiveLimits(
      maxTotalBytes: 1024,
      maxSingleFileBytes: 4096,
      maxArchiveBytes: 1024 * 1024,
    );
    await expectLater(
      ArchiveSecurity.extractZip(
        archive,
        Directory('${directory.path}/out'),
        limits: limits,
      ),
      throwsA(
        isA<ArchiveLimitException>()
            .having(
              (ArchiveLimitException e) => e.kind,
              'kind',
              ArchiveLimitKind.totalExpanded,
            )
            .having((ArchiveLimitException e) => e.actual, 'actual', 3072)
            .having((ArchiveLimitException e) => e.limit, 'limit', 1024)
            .having(
              (ArchiveLimitException e) => e.kind.isConfirmable,
              'confirmable',
              isTrue,
            ),
      ),
    );
    await directory.delete(recursive: true);
  });

  test('a one-off allowance covers exactly the inspected archive', () {
    const inspection = ArchiveInspection(
      entries: 3,
      totalBytes: 5 * 1024 * 1024,
      largestEntryBytes: 4 * 1024 * 1024,
      archiveBytes: 1024 * 1024,
    );
    const limits = ArchiveLimits(
      maxTotalBytes: 4 * 1024 * 1024,
      maxSingleFileBytes: 4 * 1024 * 1024,
      maxArchiveBytes: 1024 * 1024,
    );
    expect(inspection.violation(limits), ArchiveLimitKind.totalExpanded);

    final allowed = limits.allowing(inspection);
    expect(inspection.violation(allowed), isNull);

    // One byte more is rejected again: approving grants a size, not a bypass.
    const bigger = ArchiveInspection(
      entries: 3,
      totalBytes: 5 * 1024 * 1024 + 1,
      largestEntryBytes: 4 * 1024 * 1024,
      archiveBytes: 1024 * 1024,
    );
    expect(bigger.violation(allowed), ArchiveLimitKind.totalExpanded);
    // Structural bounds never move.
    expect(allowed.maxEntries, limits.maxEntries);
    expect(allowed.maxCompressionRatio, limits.maxCompressionRatio);
  });

  test('the setting derives the sibling bounds', () {
    expect(
      ArchiveLimits.fromExpandedLimit(null).maxTotalBytes,
      1024 * 1024 * 1024,
    );
    expect(ArchiveLimits.fromExpandedLimit(1).maxTotalBytes, 256 * 1024 * 1024);
    expect(
      ArchiveLimits.fromExpandedLimit(999999).maxTotalBytes,
      65536 * 1024 * 1024,
    );
    final raised = ArchiveLimits.fromExpandedLimit(4096);
    expect(raised.maxTotalBytes, 4 * 1024 * 1024 * 1024);
    expect(raised.maxSingleFileBytes, 4 * 1024 * 1024 * 1024);
    expect(raised.maxArchiveBytes, 4 * 1024 * 1024 * 1024);
    // The default budget keeps the archive bound, but the per-file bound now
    // follows the budget instead of staying at the old 256 MiB cap.
    final defaults = ArchiveLimits.fromExpandedLimit(1024);
    expect(defaults.maxSingleFileBytes, 1024 * 1024 * 1024);
    expect(defaults.maxArchiveBytes, 2 * 1024 * 1024 * 1024);
  });
}
