import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart' show ChangeNotifier, VoidCallback;
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/image_extensions.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/archive_security.dart';
import 'package:venera/utils/translations.dart';

import 'file_downloader.dart';
import 'download_page.dart';

abstract class DownloadTask with ChangeNotifier {
  Future<void>? _activeRun;
  bool _resumeRequested = false;

  /// Includes final library/queue persistence, even after the row disappears.
  Future<void> get settled => _activeRun ?? Future<void>.value();

  void _runSerialized(
    Future<void> Function() action,
    void Function(String) onError,
  ) {
    if (_cancellingBackgroundTask != null) return;
    if (_activeRun != null) {
      if (isPaused) _resumeRequested = true;
      return;
    }
    _resumeRequested = false;
    _activeRun = Future<void>.sync(action)
        .catchError((Object error, StackTrace stack) {
          onError('Error: $error');
          Log.error('Download', error, stack);
        })
        .whenComplete(() {
          _activeRun = null;
          if (_resumeRequested && _cancellingBackgroundTask == null) resume();
        });
  }

  BackgroundTask? _backgroundTask;
  BackgroundTask? _cancellingBackgroundTask;

  String get backgroundTaskKey => 'download:${comicType.value}:$id';

  int get completedUnits => 0;
  int? get totalUnits => null;
  String? get progressLabel => null;

  bool get _inDownloadQueue => LocalManager().downloadingTasks.contains(this);

  bool get _isQueueHead =>
      _inDownloadQueue && LocalManager().downloadingTasks.first == this;

  late final BackgroundTaskAction _moveToFirstBackgroundAction =
      BackgroundTaskAction(
        kind: BackgroundTaskActionKind.moveToFirst,
        label: 'Move To First',
        onPressed: () => LocalManager().moveToFirst(this),
      );

  late final BackgroundTaskAction _cancelBackgroundAction =
      BackgroundTaskAction(
        kind: BackgroundTaskActionKind.cancel,
        label: 'Cancel',
        onPressed: cancel,
      );

  void trackBackgroundTask({bool queued = false}) {
    final previous = _backgroundTask;
    if (previous != null && !previous.isRunning) {
      BackgroundTasks.instance.discard(previous);
      _backgroundTask = null;
    }
    if (_backgroundTask?.isRunning != true) {
      BackgroundTasks.instance.discardFinished(backgroundTaskKey);
      final running = BackgroundTasks.instance.latest(backgroundTaskKey);
      if (running != null && running.isRunning) {
        _backgroundTask = running;
      } else {
        _backgroundTask = BackgroundTasks.instance.start(
          backgroundTaskKey,
          'Download: $title',
          cancellable: true,
        );
        _backgroundTask!.actionLabel = null;
        _backgroundTask!.onAction = null;
        _backgroundTask!.setPresentation(pinned: false);
      }
    }
    _backgroundTask!.onCancel = cancel;
    _updateBackgroundTask(queued: queued);
  }

  void refreshBackgroundTask() {
    if (_backgroundTask == null) return;
    _updateBackgroundTask(queued: _inDownloadQueue && !_isQueueHead);
  }

  List<BackgroundTaskAction> _backgroundActions({
    bool allowMoveToFirst = true,
  }) => [
    if (allowMoveToFirst && _inDownloadQueue && !_isQueueHead)
      _moveToFirstBackgroundAction,
    _cancelBackgroundAction,
  ];

  void _retryDownload() {
    if (_cancellingBackgroundTask != null) return;
    if (_inDownloadQueue) {
      LocalManager().retryTask(this);
    } else {
      resume();
    }
  }

  void _updateBackgroundTask({bool queued = false}) {
    final task = _backgroundTask;
    if (task == null) return;
    task.setTitle('Download: $title');
    final queueIndex = LocalManager().downloadingTasks.indexOf(this);
    task.setOrder(queueIndex >= 0 ? queueIndex : null);
    final waitingApproval = awaitingArchiveLimitApproval;
    final failed = isError && !task.cancelRequested;
    final queueQueued = queued || (_inDownloadQueue && !_isQueueHead);
    final active = !isPaused && !isError && !waitingApproval;
    final progressMessage = task.cancelRequested
        ? ''
        : queueQueued
        ? 'Queued'
        : isPaused && !isError && !waitingApproval
        ? 'Paused'
        : message;
    if (waitingApproval) {
      task.setPresentation(pinned: true);
      task.markWaiting(
        message: progressMessage,
        actionLabel: 'Allow once',
        onAction: allowArchiveLimitOnce,
        actions: _backgroundActions(allowMoveToFirst: false),
      );
      return;
    }
    if (failed) {
      final actions = _backgroundActions(allowMoveToFirst: false);
      task.actionLabel = 'Retry';
      task.onAction = _retryDownload;
      task.setPresentation(pinned: true);
      if (task.isRunning || task.isWaiting) {
        task.fail(message, actions: actions);
      } else if (task.status == BackgroundTaskStatus.failed) {
        task.setActions(actions);
      }
      return;
    }
    if (task.isRunning) {
      final actions = task.cancelRequested
          ? const <BackgroundTaskAction>[]
          : _backgroundActions();
      String? actionLabel;
      VoidCallback? onAction;
      if (!task.cancelRequested) {
        if (active) {
          actionLabel = 'Pause';
          onAction = pause;
        } else if (isPaused &&
            !waitingApproval &&
            !failed &&
            (_isQueueHead || !_inDownloadQueue)) {
          actionLabel = 'Start';
          onAction = resume;
        }
      }
      task.actionLabel = actionLabel;
      task.onAction = onAction;
      task.update(
        completed: completedUnits,
        total: totalUnits,
        message: progressMessage,
        detailSuffix: active && !task.cancelRequested && speed > 0
            ? '${bytesToReadableString(speed)}/s'
            : '',
        progressLabel: progressLabel ?? '',
        paused:
            isPaused &&
            !queueQueued &&
            !waitingApproval &&
            !failed &&
            !task.cancelRequested,
        queued: queueQueued && !task.cancelRequested,
        actions: actions,
      );
    }
  }

  void completeBackgroundTask() {
    final task = _backgroundTask;
    if (task == null) return;
    task.actionLabel = null;
    task.onAction = null;
    task.onCancel = null;
    task.setActions(const []);
    task.finish(message: '');
  }

  /// Drops a parked entry's action so it cannot fire after the fact.
  void _clearBackgroundAction() {
    final task = _backgroundTask;
    if (task == null) return;
    task.actionLabel = null;
    task.onAction = null;
    task.setActions(const []);
    task.setPresentation(pinned: false);
  }

  void failBackgroundTask(Object error) {
    final task = _backgroundTask;
    if (task == null) return;
    task.actionLabel = null;
    task.onAction = null;
    task.onCancel = null;
    task.fail(error);
  }

  void _requestBackgroundCancellation() {
    _resumeRequested = false;
    final task = _backgroundTask;
    if (task == null) return;
    final cancellableTask =
        task.isRunning ||
        task.isWaiting ||
        task.status == BackgroundTaskStatus.failed;
    if (!cancellableTask) return;
    _cancellingBackgroundTask = task;
    task.beginCancellation();
  }

  void _finishBackgroundCancellation() {
    final task = _cancellingBackgroundTask;
    _cancellingBackgroundTask = null;
    if (task == null) return;
    task.onCancel = null;
    task.setPresentation(pinned: false);
    task.finish();
  }

