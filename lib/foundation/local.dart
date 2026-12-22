import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show ChangeNotifier;
import 'package:flutter_saf/flutter_saf.dart';
import 'package:path/path.dart' as path_utils;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:xml/xml.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/db.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/network/download.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/image_extensions.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/utils/natural_sort.dart';
import 'package:venera/utils/chapter_title_sort.dart';
import 'package:venera/utils/atomic_file.dart';

import 'local_library.dart';
import 'app.dart';
import 'history.dart';

class LocalComic with HistoryMixin implements Comic {
  @override
  final String id;

  @override
  final String title;

  @override
  final String subtitle;

  final String descriptionText;

  @override
  final List<String> tags;

  final String directory;

  final ComicChapters? chapters;

  bool get hasChapters => chapters != null;

  @override
  final String cover;

  final ComicType comicType;

  final List<String> downloadedChapters;

  final DateTime createdAt;

  final bool managedByApp;

  final int? sizeBytes;

  final DateTime? sizeCheckedAt;

  final int? pageCount;

  final int? jxlPageCount;

  const LocalComic({
    required this.id,
    required this.title,
    required this.subtitle,
    this.descriptionText = '',
    required this.tags,
    required this.directory,
    required this.chapters,
    required this.cover,
    required this.comicType,
    required this.downloadedChapters,
    required this.createdAt,
    this.managedByApp = true,
    this.sizeBytes,
    this.sizeCheckedAt,
    this.pageCount,
    this.jxlPageCount,
  });

  LocalComic.fromRow(Row row)
    : id = row['id'] as String,
      title = row['title'] as String,
      subtitle = row['subtitle'] as String,
      descriptionText = row['description'] as String? ?? '',
      tags = List.from(jsonDecode(row['tags'] as String)),
      directory = row['directory'] as String,
      chapters = ComicChapters.fromJsonOrNull(
        jsonDecode(row['chapters'] as String),
      ),
      cover = row['cover'] as String,
      comicType = ComicType(row['comic_type'] as int),
      downloadedChapters = List.from(
        jsonDecode(row['downloadedChapters'] as String),
      ),
      createdAt = DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      managedByApp = (row['managed_by_app'] as int? ?? 1) != 0,
      sizeBytes = row['size_bytes'] as int?,
      sizeCheckedAt = row['size_checked_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row['size_checked_at'] as int),
      pageCount = row['page_count'] as int?,
      jxlPageCount = row['jxl_page_count'] as int?;

  File get coverFile => File(FilePath.join(baseDir, cover));

  String get baseDir => (directory.contains('/') || directory.contains('\\'))
      ? directory
      : FilePath.join(LocalManager().path, directory);

  /// Directories the reader lists pages from; chaptered comics only read their
  /// downloaded chapter folders, not the comic root.
  List<String> get pageDirectories {
    if (hasChapters) {
      return [
        for (final id in {...downloadedChapters})
          FilePath.join(baseDir, LocalManager.getChapterDirectoryName(id)),
      ];
    }
    return [baseDir];
  }

  Future<bool> get isMissing async => !await Directory(baseDir).exists();

  @override
  String get description => descriptionText;

  @override
  String get sourceKey =>
      comicType == ComicType.local ? "local" : comicType.sourceKey;

  @override
  Map<String, dynamic> toJson() {
    return {
      "title": title,
      "cover": cover,
      "id": id,
      "subTitle": subtitle,
      "tags": tags,
      "description": description,
      "sourceKey": sourceKey,
      "chapters": chapters?.toJson(),
    };
  }

  @override
  int? get maxPage => null;

  void read({String? chapterId}) {
    if (chapterId != null && !downloadedChapters.contains(chapterId)) return;
    var history = HistoryManager().find(id, comicType);
    int? firstDownloadedChapter;
    int? firstDownloadedChapterGroup;
    if (downloadedChapters.isNotEmpty && chapters != null) {
      final chapters = this.chapters!;
      if (chapters.isGrouped) {
        for (int i = 0; i < chapters.groupCount; i++) {
          var group = chapters.getGroupByIndex(i);
          var keys = group.keys.toList();
          for (int j = 0; j < keys.length; j++) {
            var chapterId = keys[j];
            if (downloadedChapters.contains(chapterId)) {
              firstDownloadedChapter = j + 1;
              firstDownloadedChapterGroup = i + 1;
              break;
            }
          }
          if (firstDownloadedChapter != null) break;
        }
      } else {
        var keys = chapters.allChapters.keys;
        for (int i = 0; i < keys.length; i++) {
          if (downloadedChapters.contains(keys.elementAt(i))) {
            firstDownloadedChapter = i + 1;
            break;
          }
        }
      }
    }
    if (history != null && chapters != null) {
      final group = history.group ?? 1;
      final chapterMap = chapters!.isGrouped
          ? (group > 0 && group <= chapters!.groupCount
                ? chapters!.getGroupByIndex(group - 1)
                : <String, String>{})
          : chapters!.allChapters;
      final savedChapter = history.ep > 0
          ? chapterMap.keys.elementAtOrNull(history.ep - 1)
          : null;
      if (!downloadedChapters.contains(savedChapter)) history = null;
    }
    if (chapterId != null && chapters != null) {
      history = null;
      if (chapters!.isGrouped) {
        for (var i = 0; i < chapters!.groupCount; i++) {
          final keys = chapters!.getGroupByIndex(i).keys.toList();
          final index = keys.indexOf(chapterId);
          if (index >= 0) {
            firstDownloadedChapter = index + 1;
            firstDownloadedChapterGroup = i + 1;
            break;
          }
        }
      } else {
        firstDownloadedChapter = chapters!.ids.toList().indexOf(chapterId) + 1;
      }
    }
    App.rootContext.to(
      () => Reader(
        type: comicType,
        cid: id,
        name: title,
        chapters: chapters,
        initialChapter: history?.ep ?? firstDownloadedChapter,
        initialPage: history?.page,
        initialChapterGroup: history?.group ?? firstDownloadedChapterGroup,
        history: history ?? History.fromModel(model: this, ep: 0, page: 0),
        author: subtitle,
        tags: tags,
      ),
    );
  }

  @override
  HistoryType get historyType => comicType;

  @override
  String? get subTitle => subtitle;

  @override
  String? get language => null;

  @override
  String? get favoriteId => null;

  @override
  double? get stars => null;
}

class _LocalMetadata {
  final String? title;
  final String? author;
  final String? description;
  final List<String>? tags;

  const _LocalMetadata({this.title, this.author, this.description, this.tags});
}

class _CachedImageListing {
  const _CachedImageListing(this.urls, this.modified);

  final List<String> urls;
  final DateTime? modified;
}

class LocalManager with ChangeNotifier {
  static LocalManager? _instance;

  LocalManager._();

  factory LocalManager() {
    return _instance ??= LocalManager._();
  }

  late Database _db;

  bool isInitialized = false;
  Future<void>? _initializing;

  late String path;

  bool _changingPath = false;

  Directory get directory => Directory(path);

