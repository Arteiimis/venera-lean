import 'dart:convert';
import 'package:xml/xml.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/archive_worker.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/image.dart' as image;
import 'package:venera/utils/image_extensions.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/isolate_io.dart';
import 'package:venera/utils/natural_sort.dart';
import 'package:venera/utils/archive_security.dart';
import 'package:zip_flutter/zip_flutter.dart';

class ComicMetaData {
  final String title;

  final String author;

  final String description;

  final List<String> tags;

  final List<ComicChapter>? chapters;

  Map<String, dynamic> toJson() => {
    'title': title,
    'author': author,
    'description': description,
    'tags': tags,
    'chapters': chapters?.map((e) => e.toJson()).toList(),
  };

  ComicMetaData.fromJson(Map<String, dynamic> json)
    : title = (json['title'] ?? json['Title'] ?? '').toString(),
      author = (json['author'] ?? json['作者'] ?? json['Author'] ?? '')
          .toString(),
      description = (json['description'] ?? json['summary'] ?? '').toString(),
      tags = (json['tags'] is List
          ? (json['tags'] as List).map((e) => e.toString()).toList()
          : json['tags'] is String
          ? (json['tags'] as String)
                .split(RegExp(r'[,;|]'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList()
          : <String>[]),
      chapters = _parseChapters(json['chapters']);

  ComicMetaData({
    required this.title,
    required this.author,
    required this.tags,
    this.description = '',
    this.chapters,
  });

  static ComicMetaData fromComicInfoXml(
    String content, {
    String fallbackTitle = '',
  }) {
    final document = XmlDocument.parse(content);
    String read(String name) {
      final values = document.descendants
          .whereType<XmlElement>()
          .where((element) => element.localName == name)
          .map((element) => element.innerText.trim())
          .where((value) => value.isNotEmpty)
          .toList();
      return values.join(', ');
    }

    final genres = read('Genre')
        .split(RegExp(r'[,;]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    final title = read('Title');
    final writer = read('Writer');
    final notes = read('Notes');
    return ComicMetaData(
      title: title.isEmpty ? fallbackTitle : title,
      author: writer.isEmpty ? read('Penciller') : writer,
      description: read('Summary'),
      tags: genres,
      chapters: _parseChapterNotes(notes),
    );
  }

  static List<ComicChapter>? _parseChapters(dynamic value) {
    if (value is! List) return null;
    final result = <ComicChapter>[];
    for (final item in value) {
      if (item is! Map) continue;
      try {
        result.add(ComicChapter.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {}
    }
    return result.isEmpty ? null : result;
  }

  static List<ComicChapter>? _parseChapterNotes(String notes) {
    final marker = notes.indexOf('Chapters:');
    if (marker < 0) return null;
    final result = <ComicChapter>[];
    final content = notes.substring(marker + 'Chapters:'.length);
    final pattern = RegExp(r'(.+):\s*(\d+)\s*-\s*(\d+)');
    for (final item in content.split(';')) {
      final match = pattern.firstMatch(item.trim());
      if (match == null) continue;
      result.add(
        ComicChapter(
          title: match.group(1)!.trim(),
          start: int.parse(match.group(2)!),
          end: int.parse(match.group(3)!),
        ),
      );
    }
    return result.isEmpty ? null : result;
  }
}

class ComicChapter {
  final String title;

  final int start;

  final int end;

  Map<String, dynamic> toJson() => {'title': title, 'start': start, 'end': end};

  ComicChapter.fromJson(Map<String, dynamic> json)
    : title = (json['title'] ?? json['name'] ?? '').toString(),
      start = int.parse((json['start'] ?? json['startPage']).toString()),
      end = int.parse((json['end'] ?? json['endPage']).toString());

  ComicChapter({required this.title, required this.start, required this.end});
}

typedef CbzCompressor = Future<void> Function(String src, String dst);

abstract class CBZ {
  static Future<FileType> checkType(File file) async {
    var header = <int>[];
    await for (var bytes in file.openRead()) {
      header.addAll(bytes);
      if (header.length >= 32) break;
    }
    return detectFileType(header);
  }

  static Future<void> extractArchive(
    File file,
    Directory out, {
    ArchiveProgressCallback? onProgress,
    ArchiveCancelToken? cancelToken,
  }) async {
    await ArchiveSecurity.extract(
      file,
      out,
      limits: ArchiveLimits.fromSettings(),
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  static Future<LocalComic> import(
    File file, {
    ArchiveProgressCallback? onProgress,
    ArchiveCancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final extractionRoot = Directory(
      FilePath.join(
        App.cachePath,
        'cbz_import_${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    Directory? destination;
    try {
      final plan = await runArchiveWorker<_CbzImportPlan>(
        entryPoint: _cbzImportPlanIsolateMain,
        args: _CbzImportPlanRequest(
          archivePath: file.path,
          extractionRootPath: extractionRoot.path,
          fallbackTitle: file.basenameWithoutExt,
          limits: ArchiveLimits.fromSettings(),
        ),
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      cancelToken?.throwIfCancelled();
      final metaData = plan.metaData;
      if (LocalManager().findByName(metaData.title) != null) {
        throw Exception('Comic with name ${metaData.title} already exists');
      }
      if (plan.noImages) {
        throw Exception('No images found in the archive');
      }
      if (plan.invalidChapters) {
        throw const FormatException(
          'Comic metadata contains an invalid chapter range',
        );
      }
      final dest = destination = Directory(
        FilePath.join(LocalManager().path, sanitizeFileName(metaData.title)),
      );
      final copy = await runArchiveWorker<_CbzImportCopyResult>(
        entryPoint: _cbzImportCopyIsolateMain,
        args: _CbzImportCopyRequest(
          destPath: dest.path,
          coverPath: plan.coverPath,
          pagePaths: plan.pagePaths,
          chapters: metaData.chapters,
        ),
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      return LocalComic(
        id: LocalManager().findValidId(ComicType.local),
        title: metaData.title,
        subtitle: metaData.author,
        descriptionText: metaData.description,
        tags: metaData.tags,
        comicType: ComicType.local,
        directory: dest.name,
        chapters: ComicChapters.fromJsonOrNull(copy.chapterMap),
        downloadedChapters: copy.chapterMap?.keys.toList() ?? [],
        cover: 'cover.${copy.coverExtension}',
        createdAt: DateTime.now(),
      );
    } on ArchiveCancelledException {
      if (destination != null) {
        await destination.deleteIgnoreError(recursive: true);
      }
      rethrow;
    } finally {
      await extractionRoot.deleteIgnoreError(recursive: true);
    }
  }

  static Future<File> export(
    LocalComic comic,
    String outFilePath, {
    ArchiveProgressCallback? onProgress,
    ArchiveCancelToken? cancelToken,
    CbzCompressor? compressor,
  }) async {
    cancelToken?.throwIfCancelled();
    var cache = Directory(FilePath.join(App.cachePath, 'cbz_export'));
    final files = <_CbzExportFile>[];
    String pageName(int index, int count) =>
        index.toString().padLeft(count.toString().length, '0');
    String sourcePath(String path) =>
        File(path.replaceFirst('file://', '')).path;
    List<ComicChapter>? chapters;
    if (comic.chapters == null) {
      var images = await LocalManager().getImages(comic.id, comic.comicType, 1);
      for (var i = 0; i < images.length; i++) {
        files.add(
          _CbzExportFile(
            sourcePath(images[i]),
            FilePath.join(cache.path, pageName(i + 1, images.length)),
          ),
        );
      }
    } else {
      chapters = [];
      var allImages = <String>[];
      for (var c in comic.downloadedChapters) {
        var chapterName = comic.chapters![c];
        var images = await LocalManager().getImages(
          comic.id,
          comic.comicType,
          c,
        );
        allImages.addAll(images);
        var chapter = ComicChapter(
          title: chapterName!,
          start: allImages.length - images.length + 1,
          end: allImages.length,
        );
        chapters.add(chapter);
      }
      for (var i = 0; i < allImages.length; i++) {
        files.add(
          _CbzExportFile(
            sourcePath(allImages[i]),
            FilePath.join(cache.path, pageName(i + 1, allImages.length)),
          ),
        );
      }
    }
    var cover = comic.coverFile;
    files.add(_CbzExportFile(cover.path, FilePath.join(cache.path, 'cover')));
    final metaData = ComicMetaData(
      title: comic.title,
      author: comic.subtitle,
      description: comic.description,
      tags: comic.tags,
      chapters: chapters,
    );
    var compressStarted = false;
    void handleProgress(ArchiveProgress progress) {
      if (progress.phase == 'compress') compressStarted = true;
      onProgress?.call(progress);
    }

    try {
      final stage = await runArchiveWorker<_CbzExportStageResult>(
        entryPoint: _cbzExportStageIsolateMain,
        args: _CbzExportStageRequest(
          cachePath: cache.path,
          outputPath: outFilePath,
          files: files,
          metaData: metaData,
          compressor: compressor,
        ),
        onProgress: handleProgress,
        cancelToken: cancelToken,
      );
      cancelToken?.throwIfCancelled();
      var processed = stage.processed;
      for (final job in stage.jxlJobs) {
        cancelToken?.throwIfCancelled();
        await _convertJxlPage(File(job.sourcePath), job.destinationStem);
        processed++;
        onProgress?.call(
          ArchiveProgress(
            completed: processed,
            total: stage.total,
            entry: job.destinationStem,
            phase: 'copy',
          ),
        );
      }
      if (stage.jxlJobs.isNotEmpty) {
        cancelToken?.throwIfCancelled();
        compressStarted = true;
        await runArchiveWorker<void>(
          entryPoint: _cbzCompressIsolateMain,
          args: _CbzCompressRequest(
            cachePath: cache.path,
            outputPath: outFilePath,
            compressor: compressor,
          ),
          onProgress: handleProgress,
          cancelToken: cancelToken,
        );
      }
      return File(outFilePath);
    } catch (_) {
      if (compressStarted) {
        final output = File(outFilePath);
        try {
          if (output.existsSync()) output.deleteSync();
        } on FileSystemException {
          // ignore: empty_catches
        }
      }
      rethrow;
    } finally {
      await cache.deleteIgnoreError(recursive: true);
    }
  }

  /// JXL decoding uses Flutter's codec and is only suitable on the UI isolate.
  static Future<void> _convertJxlPage(File src, String destinationStem) async {
    final decoded = await image.Image.decodeImage(await src.readAsBytes());
    await File('$destinationStem.png').writeAsBytes(decoded.encodePng());
  }

  static String _buildComicInfoXml(ComicMetaData data) {
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="utf-8"?>');
    buffer.writeln(
      '<ComicInfo xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">',
    );

    buffer.writeln('  <Title>${_escapeXml(data.title)}</Title>');
    buffer.writeln('  <Series>${_escapeXml(data.title)}</Series>');

    if (data.author.isNotEmpty) {
      buffer.writeln('  <Writer>${_escapeXml(data.author)}</Writer>');
    }
    if (data.description.isNotEmpty) {
      buffer.writeln('  <Summary>${_escapeXml(data.description)}</Summary>');
    }

    if (data.tags.isNotEmpty) {
      var tags = data.tags;
      if (tags.length > 5) {
        tags = tags.sublist(0, 5);
      }
      buffer.writeln('  <Genre>${_escapeXml(tags.join(', '))}</Genre>');
    }

    if (data.chapters != null && data.chapters!.isNotEmpty) {
      final chaptersInfo = data.chapters!
          .map(
            (chapter) =>
                '${_escapeXml(chapter.title)}: ${chapter.start}-${chapter.end}',
          )
          .join('; ');
      buffer.writeln('  <Notes>Chapters: $chaptersInfo</Notes>');
    }

    buffer.writeln('  <Manga>Unknown</Manga>');
    buffer.writeln('  <BlackAndWhite>Unknown</BlackAndWhite>');

    final now = DateTime.now();
    buffer.writeln('  <Year>${now.year}</Year>');

    buffer.writeln('</ComicInfo>');
    return buffer.toString();
  }

  static String _escapeXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static Future<void> _compress(String src, String dst) async {
    final output = File(dst);
    if (output.existsSync()) output.deleteSync();
    try {
      await ZipFile.compressFolderAsync(src, dst, 4);
    } catch (_) {
      try {
        if (output.existsSync()) output.deleteSync();
      } on FileSystemException {
        // ignore: empty_catches
      }
      rethrow;
    }
  }
}

class _CbzImportPlanRequest {
  const _CbzImportPlanRequest({
    required this.archivePath,
    required this.extractionRootPath,
    required this.fallbackTitle,
    required this.limits,
  });

  final String archivePath;
  final String extractionRootPath;
  final String fallbackTitle;
  final ArchiveLimits limits;
}

class _CbzImportPlan {
  const _CbzImportPlan({
    required this.metaData,
    required this.coverPath,
    required this.pagePaths,
    required this.noImages,
    required this.invalidChapters,
  });

  final ComicMetaData metaData;
  final String coverPath;
  final List<String> pagePaths;
  final bool noImages;
  final bool invalidChapters;
}

class _CbzImportCopyRequest {
  const _CbzImportCopyRequest({
    required this.destPath,
    required this.coverPath,
    required this.pagePaths,
    required this.chapters,
  });

  final String destPath;
  final String coverPath;
  final List<String> pagePaths;
  final List<ComicChapter>? chapters;
}

class _CbzImportCopyResult {
  const _CbzImportCopyResult({
    required this.chapterMap,
    required this.coverExtension,
  });

  final Map<String, String>? chapterMap;
  final String coverExtension;
}

class _CbzExportFile {
  const _CbzExportFile(this.sourcePath, this.destinationStem);

  final String sourcePath;
  final String destinationStem;
}

class _CbzExportJxlJob {
  const _CbzExportJxlJob(this.sourcePath, this.destinationStem);

  final String sourcePath;
  final String destinationStem;
}

class _CbzExportStageRequest {
  const _CbzExportStageRequest({
    required this.cachePath,
    required this.outputPath,
    required this.files,
    required this.metaData,
    this.compressor,
  });

  final String cachePath;
  final String outputPath;
  final List<_CbzExportFile> files;
  final ComicMetaData metaData;
  final CbzCompressor? compressor;
}

class _CbzExportStageResult {
  const _CbzExportStageResult({
    required this.jxlJobs,
    required this.processed,
    required this.total,
  });

  final List<_CbzExportJxlJob> jxlJobs;
  final int processed;
  final int total;
}

class _CbzCompressRequest {
  const _CbzCompressRequest({
    required this.cachePath,
    required this.outputPath,
    this.compressor,
  });

  final String cachePath;
  final String outputPath;
  final CbzCompressor? compressor;
}

Future<void> _cbzImportPlanIsolateMain(ArchiveWorkerStart start) async {
  final request = start.args as _CbzImportPlanRequest;
  try {
    start.throwIfCancelled();
    final plan = await runWithAppFileSystem(() async {
      final extractionRoot = Directory(request.extractionRootPath);
      await extractionRoot.create(recursive: true);
      await ArchiveSecurity.extractInCurrentIsolate(
        File(request.archivePath),
        extractionRoot,
        limits: request.limits,
        checkCancelled: start.throwIfCancelled,
        onProgress: (progress) {
          sendArchiveProgress(
            start.port,
            completed: progress.completed,
            total: progress.total,
            entry: progress.entry,
            phase: progress.phase,
          );
        },
      );
      start.throwIfCancelled();
      var cache = extractionRoot;
      final topLevel = cache.listSync();
      if (topLevel.length == 1 && topLevel.first is Directory) {
        cache = topLevel.first as Directory;
      }
      final extractedFiles = cache
          .listSync(recursive: true)
          .whereType<File>()
          .toList();
      File? findMetadata(String name) {
        for (final candidate in extractedFiles) {
          if (candidate.name.toLowerCase() == name.toLowerCase()) {
            return candidate;
          }
        }
        return null;
      }

      final metaDataFile = findMetadata('metadata.json');
      ComicMetaData? metaData;
      if (metaDataFile != null && metaDataFile.existsSync()) {
        try {
          metaData = ComicMetaData.fromJson(
            jsonDecode(metaDataFile.readAsStringSync()),
          );
        } catch (_) {
          // ignore: empty_catches
        }
      }
      if (metaData == null) {
        final comicInfo = findMetadata('ComicInfo.xml');
        if (comicInfo != null && comicInfo.existsSync()) {
          try {
            metaData = ComicMetaData.fromComicInfoXml(
              comicInfo.readAsStringSync(),
              fallbackTitle: request.fallbackTitle,
            );
          } catch (_) {
            // A malformed optional metadata file must not make a valid archive unreadable.
          }
        }
      }
      metaData ??= ComicMetaData(
        title: request.fallbackTitle,
        author: "",
        tags: [],
      );

      final files = cache
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (file) => imageExtensions.contains(
              file.path.split('.').last.toLowerCase(),
            ),
          )
          .toList();
      if (files.isEmpty) {
        return _CbzImportPlan(
          metaData: metaData,
          coverPath: '',
          pagePaths: const [],
          noImages: true,
          invalidChapters: false,
        );
      }
      files.sort((a, b) => naturalCompare(a.path, b.path));
      var coverFile = files.firstWhereOrNull(
        (element) => element.basenameWithoutExt.toLowerCase() == 'cover',
      );
      if (coverFile != null) {
        files.remove(coverFile);
      } else {
        coverFile = files.first;
      }
      final invalidChapters =
          metaData.chapters != null &&
          metaData.chapters!.any(
            (chapter) =>
                chapter.start < 1 ||
                chapter.start > chapter.end ||
                chapter.end > files.length,
          );
      return _CbzImportPlan(
        metaData: metaData,
        coverPath: coverFile.path,
        pagePaths: files.map((file) => file.path).toList(),
        noImages: false,
        invalidChapters: invalidChapters,
      );
    }, paths: [request.archivePath, request.extractionRootPath]);
    sendArchiveResult(start.port, plan);
  } catch (error, stack) {
    sendArchiveError(start.port, error, stack);
  }
}

Future<void> _cbzImportCopyIsolateMain(ArchiveWorkerStart start) async {
  final request = start.args as _CbzImportCopyRequest;
  try {
    start.throwIfCancelled();
    final result = await runWithAppFileSystem(() async {
      final pageFiles = request.pagePaths.map(File.new).toList();
      Map<String, List<File>>? chapterFiles;
      var total = 1;
      if (request.chapters == null) {
        total += pageFiles.length;
      } else {
        chapterFiles = <String, List<File>>{};
        for (final chapter in request.chapters!) {
          chapterFiles[chapter.title] = pageFiles.sublist(
            chapter.start - 1,
            chapter.end,
          );
        }
        total += chapterFiles.values.fold<int>(
          0,
          (sum, files) => sum + files.length,
        );
      }
      var completed = 0;
      void report(String path) {
        completed++;
        sendArchiveProgress(
          start.port,
          completed: completed,
          total: total,
          entry: path,
          phase: 'copy',
        );
      }

      sendArchiveProgress(
        start.port,
        completed: 0,
        total: total,
        phase: 'copy',
      );
      start.throwIfCancelled();
      final dest = Directory(request.destPath);
      var destinationCreated = false;
      Map<String, String>? cpMap;
      try {
        dest.createSync();
        destinationCreated = true;
        final cover = File(request.coverPath);
        await cover.copyMem(
          FilePath.join(dest.path, 'cover.${cover.extension}'),
        );
        start.throwIfCancelled();
        report(cover.path);
        if (chapterFiles == null) {
          for (var i = 0; i < pageFiles.length; i++) {
            start.throwIfCancelled();
            final src = pageFiles[i];
            final dst = File(
              FilePath.join(dest.path, '${i + 1}.${src.path.split('.').last}'),
            );
            await src.copyMem(dst.path);
            start.throwIfCancelled();
            report(src.path);
          }
        } else {
          var chapterIndex = 0;
          cpMap = <String, String>{};
          for (final chapter in chapterFiles.entries) {
            start.throwIfCancelled();
            cpMap[chapterIndex.toString()] = chapter.key;
            final chapterDir = Directory(
              FilePath.join(dest.path, chapterIndex.toString()),
            );
            chapterDir.createSync();
            for (var i = 0; i < chapter.value.length; i++) {
              start.throwIfCancelled();
              final src = chapter.value[i];
              final dst = File(
                FilePath.join(
                  chapterDir.path,
                  '${i + 1}.${src.path.split('.').last}',
                ),
              );
              await src.copyMem(dst.path);
              start.throwIfCancelled();
              report(src.path);
            }
            chapterIndex++;
          }
        }
        return _CbzImportCopyResult(
          chapterMap: cpMap,
          coverExtension: cover.extension,
        );
      } catch (_) {
        if (destinationCreated) {
          await dest.deleteIgnoreError(recursive: true);
        }
        rethrow;
      }
    }, paths: [request.destPath, request.coverPath, ...request.pagePaths]);
    sendArchiveResult(start.port, result);
  } catch (error, stack) {
    sendArchiveError(start.port, error, stack);
  }
}

Future<void> _cbzExportStageIsolateMain(ArchiveWorkerStart start) async {
  final request = start.args as _CbzExportStageRequest;
  try {
    start.throwIfCancelled();
    final result = await runWithAppFileSystem(
      () async {
        start.throwIfCancelled();
        final cache = Directory(request.cachePath);
        if (cache.existsSync()) cache.deleteSync(recursive: true);
        cache.createSync();
        final total = request.files.length;
        var processed = 0;
        final jxlJobs = <_CbzExportJxlJob>[];
        for (final file in request.files) {
          start.throwIfCancelled();
          final source = File(file.sourcePath);
          if (source.path.toLowerCase().endsWith('.jxl')) {
            jxlJobs.add(
              _CbzExportJxlJob(file.sourcePath, file.destinationStem),
            );
            continue;
          }
          await source.copyMem(
            '${file.destinationStem}.${source.path.split('.').last}',
          );
          start.throwIfCancelled();
          processed++;
          sendArchiveProgress(
            start.port,
            completed: processed,
            total: total,
            entry: file.destinationStem,
            phase: 'copy',
          );
        }
        await File(
          FilePath.join(cache.path, 'metadata.json'),
        ).writeAsString(jsonEncode(request.metaData));
        await File(
          FilePath.join(cache.path, 'ComicInfo.xml'),
        ).writeAsString(CBZ._buildComicInfoXml(request.metaData));
        start.throwIfCancelled();
        if (jxlJobs.isEmpty) {
          sendArchiveProgress(
            start.port,
            completed: total,
            total: total,
            phase: 'compress',
          );
          await (request.compressor ?? CBZ._compress)(
            request.cachePath,
            request.outputPath,
          );
          start.throwIfCancelled();
        }
        return _CbzExportStageResult(
          jxlJobs: jxlJobs,
          processed: processed,
          total: total,
        );
      },
      paths: [
        request.cachePath,
        request.outputPath,
        ...request.files.map((file) => file.sourcePath),
      ],
    );
    sendArchiveResult(start.port, result);
  } catch (error, stack) {
    sendArchiveError(start.port, error, stack);
  }
}

Future<void> _cbzCompressIsolateMain(ArchiveWorkerStart start) async {
  final request = start.args as _CbzCompressRequest;
  try {
    start.throwIfCancelled();
    await runWithAppFileSystem(() async {
      start.throwIfCancelled();
      sendArchiveProgress(
        start.port,
        completed: 0,
        total: 1,
        phase: 'compress',
      );
      await (request.compressor ?? CBZ._compress)(
        request.cachePath,
        request.outputPath,
      );
      start.throwIfCancelled();
    }, paths: [request.cachePath, request.outputPath]);
    sendArchiveResult(start.port, null);
  } catch (error, stack) {
    sendArchiveError(start.port, error, stack);
  }
}