  @override
  void notifyListeners() {
    _updateBackgroundTask();
    super.notifyListeners();
  }

  double get progress;

  bool get isError;

  bool get isPaused;

  int get speed;

  void cancel();

  void pause();

  void resume();

  String get title;

  String? get cover;

  String get message;

  /// Whether extraction stopped on the archive size budget and waits for the
  /// user to allow that one archive. Only archive downloads use it.
  bool get awaitingArchiveLimitApproval => false;

  ArchiveLimitKind? get pendingArchiveLimitKind => null;

  int? get pendingArchiveRequiredBytes => null;

  int? get pendingArchiveLimitBytes => null;

  void allowArchiveLimitOnce() {}

  String? path;

  /// Whether this download should be recompressed to JPEG XL when it finishes.
  /// Null follows the global auto-compress setting.
  bool? get convertToJxl => null;

  Map<String, dynamic> toJson();

  LocalComic toLocalComic();

  String get id;

  ComicType get comicType;

  static DownloadTask? fromJson(Map<String, dynamic> json) {
    switch (json["type"]) {
      case "ImagesDownloadTask":
        return ImagesDownloadTask.fromJson(json);
      case "ArchiveDownloadTask":
        return ArchiveDownloadTask.fromJson(json);
      default:
        return null;
    }
  }

  static String? restoreManagedPath(Object? value) {
    if (value == null) return null;
    if (value is! String ||
        value.isEmpty ||
        value.length > 4096 ||
        !LocalManager().isManagedPath(value)) {
      throw const FormatException(
        'Download task path is outside local storage',
      );
    }
    return value;
  }

  @override
  bool operator ==(Object other) {
    return other is DownloadTask &&
        other.id == id &&
        other.comicType == comicType;
  }

  @override
  int get hashCode => Object.hash(id, comicType);
}

class ImagesDownloadTask extends DownloadTask with _TransferSpeedMixin {
  // 1x1 transparent PNG used to keep page order when an image is skipped.
  static const _skippedImagePlaceholderBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=';

  final ComicSource source;

  final String comicId;

  ComicDetails? comic;

  final List<String>? chapters;

  final bool replace;

  @override
  final bool? convertToJxl;

  /// Chapters whose staging directory has already been published. Persisted so
  /// a resume after publishing does not download the chapter a second time.
  final _published = <String>{};

  @override
  String get id => comicId;

  @override
  ComicType get comicType => ComicType(source.key.hashCode);

  String? comicTitle;

  bool _createdDownloadDirectory = false;

  ImagesDownloadTask({
    required this.source,
    required this.comicId,
    this.comic,
    this.chapters,
    this.comicTitle,
    this.replace = false,
    this.convertToJxl,
  });

  @override
  void cancel() {
    _requestBackgroundCancellation();
    _isRunning = false;
    stopRecorder();
    LocalManager().removeTask(this);
    final downloadPath = path;
    var local = LocalManager().find(id, comicType);
    unawaited(
      Future.sync(() async {
            await _cancelPendingDownloads();
            if (downloadPath == null) {
              return;
            }
            if (local == null &&
                _createdDownloadDirectory &&
                await LocalManager().isManagedPathAsync(downloadPath)) {
              try {
                await Directory(downloadPath).delete(recursive: true);
              } catch (e, s) {
                (_cancellingBackgroundTask ?? _backgroundTask)?.addError(
                  'Failed to delete directory: $e',
                );
                Log.error("Download", "Failed to delete directory: $e", s);
              }
            } else if (replace) {
              // The old copy is still the published one; only the staged new
              // pages are partial.
              await _stagingRoot(
                downloadPath,
              ).deleteIgnoreError(recursive: true);
            } else if (local != null &&
                local.managedByApp &&
                chapters != null) {
              for (var c in chapters!) {
                var dir = Directory(
                  FilePath.join(
                    downloadPath,
                    LocalManager.getChapterDirectoryName(c),
                  ),
                );
                try {
                  if (await dir.exists() &&
                      await LocalManager().isManagedPathAsync(dir.path)) {
                    await dir.delete(recursive: true);
                  }
                } catch (e, s) {
                  (_cancellingBackgroundTask ?? _backgroundTask)?.addError(
                    'Failed to delete chapter directory: $e',
                  );
                  Log.error(
                    "Download",
                    "Failed to delete chapter directory ${dir.path}: $e",
                    s,
                  );
                }
              }
            }
          })
          .catchError((e, s) {
            (_cancellingBackgroundTask ?? _backgroundTask)?.addError(
              'Failed to cancel download cleanup: $e',
            );
            Log.error("Download", "Failed to cancel download cleanup: $e", s);
          })
          .whenComplete(_finishBackgroundCancellation),
    );
  }

  Future<void> _cancelPendingDownloads() async {
    var pendingTasks = tasks.values.toList();
    for (var i = 0; i < pendingTasks.length; i++) {
      if (!pendingTasks[i].isComplete) {
        pendingTasks[i].cancel();
        await pendingTasks[i].wait();
      }
    }
  }

  @override
  String? get cover => _cover ?? comic?.cover;

  @override
  String get message => _message;

  @override
  void pause() {
    _resumeRequested = false;
    if (isPaused) {
      return;
    }
    _isRunning = false;
    _message = "Paused";
    _currentSpeed = 0;
    var shouldMove = <int>[];
    for (var entry in tasks.entries) {
      if (!entry.value.isComplete) {
        entry.value.cancel();
        shouldMove.add(entry.key);
      }
    }
    for (var i in shouldMove) {
      tasks.remove(i);
    }
    stopRecorder();
    notifyListeners();
  }

  @override
  double get progress => _totalCount == 0 ? 0 : _downloadedCount / _totalCount;

  @override
  int get completedUnits => _downloadedCount;
  @override
  int? get totalUnits => _totalCount > 0 ? _totalCount : null;

  bool _isRunning = false;

  bool _isError = false;

  String _message = "Fetching comic info";

  String? _cover;

  Map<String, List<String>>? _images;

  int _downloadedCount = 0;

  int _totalCount = 0;

  int _index = 0;

  int _chapter = 0;

  int _skippedImageCount = 0;

  var tasks = <int, _ImageDownloadWrapper>{};

  static const _downloadInfoFileName = ".venera_download.json";

  bool _isThisTaskInfo(Map<String, dynamic> info) {
    return info["id"] == comicId && info["type"] == comicType.value;
  }

  Future<Directory?> _findReusableDirectory() async {
    if (comic == null) {
      return null;
    }
    var existingLocal = LocalManager().find(comicId, comicType);
    if (existingLocal != null) {
      return Directory(
        FilePath.join(LocalManager().path, existingLocal.directory),
      );
    }
    try {
      await for (var entity in Directory(LocalManager().path).list()) {
        if (entity is! Directory) {
          continue;
        }
        var infoFile = entity.joinFile(_downloadInfoFileName);
        if (!await infoFile.exists()) {
          continue;
        }
        try {
          var info = jsonDecode(utf8.decode(await infoFile.readAsBytes()));
          if (info is Map<String, dynamic> && _isThisTaskInfo(info)) {
            return entity;
          }
        } catch (e, s) {
          Log.error(
            "Download",
            "Failed to read download info ${infoFile.path}: $e",
            s,
          );
        }
      }
    } catch (e, s) {
      Log.error("Download", "Failed to find reusable directory: $e", s);
    }

    try {
      const comicDirectoryMaxLength = 80;
      var directoryTitle = comic!.title;
      if (directoryTitle.length > comicDirectoryMaxLength) {
        directoryTitle = directoryTitle.substring(0, comicDirectoryMaxLength);
      }
      var baseName = sanitizeFileName(directoryTitle);
      await for (var entity in Directory(LocalManager().path).list()) {
        if (entity is! Directory) {
          continue;
        }
        var name = entity.name;
        var mayBePreviousDownload =
            name == baseName ||
            (name.startsWith("$baseName(") && name.endsWith(")"));
        if (mayBePreviousDownload && !await entity.list().isEmpty) {
          return entity;
        }
      }
    } catch (e, s) {
      Log.error(
        "Download",
        "Failed to find existing download directory: $e",
        s,
      );
    }
    return null;
  }

