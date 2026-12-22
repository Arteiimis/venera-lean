import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:path/path.dart' as path_utils;
import 'package:venera/utils/archive_worker.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/image_extensions.dart';
import 'package:venera/utils/isolate_io.dart';
import 'package:venera/utils/translations.dart';
import 'cbz.dart';
import 'io.dart';
import 'natural_sort.dart';
import 'chapter_title_sort.dart';

class ImportComic {
  final String? selectedFolder;
  final bool copyToLocal;

  const ImportComic({this.selectedFolder, this.copyToLocal = true});

  static Future<void> _libraryWork = Future.value();

  /// Import, rescan and path changes all mutate the same local library.
  /// Keep them ordered even when their progress views are minimized.
  static Future<T> withLibraryLock<T>(Future<T> Function() action) {
    final operation = _libraryWork.then((_) => action());
    _libraryWork = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  static bool _importing = false;
  static bool get isImporting => _importing;

  Future<bool> _exclusive(Future<bool> Function() action) async {
    if (_importing) {
      App.rootContext.showMessage(
        message: 'A comic import is already running'.tl,
      );
      return false;
    }
    _importing = true;
    try {
      return await withLibraryLock(action);
    } finally {
      _importing = false;
    }
  }

  Future<bool> cbz() => _exclusive(_cbz);
  Future<bool> multipleCbz() => _exclusive(_multipleCbz);
  Future<bool> ehViewer() => _exclusive(_ehViewer);
  Future<bool> directory(bool single) => _exclusive(() => _directory(single));
  Future<bool> localDownloads() => _exclusive(_localDownloads);

  Future<bool> _cbz() async {
    final file = await selectFile(ext: ['cbz', 'zip', '7z', 'cb7']);
    if (file == null) return false;
    final controller = showLoadingDialog(
      App.rootContext,
      allowCancel: false,
      allowBackground: true,
      message: 'Import Comics'.tl,
    );
    try {
      final comic = await CBZ.import(File(file.path));
      return await registerComics(
        {
          selectedFolder: [comic],
        },
        false,
        controller: controller,
      );
    } catch (error, stack) {
      controller.fail(error);
      Log.error('Import Comic', error, stack);
      App.rootContext.showMessage(message: error.toString());
      return false;
    } finally {
      controller.close();
    }
  }

  static bool _failImport(
    LoadingDialogController controller,
    Object error,
    StackTrace stack,
  ) {
    controller.fail(error);
    Log.error("Import Comic", error.toString(), stack);
    App.rootContext.showMessage(message: error.toString());
    return false;
  }

  static LocalComic _copyLocalComic(
    LocalComic comic, {
    required String directory,
    required bool managedByApp,
  }) {
    return LocalComic(
      id: comic.id,
      title: comic.title,
      subtitle: comic.subtitle,
      descriptionText: comic.descriptionText,
      tags: comic.tags,
      directory: directory,
      chapters: comic.chapters,
      cover: comic.cover,
      comicType: comic.comicType,
      downloadedChapters: comic.downloadedChapters,
      createdAt: comic.createdAt,
      managedByApp: managedByApp,
    );
  }

  Future<bool> _multipleCbz() async {
    final picker = DirectoryPicker();
    final dir = await picker.pickDirectory(directAccess: true);
    if (dir == null) return false;
    final controller = showLoadingDialog(
      App.rootContext,
      allowCancel: false,
      allowBackground: true,
      message: 'Import Comics'.tl,
      withProgress: true,
    );
    try {
      const supported = ['cbz', 'zip', '7z', 'cb7'];
      final files = (await dir.list().toList())
          .whereType<File>()
          .where((f) => supported.contains(f.extension.toLowerCase()))
          .toList();
      final comics = <LocalComic>[];
      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        try {
          comics.add(
            await CBZ.import(
              file,
              onProgress: (progress) {
                final phaseFraction = progress.phase == 'copy'
                    ? 0.5 + progress.fraction * 0.5
                    : progress.fraction * 0.5;
                controller.setProgress(
                  (i + phaseFraction) / files.length,
                  progressLabel: '${i + 1}/${files.length}',
                );
              },
            ),
          );
        } catch (error, stack) {
          controller.addError('${file.name}: $error');
          Log.error('Import Comic', error, stack);
        }
        controller.setProgress(
          (i + 1) / files.length,
          progressLabel: '${i + 1}/${files.length}',
        );
      }
      if (comics.isEmpty) {
        controller.addError('No valid comics found'.tl);
        App.rootContext.showMessage(message: 'No valid comics found'.tl);
      }
      return await registerComics(
        {selectedFolder: comics},
        false,
        controller: controller,
      );
    } catch (error, stack) {
      controller.fail(error);
      Log.error('Import Comic', error, stack);
      return false;
    } finally {
      controller.close();
    }
  }

