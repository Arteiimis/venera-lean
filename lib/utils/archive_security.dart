import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart' as archive_pkg;
import 'package:path/path.dart' as path_utils;
import 'package:flutter_7zip/flutter_7zip.dart' as seven_zip;
import 'package:zip_flutter/zip_flutter.dart' deferred as zip_flutter;
import 'package:venera/foundation/appdata.dart';

/// The bound an archive exceeded.
///
/// Size bounds describe how much disk the user is willing to spend and may be
/// raised for one archive after an explicit confirmation. The remaining bounds
/// describe malformed or hostile input and are never confirmed.
enum ArchiveLimitKind {
  entries,
  singleFile,
  totalExpanded,
  archiveFile,
  compressionRatio;

  bool get isConfirmable =>
      this == singleFile || this == totalExpanded || this == archiveFile;
}

/// A violated bound. Callers can tell a user-confirmable size limit apart from
/// a structural rejection without parsing the message.
class ArchiveLimitException extends FormatException {
  const ArchiveLimitException(
    this.kind, {
    required this.actual,
    required this.limit,
    required String message,
  }) : super(message);

  final ArchiveLimitKind kind;

  /// Measured value in bytes, or the entry count for [ArchiveLimitKind.entries].
  final int actual;

  /// The bound that [actual] exceeded.
  final int limit;
}

/// Header-derived facts about an archive that never touch file contents.
class ArchiveInspection {
  const ArchiveInspection({
    required this.entries,
    required this.totalBytes,
    required this.largestEntryBytes,
    required this.archiveBytes,
  });

  final int entries;

  /// Sum of the uncompressed sizes recorded for every entry.
  final int totalBytes;
  final int largestEntryBytes;

  /// Size of the archive file itself.
  final int archiveBytes;

  ArchiveLimitKind? violation(ArchiveLimits limits) {
    if (entries > limits.maxEntries) {
      return ArchiveLimitKind.entries;
    }
    if (largestEntryBytes > limits.maxSingleFileBytes) {
      return ArchiveLimitKind.singleFile;
    }
    if (totalBytes > limits.maxTotalBytes) {
      return ArchiveLimitKind.totalExpanded;
    }
    if (archiveBytes > limits.maxArchiveBytes) {
      return ArchiveLimitKind.archiveFile;
    }
    if (archiveBytes > 0 &&
        totalBytes > archiveBytes * limits.maxCompressionRatio) {
      return ArchiveLimitKind.compressionRatio;
    }
    return null;
  }

  int bytesFor(ArchiveLimitKind kind) => switch (kind) {
    ArchiveLimitKind.entries => entries,
    ArchiveLimitKind.singleFile => largestEntryBytes,
    ArchiveLimitKind.totalExpanded => totalBytes,
    ArchiveLimitKind.archiveFile => archiveBytes,
    ArchiveLimitKind.compressionRatio => totalBytes,
  };

  int limitFor(ArchiveLimits limits, ArchiveLimitKind kind) => switch (kind) {
    ArchiveLimitKind.entries => limits.maxEntries,
    ArchiveLimitKind.singleFile => limits.maxSingleFileBytes,
    ArchiveLimitKind.totalExpanded => limits.maxTotalBytes,
    ArchiveLimitKind.archiveFile => limits.maxArchiveBytes,
    ArchiveLimitKind.compressionRatio => limits.maxTotalBytes,
  };
}

/// Extraction bounds for untrusted archives.
class ArchiveLimits {
  const ArchiveLimits({
    this.maxEntries = 20000,
    this.maxSingleFileBytes = 256 * 1024 * 1024,
    this.maxTotalBytes = 1024 * 1024 * 1024,
    this.maxCompressionRatio = 1000,
    this.maxArchiveBytes = 2 * 1024 * 1024 * 1024,
  });

  static const defaults = ArchiveLimits();

  /// User-tunable bound on the total expanded size, stored in MiB.
  static const expandedLimitSettingKey = Appdata.archiveLimitSettingKey;
  static const defaultExpandedLimitMB = 1024;
  static const minExpandedLimitMB = 256;
  static const maxExpandedLimitMB = 64 * 1024;

  final int maxEntries;
  final int maxSingleFileBytes;
  final int maxTotalBytes;
  final int maxCompressionRatio;
  final int maxArchiveBytes;