  Future<void> _writeDownloadInfo() async {
    if (path == null || comic == null) {
      return;
    }
    try {
      var file = Directory(path!).joinFile(_downloadInfoFileName);
      await file.writeAsBytes(
        utf8.encode(
          jsonEncode({
            "id": comicId,
            "type": comicType.value,
            "source": source.key,
            "title": comic!.title,
          }),
        ),
      );
    } catch (e, s) {
      Log.error("Download", "Failed to write download info: $e", s);
    }
  }

  Future<void> _deleteDownloadInfo() async {
    if (path == null) {
      return;
    }
    await Directory(path!).joinFile(_downloadInfoFileName).deleteIgnoreError();
  }

  Directory _chapterDirectory(String chapterId) {
    return Directory(
      FilePath.join(path!, LocalManager.getChapterDirectoryName(chapterId)),
    );
  }

  /// Root of the staging area used by a re-download. It lives inside the
  /// comic directory, which keeps it on the same file system and out of the
  /// image listings, whose names never start with a dot.
  Directory _stagingRoot([String? atPath]) =>
      Directory(FilePath.join(atPath ?? path!, '.redownload'));

  /// Where a re-download writes before it replaces the published chapter.
  /// The old files stay readable until the new chapter is complete, so a
  /// cancel or a crash never loses a chapter that was already downloaded.
  Directory _stagingDirectory(String chapterId) {
    if (comic?.chapters == null) {
      return Directory(FilePath.join(_stagingRoot().path, 'root'));
    }
    return Directory(
      FilePath.join(
        _stagingRoot().path,
        LocalManager.getChapterDirectoryName(chapterId),
      ),
    );
  }

  Directory _currentSaveDirectory() {
    if (comic!.chapters != null) {
      final chapterId = _images!.keys.elementAt(_chapter);
      return replace
          ? _stagingDirectory(chapterId)
          : _chapterDirectory(chapterId);
    }
    return replace ? _stagingDirectory('') : Directory(path!);
  }

  static const _pageExtensions = imageExtensions;

  /// Whether [name] is one of the page files the reader lists. Covers, hidden
  /// markers and unrelated files are kept when a chapterless comic publishes
  /// a re-download over its own directory.
  bool _isPageFile(String name) {
    if (name.startsWith('.')) return false;
    final lower = name.toLowerCase();
    if (lower.startsWith('cover.')) return false;
    return _pageExtensions.contains(lower.split('.').last);
  }

  /// Publishes a fully downloaded staging directory over the old chapter.
  /// Chaptered comics swap the chapter directories; a chapterless comic keeps
  /// its cover and download marker and swaps only the page files.
  Future<void> _publishReplacedChapter(String chapterId) async {
    final staging = _stagingDirectory(chapterId);
    if (!await staging.exists()) return;
    if (comic!.chapters != null) {
      final target = _chapterDirectory(chapterId);
      await target.deleteIgnoreError(recursive: true);
      await staging.rename(target.path);
      return;
    }
    final target = Directory(path!);
    final stalePages = <File>[];
    await for (final entity in target.list(followLinks: false)) {
      if (entity is File && _isPageFile(entity.name)) {
        stalePages.add(entity);
      }
    }
    for (final page in stalePages) {
      await page.deleteIgnoreError();
    }
    final stagedPages = <FileSystemEntity>[];
    await for (final entity in staging.list(followLinks: false)) {
      stagedPages.add(entity);
    }
    for (final entity in stagedPages) {
      await entity.rename(FilePath.join(target.path, entity.name));
    }
    await staging.deleteIgnoreError(recursive: true);
  }

  Iterable<String> _requestedChapterIds() sync* {
    var comicChapters = comic?.chapters;
    if (comicChapters == null) {
      return;
    }
    var selectedChapters = chapters?.toSet();
    for (var chapterId in comicChapters.ids) {
      if (selectedChapters == null || selectedChapters.contains(chapterId)) {
        yield chapterId;
      }
    }
  }

  List<String> _chapterIdsNeedingImageList() {
    if (comic?.chapters == null) {
      return const [];
    }
    var images = _images;
    return _requestedChapterIds()
        .where((id) => images?[id]?.isNotEmpty != true)
        .toList();
  }

  void _refreshTotalCount() {
    _totalCount =
        _images?.values.fold<int>(
          0,
          (total, images) => total + images.length,
        ) ??
        0;
  }

  int _countDownloadedPagesOnDisk() {
    var images = _images;
    if (path == null || images == null) {
      return 0;
    }
    var total = 0;
    if (comic?.chapters == null) {
      var pages = images[''];
      if (pages != null) {
        var directory = replace && !_published.contains('')
            ? _stagingDirectory('')
            : Directory(path!);
        total += _downloadedPageIndexes(directory, pages.length).length;
      }
      return total;
    }
    for (var chapterId in _requestedChapterIds()) {
      var pages = images[chapterId];
      if (pages == null) {
        continue;
      }
      var directory = replace && !_published.contains(chapterId)
          ? _stagingDirectory(chapterId)
          : _chapterDirectory(chapterId);
      total += _downloadedPageIndexes(directory, pages.length).length;
    }
    return total;
  }

  void _refreshDownloadedCountFromDisk() {
    _downloadedCount = _countDownloadedPagesOnDisk();
  }

  Future<void> _writeSkippedImagePlaceholder(
    Directory saveTo,
    int index,
    Object error,
  ) async {
    if (!saveTo.existsSync()) {
      saveTo.createSync(recursive: true);
    }
    var file = saveTo.joinFile("$index.png");
    await file.writeAsBytes(base64Decode(_skippedImagePlaceholderBase64));
    var errorFile = saveTo.joinFile(".$index.error.txt");
    await errorFile.writeAsBytes(utf8.encode(error.toString()));
    _skippedImageCount++;
  }

  Set<int> _downloadedPageIndexes(Directory directory, int expectedCount) {
    if (!directory.existsSync()) {
      return const {};
    }
    try {
      var indexes = <int>{};
      for (var entity in directory.listSync()) {
        if (entity is! File) {
          continue;
        }
        if (entity.name.startsWith('cover.') || entity.name.startsWith('.')) {
          continue;
        }
        // SAF listing handles use child-query URIs. Reopen the document by
        // path before querying its size, or valid images can report zero.
        if (File(entity.path).lengthSync() <= 0) {
          continue;
        }
        var index = int.tryParse(entity.basenameWithoutExt);
        if (index != null && index >= 0 && index < expectedCount) {
          if (File(
            FilePath.join(directory.path, ".$index.error.txt"),
          ).existsSync()) {
            continue;
          }
          indexes.add(index);
        }
      }
      return indexes;
    } catch (e, s) {
      Log.error("Download", "Failed to check downloaded files: $e", s);
      return const {};
    }
  }