  static const int _maxFindCacheEntries = 1024;
  static const int _maxImageCacheEntries = 64;
  final Map<(String, int), LocalComic?> _findCache = {};
  final Map<(String, int, String), _CachedImageListing> _imageCache = {};
  final Map<(String, int, String), Future<_CachedImageListing>> _imageLoads =
      {};
  int _imageCacheGeneration = 0;

  @visibleForTesting
  int debugFindQueries = 0;

  @visibleForTesting
  int debugImageDirectoryLists = 0;

  @visibleForTesting
  int debugImageDirectoryStats = 0;

  void _invalidateFindCache(String id, ComicType type) {
    _findCache.remove((id, type.value));
  }

  void _invalidateImageCache(String id, ComicType type) {
    _imageCacheGeneration++;
    _imageCache.removeWhere((key, _) => key.$1 == id && key.$2 == type.value);
    _imageLoads.removeWhere((key, _) => key.$1 == id && key.$2 == type.value);
  }

  void _invalidateComicCaches(String id, ComicType type) {
    _invalidateFindCache(id, type);
    _invalidateImageCache(id, type);
  }

  void _clearImageCache() {
    _imageCacheGeneration++;
    _imageCache.clear();
    _imageLoads.clear();
  }

  void _clearLocalCaches() {
    _findCache.clear();
    _clearImageCache();
  }

  void _putFindCache((String, int) key, LocalComic? comic) {
    _findCache.remove(key);
    if (_findCache.length >= _maxFindCacheEntries) {
      _findCache.remove(_findCache.keys.first);
    }
    _findCache[key] = comic;
  }

  void _putImageCache((String, int, String) key, _CachedImageListing listing) {
    if (listing.modified == null) return;
    _imageCache.remove(key);
    if (_imageCache.length >= _maxImageCacheEntries) {
      _imageCache.remove(_imageCache.keys.first);
    }
    _imageCache[key] = listing;
  }

