import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/db.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/image_provider/image_favorites_provider.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/channel.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';

import 'app.dart';
import 'consts.dart';

part "image_favorites.dart";

typedef HistoryType = ComicType;

abstract mixin class HistoryMixin {
  String get title;

  String? get subTitle;

  String get cover;

  String get id;

  int? get maxPage => null;

  HistoryType get historyType;
}

class History implements Comic {
  HistoryType type;

  DateTime time;

  @override
  String title;

  @override
  String subtitle;

  @override
  String cover;

  int ep;

  int page;

  int? group;

  @override
  String id;

  Set<String> readEpisode;

  @override
  int? maxPage;

  History.fromModel({
    required HistoryMixin model,
    required this.ep,
    required this.page,
    this.group,
    Set<String>? readChapters,
    DateTime? time,
  }) : type = model.historyType,
       title = model.title,
       subtitle = model.subTitle ?? '',
       cover = model.cover,
       id = model.id,
       readEpisode = readChapters ?? <String>{},
       time = time ?? DateTime.now();

  History.fromMap(Map<String, dynamic> map)
    : type = HistoryType(map["type"]),
      time = DateTime.fromMillisecondsSinceEpoch(map["time"]),
      title = map["title"],
      subtitle = map["subtitle"],
      cover = map["cover"],
      ep = map["ep"],
      page = map["page"],
      id = map["id"],
      readEpisode = Set<String>.from(
        (map["readEpisode"] as List<dynamic>?)?.toSet() ?? const <String>{},
      ),
      maxPage = map["max_page"];

  @override
  String toString() {
    return 'History{type: $type, time: $time, title: $title, subtitle: $subtitle, cover: $cover, ep: $ep, page: $page, id: $id}';
  }

  History.fromRow(Row row)
    : type = HistoryType(row["type"]),
      time = DateTime.fromMillisecondsSinceEpoch(row["time"]),
      title = row["title"],
      subtitle = row["subtitle"],
      cover = row["cover"],
      ep = row["ep"],
      page = row["page"],
      id = row["id"],
      readEpisode = Set<String>.from(
        (row["readEpisode"] as String)
            .split(',')
            .where((element) => element != ""),
      ),
      maxPage = row["max_page"],
      group = row["chapter_group"];

  @override
  bool operator ==(Object other) {
    return other is History && type == other.type && id == other.id;
  }

  @override
  int get hashCode => Object.hash(id, type);

  /// Lowercased text [matchesQuery] searches over. The history page keeps one
  /// of these per row so typing does not rebuild it per keystroke.
  String get searchableText => [
    title,
    subtitle,
    id,
    sourceKey,
    type.comicSource?.name ?? '',
  ].join('\n').toLowerCase();

  bool matchesQuery(String query) {
    final words = query.trim().toLowerCase().split(RegExp(r'\s+'));
    return words.every(searchableText.contains);
  }

  String get lastReadTime {
    final local = time.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${pad(local.month)}-${pad(local.day)} '
        '${pad(local.hour)}:${pad(local.minute)}';
  }

  @override
  String get description {
    var res = "";
    if (group != null) {
      res += "${"Group @group".tlParams({"group": group!})} - ";
    }
    if (ep >= 1) {
      res += "Chapter @ep".tlParams({"ep": ep});
    }
    if (page >= 1) {
      if (ep >= 1) {
        res += " - ";
      }
      res += "Page @page".tlParams({"page": page});
    }
    return res.isEmpty ? lastReadTime : '$res\n$lastReadTime';
  }

  @override
  String? get favoriteId => null;

  @override
  String? get language => null;

  @override
  String get sourceKey => type == ComicType.local
      ? 'local'
      : type.comicSource?.key ?? "Unknown:${type.value}";

  @override
  double? get stars => null;

  @override
  List<String>? get tags => null;

  @override
  Map<String, dynamic> toJson() {
    throw UnimplementedError();
  }
}

class ReadCompletion {
  ReadCompletion(this._completed);

  final Set<String> _completed;

  bool isCompleted(String id, ComicType type) =>
      _completed.contains("${type.value}:$id");

  bool sameAs(ReadCompletion? other) {
    if (other == null || other._completed.length != _completed.length) {
      return false;
    }
    return _completed.containsAll(other._completed);
  }
}

class HistoryBadge {
  const HistoryBadge(this.page, this.maxPage);