  bool _hasDownloadedPages(Directory directory, int expectedCount) {
    if (expectedCount == 0) {
      return false;
    }
    // A placeholder is kept for a failed image so page order remains stable,
    // but the chapter must not be marked downloaded until that image succeeds.
    if (directory.existsSync() &&
        directory.listSync().whereType<File>().any(
          (file) => file.name.endsWith('.error.txt'),
        )) {
      return false;
    }
    return _downloadedPageIndexes(directory, expectedCount).length >=
        expectedCount;
  }

  List<String> _downloadedChapterIds() {
    if (comic?.chapters == null || path == null || _images == null) {
      return [];
    }
    var downloadedChapters = <String>[];
    for (var chapterId in _requestedChapterIds()) {
      var images = _images![chapterId];
      if (images == null || images.isEmpty) {
        continue;
      }
      var directory = Directory(
        FilePath.join(path!, LocalManager.getChapterDirectoryName(chapterId)),
      );
      if (_hasDownloadedPages(directory, images.length)) {
        downloadedChapters.add(chapterId);
      }
    }
    return downloadedChapters;
  }

  String? _downloadCompletionError() {
    var images = _images;
    if (images == null || images.isEmpty) {
      return "Error: No image list found";
    }
    if (_totalCount == 0) {
      return "Error: Image list is empty";
    }
    if (comic?.chapters == null) {
      var pages = images[''];
      if (pages == null || pages.isEmpty) {
        return "Error: Image list is empty";
      }
      if (!_hasDownloadedPages(Directory(path!), pages.length)) {
        return "Error: Downloaded images are incomplete";
      }
      if (replace &&
          !_published.contains('') &&
          !_hasDownloadedPages(_stagingDirectory(''), pages.length)) {
        // The old pages are complete, but the replacement never published
        // because a page was skipped. Keep the old copy and report failure.
        return "Error: Downloaded images are incomplete";
      }
      return null;
    }
    var requestedChapters = _requestedChapterIds().toList();
    if (requestedChapters.isEmpty) {
      return "Error: No chapters to download";
    }
    if (_chapterIdsNeedingImageList().isNotEmpty) {
      return "Error: Image list is incomplete";
    }
    if (_downloadedChapterIds().length != requestedChapters.length) {
      return "Error: Downloaded chapters are incomplete";
    }
    if (replace) {
      // A chapter whose staged copy still has failed pages keeps the old
      // chapter in place (see the publish step), so the task must not report
      // success while the requested quality was not published for it.
      for (final chapterId in requestedChapters) {
        if (_published.contains(chapterId)) continue;
        final pages = _images![chapterId];
        if (pages == null || pages.isEmpty) continue;
        if (!_hasDownloadedPages(_stagingDirectory(chapterId), pages.length)) {
          return "Error: Downloaded chapters are incomplete";
        }
      }
    }
    return null;
  }

  int get _maxConcurrentTasks {
    final value = appdata.settings["downloadThreads"];
    if (value is! num || !value.isFinite) {
      return 1;
    }
    return value.toInt().clamp(1, 32);
  }

  void _scheduleTasks([Set<int>? downloadedPages]) {
    if (!_isRunning || _chapter >= _images!.length) {
      return;
    }
    var images = _images![_images!.keys.elementAt(_chapter)]!;
    var downloading = 0;
    var saveTo = _currentSaveDirectory();
    if (!saveTo.existsSync()) {
      saveTo.createSync(recursive: true);
    }
    downloadedPages ??= _downloadedPageIndexes(saveTo, images.length);
    for (var i = _index; i < images.length; i++) {
      if (downloadedPages.contains(i)) {
        continue;
      }
      if (downloading >= _maxConcurrentTasks) {
        return;
      }
      if (tasks[i] != null) {
        if (!tasks[i]!.isComplete) {
          downloading++;
        }
        if (tasks[i]!.error == null) {
          continue;
        }
      }
      var task = _ImageDownloadWrapper(
        this,
        _images!.keys.elementAt(_chapter),
        images[i],
        saveTo,
        i,
      );
      tasks[i] = task;
      final scheduledChapter = _chapter;
      task
          .wait()
          .then((task) {
            if (_isRunning &&
                task.isComplete &&
                scheduledChapter == _chapter &&
                identical(tasks[i], task)) {
              _scheduleTasks(downloadedPages);
            }
          })
          .catchError((Object error, StackTrace stack) {
            _setError('Error: $error');
            Log.error('Download', error, stack);
          });
      downloading++;
    }
  }

  @override
  void resume() {
    _runSerialized(_resume, _setError);
  }