  /// The settings only carry the total budget. The per-file and archive bounds
  /// follow it, otherwise a raised budget would still be capped by a smaller
  /// sibling limit.
  factory ArchiveLimits.fromSettings() => ArchiveLimits.fromExpandedLimit(
    appdata.settings[expandedLimitSettingKey],
  );

  factory ArchiveLimits.fromExpandedLimit(Object? stored) {
    final raw = switch (stored) {
      int value => value,
      String value => int.tryParse(value) ?? defaultExpandedLimitMB,
      _ => defaultExpandedLimitMB,
    };
    final mb = raw.clamp(minExpandedLimitMB, maxExpandedLimitMB);
    final total = mb * 1024 * 1024;
    return ArchiveLimits(
      maxTotalBytes: total,
      maxSingleFileBytes: math.max(defaults.maxSingleFileBytes, total),
      maxArchiveBytes: math.max(defaults.maxArchiveBytes, total),
    );
  }

  /// Raises the size bounds just enough for one inspected archive. Structural
  /// bounds stay untouched.
  ArchiveLimits allowing(ArchiveInspection inspection) => ArchiveLimits(
    maxEntries: maxEntries,
    maxSingleFileBytes: math.max(
      maxSingleFileBytes,
      inspection.largestEntryBytes,
    ),
    maxTotalBytes: math.max(maxTotalBytes, inspection.totalBytes),
    maxArchiveBytes: math.max(maxArchiveBytes, inspection.archiveBytes),
    maxCompressionRatio: maxCompressionRatio,
  );
}

/// Bounded archive extraction used for untrusted downloads and imports.
///
/// Extraction always happens into a staging directory. Callers should only
/// publish that directory after their own validation succeeds.
abstract final class ArchiveSecurity {
  static String safeTarget(String root, String archiveName) {
    final normalized = archiveName.replaceAll('\\', '/');
    if (normalized.isEmpty || normalized.contains('\u0000')) {
      throw const FormatException('Archive contains an invalid entry name');
    }
    if (normalized.startsWith('/') ||
        normalized.startsWith('//') ||
        RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
      throw const FormatException('Archive contains an absolute entry path');
    }
    final segments = normalized.split('/');
    if (segments.any((segment) => segment == '..')) {
      throw const FormatException('Archive contains a parent entry path');
    }
    final canonicalRoot = path_utils.canonicalize(root);
    final target = path_utils.canonicalize(
      path_utils.join(canonicalRoot, normalized),
    );
    if (target != canonicalRoot &&
        !path_utils.isWithin(canonicalRoot, target)) {
      throw const FormatException('Archive entry escapes extraction directory');
    }
    return target;
  }

  static const _messages = {
    ArchiveLimitKind.entries: 'Archive contains too many entries',
    ArchiveLimitKind.singleFile: 'Archive entry is too large',
    ArchiveLimitKind.totalExpanded: 'Archive expands beyond the allowed size',
    ArchiveLimitKind.archiveFile: 'Archive is too large',
    ArchiveLimitKind.compressionRatio: 'Archive compression ratio is unsafe',
  };

  static ArchiveLimitException limitException(
    ArchiveInspection inspection,
    ArchiveLimits limits,
    ArchiveLimitKind kind,
  ) => ArchiveLimitException(
    kind,
    actual: inspection.bytesFor(kind),
    limit: inspection.limitFor(limits, kind),
    message: _messages[kind]!,
  );

  static void _checkLimits(ArchiveInspection inspection, ArchiveLimits limits) {
    final kind = inspection.violation(limits);
    if (kind != null) {
      throw limitException(inspection, limits, kind);
    }
  }

  static void _checkExistingPath(String root, String target) {
    var current = target;
    final canonicalRoot = path_utils.canonicalize(root);
    while (true) {
      final type = FileSystemEntity.typeSync(current, followLinks: false);
      if (type == FileSystemEntityType.link) {
        throw const FormatException('Archive extraction encountered a symlink');
      }
      if (current == canonicalRoot) break;
      final parent = path_utils.dirname(current);
      if (parent == current) break;
      current = parent;
    }
  }