  Future<bool> _ehViewer() async {
    var dbFile = await selectFile(ext: ['db']);
    final picker = DirectoryPicker();
    final comicSrc = await picker.pickDirectory();
    Map<String?, List<LocalComic>> imported = {};
    if (dbFile == null || comicSrc == null) {
      return false;
    }

    bool cancelled = false;
    final cancelToken = ArchiveCancelToken();
    var controller = showLoadingDialog(
      App.rootContext,
      allowBackground: true,
      message: 'Import Comics'.tl,
      onCancel: () {
        cancelled = true;
        cancelToken.cancel();
      },
    );

    try {
      Future<List<LocalComic>> validateComics(
        List<Map<String, Object?>> comics,
      ) async {
        final candidates = <_ComicScanCandidate>[];
        final sourceRoot = path_utils.canonicalize(comicSrc.path);
        for (var comic in comics) {
          if (cancelled) {
            return [];
          }
          final rawDirectory = comic['DIRNAME'];
          if (rawDirectory is! String || rawDirectory.isEmpty) continue;
          final candidatePath = path_utils.canonicalize(
            FilePath.join(comicSrc.path, rawDirectory),
          );
          if (candidatePath == sourceRoot ||
              !path_utils.isWithin(sourceRoot, candidatePath)) {
            Log.warning(
              "Import Comic",
              "Ignoring EhViewer directory outside the selected root",
            );
            continue;
          }
          final comicDir = Directory(candidatePath);
          String titleJP = comic['TITLE_JPN'] == null
              ? ""
              : comic['TITLE_JPN'] as String;
          String title = titleJP == "" ? comic['TITLE'] as String : titleJP;
          int timeStamp = comic['TIME'] as int;
          DateTime downloadTime = timeStamp != 0
              ? DateTime.fromMillisecondsSinceEpoch(timeStamp)
              : DateTime.now();
          candidates.add(
            _ComicScanCandidate(
              path: candidatePath,
              directoryName: comicDir.name,
              directoryPath: candidatePath,
              title: title,
              tags: [
                [
                  "MISC",
                  "DOUJINSHI",
                  "MANGA",
                  "ARTISTCG",
                  "GAMECG",
                  "IMAGE SET",
                  "COSPLAY",
                  "ASIAN PORN",
                  "NON-H",
                  "WESTERN",
                ][(log(comic['CATEGORY'] as int) / ln2).floor()],
              ],
              createTime: downloadTime,
            ),
          );
        }
        if (candidates.isEmpty) return [];
        final scanned = await _scanCandidates(
          candidates,
          cancelToken: cancelToken,
        );
        return scanned.whereType<LocalComic>().toList();
      }

      final labelTags = await runArchiveWorker<List<String>>(
        entryPoint: _ehViewerTagsIsolateMain,
        args: _EhViewerTagsRequest(dbFile.path),
        cancelToken: cancelToken,
      );
      var tags = <String>["", ...labelTags];
      for (var tag in tags) {
        if (cancelled) {
          break;
        }
        var folderName = tag == '' ? '(EhViewer)Default'.tl : '(EhViewer)$tag';
        final comicList = await runArchiveWorker<List<Map<String, Object?>>>(
          entryPoint: _ehViewerComicsIsolateMain,
          args: _EhViewerComicsRequest(dbFile.path, tag),
          cancelToken: cancelToken,
        );
        var validComics = await validateComics(comicList);
        imported[folderName] = validComics;
        if (validComics.isNotEmpty &&
            !LocalFavoritesManager().existsFolder(folderName)) {
          LocalFavoritesManager().createFolder(folderName);
        }
      }
      var cache = FilePath.join(App.cachePath, dbFile.name);
      await File(cache).deleteIgnoreError();
    } on ArchiveCancelledException {
      if (!cancelled) {
        return _failImport(
          controller,
          const ArchiveCancelledException(),
          StackTrace.current,
        );
      }
      await File(FilePath.join(App.cachePath, dbFile.name)).deleteIgnoreError();
    } catch (e, s) {
      return _failImport(controller, e, s);
    }
    if (cancelled) {
      controller.close();
      return false;
    }
    return registerComics(
      imported,
      copyToLocal,
      controller: controller,
      isCancelled: () => cancelled,
    );
  }