  final int page;

  final int? maxPage;
}

class HistoryChange {
  HistoryChange.added(History item)
    : id = item.id,
      type = item.type,
      history = item;

  HistoryChange.removed(this.id, this.type) : history = null;

  final String id;

  final ComicType type;

  final History? history;

  bool get isRemoval => history == null;
}

class HistoryChangeEvent {
  const HistoryChangeEvent(this.sequence, this.changes, {this.reset = false});

  final int sequence;

  final List<HistoryChange> changes;

  final bool reset;
}

class HistoryManager with ChangeNotifier {
  static HistoryManager? cache;

  HistoryManager.create();

  factory HistoryManager() =>
      cache == null ? (cache = HistoryManager.create()) : cache!;

  late Database _db;

  int get length => _db.select("select count(*) from history;").first[0] as int;

  Map<String, bool>? _cachedHistoryIds;

  final cachedHistories = <String, History>{};

  /// Page numbers for the tile badge. Tiles rebuild often (scroll, selection,
  /// history notifications), and [find] reads and decodes a whole row for each
  /// visible tile every time. This keeps only what the badge draws and is
  /// dropped whenever a row changes.
  static const _badgeCacheLimit = 512;
  final _badges = <String, HistoryBadge>{};

  final _badgeListenables = <String, ValueNotifier<HistoryBadge?>>{};

  // Bounded so a page that stays mounted long enough to receive events from a
  // stale reader can still tell that history it already saw is complete.
  static const _eventLogLimit = 256;
  static final _eventLog = <HistoryChangeEvent>[];
  static int _eventSequence = 0;

  static int get eventSequence => _eventSequence;

  /// The retained events after [sequence], or null when events were evicted
  /// and listeners must reload from the database.
  static List<HistoryChangeEvent>? eventsAfter(int sequence) {
    if (sequence == _eventSequence) return const [];
    final events = <HistoryChangeEvent>[];
    for (final event in _eventLog) {
      if (event.sequence > sequence) events.add(event);
    }
    if (events.isEmpty || events.first.sequence != sequence + 1) return null;
    return events;
  }

  void _emitEvent([
    List<HistoryChange> changes = const [],
    bool reset = false,
  ]) {
    _eventLog.add(HistoryChangeEvent(++_eventSequence, changes, reset: reset));
    if (_eventLog.length > _eventLogLimit) {
      _eventLog.removeRange(0, _eventLog.length - _eventLogLimit);
    }
    notifyListeners();
  }

  void _setBadgeListenable(String id, ComicType type, HistoryBadge? value) {
    final notifier = _badgeListenables[_cacheKey(id, type)];
    if (notifier == null) return;
    final current = notifier.value;
    if (current == null ? value != null : value == null) {
      notifier.value = value;
    } else if (current != null &&
        value != null &&
        (current.page != value.page || current.maxPage != value.maxPage)) {
      notifier.value = value;
    }
  }

  ValueListenable<HistoryBadge?> badgeListenable(String id, ComicType type) {
    final cacheKey = _cacheKey(id, type);
    final existing = _badgeListenables[cacheKey];
    if (existing != null) return existing;
    if (_badgeListenables.length >= _badgeCacheLimit) {
      _badgeListenables.removeWhere((_, notifier) => !notifier.hasListeners);
    }
    final notifier = ValueNotifier<HistoryBadge?>(badge(id, type));
    _badgeListenables[cacheKey] = notifier;
    return notifier;
  }

  bool isInitialized = false;
  Future<void>? _initializing;

  String _cacheKey(String id, HistoryType type) => "${type.value}:$id";

  Future<void> init() => _initializing ??= _initWithReset();