  static Future<List<int>> _readHeader(File input) => input
      .openRead(0, 32)
      .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));

  static bool _isZipHeader(List<int> header) =>
      header.length >= 2 && header[0] == 0x50 && header[1] == 0x4b;

  static bool _is7zHeader(String path, List<int> header) =>
      path.toLowerCase().endsWith('.7z') ||
      (header.length >= 6 &&
          header[0] == 0x37 &&
          header[1] == 0x7a &&
          header[2] == 0xbc &&
          header[3] == 0xaf &&
          header[4] == 0x27 &&
          header[5] == 0x1c);

  /// Reads entry metadata only, so callers can size-check an archive before
  /// extracting anything.
  static Future<ArchiveInspection> inspect(File input) async {
    final archiveBytes = await input.length();
    final header = await _readHeader(input);
    if (_isZipHeader(header)) {
      return _inspectZip(input, archiveBytes);
    }
    if (_is7zHeader(input.path, header)) {
      return _inspect7z(input, archiveBytes);
    }
    throw const FormatException('Unsupported archive type');
  }

  static Future<ArchiveInspection> _inspectZip(
    File input,
    int archiveBytes,
  ) async {
    final stream = archive_pkg.InputFileStream(input.path);
    try {
      final directory = archive_pkg.ZipDirectory()..read(stream);
      var total = 0;
      var largest = 0;
      for (final entry in directory.fileHeaders) {
        final size = entry.uncompressedSize;
        if (size < 0) {
          throw const FormatException('Archive entry is too large');
        }
        total += size;
        if (size > largest) largest = size;
      }
      return ArchiveInspection(
        entries: directory.fileHeaders.length,
        totalBytes: total,
        largestEntryBytes: largest,
        archiveBytes: archiveBytes,
      );
    } finally {
      await stream.close();
    }
  }

  static Future<ArchiveInspection> _inspect7z(
    File input,
    int archiveBytes,
  ) async {
    final archive = seven_zip.SZArchive.open(input.path);
    try {
      var total = 0;
      var largest = 0;
      for (var i = 0; i < archive.numFiles; i++) {
        final entry = archive.getFile(i);
        if (entry.isDirectory) continue;
        if (entry.size < 0) {
          throw const FormatException('Archive entry is too large');
        }
        total += entry.size;
        if (entry.size > largest) largest = entry.size;
      }
      return ArchiveInspection(
        entries: archive.numFiles,
        totalBytes: total,
        largestEntryBytes: largest,
        archiveBytes: archiveBytes,
      );
    } finally {
      archive.dispose();
    }
  }

  static Future<void> extractZip(
    File input,
    Directory output, {
    ArchiveLimits limits = ArchiveLimits.defaults,
  }) async {
    final archiveBytes = await input.length();
    if (archiveBytes > limits.maxArchiveBytes) {
      throw ArchiveLimitException(
        ArchiveLimitKind.archiveFile,
        actual: archiveBytes,
        limit: limits.maxArchiveBytes,
        message: _messages[ArchiveLimitKind.archiveFile]!,
      );
    }
    final stream = archive_pkg.InputFileStream(input.path);
    try {
      final directory = archive_pkg.ZipDirectory()..read(stream);
      final root = path_utils.canonicalize(output.path);
      final seen = <String>{};
      dynamic nativeArchive;
      final verifiedSizes = <String, int>{};
      // Native Venera 1.6 ZIPs have correct central-directory sizes, while
      // archive's lazy entry objects can report zero on every platform.
      // Preflight the directory before decoding content (including symlinks).
      var total = 0;
      var largest = 0;
      for (final entry in directory.fileHeaders) {
        final target = safeTarget(root, entry.filename);
        if (!seen.add(target)) {
          throw const FormatException('Archive contains duplicate entry names');
        }
        if (((entry.externalFileAttributes >> 16) & 0xf000) == 0xa000) {
          throw const FormatException('Archive symlinks are not supported');
        }
        final size = entry.uncompressedSize;
        if (size < 0) {
          throw const FormatException('Archive entry is too large');
        }
        if (size > limits.maxSingleFileBytes) {
          throw ArchiveLimitException(
            ArchiveLimitKind.singleFile,
            actual: size,
            limit: limits.maxSingleFileBytes,
            message: _messages[ArchiveLimitKind.singleFile]!,
          );
        }
        verifiedSizes[entry.filename] = size;
        total += size;
        if (size > largest) largest = size;
      }
      _checkLimits(
        ArchiveInspection(
          entries: directory.fileHeaders.length,
          totalBytes: total,
          largestEntryBytes: largest,
          archiveBytes: archiveBytes,
        ),
        limits,
      );
      stream.position = 0;
      final archive = archive_pkg.ZipDecoder().decodeStream(stream);
      await output.create(recursive: true);
      try {
        for (var index = 0; index < archive.length; index++) {
          final entry = archive[index];
          if (!verifiedSizes.containsKey(entry.name)) {
            throw const FormatException(
              'Archive local and central entry names differ',
            );
          }
          final target = safeTarget(root, entry.name);
          _checkExistingPath(root, target);
          if (entry.isSymbolicLink) {
            throw const FormatException('Archive symlinks are not supported');
          }
          if (entry.isDirectory) {
            await Directory(target).create(recursive: true);
            continue;
          }
          final expectedSize = verifiedSizes[entry.name] ?? entry.size;
          Uint8List? content;
          var extractedByNative = false;
          try {
            content = entry.readBytes();
          } catch (_) {
            content = null;
          }
          // zip_flutter creates valid archives whose entries may not be readable
          // through archive's lazy FileContent implementation on Android.
          if (content == null || content.length != expectedSize) {
            await zip_flutter.loadLibrary();
            nativeArchive ??= zip_flutter.ZipFile.openRead(input.path);
            // Do not couple two ZIP readers by their entry indexes. Readers
            // may represent directory or duplicate entries differently.
            final nativeEntry = nativeArchive.getEntryByName(entry.name);
            final targetFile = File(target);
            await targetFile.parent.create(recursive: true);
            nativeEntry.writeToFile(target);
            extractedByNative = true;
            final actualLength = await targetFile.length();
            if (actualLength != expectedSize) {
              throw FormatException(
                'Archive entry size mismatch: expected $expectedSize, got $actualLength',
              );
            }
          }
          if (extractedByNative) continue;
          if (content == null || content.length != expectedSize) {
            throw const FormatException('Archive entry could not be read');
          }
          final targetFile = File(target);
          await targetFile.parent.create(recursive: true);
          await targetFile.writeAsBytes(content, flush: true);
        }
      } finally {
        nativeArchive?.close();
      }
    } finally {
      await stream.close();
    }
  }

  static Future<void> extract7z(
    File input,
    Directory output, {
    ArchiveLimits limits = ArchiveLimits.defaults,
  }) async {
    final archive = seven_zip.SZArchive.open(input.path);
    try {
      final root = path_utils.canonicalize(output.path);
      final seen = <String>{};
      var total = 0;
      var largest = 0;
      for (var i = 0; i < archive.numFiles; i++) {
        final entry = archive.getFile(i);
        final target = safeTarget(root, entry.name);
        if (!seen.add(target)) {
          throw const FormatException('Archive contains duplicate entry names');
        }
        if (!entry.isDirectory) {
          if (entry.size > limits.maxSingleFileBytes) {
            throw ArchiveLimitException(
              ArchiveLimitKind.singleFile,
              actual: entry.size,
              limit: limits.maxSingleFileBytes,
              message: _messages[ArchiveLimitKind.singleFile]!,
            );
          }
          total += entry.size;
          if (entry.size > largest) largest = entry.size;
        }
      }
      final archiveBytes = await input.length();
      _checkLimits(
        ArchiveInspection(
          entries: archive.numFiles,
          totalBytes: total,
          largestEntryBytes: largest,
          archiveBytes: archiveBytes,
        ),
        limits,
      );
      await output.create(recursive: true);
      for (var i = 0; i < archive.numFiles; i++) {
        final entry = archive.getFile(i);
        final target = safeTarget(root, entry.name);
        _checkExistingPath(root, target);
        if (entry.isDirectory) {
          await Directory(target).create(recursive: true);
          continue;
        }
        await Directory(path_utils.dirname(target)).create(recursive: true);
        archive.extractToFile(i, target);
        if (FileSystemEntity.typeSync(target, followLinks: false) ==
            FileSystemEntityType.link) {
          throw const FormatException('Archive symlinks are not supported');
        }
        final actualLength = await File(target).length();
        if (actualLength != entry.size) {
          throw const FormatException('Archive entry size mismatch');
        }
      }
    } finally {
      archive.dispose();
    }
  }

  static Future<void> extract(
    File input,
    Directory output, {
    ArchiveLimits limits = ArchiveLimits.defaults,
  }) async {
    final header = await _readHeader(input);
    if (_isZipHeader(header)) {
      await extractZip(input, output, limits: limits);
    } else if (_is7zHeader(input.path, header)) {
      await extract7z(input, output, limits: limits);
    } else {
      throw const FormatException('Unsupported archive type');
    }
  }
}