  Future<bool> _directory(bool single) async {
    final picker = DirectoryPicker();
    final path = await picker.pickDirectory();
    if (path == null) {
      return false;
    }
    Map<String?, List<LocalComic>> imported = {selectedFolder: []};
    final controller = showLoadingDialog(
      App.rootContext,
      allowCancel: false,
      allowBackground: true,
      message: 'Import Comics'.tl,
    );
    try {
      if (single) {
        var result = await _checkSingleComic(path);
        if (result != null) {
          imported[selectedFolder]!.add(result);
        } else {
          controller.fail('Invalid Comic'.tl);
          App.rootContext.showMessage(message: "Invalid Comic".tl);
          return false;
        }
      } else {
        final candidates = <_ComicScanCandidate>[];
        await for (var entry in path.list()) {
          if (entry is Directory) {
            candidates.add(
              _ComicScanCandidate(
                path: entry.path,
                directoryName: entry.name,
                directoryPath: entry.path,
              ),
            );
          }
        }
        final results = await _scanCandidates(candidates);
        for (final result in results) {
          if (result != null) {
            imported[selectedFolder]!.add(result);
          }
        }
      }
    } catch (e, s) {
      return _failImport(controller, e, s);
    }
    return registerComics(imported, copyToLocal, controller: controller);
  }

  Future<bool> _localDownloads() async {
    var localDir = LocalManager().directory;
    Map<String?, List<LocalComic>> imported = {null: []};
    bool cancelled = false;
    final cancelToken = ArchiveCancelToken();
    var controller = showLoadingDialog(
      App.rootContext,
      allowBackground: true,
      message: 'Import Comics'.tl,
      onCancel: () {
        cancelled = true;
        cancelToken.cancel();
      },
    );
    try {
      if (!await localDir.exists()) {
        App.rootContext.showMessage(message: "Local path not found".tl);
        controller.fail('Local path not found'.tl);
        return false;
      }
      final candidates = <_ComicScanCandidate>[];
      await for (var entry in localDir.list()) {
        if (cancelled) {
          break;
        }
        if (entry is Directory) {
          var stat = await entry.stat();
          candidates.add(
            _ComicScanCandidate(
              path: entry.path,
              directoryName: entry.name,
              directoryPath: entry.name,
              createTime: validLocalModifiedTime(stat.modified),
            ),
          );
        }
      }
      if (!cancelled && candidates.isNotEmpty) {
        final results = await _scanCandidates(
          candidates,
          cancelToken: cancelToken,
        );
        for (final result in results) {
          if (result != null) {
            imported[null]!.add(result);
          }
        }
      }
      if (!cancelled && imported[null]!.isEmpty) {
        App.rootContext.showMessage(message: "No valid comics found".tl);
      }
    } on ArchiveCancelledException {
      if (!cancelled) {
        return _failImport(
          controller,
          const ArchiveCancelledException(),
          StackTrace.current,
        );
      }
    } catch (e, s) {
      return _failImport(controller, e, s);
    }
    if (cancelled) {
      controller.close();
      return false;
    }
    return registerComics(
      imported,
      false,
      controller: controller,
      isCancelled: () => cancelled,
    );
  }

  Future<LocalComic?> _checkSingleComic(
    Directory directory, {
    String? id,
    String? title,
    String? subtitle,
    List<String>? tags,
    DateTime? createTime,
    bool useRelativePath = false,
  }) async {
    final results = await _scanCandidates([
      _ComicScanCandidate(
        path: directory.path,
        directoryName: directory.name,
        directoryPath: useRelativePath ? directory.name : directory.path,
        id: id,
        title: title,
        subtitle: subtitle,
        tags: tags,
        createTime: createTime,
      ),
    ]);
    return results.isEmpty ? null : results.first;
  }