  Future<void> _resume() async {
    if (_isRunning) return;
    comicTitle ??= comic?.title;
    _isError = false;
    _message = "Resuming";
    _isRunning = true;
    trackBackgroundTask();
    await _cancelPendingDownloads();
    if (!_isRunning) return;
    tasks.clear();
    _chapter = 0;
    _index = 0;
    _skippedImageCount = 0;
    notifyListeners();
    runRecorder();

    if (comic == null) {
      _message = "Fetching comic info...";
      notifyListeners();
      var res = await _runWithRetry(() async {
        var r = await source.loadComicInfo!(comicId);
        if (r.error) {
          throw r.errorMessage!;
        } else {
          return r.data;
        }
      }, shouldContinue: () => _isRunning);
      if (!_isRunning) {
        return;
      }
      if (res.error) {
        _setError("Error: ${res.errorMessage}");
        return;
      } else {
        comic = res.data;
        comicTitle = res.data.title;
        notifyListeners();
      }
    }

    if (path == null) {
      try {
        var dir =
            await _findReusableDirectory() ??
            await LocalManager().findValidDirectory(
              comicId,
              comicType,
              comic!.title,
            );
        final existed = await dir.exists();
        if (!existed) {
          await dir.create();
        }
        path = dir.path;
        _createdDownloadDirectory = !existed;
      } catch (e, s) {
        Log.error("Download", e.toString(), s);
        _setError("Error: $e");
        return;
      }
    }

    if (path == null || !await LocalManager().isManagedPathAsync(path!)) {
      _setError("Error: Download path is outside local storage");
      return;
    }

    await _writeDownloadInfo();
    await LocalManager().saveCurrentDownloadingTasks();

    if (_cover == null) {
      _message = "Downloading cover";
      notifyListeners();
      var res = await _runWithRetry(() async {
        Uint8List? data;
        await for (var progress in ImageDownloader.loadThumbnail(
          comic!.cover,
          source.key,
        )) {
          if (progress.imageBytes != null) {
            data = progress.imageBytes;
          }
        }
        if (data == null) {
          throw "Failed to download cover";
        }
        var fileType = detectFileType(data);
        var file = File(FilePath.join(path!, "cover${fileType.ext}"));
        file.writeAsBytesSync(data);
        return "file://${file.path}";
      }, shouldContinue: () => _isRunning);
      if (!_isRunning) {
        return;
      }
      if (res.error) {
        Log.error("Download", res.errorMessage!);
        _setError("Error: ${res.errorMessage}");
        return;
      } else {
        _cover = res.data;
        notifyListeners();
      }
      await LocalManager().saveCurrentDownloadingTasks();
    }

    var shouldFetchImages =
        _images == null ||
        (comic!.chapters == null
            ? _images!['']?.isNotEmpty != true
            : _chapterIdsNeedingImageList().isNotEmpty);
    if (shouldFetchImages) {
      if (comic!.chapters == null) {
        _message = "Fetching image list";
        notifyListeners();
        var res = await _runWithRetry(() async {
          var r = await source.loadComicPages!(comicId, null);
          if (r.error) {
            throw r.errorMessage!;
          } else {
            return r.data;
          }
        }, shouldContinue: () => _isRunning);
        if (!_isRunning) {
          return;
        }
        if (res.error) {
          Log.error("Download", res.errorMessage!);
          _setError("Error: ${res.errorMessage}");
          return;
        } else {
          _images = {'': res.data};
          _refreshTotalCount();
        }
      } else {
        _images ??= {};
        _refreshTotalCount();
        int cpCount = 0;
        var chaptersNeedingImageList = _chapterIdsNeedingImageList();
        int totalCpCount = chaptersNeedingImageList.length;
        for (var i in chaptersNeedingImageList) {
          _message = "Fetching image list ($cpCount/$totalCpCount)";
          notifyListeners();
          var res = await _runWithRetry(() async {
            var r = await source.loadComicPages!(comicId, i);
            if (r.error) {
              throw r.errorMessage!;
            } else {
              return r.data;
            }
          }, shouldContinue: () => _isRunning);
          if (!_isRunning) {
            return;
          }
          if (res.error) {
            Log.error("Download", res.errorMessage!);
            _setError("Error: ${res.errorMessage}");
            return;
          } else {
            _images![i] = res.data;
            _refreshTotalCount();
          }
          cpCount++;
        }
      }
      _refreshTotalCount();
      _message = "";
      notifyListeners();
      await LocalManager().saveCurrentDownloadingTasks();
    } else {
      _refreshTotalCount();
    }
    _refreshDownloadedCountFromDisk();
    _message = "";
    notifyListeners();

    if (!_isRunning) return;

    while (_chapter < _images!.length) {
      final chapterId = _images!.keys.elementAt(_chapter);
      if (_published.contains(chapterId)) {
        _index = 0;
        _chapter++;
        continue;
      }
      var images = _images![chapterId]!;
      var saveTo = _currentSaveDirectory();
      if (!saveTo.existsSync()) {
        saveTo.createSync(recursive: true);
      }
      var downloadedPages = _downloadedPageIndexes(saveTo, images.length);
      tasks.clear();
      while (_index < images.length) {
        if (downloadedPages.contains(_index)) {
          _index++;
          _message = "";
          LocalManager().scheduleCurrentDownloadingTasksSave();
          continue;
        }
        _scheduleTasks(downloadedPages);
        var task = tasks[_index]!;
        await task.wait();
        if (isPaused) {
          return;
        }
        if (task.error != null) {
          Log.error("Download", task.error.toString());
          _setError("Error: ${task.error}");
          return;
        }
        if (task.skippedError != null) {
          _backgroundTask?.addError(
            'Page ${task.index + 1}: ${task.skippedError}',
          );
          Log.error("Download", "Skipped image: ${task.skippedError}");
        }
        _index++;
        _downloadedCount++;
        downloadedPages.add(task.index);
        _message = "";
        _updateBackgroundTask();
        LocalManager().scheduleCurrentDownloadingTasksSave();
      }
      if (replace) {
        // Finish the swap only when every page is really present: a skipped
        // page keeps its placeholder and the old chapter must survive until a
        // retry replaces it with a complete one.
        if (_hasDownloadedPages(saveTo, images.length)) {
          await _publishReplacedChapter(chapterId);
          _published.add(chapterId);
          await LocalManager().saveCurrentDownloadingTasks();
        }
      }
      _index = 0;
      _chapter++;
      if (isPaused) return;
    }

    var completionError = _downloadCompletionError();
    if (completionError != null) {
      _setError(completionError);
      return;
    }

    if (replace) {
      await _stagingRoot().deleteIgnoreError(recursive: true);
    }
    await _deleteDownloadInfo();
    await LocalManager().completeTask(this);
    _isRunning = false;
    stopRecorder();
  }

  @override
  void onNextSecond(Timer t) {
    notifyListeners();
    super.onNextSecond(t);
  }

  void _setError(String message) {
    _isRunning = false;
    _isError = true;
    _message = message;
    notifyListeners();
    stopRecorder();
  }

  @override
  int get speed => currentSpeed;

  @override
  String get title => comic?.title ?? comicTitle ?? "Loading...";

  @override
  Map<String, dynamic> toJson() {
    return {
      "type": "ImagesDownloadTask",
      "source": source.key,
      "comicId": comicId,
      "comic": comic?.toJson(),
      "comicTitle": comicTitle,
      "chapters": chapters,
      "path": path,
      "cover": _cover,
      "images": _images,
      "downloadedCount": _downloadedCount,
      "skippedImageCount": _skippedImageCount,
      "totalCount": _totalCount,
      "index": _index,
      "chapter": _chapter,
      "replace": replace,
      "convertToJxl": convertToJxl,
      "published": _published.toList(),
    };
  }

  static ImagesDownloadTask? fromJson(Map<String, dynamic> json) {
    if (json["type"] != "ImagesDownloadTask") {
      return null;
    }

    Map<String, List<String>>? images;
    if (json["images"] != null) {
      images = {};
      for (var entry in json["images"].entries) {
        images[entry.key] = List<String>.from(entry.value);
      }
    }

    final source = ComicSource.find(json["source"]);
    if (source == null) return null;
    final comic = json["comic"] == null
        ? null
        : ComicDetails.fromJson(json["comic"]);
    return ImagesDownloadTask(
        source: source,
        comicId: json["comicId"],
        comic: comic,
        comicTitle: json["comicTitle"] is String
            ? json["comicTitle"] as String
            : comic?.title,
        chapters: ListOrNull.from(json["chapters"]),
        replace: json["replace"] == true,
        convertToJxl: json["convertToJxl"] is bool
            ? json["convertToJxl"] as bool
            : null,
      )
      ..path = DownloadTask.restoreManagedPath(json["path"])
      .._cover = json["cover"]
      .._images = images
      .._downloadedCount = json["downloadedCount"]
      .._skippedImageCount = json["skippedImageCount"] ?? 0
      .._totalCount = json["totalCount"]
      .._index = json["index"]
      .._chapter = json["chapter"]
      .._published.addAll(
        (json["published"] as List?)?.cast<String>() ?? const [],
      );
  }

  @override
  bool get isError => _isError;

  @override
  bool get isPaused => !_isRunning;

  @override
  LocalComic toLocalComic() {
    return LocalComic(
      id: comic!.id,
      title: title,
      subtitle: comic!.subTitle ?? '',
      tags: comic!.tags.entries.expand((e) {
        return e.value.map((v) => "${e.key}:$v");
      }).toList(),
      directory: Directory(path!).name,
      chapters: comic!.chapters,
      cover: File(_cover!.split("file://").last).name,
      comicType: ComicType(source.key.hashCode),
      downloadedChapters: _downloadedChapterIds(),
      createdAt: DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is ImagesDownloadTask) {
      return other.comicId == comicId && other.source.key == source.key;
    }
    return false;
  }