  Future<FileStat?> _statImageDirectory(Directory directory) async {
    debugImageDirectoryStats++;
    try {
      return await directory.stat();
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _deleteDirectoryContents(Directory directory) async {
    if (!await directory.exists()) return;
    await for (final child in directory.list()) {
      try {
        await child.delete(recursive: true);
      } on FileSystemException {
        if (await child.exists()) rethrow;
      }
    }
  }

  Future<void> _checkNoMedia() async {
    if (App.isAndroid) {
      final file = File(FilePath.join(path, '.nomedia'));
      if (!await file.exists()) {
        await file.create();
      }
    }
  }

  Future<String?> setNewPath(String newPath) async {
    if (_changingPath) {
      return "Storage path change already in progress";
    }
    var newDir = Directory(newPath);
    if (!await newDir.exists()) {
      return "Directory does not exist";
    }
    final sourcePath = path_utils.canonicalize(path);
    final destinationPath = path_utils.canonicalize(newPath);
    if (sourcePath == destinationPath) {
      return null;
    }
    if (downloadingTasks.isNotEmpty) {
      return 'Please finish or cancel downloads before changing the storage path'
          .tl;
    }
    if (path_utils.isWithin(sourcePath, destinationPath)) {
      return "New storage path cannot be inside the current storage path";
    }
    if (!await newDir.list().isEmpty) {
      return "Directory is not empty";
    }
    _changingPath = true;
    try {
      final oldDirectory = directory;
      await copyDirectoryIsolate(oldDirectory, newDir);
      if (App.isAndroid) await newDir.joinFile('.nomedia').create();
      await atomicWriteString(
        File(FilePath.join(App.dataPath, 'local_path')),
        newPath,
      );
      path = newPath;
      _clearLocalCaches();
      notifyListeners();
      // The new location is committed. A locked old file on Windows must not
      // leave the running app pointing at a partially deleted old directory.
      try {
        await _deleteDirectoryContents(oldDirectory);
      } catch (error, stack) {
        Log.warning(
          'IO',
          'Storage moved; old directory cleanup failed: $error',
        );
        Log.error('IO', error, stack);
      }
      return null;
    } catch (e, s) {
      Log.error("IO", e, s);
      return e.toString();
    } finally {
      _changingPath = false;
    }
  }

  Future<String> findDefaultPath() async {
    if (App.isAndroid) {
      var external = await getExternalStorageDirectories();
      if (external != null && external.isNotEmpty) {
        return FilePath.join(external.first.path, 'local');
      } else {
        return FilePath.join(App.dataPath, 'local');
      }
    } else if (App.isIOS) {
      var oldPath = FilePath.join(App.dataPath, 'local');
      final old = Directory(oldPath);
      if (await old.exists() && !(await old.list().isEmpty)) {
        return oldPath;
      } else {
        var directory = await getApplicationDocumentsDirectory();
        return FilePath.join(directory.path, 'local');
      }
    } else {
      return FilePath.join(App.dataPath, 'local');
    }
  }

  Future<void> _checkPathValidation() async {
    var testFile = File(FilePath.join(path, 'venera_test'));
    try {
      await testFile.create();
      await testFile.delete();
    } catch (e) {
      if (path.startsWith('android://')) {
        Log.error("IO", "SAF storage unavailable; keeping configured path: $e");
        return;
      }
      Log.error(
        "IO",
        "Failed to create test file in local path: $e\nUsing default path instead.",
      );
      path = await findDefaultPath();
      await _persistPath();
      _clearLocalCaches();
    }
  }

  Future<void> _persistPath() async {
    await atomicWriteString(
      File(FilePath.join(App.dataPath, 'local_path')),
      path,
    );
  }

  Future<void> init() => _initializing ??= _initWithReset();

  Future<void> _initWithReset() async {
    try {
      await _initInternal();
    } catch (_) {
      _initializing = null;
      isInitialized = false;
      _clearLocalCaches();
      try {
        _db.close();
      } catch (_) {}
      rethrow;
    }
  }

  void _createComicsTable(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS comics (
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        tags TEXT NOT NULL,
        directory TEXT NOT NULL,
        chapters TEXT NOT NULL,
        cover TEXT NOT NULL,
        comic_type INTEGER NOT NULL,
        downloadedChapters TEXT NOT NULL,
        created_at INTEGER,
        managed_by_app INTEGER NOT NULL DEFAULT 1,
        size_bytes INTEGER,
        size_checked_at INTEGER,
        page_count INTEGER,
        jxl_page_count INTEGER,
        PRIMARY KEY (id, comic_type)
      );
    ''');
  }

  Future<void> _initInternal() async {
    if (isInitialized) return;
    _clearLocalCaches();
    final dbPath = '${App.dataPath}/local.db';
    _db = await openAppDatabaseWithRecovery(
      path: dbPath,
      integrityCheckFailedMessage: 'local database integrity check failed',
      logTag: 'Local',
      createSchema: _createComicsTable,
    );
    library = LocalLibrary(_db);
    final columns = _db.select('PRAGMA table_info(comics);');
    const columnMigrations = [
      (
        column: 'description',
        sql:
            "ALTER TABLE comics ADD COLUMN description TEXT NOT NULL DEFAULT '';",
      ),
      (
        column: 'managed_by_app',
        sql:
            'ALTER TABLE comics ADD COLUMN managed_by_app INTEGER NOT NULL DEFAULT 1;',
      ),
      (
        column: 'size_bytes',
        sql: 'ALTER TABLE comics ADD COLUMN size_bytes INTEGER;',
      ),
      (
        column: 'size_checked_at',
        sql: 'ALTER TABLE comics ADD COLUMN size_checked_at INTEGER;',
      ),
      (
        column: 'page_count',
        sql: 'ALTER TABLE comics ADD COLUMN page_count INTEGER;',
      ),
      (
        column: 'jxl_page_count',
        sql: 'ALTER TABLE comics ADD COLUMN jxl_page_count INTEGER;',
      ),
    ];
    final hadPageStats = columns.any((row) => row['name'] == 'page_count');
    for (final migration in columnMigrations) {
      if (!columns.any((row) => row['name'] == migration.column)) {
        _db.execute(migration.sql);
      }
    }
    if (!hadPageStats) {
      // Cached sizes written before page stats existed have no matching page
      // counts; clearing them makes the next tile view measure both.
      _db.execute(
        'UPDATE comics SET size_bytes = NULL, size_checked_at = NULL;',
      );
    }
    final pathFile = File(FilePath.join(App.dataPath, 'local_path'));
    if (await pathFile.exists()) {
      path = (await pathFile.readAsString()).trim();
      if (path.isEmpty ||
          (!path.startsWith('android://') && !await directory.exists())) {
        path = await findDefaultPath();
        await _persistPath();
      }
    } else {
      path = await findDefaultPath();
      await _persistPath();
    }
    try {
      if (!await directory.exists()) {
        await directory.create();
      }
    } catch (e, s) {
      Log.error("IO", "Failed to create local folder: $e", s);
    }
    await _checkPathValidation();
    try {
      await _checkNoMedia();
    } catch (e, s) {
      Log.error("IO", "Failed to create .nomedia: $e", s);
    }
    isInitialized = true;
  }

  String findValidId(ComicType type) {
    final res = _db.select(
      '''
      SELECT id FROM comics WHERE comic_type = ?
      ORDER BY CAST(id AS INTEGER) DESC
      LIMIT 1;
      ''',
      [type.value],
    );
    if (res.isEmpty) {
      return '1';
    }
    return (int.parse((res.first[0])) + 1).toString();
  }

  Future<void> add(LocalComic comic, [String? id]) async {
    var old = find(id ?? comic.id, comic.comicType);
    // A resumed task may report chapters already present in the database.
    // Merge idempotently so retries never duplicate chapter identifiers.
    var downloaded = <String>{...comic.downloadedChapters};
    if (old != null) {
      downloaded.addAll(old.downloadedChapters);
    }
    // Any write may change the files on disk, so the measured size is no
    // longer known; the next view of the comic measures it again.
    _db.execute(
      '''INSERT INTO comics
         (id, title, subtitle, description, tags, directory, chapters, cover,
          comic_type, downloadedChapters, created_at, managed_by_app)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(id, comic_type) DO UPDATE SET
           title = excluded.title, subtitle = excluded.subtitle,
           description = excluded.description, tags = excluded.tags,
           directory = excluded.directory, chapters = excluded.chapters,
           cover = excluded.cover, downloadedChapters = excluded.downloadedChapters,
           created_at = excluded.created_at, managed_by_app = excluded.managed_by_app,
           size_bytes = NULL, size_checked_at = NULL,
           page_count = NULL, jxl_page_count = NULL;''',
      [
        id ?? comic.id,
        comic.title,
        comic.subtitle,
        comic.description,
        jsonEncode(comic.tags),
        comic.directory,
        jsonEncode(comic.chapters),
        comic.cover,
        comic.comicType.value,
        jsonEncode(downloaded.toList()),
        comic.createdAt.millisecondsSinceEpoch,
        comic.managedByApp ? 1 : 0,
      ],
    );
    _invalidateComicCaches(id ?? comic.id, comic.comicType);
    if (id != null && id != comic.id) {
      _invalidateComicCaches(comic.id, comic.comicType);
    }
    notifyListeners();
  }

  void remove(String id, ComicType comicType) async {
    _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
      id,
      comicType.value,
    ]);
    _invalidateComicCaches(id, comicType);
    notifyListeners();
  }

  void removeComic(LocalComic comic) {
    remove(comic.id, comic.comicType);
    notifyListeners();
  }

  /// Measured sizes older than this are re-measured when their tile is shown.
  /// This is the only way edits made outside the app are noticed; every write
  /// through [add] resets the size immediately.
  static const sizeCacheTtl = Duration(days: 1);

  /// Rows written by a build without page stats can carry a size and its check
  /// time with null page counts; treating them as fresh would skip the
  /// measurement that fills the counts, so JXL badges would never appear.
  static bool hasFreshSize(LocalComic comic, {DateTime? now}) {
    final checkedAt = comic.sizeCheckedAt;
    return comic.sizeBytes != null &&
        comic.pageCount != null &&
        comic.jxlPageCount != null &&
        checkedAt != null &&
        (now ?? DateTime.now()).difference(checkedAt) < sizeCacheTtl;
  }

  void setSize(String id, ComicType comicType, int bytes, {DateTime? now}) {
    _db.execute(
      'UPDATE comics SET size_bytes = ?, size_checked_at = ? '
      'WHERE id = ? AND comic_type = ?;',
      [
        bytes,
        (now ?? DateTime.now()).millisecondsSinceEpoch,
        id,
        comicType.value,
      ],
    );
    _invalidateFindCache(id, comicType);
  }

  void setStats(
    String id,
    ComicType comicType,
    DirectoryStats stats, {
    DateTime? now,
  }) {
    _db.execute(
      'UPDATE comics SET size_bytes = ?, size_checked_at = ?, '
      'page_count = ?, jxl_page_count = ? '
      'WHERE id = ? AND comic_type = ?;',
      [
        stats.bytes,
        (now ?? DateTime.now()).millisecondsSinceEpoch,
        stats.pages,
        stats.jxlPages,
        id,
        comicType.value,
      ],
    );
    _invalidateFindCache(id, comicType);
  }

  /// Drops measurements after a compression pass replaced pages; the next
  /// visible tile measures the directory again.
  void invalidateMeasurements(LocalComic comic) {
    if (!isInitialized) return;
    _db.execute(
      'UPDATE comics SET size_bytes = NULL, size_checked_at = NULL, '
      'page_count = NULL, jxl_page_count = NULL '
      'WHERE id = ? AND comic_type = ?;',
      [comic.id, comic.comicType.value],
    );
    _invalidateComicCaches(comic.id, comic.comicType);
    notifyListeners();
  }

  Future<void> _sizeQueue = Future<void>.value();
  int _sizeGeneration = 0;

  /// Measures the comic directory on a worker isolate and records its size and
  /// page format counts.
  ///
  /// Measurements are serialized: a page with many stale tiles used to spawn
  /// one directory walk per visible tile at once, saturating the disk and CPU
  /// while the user was still entering the page.
  Future<DirectoryStats> measureStats(LocalComic comic) {
    final generation = _sizeGeneration;
    final result = _sizeQueue.then((_) async {
      final stats = await directoryStatsIsolate(
        comic.baseDir,
        comic.pageDirectories,
      );
      if (generation == _sizeGeneration && isInitialized) {
        setStats(comic.id, comic.comicType, stats);
      }
      return stats;
    });
    _sizeQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<int> measureSize(LocalComic comic) async =>
      (await measureStats(comic)).bytes;

  late LocalLibrary library;

  List<LocalComic> getComics(LocalSortType sortType) {
    // Unmeasured rows (size_bytes is NULL) sort after measured ones whichever
    // way the measured ones are ranked, so a size sort never puts the comics
    // it knows least about on top.
    final order = switch (sortType) {
      LocalSortType.name => 'title DESC',
      LocalSortType.timeAsc => 'created_at ASC',
      LocalSortType.timeDesc => 'created_at DESC',
      LocalSortType.sizeAsc => 'size_bytes IS NULL, size_bytes ASC, title ASC',
      LocalSortType.sizeDesc =>
        'size_bytes IS NULL, size_bytes DESC, title ASC',
    };
    var res = _db.select('SELECT * FROM comics ORDER BY $order;');
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  LocalComic? find(String id, ComicType comicType) {
    final key = (id, comicType.value);
    if (_findCache.containsKey(key)) {
      return _findCache[key];
    }
    debugFindQueries++;
    final res = _db.select(
      'SELECT * FROM comics WHERE id = ? AND comic_type = ?;',
      [id, comicType.value],
    );
    final comic = res.isEmpty ? null : LocalComic.fromRow(res.first);
    _putFindCache(key, comic);
    return comic;
  }

  @override
  void dispose() {
    super.dispose();
    close();
  }

  void close() {
    _sizeGeneration++;
    _sizeQueue = Future<void>.value();
    _clearLocalCaches();
    if (!isInitialized) return;
    _db.close();
    isInitialized = false;
    _initializing = null;
  }

  List<LocalComic> getRecent() {
    final res = _db.select('''
      SELECT * FROM comics
      ORDER BY created_at DESC
      LIMIT 20;
    ''');
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  int get count {
    final res = _db.select('''
      SELECT COUNT(*) FROM comics;
    ''');
    return res.first[0] as int;
  }

  LocalComic? findByName(String name) {
    final res = _db.select(
      '''
      SELECT * FROM comics
      WHERE title = ? OR directory = ?;
    ''',
      [name, name],
    );
    if (res.isEmpty) {
      return null;
    }
    return LocalComic.fromRow(res.first);
  }

  List<LocalComic> search(String keyword) {
    final res = _db.select(
      '''
      SELECT * FROM comics
      WHERE title LIKE ? OR tags LIKE ? OR subtitle LIKE ?
      ORDER BY created_at DESC;
    ''',
      ['%$keyword%', '%$keyword%', '%$keyword%'],
    );
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  Future<LocalRefreshResult> refresh({bool Function()? isCanceled}) async {
    // A scan may add, rename or remove pages without touching the database.
    _clearImageCache();
    final root = Directory(path);
    if (!await root.exists()) {
      return const LocalRefreshResult(0, 0, 0, true);
    }
    var discovered = 0;
    var updated = 0;
    var missing = 0;
    final known = <String, LocalComic>{
      for (final comic in getComics(LocalSortType.timeDesc))
        path_utils.canonicalize(comic.baseDir): comic,
    };
    await for (final entity in root.list(followLinks: false)) {
      if (isCanceled?.call() == true) {
        _clearImageCache();
        return LocalRefreshResult(discovered, updated, missing, true);
      }
      if (entity is! Directory) continue;
      final canonical = path_utils.canonicalize(entity.path);
      final existing = known[canonical];
      final imageFiles = await _imageFiles(entity);
      final chapterDirs = <Directory>[];
      await for (final child in entity.list(followLinks: false)) {
        if (child is Directory && (await _imageFiles(child)).isNotEmpty) {
          chapterDirs.add(child);
        }
      }
      chapterDirs.sort((a, b) {
        final result = compareChapterTitles(a.name, b.name);
        return result == 0 ? naturalCompare(a.name, b.name) : result;
      });
      final metadata = await _readLocalMetadata(entity);
      if (existing != null) {
        updated++;
        await _updateExistingComic(existing, imageFiles, chapterDirs, metadata);
        continue;
      }
      if (imageFiles.isEmpty && chapterDirs.isEmpty) continue;
      final cover = await _findCover(entity, imageFiles, chapterDirs);
      if (cover == null) continue;
      final chapters = chapterDirs.isEmpty
          ? null
          : ComicChapters({
              for (final chapter in chapterDirs) chapter.name: chapter.name,
            });
      final comic = LocalComic(
        id: findValidId(ComicType.local),
        title: metadata?.title ?? entity.name,
        subtitle: metadata?.author ?? '',
        descriptionText: metadata?.description ?? '',
        tags: metadata?.tags ?? const [],
        directory: entity.name,
        chapters: chapters,
        cover: cover,
        comicType: ComicType.local,
        downloadedChapters: chapters?.ids.toList() ?? const [],
        createdAt: validLocalModifiedTime((await entity.stat()).modified),
      );
      await add(comic);
      discovered++;
    }
    for (final comic in known.values) {
      if (await comic.isMissing) missing++;
    }
    _clearImageCache();
    notifyListeners();
    return LocalRefreshResult(discovered, updated, missing, false);
  }

  /// Rebuilds the stored metadata of one comic after its files changed on
  /// disk, for example when a transcode pass renamed its pages.
  Future<LocalComic?> refreshComic(LocalComic existing) async {
    _invalidateImageCache(existing.id, existing.comicType);
    final entity = Directory(existing.baseDir);
    if (!await entity.exists()) return null;
    final imageFiles = await _imageFiles(entity);
    final chapterDirs = <Directory>[];
    await for (final child in entity.list(followLinks: false)) {
      if (child is Directory && (await _imageFiles(child)).isNotEmpty) {
        chapterDirs.add(child);
      }
    }
    chapterDirs.sort((a, b) {
      final result = compareChapterTitles(a.name, b.name);
      return result == 0 ? naturalCompare(a.name, b.name) : result;
    });
    final metadata = await _readLocalMetadata(entity);
    return _updateExistingComic(existing, imageFiles, chapterDirs, metadata);
  }

  Future<LocalComic> _updateExistingComic(
    LocalComic existing,
    List<File> imageFiles,
    List<Directory> chapterDirs,
    _LocalMetadata? metadata,
  ) async {
    final cover = await _findCover(
      Directory(existing.baseDir),
      imageFiles,
      chapterDirs,
    );
    final refreshedChapters = _chaptersFromDisk(existing, chapterDirs);
    var title = metadata?.title ?? existing.title;
    if (title != existing.title) {
      final duplicate = findByName(title);
      if (duplicate != null && duplicate.id != existing.id) {
        title = existing.title;
      }
    }
    final refreshed = LocalComic(
      id: existing.id,
      title: title,
      subtitle: metadata?.author ?? existing.subtitle,
      descriptionText: metadata?.description ?? existing.descriptionText,
      tags: metadata?.tags ?? existing.tags,
      directory: existing.directory,
      chapters: refreshedChapters ?? existing.chapters,
      cover: cover ?? existing.cover,
      comicType: existing.comicType,
      downloadedChapters: _downloadedChapterIds(
        refreshedChapters ?? existing.chapters,
        chapterDirs,
      ),
      createdAt: existing.createdAt,
      managedByApp: existing.managedByApp,
      pageCount: existing.pageCount,
      jxlPageCount: existing.jxlPageCount,
    );
    if (!_sameLocalMetadata(existing, refreshed)) {
      await add(refreshed);
    }
    return refreshed;
  }

  Future<_LocalMetadata?> _readLocalMetadata(Directory directory) async {
    final jsonFile = File(FilePath.join(directory.path, 'metadata.json'));
    if (await jsonFile.exists()) {
      try {
        final decoded = jsonDecode(await jsonFile.readAsString());
        if (decoded is Map) {
          String? text(String key) {
            final value = decoded[key];
            if (value is! String || value.length > 1024 * 1024) return null;
            final trimmed = value.trim();
            return trimmed.isEmpty ? null : trimmed;
          }

          final rawTags = decoded['tags'];
          List<String>? tags;
          if (rawTags is List && rawTags.length <= 256) {
            final values = rawTags.whereType<String>().toList();
            if (values.length == rawTags.length &&
                values.every((value) => value.length <= 1024)) {
              tags = values;
            }
          } else if (rawTags is String && rawTags.length <= 64 * 1024) {
            tags = rawTags
                .split(RegExp(r'[,;|]'))
                .map((value) => value.trim())
                .where((value) => value.isNotEmpty)
                .take(256)
                .toList();
          }
          return _LocalMetadata(
            title: text('title') ?? text('Title'),
            author: text('author') ?? text('Author'),
            description: text('description') ?? text('summary'),
            tags: tags,
          );
        }
      } catch (_) {}
    }

    final xmlFile = File(FilePath.join(directory.path, 'ComicInfo.xml'));
    if (await xmlFile.exists()) {
      try {
        final document = XmlDocument.parse(await xmlFile.readAsString());
        String read(String name) {
          return document.descendants
              .whereType<XmlElement>()
              .where((element) => element.localName == name)
              .map((element) => element.innerText.trim())
              .where((value) => value.isNotEmpty)
              .join(', ');
        }

        String? nullableText(String value) => value.isEmpty ? null : value;
        final genres = read('Genre')
            .split(RegExp(r'[,;]'))
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .take(256)
            .toList();
        return _LocalMetadata(
          title: nullableText(read('Title')),
          author:
              (nullableText(read('Writer')) ?? nullableText(read('Penciller'))),
          description: nullableText(read('Summary')),
          tags: genres,
        );
      } catch (_) {}
    }
    return null;
  }

  ComicChapters? _chaptersFromDisk(
    LocalComic existing,
    List<Directory> chapterDirs,
  ) {
    if (chapterDirs.isEmpty) return existing.chapters;
    final diskNames = chapterDirs.map((directory) => directory.name).toSet();
    final chapters = <String, String>{};
    final existingChapters = existing.chapters?.allChapters ?? const {};
    if (existing.comicType != ComicType.local) {
      // Network downloads may only contain a subset of the source chapters.
      // Keep the source metadata and add any chapter directories introduced
      // by an older export or a manual filesystem change.
      chapters.addAll(existingChapters);
    } else {
      for (final entry in existingChapters.entries) {
        final directoryName = getChapterDirectoryName(entry.key);
        if (diskNames.contains(entry.key) ||
            diskNames.contains(directoryName)) {
          chapters[entry.key] = entry.value;
        }
      }
    }
    for (final directory in chapterDirs) {
      if (!chapters.keys.any(
        (id) => getChapterDirectoryName(id) == directory.name,
      )) {
        chapters[directory.name] = directory.name;
      }
    }
    return chapters.isEmpty ? null : ComicChapters(chapters);
  }

  List<String> _downloadedChapterIds(
    ComicChapters? chapters,
    List<Directory> chapterDirs,
  ) {
    if (chapters == null || chapterDirs.isEmpty) return const [];
    final existingIds = chapters.allChapters.keys.toList();
    return chapterDirs
        .map((directory) {
          return existingIds.firstWhere(
            (id) =>
                id == directory.name ||
                getChapterDirectoryName(id) == directory.name,
            orElse: () => directory.name,
          );
        })
        .toSet()
        .toList();
  }

  bool _sameLocalMetadata(LocalComic a, LocalComic b) {
    return a.title == b.title &&
        a.subtitle == b.subtitle &&
        a.descriptionText == b.descriptionText &&
        a.cover == b.cover &&
        _sameList(a.tags, b.tags) &&
        _sameList(a.downloadedChapters, b.downloadedChapters) &&
        jsonEncode(a.chapters?.toJson()) == jsonEncode(b.chapters?.toJson());
  }

  bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<List<File>> _imageFiles(
    Directory directory, {
    bool includeCover = false,
  }) async {
    final files = <File>[];
    if (!await directory.exists()) return files;
    await for (final entity in directory.list()) {
      if (entity is File &&
          imageExtensions.contains(entity.extension.toLowerCase()) &&
          (includeCover || !entity.name.toLowerCase().startsWith('cover.'))) {
        files.add(entity);
      }
    }
    files.sort((a, b) => naturalCompare(a.name, b.name));
    return files;
  }

  Future<String?> _findCover(
    Directory root,
    List<File> rootImages,
    List<Directory> chapterDirs,
  ) async {
    final cover = await _imageFiles(root, includeCover: true);
    File? preferred;
    for (final file in cover) {
      if (file.basenameWithoutExt.toLowerCase() == 'cover') {
        preferred = file;
        break;
      }
    }
    if (preferred != null) return preferred.name;
    if (rootImages.isNotEmpty) return rootImages.first.name;
    if (chapterDirs.isNotEmpty) {
      final images = await _imageFiles(chapterDirs.first);
      if (images.isNotEmpty) {
        return FilePath.join(chapterDirs.first.name, images.first.name);
      }
    }
    return null;
  }

  Future<List<String>> getImages(String id, ComicType type, Object ep) async {
    if (ep is! String && ep is! int) {
      throw "Invalid ep";
    }
    var comic = find(id, type) ?? (throw "Comic Not Found");
    var directory = Directory(comic.baseDir);
    if (comic.hasChapters) {
      var cid = ep is int
          ? comic.chapters!.ids.elementAt(ep - 1)
          : (ep as String);
      cid = getChapterDirectoryName(cid);
      directory = Directory(FilePath.join(directory.path, cid));
    }
    final key = (id, type.value, directory.path);
    final generation = _imageCacheGeneration;
    final cached = _imageCache[key];
    if (cached != null) {
      final stat = await _statImageDirectory(directory);
      if (generation == _imageCacheGeneration &&
          stat != null &&
          stat.modified == cached.modified) {
        return List.of(cached.urls);
      }
      if (generation == _imageCacheGeneration) {
        _imageCache.remove(key);
      }
    }
    final pending = _imageLoads[key];
    if (pending != null) {
      return List.of((await pending).urls);
    }
    final future = _readImageListing(directory);
    _imageLoads[key] = future;
    try {
      final listing = await future;
      if (generation == _imageCacheGeneration) {
        _putImageCache(key, listing);
      }
      return List.of(listing.urls);
    } finally {
      if (identical(_imageLoads[key], future)) {
        _imageLoads.remove(key);
      }
    }
  }

  Future<_CachedImageListing> _readImageListing(Directory directory) async {
    debugImageDirectoryLists++;
    final statFuture = _statImageDirectory(directory);
    var files = <File>[];
    await for (var entity in directory.list()) {
      if (entity is File) {
        if (entity.name.toLowerCase().startsWith('cover.')) {
          continue;
        }
        //Hidden file in some file system
        if (entity.name.startsWith('.')) {
          continue;
        }
        // Ignore metadata and unrelated files; passing them to the image
        // decoder can crash when a local comic folder contains extra files.
        if (!imageExtensions.contains(entity.extension.toLowerCase())) {
          continue;
        }
        files.add(entity);
      }
    }
    files.sort((a, b) => naturalCompare(a.name, b.name));
    final urls = [for (final file in files) "file://${file.path}"];
    final stat = await statFuture;
    // SAF providers may not refresh a directory's modified time; app
    // mutations and refresh() invalidate this cache explicitly instead.
    return _CachedImageListing(urls, stat?.modified);
  }

  bool isDownloaded(
    String id,
    ComicType type, [
    int? ep,
    ComicChapters? chapters,
  ]) {
    var comic = find(id, type);
    if (comic == null) return false;
    if (comic.chapters == null || ep == null) return true;
    if (chapters != null) {
      if (comic.chapters?.length != chapters.length) {
        add(
          LocalComic(
            id: comic.id,
            title: comic.title,
            subtitle: comic.subtitle,
            descriptionText: comic.descriptionText,
            tags: comic.tags,
            directory: comic.directory,
            chapters: chapters,
            cover: comic.cover,
            comicType: comic.comicType,
            downloadedChapters: comic.downloadedChapters,
            createdAt: comic.createdAt,
            managedByApp: comic.managedByApp,
          ),
        );
      }
    }
    return comic.downloadedChapters.contains(
      (chapters ?? comic.chapters)!.ids.elementAtOrNull(ep - 1),
    );
  }

  List<DownloadTask> downloadingTasks = [];

  bool isDownloading(String id, ComicType type) {
    return downloadingTasks.any(
      (element) => element.id == id && element.comicType == type,
    );
  }

  Future<Directory> findValidDirectory(
    String id,
    ComicType type,
    String name,
  ) async {
    var comic = find(id, type);
    if (comic != null) {
      return Directory(FilePath.join(path, comic.directory));
    }
    const comicDirectoryMaxLength = 80;
    if (name.length > comicDirectoryMaxLength) {
      name = name.substring(0, comicDirectoryMaxLength);
    }
    var dir = findValidDirectoryName(path, name);
    return Directory(FilePath.join(path, dir));
  }

  Future<void> completeTask(DownloadTask task) async {
    // Keep failed finalization in the queue so Continue can retry it safely.
    await add(task.toLocalComic());
    final position = downloadingTasks.indexOf(task);
    downloadingTasks.remove(task);
    try {
      await saveCurrentDownloadingTasks();
    } catch (_) {
      if (position >= 0 && !downloadingTasks.contains(task)) {
        downloadingTasks.insert(
          position.clamp(0, downloadingTasks.length),
          task,
        );
      }
      notifyListeners();
      rethrow;
    }
    task.completeBackgroundTask();
    notifyListeners();
    downloadingTasks.firstOrNull?.resume();
    refreshDownloadBackgroundTasks();
    if (task.convertToJxl ?? JxlTranscodeService.autoEnabled) {
      unawaited(
        JxlTranscodeService.autoTranscode(task.toLocalComic(), enabled: true),
      );
    }
  }

  void removeTask(DownloadTask task) {
    final wasHead =
        downloadingTasks.isNotEmpty && downloadingTasks.first == task;
    downloadingTasks.remove(task);
    task.refreshBackgroundTask();
    notifyListeners();
    saveCurrentDownloadingTasks();
    refreshDownloadBackgroundTasks();
    if (wasHead &&
        downloadingTasks.isNotEmpty &&
        !downloadingTasks.first.isError) {
      downloadingTasks.first.resume();
    }
  }

  void moveToFirst(DownloadTask task) {
    if (!downloadingTasks.contains(task) || downloadingTasks.first == task) {
      return;
    }
    var shouldResume = !downloadingTasks.first.isPaused;
    downloadingTasks.first.pause();
    downloadingTasks.remove(task);
    downloadingTasks.insert(0, task);
    notifyListeners();
    saveCurrentDownloadingTasks();
    if (shouldResume) {
      downloadingTasks.first.resume();
    }
    refreshDownloadBackgroundTasks();
  }

  void retryTask(DownloadTask task) {
    if (!downloadingTasks.contains(task) || !task.isError) return;
    moveToFirst(task);
    task.resume();
  }

  Future<void> _taskSaveTail = Future<void>.value();
  Timer? _scheduledTaskSave;

  void scheduleCurrentDownloadingTasksSave() {
    _scheduledTaskSave ??= Timer(const Duration(seconds: 1), () {
      _scheduledTaskSave = null;
      unawaited(saveCurrentDownloadingTasks());
    });
  }

  Future<void> saveCurrentDownloadingTasks() {
    _scheduledTaskSave?.cancel();
    _scheduledTaskSave = null;
    final write = _taskSaveTail.then((_) async {
      final tasks = downloadingTasks.map((e) => e.toJson()).toList();
      await atomicWriteString(
        File(FilePath.join(App.dataPath, 'downloading_tasks.json')),
        jsonEncode(tasks),
      );
    });
    _taskSaveTail = write.catchError((Object error, StackTrace stack) {
      Log.error('Download', 'Failed to save download queue: $error', stack);
    });
    return write;
  }

  void restoreDownloadingTasks() {
    var file = File(FilePath.join(App.dataPath, 'downloading_tasks.json'));
    if (file.existsSync()) {
      try {
        _applyRestoredDownloadingTasks(jsonDecode(file.readAsStringSync()));
      } catch (e) {
        Log.error("LocalManager", "Failed to restore downloading tasks: $e");
      }
    }
  }

  Future<void> restoreDownloadingTasksAsync() async {
    final path = FilePath.join(App.dataPath, 'downloading_tasks.json');
    List<Object?> loaded;
    try {
      loaded = await Isolate.run(() async {
        final file = File(path);
        if (!await file.exists()) return const <Object?>[false, null];
        return <Object?>[true, jsonDecode(await file.readAsString())];
      });
    } catch (e) {
      Log.error("LocalManager", "Failed to restore downloading tasks: $e");
      return;
    }
    if (loaded[0] != true) return;
    try {
      _applyRestoredDownloadingTasks(loaded[1]);
    } catch (e) {
      Log.error("LocalManager", "Failed to restore downloading tasks: $e");
    }
  }

  void _applyRestoredDownloadingTasks(Object? tasks) {
    if (tasks is! Iterable) {
      throw const FormatException('Invalid task list');
    }
    for (var e in tasks) {
      if (e is! Map<String, dynamic>) continue;
      try {
        var task = DownloadTask.fromJson(e);
        if (task != null) {
          downloadingTasks.add(task);
          task.trackBackgroundTask(queued: true);
        }
      } catch (taskError, taskStack) {
        Log.error(
          "LocalManager",
          "Failed to restore one download task: $taskError",
          taskStack,
        );
      }
    }
  }

  void addTask(DownloadTask task) {
    if (downloadingTasks.contains(task)) {
      return;
    }
    downloadingTasks.add(task);
    task.trackBackgroundTask(queued: true);
    notifyListeners();
    saveCurrentDownloadingTasks();
    downloadingTasks.first.resume();
    refreshDownloadBackgroundTasks();
  }

  void refreshDownloadBackgroundTasks() {
    for (final task in List<DownloadTask>.of(downloadingTasks)) {
      task.refreshBackgroundTask();
    }
  }

  void deleteComic(LocalComic c, [bool removeFileOnDisk = true]) {
    if (removeFileOnDisk && c.managedByApp && _isManagedPathString(c.baseDir)) {
      _deleteDirectories([Directory(c.baseDir)]);
    }
    _dropLocalComicReferences(c);
  }

  Future<void> deleteComicAsync(
    LocalComic c, [
    bool removeFileOnDisk = true,
  ]) async {
    if (removeFileOnDisk &&
        c.managedByApp &&
        await _isManagedPathAsync(c.baseDir)) {
      _deleteDirectories([Directory(c.baseDir)]);
    }
    _dropLocalComicReferences(c);
  }

  void _dropLocalComicReferences(LocalComic c) {
    if (c.comicType == ComicType.local) {
      if (HistoryManager().find(c.id, c.comicType) != null) {
        HistoryManager().remove(c.id, c.comicType);
      }
      var folders = LocalFavoritesManager().find(c.id, c.comicType);
      for (var f in folders) {
        LocalFavoritesManager().deleteComicWithId(f, c.id, c.comicType);
      }
    }
    remove(c.id, c.comicType);
    notifyListeners();
  }

  List<Directory> _chapterDirectories(LocalComic c, List<String> chapters) => [
    for (final chapter in chapters)
      Directory(FilePath.join(c.baseDir, getChapterDirectoryName(chapter))),
  ];

  void _deleteChapterRecords(LocalComic c, List<String> chapters) {
    var newDownloadedChapters = c.downloadedChapters
        .where((e) => !chapters.contains(e))
        .toList();
    if (newDownloadedChapters.isNotEmpty) {
      _db.execute(
        'UPDATE comics SET downloadedChapters = ? WHERE id = ? AND comic_type = ?;',
        [jsonEncode(newDownloadedChapters), c.id, c.comicType.value],
      );
    } else {
      _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
        c.id,
        c.comicType.value,
      ]);
    }
    _invalidateComicCaches(c.id, c.comicType);
  }

  void deleteComicChapters(LocalComic c, List<String> chapters) {
    if (chapters.isEmpty) {
      return;
    }
    final directories = _chapterDirectories(c, chapters);
    final shouldRemove =
        c.managedByApp &&
        directories.isNotEmpty &&
        directories.every((dir) => _isManagedPathString(dir.path));
    _deleteChapterRecords(c, chapters);
    if (shouldRemove) {
      _deleteDirectories(directories);
    }
    notifyListeners();
  }

  Future<void> deleteComicChaptersAsync(
    LocalComic c,
    List<String> chapters,
  ) async {
    if (chapters.isEmpty) {
      return;
    }
    final directories = _chapterDirectories(c, chapters);
    final existing = <Directory>[];
    for (final dir in directories) {
      if (await dir.exists()) {
        existing.add(dir);
      }
    }
    var shouldRemove = c.managedByApp && existing.isNotEmpty;
    if (shouldRemove) {
      for (final dir in existing) {
        if (!await _isManagedPathAsync(dir.path)) {
          shouldRemove = false;
          break;
        }
      }
    }
    _deleteChapterRecords(c, chapters);
    if (shouldRemove) {
      _deleteDirectories(existing);
    }
    notifyListeners();
  }

  bool _deleteComicRecordsBatch(
    List<LocalComic> comics,
    bool removeFavoriteAndHistory,
  ) {
    _db.execute('BEGIN TRANSACTION;');
    try {
      for (var c in comics) {
        _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
          c.id,
          c.comicType.value,
        ]);
      }
    } catch (e, s) {
      Log.error("LocalManager", "Failed to batch delete comics: $e", s);
      _db.execute('ROLLBACK;');
      return false;
    }
    _db.execute('COMMIT;');

    for (final c in comics) {
      _invalidateComicCaches(c.id, c.comicType);
    }
    var comicIDs = comics.map((e) => ComicID(e.comicType, e.id)).toList();
    if (removeFavoriteAndHistory) {
      LocalFavoritesManager().batchDeleteComicsInAllFolders(comicIDs);
      HistoryManager().batchDeleteHistories(comicIDs);
    }
    notifyListeners();
    return true;
  }

  void batchDeleteComics(
    List<LocalComic> comics, [
    bool removeFileOnDisk = true,
    bool removeFavoriteAndHistory = true,
  ]) {
    if (comics.isEmpty) {
      return;
    }
    var shouldRemovedDirs = <Directory>[];
    if (removeFileOnDisk) {
      for (var c in comics) {
        if (c.managedByApp && _isManagedPathString(c.baseDir)) {
          shouldRemovedDirs.add(Directory(c.baseDir));
        }
      }
    }
    if (!_deleteComicRecordsBatch(comics, removeFavoriteAndHistory)) {
      return;
    }
    if (removeFileOnDisk) {
      _deleteDirectories(shouldRemovedDirs);
    }
  }

  Future<void> batchDeleteComicsAsync(
    List<LocalComic> comics, [
    bool removeFileOnDisk = true,
    bool removeFavoriteAndHistory = true,
  ]) async {
    if (comics.isEmpty) {
      return;
    }
    var shouldRemovedDirs = <Directory>[];
    if (removeFileOnDisk) {
      for (var c in comics) {
        if (!c.managedByApp) continue;
        final dir = Directory(c.baseDir);
        if (await dir.exists() && await _isManagedPathAsync(dir.path)) {
          shouldRemovedDirs.add(dir);
        }
      }
    }
    if (!_deleteComicRecordsBatch(comics, removeFavoriteAndHistory)) {
      return;
    }
    if (removeFileOnDisk) {
      _deleteDirectories(shouldRemovedDirs);
    }
  }

  static int _deleteBatchId = 0;

  /// Keep each deletion batch independent: another batch must never replace or
  /// deduplicate work that has already removed its corresponding DB records.
  static void _deleteDirectories(List<Directory> directories) {
    if (directories.isEmpty) return;
    final paths = directories.map((dir) => dir.path).toList();
    final storagePath = LocalManager().path;
    final root = storagePath.startsWith('android://')
        ? storagePath
        : path_utils.canonicalize(storagePath);
    unawaited(
      BackgroundTasks.instance
          .run<void>('local-delete:${++_deleteBatchId}', 'Delete local files', (
            task,
          ) async {
            task.update(completed: 0, total: paths.length);
            final progress = ReceivePort();
            final subscription = progress.listen((completed) {
              task.update(completed: completed as int);
            });
            late List<String> errors;
            try {
              errors = await _deleteDirectoriesInIsolate(
                paths,
                root,
                progress.sendPort,
              );
            } finally {
              await subscription.cancel();
              progress.close();
            }
            for (final error in errors) {
              task.addError(error);
              Log.error('LocalManager', error);
            }
            task.update(completed: paths.length);
          })
          .catchError((Object error, StackTrace stack) {
            Log.error(
              'LocalManager',
              'Failed to run local directory cleanup: $error',
              stack,
            );
          }),
    );
  }

  // Only send paths, the captured storage root, and a SendPort to the worker.
  // In particular, do not capture the UI task/notifier in an isolate closure.
  static Future<List<String>> _deleteDirectoriesInIsolate(
    List<String> paths,
    String root,
    SendPort progress,
  ) => Isolate.run(() async {
    var errors = <String>[];
    await SAFTaskWorker().init();
    await overrideIO(() async {
      var completed = 0;
      for (var path in paths) {
        var dir = Directory(path);
        try {
          final target = path_utils.canonicalize(path);
          var current = target;
          final saf = root.startsWith('android://');
          var safe = saf
              ? _isSafChild(root, path)
              : target != root && path_utils.isWithin(root, target);
          while (safe && !saf) {
            if (FileSystemEntity.typeSync(current, followLinks: false) ==
                FileSystemEntityType.link) {
              safe = false;
              break;
            }
            if (current == root) break;
            final parent = path_utils.dirname(current);
            if (parent == current ||
                (parent != root && !path_utils.isWithin(root, parent))) {
              safe = false;
              break;
            }
            current = parent;
          }
          if (!safe) {
            throw const FileSystemException(
              'Refusing to delete a path outside local storage',
            );
          }
          for (var attempt = 0; attempt < 3; attempt++) {
            if (!await dir.exists()) {
              break;
            }
            if (FileSystemEntity.typeSync(dir.path, followLinks: false) ==
                FileSystemEntityType.link) {
              throw const FileSystemException(
                'Refusing to delete a symbolic link',
              );
            }
            try {
              await dir.delete(recursive: true);
            } catch (e) {
              if (attempt == 2) rethrow;
            }
            if (!await dir.exists()) {
              break;
            }
            await Future.delayed(Duration(milliseconds: 100 * (attempt + 1)));
          }
          if (await dir.exists()) {
            throw FileSystemException(
              'Directory still exists after delete retries',
              dir.path,
            );
          }
        } catch (e, s) {
          errors.add(
            "Failed to delete local directory ${dir.path}: "
            "$e\n${s.toString()}",
          );
        } finally {
          progress.send(++completed);
        }
      }
    });
    return errors;
  });

  static bool _isSafChild(String root, String target) {
    if (!target.startsWith('$root/')) return false;
    return target
        .substring(root.length + 1)
        .split('/')
        .every((part) => part.isNotEmpty && part != '.' && part != '..');
  }

  bool _isManagedPathString(String candidate) {
    if (path.startsWith('android://')) return _isSafChild(path, candidate);
    final root = path_utils.canonicalize(path);
    final target = path_utils.canonicalize(candidate);
    return target != root && path_utils.isWithin(root, target);
  }

  bool _isManagedPath(String candidate) {
    if (!_isManagedPathString(candidate)) return false;
    if (path.startsWith('android://')) return true;

    // A canonical string alone does not protect against an existing symlink
    // in a path component. Reject links before any caller writes or deletes.
    final root = path_utils.canonicalize(path);
    var current = path_utils.canonicalize(candidate);
    while (true) {
      if (FileSystemEntity.typeSync(current, followLinks: false) ==
          FileSystemEntityType.link) {
        return false;
      }
      if (current == root) break;
      final parent = path_utils.dirname(current);
      if (parent == current ||
          (parent != root && !path_utils.isWithin(root, parent))) {
        return false;
      }
      current = parent;
    }
    return true;
  }

  Future<bool> _isManagedPathAsync(String candidate) async {
    if (!_isManagedPathString(candidate)) return false;
    if (path.startsWith('android://')) return true;
    final root = path_utils.canonicalize(path);
    var current = path_utils.canonicalize(candidate);
    while (true) {
      if (await FileSystemEntity.type(current, followLinks: false) ==
          FileSystemEntityType.link) {
        return false;
      }
      if (current == root) break;
      final parent = path_utils.dirname(current);
      if (parent == current ||
          (parent != root && !path_utils.isWithin(root, parent))) {
        return false;
      }
      current = parent;
    }
    return true;
  }

  bool isManagedPath(String candidate) => _isManagedPath(candidate);

  Future<bool> isManagedPathAsync(String candidate) =>
      _isManagedPathAsync(candidate);

  static String getChapterDirectoryName(String name) {
    var builder = StringBuffer();
    for (var i = 0; i < name.length; i++) {
      var char = name[i];
      if (char == '/' ||
          char == '\\' ||
          char == ':' ||
          char == '*' ||
          char == '?' ||
          char == '"' ||
          char == '<' ||
          char == '>' ||
          char == '|') {
        builder.write('_');
      } else {
        builder.write(char);
      }
    }
    return builder.toString();
  }
}

class LocalRefreshResult {
  final int discovered;
  final int updated;
  final int missing;
  final bool canceled;

  const LocalRefreshResult(
    this.discovered,
    this.updated,
    this.missing,
    this.canceled,
  );
}

enum LocalSortType {
  name("name"),
  timeAsc("time_asc"),
  timeDesc("time_desc"),
  sizeAsc("size_asc"),
  sizeDesc("size_desc");

  final String value;

  const LocalSortType(this.value);

  static LocalSortType fromString(String value) {
    for (var type in values) {
      if (type.value == value) {
        return type;
      }
    }
    return name;
  }
}

DateTime validLocalModifiedTime(DateTime modified) =>
    modified.millisecondsSinceEpoch > 0 ? modified : DateTime.now();