  Future<List<LocalComic?>> _scanCandidates(
    List<_ComicScanCandidate> candidates, {
    ArchiveProgressCallback? onProgress,
    ArchiveCancelToken? cancelToken,
  }) async {
    if (candidates.isEmpty) return const [];
    final results = await runArchiveWorker<List<_ComicScanResult>>(
      entryPoint: _scanDirectoriesIsolateMain,
      args: _ComicScanRequest(candidates.map((e) => e.path).toList()),
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    final comics = <LocalComic?>[];
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      final scan = results[i];
      final name = candidate.title ?? candidate.directoryName;
      if (scan.missing) {
        comics.add(null);
        continue;
      }
      if (LocalManager().findByName(name) != null) {
        Log.info("Import Comic", "Comic already exists: $name");
        comics.add(null);
        continue;
      }
      if (scan.empty) {
        comics.add(null);
        continue;
      }
      if (scan.invalidChapterName != null) {
        Log.info(
          "Import Comic",
          "Invalid Chapter: ${scan.invalidChapterName}\nA directory is found in the chapter directory.",
        );
        comics.add(null);
        continue;
      }
      if (scan.coverPath.isEmpty) {
        Log.info("Import Comic", "Invalid Comic: $name\nNo cover image found.");
        comics.add(null);
        continue;
      }
      comics.add(
        LocalComic(
          id: candidate.id ?? '0',
          title: name,
          subtitle: candidate.subtitle ?? '',
          tags: candidate.tags ?? [],
          directory: candidate.directoryPath,
          chapters: scan.hasChapters
              ? ComicChapters(Map.fromIterables(scan.chapters, scan.chapters))
              : null,
          cover: scan.coverPath,
          comicType: ComicType.local,
          downloadedChapters: scan.chapters,
          createdAt: candidate.createTime ?? DateTime.now(),
        ),
      );
    }
    return comics;
  }

  static Future<Map<String, String>> _copyDirectories(
    Map<String, dynamic> data,
  ) async {
    return overrideIO(() async {
      var toBeCopied = data['toBeCopied'] as List<String>;
      var destination = data['destination'] as String;
      Map<String, String> result = {};
      for (var dir in toBeCopied) {
        var source = Directory(dir);
        var dest = Directory("$destination/${source.name}");
        if (dest.existsSync()) {
          Log.info(
            "Import Comic",
            "Directory already exists: ${source.name}\nRenaming the old directory.",
          );
          dest.renameSync(
            findValidDirectoryName(dest.parent.path, "${dest.path}_old"),
          );
        }
        dest.createSync();
        await copyDirectory(source, dest);
        result[source.path] = dest.path;
      }
      return result;
    });
  }

  Future<Map<String?, List<LocalComic>>> _copyComicsToLocalDir(
    Map<String?, List<LocalComic>> comics, {
    LoadingDialogController? controller,
  }) async {
    var destPath = LocalManager().path;
    final canonicalDest = path_utils.canonicalize(destPath);
    bool isInLocalStorage(LocalComic comic) {
      final candidate = path_utils.canonicalize(comic.baseDir);
      return candidate != canonicalDest &&
          path_utils.isWithin(canonicalDest, candidate);
    }

    Map<String?, List<LocalComic>> result = {};
    for (var favoriteFolder in comics.keys) {
      result[favoriteFolder] = comics[favoriteFolder]!
          .where(isInLocalStorage)
          .toList();
      comics[favoriteFolder]!.removeWhere(isInLocalStorage);

      if (comics[favoriteFolder]!.isEmpty) {
        continue;
      }

      try {
        var pathMap = await compute<Map<String, dynamic>, Map<String, String>>(
          _copyDirectories,
          {
            'toBeCopied': comics[favoriteFolder]!
                .map((e) => e.directory)
                .toList(),
            'destination': destPath,
          },
        );
        for (var c in comics[favoriteFolder]!) {
          result[favoriteFolder]!.add(
            _copyLocalComic(
              c,
              directory: pathMap[c.directory]!,
              managedByApp: true,
            ),
          );
        }
      } catch (e, s) {
        controller?.addError(e);
        App.rootContext.showMessage(message: "Failed to copy comics".tl);
        Log.error("Import Comic", e.toString(), s);
        return result;
      }
    }
    return result;
  }