  @override
  int get hashCode => Object.hash(comicId, source.key);
}

Future<Res<T>> _runWithRetry<T>(
  Future<T> Function() task, {
  int retry = 6,
  bool Function()? shouldContinue,
}) async {
  for (var i = 0; i < retry; i++) {
    if (shouldContinue != null && !shouldContinue()) {
      return const Res.error("Canceled");
    }
    try {
      return Res(await task());
    } catch (e) {
      if (i == retry - 1) {
        return Res.error(e.toString());
      }
      await Future.delayed(Duration(seconds: (i + 1).clamp(1, 30)));
    }
  }
  throw UnimplementedError();
}

class _ImageDownloadWrapper {
  final ImagesDownloadTask task;

  final String chapter;

  final int index;

  final String image;

  final Directory saveTo;

  _ImageDownloadWrapper(
    this.task,
    this.chapter,
    this.image,
    this.saveTo,
    this.index,
  ) {
    start();
  }

  bool isComplete = false;

  String? error;

  String? skippedError;

  bool isCancelled = false;

  void cancel() {
    isCancelled = true;
    var pendingWrite = _pendingWrite;
    if (pendingWrite == null) {
      _completeWaiters();
    } else {
      unawaited(pendingWrite.catchError((_) {}).whenComplete(_completeWaiters));
    }
  }

  var completers = <Completer<_ImageDownloadWrapper>>[];

  var retry = 6;

  Future<void>? _pendingWrite;

  void _completeWaiters() {
    for (var c in completers) {
      if (!c.isCompleted) {
        c.complete(this);
      }
    }
    completers.clear();
  }

  void start() async {
    int lastBytes = 0;
    try {
      await for (var p in ImageDownloader.loadComicImageUnwrapped(
        image,
        task.source.key,
        task.comicId,
        chapter,
        cacheResult: false,
      )) {
        if (isCancelled) {
          return;
        }
        task.onData(p.currentBytes - lastBytes);
        lastBytes = p.currentBytes;
        if (p.imageBytes != null) {
          var fileType = detectFileType(p.imageBytes!);
          var file = saveTo.joinFile("$index${fileType.ext}");
          var pendingWrite = writeDownloadedPage(file, index, p.imageBytes!);
          _pendingWrite = pendingWrite;
          try {
            await pendingWrite;
          } finally {
            _pendingWrite = null;
          }
          if (isCancelled) {
            _completeWaiters();
            return;
          }
          isComplete = true;
          _completeWaiters();
        }
      }
    } catch (e, s) {
      if (isCancelled) {
        _completeWaiters();
        return;
      }
      Log.error("Download", e.toString(), s);
      retry--;
      if (retry > 0) {
        unawaited(
          Future.delayed(Duration(seconds: _retryDelaySeconds())).then((_) {
            if (!isCancelled) {
              start();
            }
          }),
        );
        return;
      }
      try {
        await task._writeSkippedImagePlaceholder(saveTo, index, e);
        skippedError = e.toString();
        isComplete = true;
      } catch (writeError, stackTrace) {
        Log.error("Download", writeError.toString(), stackTrace);
        error = "$e\nFailed to write skipped image placeholder: $writeError";
      }
      _completeWaiters();
    }
  }

  int _retryDelaySeconds() {
    var usedRetries = 6 - retry;
    return usedRetries.clamp(1, 30);
  }

  Future<_ImageDownloadWrapper> wait() {
    if (isComplete || error != null || (isCancelled && _pendingWrite == null)) {
      return Future.value(this);
    }
    var c = Completer<_ImageDownloadWrapper>();
    completers.add(c);
    return c.future;
  }
}

abstract mixin class _TransferSpeedMixin {
  int _bytesSinceLastSecond = 0;

  int _currentSpeed = 0;

  int get currentSpeed => _currentSpeed;

  Timer? timer;

  void onData(int length) {
    if (timer == null) return;
    if (length < 0) {
      return;
    }
    _bytesSinceLastSecond += length;
  }

  void onNextSecond(Timer t) {
    _currentSpeed = _bytesSinceLastSecond;
    _bytesSinceLastSecond = 0;
  }

  void runRecorder() {
    if (timer != null) {
      timer!.cancel();
    }
    _bytesSinceLastSecond = 0;
    timer = Timer.periodic(const Duration(seconds: 1), onNextSecond);
  }

  void stopRecorder() {
    timer?.cancel();
    timer = null;
    _currentSpeed = 0;
    _bytesSinceLastSecond = 0;
  }
}

class ArchiveDownloadTask extends DownloadTask {
  final String archiveUrl;

  final ComicDetails comic;

  final bool replace;

  @override
  final bool? convertToJxl;

  late ComicSource source;

  /// Download comic by archive url
  ///
  /// Currently only support zip file and comics without chapters.
  ///
  /// [limits] overrides the device setting for this task. Production callers
  /// leave it null; tests use it to exercise small budgets.
  ArchiveDownloadTask(
    this.archiveUrl,
    this.comic, {
    this.replace = false,
    this.convertToJxl,
    ArchiveLimits? limits,
  }) : _configuredLimits = limits {
    source = ComicSource.find(comic.sourceKey)!;
  }

  FileDownloader? _downloader;
  Future<void>? _extracting;
  Future<void>? _inspecting;
  ArchiveCancelToken? _extractionCancel;
  bool _extractingActive = false;
  int _extractionCompleted = 0;
  int _extractionTotal = 0;

  bool _createdDownloadDirectory = false;

  final ArchiveLimits? _configuredLimits;

  /// Size budget before any confirmation, either injected or from settings.
  ArchiveLimits get _baseLimits =>
      _configuredLimits ?? ArchiveLimits.fromSettings();

  /// One-archive allowance granted by [allowArchiveLimitOnce]. In memory only:
  /// the queue file never stores a permission.
  ArchiveLimits? _oneOffLimits;

  ArchiveInspection? _pendingInspection;
  ArchiveLimitKind? _pendingKind;
  int _pendingRequiredBytes = 0;
  int _pendingLimitBytes = 0;
  bool _awaitingLimitApproval = false;