  Future<void> _initWithReset() async {
    try {
      await _initInternal();
    } catch (_) {
      _initializing = null;
      isInitialized = false;
      _cachedHistoryIds = null;
      cachedHistories.clear();
      _badges.clear();
      try {
        _db.close();
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> _initInternal() async {
    if (isInitialized) return;
    final dbPath = "${App.dataPath}/history.db";
    _db = await openAppDatabaseWithRecovery(
      path: dbPath,
      integrityCheckFailedMessage: 'history database integrity check failed',
      logTag: 'History',
      createSchema: _createHistoryTable,
    );

    var columns = _db.select("PRAGMA table_info(history);");
    if (!columns.any((element) => element["name"] == "chapter_group")) {
      _db.execute("alter table history add column chapter_group int;");
    }
    final hasSingleIdPrimaryKey =
        columns.any(
          (element) => element['name'] == 'id' && element['pk'] == 1,
        ) &&
        !columns.any(
          (element) => element['name'] == 'type' && element['pk'] == 2,
        );
    if (hasSingleIdPrimaryKey) {
      _db.execute('BEGIN;');
      try {
        _db.execute('''
          CREATE TABLE history_migrated (
            id TEXT NOT NULL, title TEXT, subtitle TEXT, cover TEXT,
            time INT, type INT, ep INT, page INT, readEpisode TEXT,
            max_page INT, chapter_group INT, PRIMARY KEY (id, type)
          );
        ''');
        _db.execute('''
          INSERT OR REPLACE INTO history_migrated
          SELECT id, title, subtitle, cover, time, type, ep, page,
                 readEpisode, max_page, chapter_group FROM history;
        ''');
        _db.execute('DROP TABLE history;');
        _db.execute('ALTER TABLE history_migrated RENAME TO history;');
        _db.execute('COMMIT;');
      } catch (_) {
        _db.execute('ROLLBACK;');
        rethrow;
      }
    }

    // getRecent() and the history list sort by time on every call. Without an
    // index SQLite sorts the whole table each time (3.8 ms for 4k rows; 0.08 ms
    // with the index).
    _db.execute('CREATE INDEX IF NOT EXISTS history_time ON history(time);');

    _emitEvent();
    ImageFavoriteManager().init();
    isInitialized = true;
  }

  void _createHistoryTable(Database db) {
    db.execute("""
        create table if not exists history (
          id text not null,
          title text,
          subtitle text,
          cover text,
          time int,
          type int,
          ep int,
          page int,
          readEpisode text,
          max_page int,
          chapter_group int,
          primary key (id, type)
        );
      """);
  }

  static const _insertHistorySql = """
        insert or replace into history (id, title, subtitle, cover, time, type, ep, page, readEpisode, max_page, chapter_group)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      """;

  /// Native sqlite handles must stay in their owning isolate.
  Future<void> addHistoryAsync(History newItem) async {
    addHistory(newItem);
  }

  void addHistory(History newItem) {
    _db.execute(_insertHistorySql, [
      newItem.id,
      newItem.title,
      newItem.subtitle,
      newItem.cover,
      newItem.time.millisecondsSinceEpoch,
      newItem.type.value,
      newItem.ep,
      newItem.page,
      newItem.readEpisode.join(','),
      newItem.maxPage,
      newItem.group,
    ]);
    if (_cachedHistoryIds == null) {
      updateCache();
    } else {
      _cachedHistoryIds![_cacheKey(newItem.id, newItem.type)] = true;
    }
    final cacheKey = _cacheKey(newItem.id, newItem.type);
    cachedHistories[cacheKey] = newItem;
    if (cachedHistories.length > 10) {
      cachedHistories.remove(cachedHistories.keys.first);
    }
    _badges.remove(cacheKey);
    _badges[cacheKey] = HistoryBadge(newItem.page, newItem.maxPage);
    if (_badges.length > _badgeCacheLimit) {
      _badges.remove(_badges.keys.first);
    }
    _setBadgeListenable(
      newItem.id,
      newItem.type,
      HistoryBadge(newItem.page, newItem.maxPage),
    );
    _emitEvent([HistoryChange.added(newItem)]);
  }

  void clearHistory() {
    _db.execute("delete from history;");
    updateCache();
    for (final notifier in _badgeListenables.values) {
      notifier.value = null;
    }
    _emitEvent(const [], true);
    DataSync.instance?.onDataChanged();
  }

  void clearUnfavoritedHistory() {
    final removed = <HistoryChange>[];
    _db.execute('BEGIN TRANSACTION;');
    try {
      final idAndTypes = _db.select("""
      select id, type from history;
    """);
      for (var element in idAndTypes) {
        final id = element["id"] as String;
        final type = ComicType(element["type"] as int);
        if (!LocalFavoritesManager().isExist(id, type)) {
          _db.execute(
            """
          delete from history
          where id == ? and type == ?;
        """,
            [id, type.value],
          );
          removed.add(HistoryChange.removed(id, type));
        }
      }
      _db.execute('COMMIT;');
    } catch (e) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
    updateCache();
    for (final change in removed) {
      _setBadgeListenable(change.id, change.type, null);
    }
    _emitEvent(removed);
    DataSync.instance?.onDataChanged();
  }

  void remove(String id, ComicType type) async {
    _db.execute(
      """
      delete from history
      where id == ? and type == ?;
    """,
      [id, type.value],
    );
    updateCache();
    _setBadgeListenable(id, type, null);
    _emitEvent([HistoryChange.removed(id, type)]);
    DataSync.instance?.onDataChanged();
  }

  void updateCache() {
    _cachedHistoryIds = {};
    _badges.clear();
    var res = _db.select("""
        select id, type from history;
      """);
    for (var element in res) {
      _cachedHistoryIds![_cacheKey(
            element["id"] as String,
            ComicType(element["type"] as int),
          )] =
          true;
    }
    for (var key in cachedHistories.keys.toList()) {
      if (!_cachedHistoryIds!.containsKey(key)) {
        cachedHistories.remove(key);
      }
    }
  }

  History? find(String id, ComicType type) {
    if (_cachedHistoryIds == null) {
      updateCache();
    }
    var cacheKey = _cacheKey(id, type);
    if (!_cachedHistoryIds!.containsKey(cacheKey)) {
      return null;
    }
    if (cachedHistories.containsKey(cacheKey)) {
      return cachedHistories[cacheKey];
    }

    var res = _db.select(
      """
      select * from history
      where id == ? and type == ?;
    """,
      [id, type.value],
    );
    if (res.isEmpty) {
      return null;
    }
    return History.fromRow(res.first);
  }

  HistoryBadge? badge(String id, ComicType type) {
    if (_cachedHistoryIds == null) {
      updateCache();
    }
    var cacheKey = _cacheKey(id, type);
    final cached = _badges.remove(cacheKey);
    if (cached != null) {
      _badges[cacheKey] = cached;
      return cached;
    }
    if (!_cachedHistoryIds!.containsKey(cacheKey)) {
      return null;
    }
    var res = _db.select(
      """
      select page, max_page from history
      where id == ? and type == ?;
    """,
      [id, type.value],
    );
    if (res.isEmpty) {
      return null;
    }
    final badge = HistoryBadge(
      res.first['page'] as int,
      res.first['max_page'] as int?,
    );
    _badges[cacheKey] = badge;
    if (_badges.length > _badgeCacheLimit) {
      _badges.remove(_badges.keys.first);
    }
    return badge;
  }

  /// Which comics have been read to their last page.
  ///
  /// Reads only the columns the read filter needs, so callers can refresh it
  /// without decoding every history row.
  ReadCompletion readCompletion() {
    if (_cachedHistoryIds == null) {
      updateCache();
    }
    final res = _db.select("""
      select id, type from history
      where page == max_page;
    """);
    return ReadCompletion({
      for (var element in res) "${element["type"]}:${element["id"]}",
    });
  }

  List<History> getAll() {
    var res = _db.select("""
      select * from history
      order by time DESC;
    """);
    return res.map((element) => History.fromRow(element)).toList();
  }

  List<History> getRecent() {
    var res = _db.select("""
      select * from history
      order by time DESC
      limit 20;
    """);
    return res.map((element) => History.fromRow(element)).toList();
  }

  int count() {
    var res = _db.select("""
      select count(*) from history;
    """);
    return res.first[0] as int;
  }

  void close() {
    if (!isInitialized) return;
    isInitialized = false;
    _db.close();
    _cachedHistoryIds = null;
    cachedHistories.clear();
    _badges.clear();
    for (final notifier in _badgeListenables.values) {
      notifier.value = null;
    }
    _badgeListenables.clear();
    _initializing = null;
  }

  void batchDeleteHistories(List<ComicID> histories) {
    if (histories.isEmpty) return;
    _db.execute('BEGIN TRANSACTION;');
    try {
      for (var history in histories) {
        _db.execute(
          """
          delete from history
          where id == ? and type == ?;
        """,
          [history.id, history.type.value],
        );
      }
      _db.execute('COMMIT;');
    } catch (e) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
    updateCache();
    for (final history in histories) {
      _setBadgeListenable(history.id, history.type, null);
    }
    _emitEvent([
      for (final history in histories)
        HistoryChange.removed(history.id, history.type),
    ]);
    DataSync.instance?.onDataChanged();
  }

  Future<bool> refreshHistoryInfo(
    History history, {
    bool Function()? isCancelled,
    void Function(String reason)? onError,
  }) async {
    if (history.type == ComicType.local) return false;
    return _refreshSingleHistory(
      history,
      isCancelled: isCancelled,
      onError: onError,
    );
  }

  Future<bool> _refreshSingleHistory(
    History history, {
    bool Function()? isCancelled,
    void Function(String reason)? onError,
  }) async {
    if (isCancelled?.call() == true) return false;
    final source = history.type.comicSource;
    if (source?.loadComicInfo == null) {
      onError?.call('Comic source is unavailable');
      return false;
    }
    for (var attempt = 0; attempt < 3; attempt++) {
      if (isCancelled?.call() == true) return false;
      try {
        final details = (await source!.loadComicInfo!(history.id)).data;
        if (isCancelled?.call() == true) return false;
        // Keep reading progress changed while this background request was
        // running, and never recreate a history the user has just removed.
        final current = find(history.id, history.type);
        if (current == null) return true;
        final updated = History.fromMap({
          'type': current.type.value,
          'time': current.time.millisecondsSinceEpoch,
          'title': details.title,
          'subtitle': details.subTitle ?? '',
          'cover': details.cover,
          'ep': current.ep,
          'page': current.page,
          'id': current.id,
          'readEpisode': current.readEpisode.toList(),
          'max_page': current.maxPage,
        });
        updated.group = current.group;
        addHistory(updated);
        return true;
      } catch (error, stack) {
        if (isCancelled?.call() == true) return false;
        Log.error(
          'History',
          'Exception while refreshing history info: $error',
          stack,
        );
        if (attempt == 2) {
          onError?.call(error.toString());
          return false;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    return false;
  }

  Stream<RefreshProgress> refreshAllHistoriesStream({
    bool Function()? isCancelled,
    void Function(History history, String reason)? onError,
  }) {
    var subscriptionCancelled = false;
    final controller = StreamController<RefreshProgress>(
      onCancel: () => subscriptionCancelled = true,
    );
    bool cancelled() => subscriptionCancelled || isCancelled?.call() == true;
    _refreshAllHistoriesBase(controller, cancelled, onError).then(
      (_) {
        controller.close();
      },
      onError: (Object error, StackTrace stack) {
        if (!subscriptionCancelled) controller.addError(error, stack);
        controller.close();
      },
    );
    return controller.stream;
  }

  Future<void> _refreshAllHistoriesBase(
    StreamController<RefreshProgress> controller,
    bool Function() isCancelled,
    void Function(History history, String reason)? onError,
  ) async {
    final histories = getAll();
    final remote = histories.where((h) => h.type != ComicType.local).toList();
    final skipped = histories.length - remote.length;
    var current = 0;
    var success = 0;
    var failed = 0;
    void report() {
      if (!isCancelled()) {
        controller.add(
          RefreshProgress(remote.length, current, success, failed, skipped),
        );
      }
    }

    report();
    final channel = Channel<History>(10);
    final producer = () async {
      try {
        var count = 0;
        for (final history in remote) {
          if (isCancelled()) break;
          await channel.push(history);
          count++;
          if (count % 5 == 0 && count < remote.length && !isCancelled()) {
            final delay = (count % 100 + 1).clamp(1, 10);
            await Future<void>.delayed(Duration(seconds: delay));
          }
        }
      } finally {
        channel.close();
      }
    }();
    await Future.wait(
      List.generate(5, (_) async {
        while (true) {
          final history = await channel.pop();
          if (history == null) break;
          // Drain the bounded queue when cancelled so the producer cannot stay
          // blocked in push() after all workers stop making requests.
          if (isCancelled()) continue;
          final ok = await _refreshSingleHistory(
            history,
            isCancelled: isCancelled,
            onError: (reason) => onError?.call(history, reason),
          );
          if (isCancelled()) continue;
          current++;
          if (ok) {
            success++;
          } else {
            failed++;
          }
          report();
        }
      }),
    );
    await producer;
    _emitEvent();
  }
}

class RefreshProgress {
  final int total;
  final int current;
  final int success;
  final int failed;
  final int skipped;

  RefreshProgress(
    this.total,
    this.current,
    this.success,
    this.failed,
    this.skipped,
  );
}