  Future<bool> registerComics(
    Map<String?, List<LocalComic>> importedComics,
    bool copy, {
    LoadingDialogController? controller,
    bool Function()? isCancelled,
  }) async {
    controller ??= showLoadingDialog(
      App.rootContext,
      allowCancel: false,
      allowBackground: true,
      message: 'Import Comics'.tl,
    );
    try {
      if (isCancelled?.call() == true) return false;
      controller.setProgress(null);
      if (copy) {
        importedComics = await _copyComicsToLocalDir(
          importedComics,
          controller: controller,
        );
      }
      if (isCancelled?.call() == true) return false;
      int importedCount = 0;
      for (var folder in importedComics.keys) {
        for (var comic in importedComics[folder]!) {
          var id = LocalManager().findValidId(ComicType.local);
          final localRoot = path_utils.canonicalize(LocalManager().path);
          final comicPath = path_utils.canonicalize(comic.baseDir);
          final managed =
              comicPath != localRoot &&
              path_utils.isWithin(localRoot, comicPath);
          final toStore = managed == comic.managedByApp
              ? comic
              : _copyLocalComic(
                  comic,
                  directory: comic.directory,
                  managedByApp: managed,
                );
          LocalManager().add(toStore, id);
          importedCount++;
          if (folder != null) {
            LocalFavoritesManager().addComic(
              folder,
              FavoriteItem(
                id: id,
                name: comic.title,
                coverPath: comic.cover,
                author: comic.subtitle,
                type: comic.comicType,
                tags: comic.tags,
                favoriteTime: comic.createdAt,
              ),
            );
          }
        }
      }
      final message = "Imported @a comics".tlParams({'a': importedCount});
      controller.setMessage(message);
      App.rootContext.showMessage(message: message);
    } catch (e, s) {
      controller.fail(e);
      App.rootContext.showMessage(message: "Failed to register comics".tl);
      Log.error("Import Comic", e.toString(), s);
      return false;
    } finally {
      controller.close();
    }
    return true;
  }
}

class _ComicScanCandidate {
  const _ComicScanCandidate({
    required this.path,
    required this.directoryName,
    required this.directoryPath,
    this.id,
    this.title,
    this.subtitle,
    this.tags,
    this.createTime,
  });

  final String path;
  final String directoryName;
  final String directoryPath;
  final String? id;
  final String? title;
  final String? subtitle;
  final List<String>? tags;
  final DateTime? createTime;
}

class _ComicScanRequest {
  const _ComicScanRequest(this.paths);

  final List<String> paths;
}

class _ComicScanResult {
  const _ComicScanResult({
    this.missing = false,
    this.empty = false,
    this.invalidChapterName,
    this.hasChapters = false,
    this.chapters = const [],
    this.coverPath = '',
  });

  final bool missing;
  final bool empty;
  final String? invalidChapterName;
  final bool hasChapters;
  final List<String> chapters;
  final String coverPath;
}

Future<_ComicScanResult> _scanOneDirectory(
  String path, {
  void Function()? checkCancelled,
}) async {
  checkCancelled?.call();
  final directory = Directory(path);
  if (!(await directory.exists())) {
    return const _ComicScanResult(missing: true);
  }
  checkCancelled?.call();
  var hasChapters = false;
  final chapters = <String>[];
  var coverPath = '';
  final fileList = <String>[];
  await for (final entry in directory.list()) {
    checkCancelled?.call();
    if (entry is Directory) {
      var chapterHasImages = false;
      await for (final file in entry.list()) {
        checkCancelled?.call();
        if (file is Directory) {
          return _ComicScanResult(invalidChapterName: entry.name);
        }
        if (file is File &&
            imageExtensions.contains(file.extension.toLowerCase())) {
          chapterHasImages = true;
        }
      }
      if (chapterHasImages) {
        hasChapters = true;
        chapters.add(entry.name);
      }
    } else if (entry is File) {
      if (imageExtensions.contains(entry.extension.toLowerCase())) {
        fileList.add(entry.name);
      }
    }
  }
  if (fileList.isEmpty && !hasChapters) {
    return const _ComicScanResult(empty: true);
  }
  fileList.sort(naturalCompare);
  if (fileList.isNotEmpty) {
    coverPath =
        fileList.firstWhereOrNull((l) => l.toLowerCase().startsWith('cover')) ??
        fileList.first;
  }
  chapters.sort((a, b) {
    final result = compareChapterTitles(a, b);
    return result == 0 ? naturalCompare(a, b) : result;
  });
  if (hasChapters && coverPath == '') {
    final firstChapter = Directory('${directory.path}/${chapters.first}');
    await for (final entry in firstChapter.list()) {
      checkCancelled?.call();
      if (entry is File &&
          imageExtensions.contains(entry.extension.toLowerCase())) {
        coverPath = entry.name;
        break;
      }
    }
  }
  return _ComicScanResult(
    hasChapters: hasChapters,
    chapters: chapters,
    coverPath: coverPath,
  );
}