  String get _taskKey {
    var hash = 0x811c9dc5;
    for (final codeUnit in '$id:${comicType.value}:$archiveUrl'.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash.toRadixString(16);
  }

  File get _archiveFile =>
      File(FilePath.join(App.dataPath, 'archive_downloading_$_taskKey.zip'));

  File get _archiveStatusFile => File('${_archiveFile.path}.download');

  String _message = "Fetching comic info";

  bool _isRunning = false;

  bool _isError = false;

  void _setError(String message) {
    _isRunning = false;
    _isError = true;
    _speed = 0;
    _message = message;
    _clearLimitApproval();
    // A failed attempt must not reuse the confirmation given to the previous
    // one: the next try asks again.
    _oneOffLimits = null;
    notifyListeners();
    Log.error("Download", message);
  }

  void _clearLimitApproval() {
    _awaitingLimitApproval = false;
    _pendingInspection = null;
    _pendingKind = null;
    _pendingRequiredBytes = 0;
    _pendingLimitBytes = 0;
  }

  void _finishWaitingBackgroundTask() {
    final task = _backgroundTask;
    if (task == null || !task.isWaiting) return;
    task.finish(message: '');
  }

  Future<void> _cleanupCreatedDirectory() async {
    final downloadPath = path;
    if (!_createdDownloadDirectory || downloadPath == null) return;
    if (await LocalManager().isManagedPathAsync(downloadPath)) {
      await Directory(downloadPath).deleteIgnoreError(recursive: true);
    }
    path = null;
    _createdDownloadDirectory = false;
  }

  @override
  void cancel() async {
    _requestBackgroundCancellation();
    _isRunning = false;
    _speed = 0;
    _clearLimitApproval();
    _oneOffLimits = null;
    _extractionCancel?.cancel();
    try {
      await _downloader?.stop();
      try {
        await _extracting;
      } catch (_) {}
      try {
        await _inspecting;
      } catch (_) {
        // ignore: empty_catches
      }
      if (_createdDownloadDirectory &&
          path != null &&
          await LocalManager().isManagedPathAsync(path!)) {
        await Directory(path!).deleteIgnoreError(recursive: true);
      }
      if (replace &&
          path != null &&
          await LocalManager().isManagedPathAsync(path!)) {
        await _recoverInterruptedSwap(path!, _taskKey);
      }
      await _archiveFile.deleteIgnoreError();
      await _archiveStatusFile.deleteIgnoreError();
      await Directory(
        FilePath.join(App.cachePath, 'archive_staging_$_taskKey'),
      ).deleteIgnoreError(recursive: true);
      path = null;
      LocalManager().removeTask(this);
    } catch (error) {
      (_cancellingBackgroundTask ?? _backgroundTask)?.addError(
        error.toString(),
      );
      rethrow;
    } finally {
      _finishBackgroundCancellation();
    }
  }

  @override
  ComicType get comicType => ComicType(source.key.hashCode);

  @override
  String? get cover => comic.cover;

  @override
  String get id => comic.id;

  @override
  bool get isError => _isError;

  @override
  bool get isPaused => !_isRunning;

  @override
  String get message => _message;

  @override
  bool get awaitingArchiveLimitApproval => _awaitingLimitApproval;

  @override
  ArchiveLimitKind? get pendingArchiveLimitKind => _pendingKind;

  @override
  int? get pendingArchiveRequiredBytes =>
      _awaitingLimitApproval ? _pendingRequiredBytes : null;

  @override
  int? get pendingArchiveLimitBytes =>
      _awaitingLimitApproval ? _pendingLimitBytes : null;

  int _currentBytes = 0;

  int _expectedBytes = 0;

  int _speed = 0;

  @override
  void pause() {
    if (_awaitingLimitApproval) return;
    _resumeRequested = false;
    _isRunning = false;
    _speed = 0;
    _message = "Paused";
    _downloader?.stop();
    notifyListeners();
  }

  @override
  double get progress => _extractingActive && _extractionTotal > 0
      ? _extractionCompleted / _extractionTotal
      : _expectedBytes == 0
      ? 0
      : _currentBytes / _expectedBytes;

  @override
  int get completedUnits =>
      _extractingActive ? _extractionCompleted : _currentBytes;
  @override
  int? get totalUnits => _extractingActive && _extractionTotal > 0
      ? _extractionTotal
      : _expectedBytes > 0
      ? _expectedBytes
      : null;

  @override
  String? get progressLabel {
    if (_extractingActive && _extractionTotal > 0) {
      return '$_extractionCompleted/$_extractionTotal';
    }
    if (_currentBytes <= 0 && _expectedBytes <= 0) return null;
    if (_expectedBytes <= 0) return bytesToReadableString(_currentBytes);
    return '${bytesToReadableString(_currentBytes)} / '
        '${bytesToReadableString(_expectedBytes)}';
  }

  @override
  void resume() {
    _runSerialized(_resume, _setError);
  }

  Future<void> _resume() async {
    if (_isRunning) {
      return;
    }
    _isError = false;
    _isRunning = true;
    _speed = 0;
    _message = "Downloading";
    trackBackgroundTask();
    notifyListeners();

    if (!await _prepareDownloadDirectory()) return;

    final archiveFile = _archiveFile;

    Log.info("Download", "Downloading ${MyLogInterceptor.safeUrl(archiveUrl)}");

    _downloader = FileDownloader(archiveUrl, archiveFile.path);

    bool isDownloaded = false;

    try {
      await for (var status in _downloader!.start()) {
        _currentBytes = status.downloadedBytes;
        _expectedBytes = status.totalBytes;
        _speed = status.bytesPerSecond;
        isDownloaded = status.isFinished;
        notifyListeners();
      }
    } catch (e) {
      await _cleanupCreatedDirectory();
      _setError("Error: $e");
      return;
    }

    _speed = 0;
    if (!_isRunning) {
      return;
    }

    if (!isDownloaded) {
      await _cleanupCreatedDirectory();
      _setError("Error: Download failed");
      return;
    }

    try {
      if (!await _extractAndPublish(archiveFile)) return;
    } on ArchiveCancelledException {
      return;
    } catch (e) {
      if (!_isRunning) return;
      await _cleanupCreatedDirectory();
      _setError("Failed to extract archive: $e");
      return;
    }

    if (!_isRunning) return;
    await archiveFile.deleteIgnoreError();

    await LocalManager().completeTask(this);
    _isRunning = false;
  }

  Future<bool> _prepareDownloadDirectory() async {
    if (path == null) {
      var dir = await LocalManager().findValidDirectory(
        comic.id,
        comicType,
        comic.title,
      );
      final existed = await dir.exists();
      if (!existed) {
        try {
          await dir.create();
        } catch (e) {
          _setError("Error: $e");
          return false;
        }
      }
      path = dir.path;
      _createdDownloadDirectory = !existed;
    }

    if (path == null || !await LocalManager().isManagedPathAsync(path!)) {
      _setError("Error: Download path is outside local storage");
      return false;
    }

    if (replace) {
      await _recoverInterruptedSwap(path!, _taskKey);
    }
    return true;
  }

  /// Extracts and publishes the downloaded archive.
  ///
  /// Returns false when the archive waits for a size-limit confirmation: in
  /// that case nothing reached the library and the archive file is kept so an
  /// approval does not download it again.
  Future<bool> _extractAndPublish(File archiveFile) async {
    final limits = _oneOffLimits ?? _baseLimits;
    final inspectionFuture = ArchiveSecurity.inspect(archiveFile);
    _inspecting = inspectionFuture.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    final ArchiveInspection inspection;
    try {
      inspection = await inspectionFuture;
    } finally {
      _inspecting = null;
    }
    if (!_isRunning) return false;
    final violation = inspection.violation(limits);
    if (violation != null) {
      // Only size bounds are the user's call; a bomb or a malformed archive is
      // rejected here instead of parking the queue.
      if (!violation.isConfirmable) {
        throw ArchiveSecurity.limitException(inspection, limits, violation);
      }
      await _awaitLimitApproval(inspection, violation, limits);
      return false;
    }

    _speed = 0;
    _message = 'Extracting archive';
    _extractingActive = true;
    _extractionCompleted = 0;
    _extractionTotal = 0;
    final extractionCancel = _extractionCancel = ArchiveCancelToken();
    notifyListeners();
    try {
      final extracting = _extractArchive(
        archiveFile.path,
        path!,
        _taskKey,
        limits: limits,
        replace: replace,
        cancelToken: extractionCancel,
        onProgress: (progress) {
          if (extractionCancel.isCancelled) return;
          _extractionCompleted = progress.completed;
          _extractionTotal = progress.total;
          notifyListeners();
        },
      );
      _extracting = extracting;
      await extracting;
    } on ArchiveLimitException catch (error) {
      if (!error.kind.isConfirmable) rethrow;
      final fresh = await ArchiveSecurity.inspect(archiveFile);
      final kind = fresh.violation(limits);
      if (kind == null || !kind.isConfirmable) rethrow;
      await _awaitLimitApproval(fresh, kind, limits);
      return false;
    } finally {
      _extracting = null;
      _extractingActive = false;
      _extractionCancel = null;
      _extractionCompleted = 0;
      _extractionTotal = 0;
    }
    _oneOffLimits = null;
    return true;
  }

  /// Parks the task instead of failing it: the user may allow this archive
  /// once, and a retry must not start over from a 1+ GB download.
  Future<void> _awaitLimitApproval(
    ArchiveInspection inspection,
    ArchiveLimitKind kind,
    ArchiveLimits limits,
  ) async {
    await _cleanupCreatedDirectory();
    _oneOffLimits = null;
    _awaitingLimitApproval = true;
    _pendingInspection = inspection;
    _pendingKind = kind;
    _pendingRequiredBytes = inspection.bytesFor(kind);
    _pendingLimitBytes = inspection.limitFor(limits, kind);
    _isRunning = false;
    _isError = false;
    _speed = 0;
    _message =
        (_pendingKind == ArchiveLimitKind.singleFile
                ? 'A file inside needs @size, above the @limit limit'
                : 'Archive expands to @size, above the @limit limit')
            .tlParams({
              'size': bytesToReadableString(_pendingRequiredBytes),
              'limit': bytesToReadableString(_pendingLimitBytes),
            });
    notifyListeners();
  }

  @override
  void allowArchiveLimitOnce() {
    final inspection = _pendingInspection;
    if (!_awaitingLimitApproval || inspection == null) return;
    // The allowance covers exactly the measured archive. A file replaced since
    // then fails extraction again instead of inheriting the permission.
    final oneOff = _baseLimits.allowing(inspection);
    _clearLimitApproval();
    _oneOffLimits = oneOff;
    _clearBackgroundAction();
    _finishWaitingBackgroundTask();
    _runSerialized(_continueExtraction, _setError);
  }

  /// Extracts an already downloaded archive after a one-off allowance.
  Future<void> _continueExtraction() async {
    if (_isRunning) return;
    final archiveFile = _archiveFile;
    _isError = false;
    _isRunning = true;
    _speed = 0;
    _message = "Extracting archive";
    trackBackgroundTask();
    notifyListeners();

    if (!await archiveFile.exists()) {
      _setError("Error: Archive file is missing");
      return;
    }

    if (!await _prepareDownloadDirectory()) return;

    try {
      if (!await _extractAndPublish(archiveFile)) return;
    } on ArchiveCancelledException {
      return;
    } catch (e) {
      if (!_isRunning) return;
      await _cleanupCreatedDirectory();
      _setError("Failed to extract archive: $e");
      return;
    }

    if (!_isRunning) return;
    await archiveFile.deleteIgnoreError();
    await LocalManager().completeTask(this);
    _isRunning = false;
  }

  static Future<void> _extractArchive(
    String archive,
    String outDir,
    String taskKey, {
    required ArchiveLimits limits,
    bool replace = false,
    ArchiveCancelToken? cancelToken,
    ArchiveProgressCallback? onProgress,
  }) async {
    if (!await LocalManager().isManagedPathAsync(outDir)) {
      throw const FileSystemException(
        'Refusing to publish archive outside local storage',
      );
    }
    final staging = Directory(
      FilePath.join(App.cachePath, 'archive_staging_$taskKey'),
    );
    try {
      await ArchiveSecurity.extract(
        File(archive),
        staging,
        limits: limits,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      if (replace) {
        await _publishArchive(staging, Directory(outDir), taskKey);
      } else {
        await copyDirectoryIsolate(staging, Directory(outDir));
      }
    } finally {
      await staging.deleteIgnoreError(recursive: true);
    }
  }

  /// Replaces the old comic directory with the extracted archive. The old
  /// files move aside first so a failed rename restores them instead of
  /// leaving the comic half written.
  static Future<void> _publishArchive(
    Directory source,
    Directory target,
    String taskKey,
  ) async {
    final temp = Directory('${target.path}.__redownload_$taskKey');
    final backup = Directory('${target.path}.__backup_$taskKey');
    await temp.deleteIgnoreError(recursive: true);
    await backup.deleteIgnoreError(recursive: true);
    try {
      await temp.create(recursive: true);
      await copyDirectoryIsolate(source, temp);
      final targetExists = await target.exists();
      if (targetExists) {
        await target.rename(backup.path);
      }
      try {
        await temp.rename(target.path);
      } catch (_) {
        if (targetExists) await backup.rename(target.path);
        rethrow;
      }
      await backup.deleteIgnoreError(recursive: true);
    } finally {
      await temp.deleteIgnoreError(recursive: true);
    }
  }

  /// Undoes a swap that a crash or a failed rename left behind. The extracted
  /// copy is discarded; the old directory wins whenever the target is gone.
  static Future<void> _recoverInterruptedSwap(
    String outDir,
    String taskKey,
  ) async {
    final target = Directory(outDir);
    final temp = Directory('$outDir.__redownload_$taskKey');
    final backup = Directory('$outDir.__backup_$taskKey');
    await temp.deleteIgnoreError(recursive: true);
    if (!await target.exists()) {
      if (await backup.exists()) {
        await backup.rename(outDir);
      }
      return;
    }
    await backup.deleteIgnoreError(recursive: true);
  }

  @override
  int get speed => _speed;

  @override
  String get title => comic.title;

  @override
  Map<String, dynamic> toJson() {
    return {
      "type": "ArchiveDownloadTask",
      "archiveUrl": archiveUrl,
      "comic": comic.toJson(),
      "path": path,
      "replace": replace,
      "convertToJxl": convertToJxl,
    };
  }

  static ArchiveDownloadTask? fromJson(Map<String, dynamic> json) {
    if (json["type"] != "ArchiveDownloadTask") {
      return null;
    }
    final comic = ComicDetails.fromJson(json["comic"]);
    if (ComicSource.find(comic.sourceKey) == null) return null;
    return ArchiveDownloadTask(
      json["archiveUrl"],
      comic,
      replace: json["replace"] == true,
      convertToJxl: json["convertToJxl"] is bool
          ? json["convertToJxl"] as bool
          : null,
    )..path = DownloadTask.restoreManagedPath(json["path"]);
  }

  String _findCover() {
    var files = Directory(path!).listSync();
    for (var f in files) {
      if (f.name.startsWith('cover')) {
        return f.name;
      }
    }
    files.sort((a, b) {
      return a.name.compareTo(b.name);
    });
    return files.first.name;
  }

  @override
  LocalComic toLocalComic() {
    return LocalComic(
      id: comic.id,
      title: title,
      subtitle: comic.subTitle ?? '',
      tags: comic.tags.entries.expand((e) {
        return e.value.map((v) => "${e.key}:$v");
      }).toList(),
      directory: Directory(path!).name,
      chapters: null,
      cover: _findCover(),
      comicType: ComicType(source.key.hashCode),
      downloadedChapters: [],
      createdAt: DateTime.now(),
    );
  }
}