Future<void> _scanDirectoriesIsolateMain(ArchiveWorkerStart start) async {
  final request = start.args as _ComicScanRequest;
  try {
    start.throwIfCancelled();
    final results = await runWithAppFileSystem(() async {
      final results = <_ComicScanResult>[];
      final total = request.paths.length;
      sendArchiveProgress(
        start.port,
        completed: 0,
        total: total,
        phase: 'scan',
      );
      for (var i = 0; i < total; i++) {
        start.throwIfCancelled();
        results.add(
          await _scanOneDirectory(
            request.paths[i],
            checkCancelled: start.throwIfCancelled,
          ),
        );
        start.throwIfCancelled();
        sendArchiveProgress(
          start.port,
          completed: i + 1,
          total: total,
          entry: request.paths[i],
          phase: 'scan',
        );
      }
      return results;
    }, paths: request.paths);
    start.throwIfCancelled();
    sendArchiveResult(start.port, results);
  } catch (error, stack) {
    sendArchiveError(start.port, error, stack);
  }
}

class _EhViewerTagsRequest {
  const _EhViewerTagsRequest(this.dbPath);

  final String dbPath;
}

class _EhViewerComicsRequest {
  const _EhViewerComicsRequest(this.dbPath, this.tag);

  final String dbPath;
  final String tag;
}

Future<void> _ehViewerTagsIsolateMain(ArchiveWorkerStart start) async {
  final request = start.args as _EhViewerTagsRequest;
  try {
    start.throwIfCancelled();
    final db = sql.sqlite3.open(request.dbPath);
    final List<String> tags;
    try {
      tags = db
          .select("""
            SELECT * FROM DOWNLOAD_LABELS LB
            ORDER BY  LB.TIME DESC;
          """)
          .map((r) => r['LABEL'] as String)
          .toList();
    } finally {
      db.close();
    }
    start.throwIfCancelled();
    sendArchiveResult(start.port, tags);
  } catch (error, stack) {
    sendArchiveError(start.port, error, stack);
  }
}

Future<void> _ehViewerComicsIsolateMain(ArchiveWorkerStart start) async {
  final request = start.args as _EhViewerComicsRequest;
  try {
    start.throwIfCancelled();
    final db = sql.sqlite3.open(request.dbPath);
    final List<Map<String, Object?>> rows;
    try {
      final tag = request.tag;
      rows = db
          .select("""
              SELECT *
              FROM DOWNLOAD_DIRNAME DN
              LEFT JOIN DOWNLOADS DL
              ON DL.GID = DN.GID
              WHERE DL.LABEL ${tag == '' ? 'IS NULL' : '= ?'} AND DL.STATE = 3
              ORDER BY DL.TIME DESC
            """, tag == '' ? const [] : [tag])
          .map(
            (r) => <String, Object?>{
              'DIRNAME': r['DIRNAME'],
              'TITLE_JPN': r['TITLE_JPN'],
              'TITLE': r['TITLE'],
              'TIME': r['TIME'],
              'CATEGORY': r['CATEGORY'],
            },
          )
          .toList();
    } finally {
      db.close();
    }
    start.throwIfCancelled();
    sendArchiveResult(start.port, rows);
  } catch (error, stack) {
    sendArchiveError(start.port, error, stack);
  }
}
