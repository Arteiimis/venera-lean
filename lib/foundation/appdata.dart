import 'dart:convert';
import 'dart:async';
import 'package:venera/foundation/search_history.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata_writer.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/reader_orientation_behavior.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/init.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/atomic_file.dart';

export 'package:venera/foundation/appdata_writer.dart';

class Appdata with Init, WidgetsBindingObserver {
  Appdata._create();

  /// Extraction budget in MiB. Owned here because device-specific settings
  /// list keys, while [ArchiveLimits] reads it through this constant.
  static const archiveLimitSettingKey = 'archiveMaxExpandedMB';

  /// Shared by the wide shell toggle and Appearance settings and kept synced
  /// so the collapse choice follows the user across devices.
  static const mainSidebarCollapsedSettingKey = 'mainSidebarCollapsed';

  final Settings settings = Settings._create();

  var searchHistory = <String>[];
  var searchRecords = <SearchHistoryEntry>[];
  Timer? _searchSaveTimer;
  bool _searchProgressDirty = false;

  List<SearchHistoryEntry> get searchHistoryEntries => [
    ...searchRecords,
    for (final word in searchHistory)
      if (!searchRecords.any((e) => e.keyword == word))
        SearchHistoryEntry(keyword: word),
  ].take(50).toList();

  void rememberSearch(SearchHistoryEntry entry) {
    searchRecords.removeWhere((e) => e.identity == entry.identity);
    searchRecords.insert(0, entry);
    if (searchRecords.length > 50) searchRecords.removeLast();
    searchHistory.remove(entry.keyword);
    searchHistory.insert(0, entry.keyword);
    if (searchHistory.length > 50) searchHistory.removeLast();
    _searchProgressDirty = true;
    _markSearchChanged();
    unawaited(saveData(false));
  }

  void updateSearchPage(String identity, int page) {
    final index = searchRecords.indexWhere((e) => e.identity == identity);
    if (index < 0 || page < 1 || searchRecords[index].page == page) return;
    searchRecords[index] = searchRecords[index].atPage(page);
    _searchProgressDirty = true;
    _markSearchChanged();
    _searchSaveTimer?.cancel();
    _searchSaveTimer = Timer(const Duration(seconds: 2), () {
      _searchSaveTimer = null;
      unawaited(saveData(false));
    });
  }

  Future<void> flushSearchProgress() async {
    _searchSaveTimer?.cancel();
    _searchSaveTimer = null;
    if (_searchProgressDirty) {
      _searchProgressDirty = false;
      unawaited(saveData());
    }
    _flushPendingSave();
    await _pendingSave;
  }

  void removeSearchEntry(SearchHistoryEntry entry) {
    searchRecords.removeWhere((e) => e.identity == entry.identity);
    if (!searchRecords.any((e) => e.keyword == entry.keyword)) {
      searchHistory.remove(entry.keyword);
    }
    _markSearchChanged();
    saveData();
  }

  void _restoreSearchRecords(dynamic value) {
    _searchSaveTimer?.cancel();
    _searchSaveTimer = null;
    _searchProgressDirty = false;
    searchRecords = SearchHistoryEntry.decode(value);
    _markSearchChanged();
  }

  static final _invalidSetting = Object();

  Object? _sanitizeValue(Object? value, [int depth = 0]) {
    if (depth > 8) return _invalidSetting;
    if (value == null || value is bool || value is num) return value;
    if (value is String) {
      return value.length <= 1024 * 1024 ? value : _invalidSetting;
    }
    if (value is List) {
      if (value.length > 10000) return _invalidSetting;
      final result = <dynamic>[];
      for (final item in value) {
        final sanitized = _sanitizeValue(item, depth + 1);
        if (identical(sanitized, _invalidSetting)) return _invalidSetting;
        result.add(sanitized);
      }
      return result;
    }
    if (value is Map) {
      if (value.length > 1000) return _invalidSetting;
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        if (entry.key is! String) return _invalidSetting;
        final sanitized = _sanitizeValue(entry.value, depth + 1);
        if (identical(sanitized, _invalidSetting)) return _invalidSetting;
        result[entry.key as String] = sanitized;
      }
      return result;
    }
    return _invalidSetting;
  }

  bool _matchesExpectedType(Object? expected, Object? value) {
    if (expected == null || value == null) return true;
    if (expected is bool) return value is bool;
    if (expected is num) return value is num;
    if (expected is String) return value is String;
    if (expected is List) return value is List;
    if (expected is Map) return value is Map;
    return true;
  }

  Map<String, dynamic> _sanitizeSettings(Map raw) {
    final result = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) continue;
      final value = _sanitizeValue(entry.value);
      if (identical(value, _invalidSetting) ||
          !_matchesExpectedType(settings._data[entry.key], value)) {
        Log.warning("Appdata", "Ignoring an invalid setting: ${entry.key}");
        continue;
      }
      result[entry.key as String] = value;
    }
    return result;
  }

  /// Rapid saves share one delayed write so a burst of setting changes only
  /// encodes and replaces each file once. Callers awaiting the returned future
  /// still wait for the write, and [_maxSaveDelay] bounds a continuous stream
  /// of changes that would otherwise keep resetting the timer.
  static const _writeDebounce = Duration(milliseconds: 50);

  /// Reader fields accumulate during chapter and spread navigation. A longer
  /// window coalesces those writes without delaying other settings; lifecycle
  /// changes and [flushPendingWrites] still drain them.
  static const _highFrequencyDebounce = Duration(milliseconds: 200);
  static const _maxSaveDelay = Duration(milliseconds: 500);

  static const _highFrequencySettingKeys = {
    'comicSpecificSettings',
    'readerSpreadOverrides',
    'detectedChapterReadingOrder',
    'comicSourceProvenance',
  };

  /// Every file write goes through this chain so that the atomic replaces
  /// never interleave and callers can wait for all queued writes. The chain
  /// lives in the root zone and starts lazily: a future created inside a
  /// widget test's fake-async zone would never complete once that zone stops
  /// being pumped.
  Future<void>? _writeChain;
  Timer? _saveTimer;
  Timer? _maxSaveTimer;
  Completer<void>? _pendingBatch;
  bool _pendingSync = false;
  _QueuedAppDataWrite? _queuedAppDataWrite;

  /// Last digests known to be on disk. Not updated when a write throws, so a
  /// later save or flush retries the same snapshot instead of skipping it.
  _PersistedAppData? _persisted;
  bool _dirty = false;
  bool _dirtySync = false;
  int _activeAppDataWrites = 0;
  int _scheduledSettingsVersion = -1;
  int _scheduledSearchVersion = -1;
  int _searchChangeVersion = 0;
  bool _searchChangedSinceFlush = false;
  bool _lifecycleObserved = false;

  /// Tail of the latest enqueued write, so a flushing caller can wait for
  /// every write that was already queued rather than only the last one.
  Future<void> _pendingSave = Future<void>.value();

  @visibleForTesting
  int debugSaveCallCount = 0;

  @visibleForTesting
  int debugWriteCount = 0;

  /// Files actually replaced; unchanged snapshots are skipped.
  @visibleForTesting
  int debugPersistCount = 0;

  @visibleForTesting
  AppDataWriteExecutor? debugWriteExecutor;

  @visibleForTesting
  bool debugUseIsolateWriter = true;

  void _markSearchChanged() {
    _searchChangedSinceFlush = true;
    _searchChangeVersion++;
  }

  void _ensureLifecycleObserver() {
    if (_lifecycleObserved) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleObserved = true;
    } catch (_) {
      // ignore: empty_catches
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(flushPendingWrites());
    }
  }

  Future<void> _enqueueWrite(Future<void> Function() write) {
    return Zone.root.run(() {
      final chain = _writeChain;
      final result = chain == null
          ? Future<void>.sync(write)
          : chain.then((_) => write());
      // A failed write must not poison the writes queued behind it.
      _writeChain = result.then<void>((_) {}, onError: (Object _) {});
      return result;
    });
  }

  /// Writes appdata.json and syncdata.json. Calls arriving within the debounce
  /// window are merged into one batch that captures the latest state; writes
  /// stay serialized so a call arriving during a write runs after it.
  Future<void> saveData([bool sync = true]) {
    debugSaveCallCount++;
    _dirty = true;
    if (sync) _pendingSync = true;
    // Created in the caller's zone so an error completes the future there
    // instead of surfacing as an uncaught root-zone error.
    final batch = _pendingBatch ??= Completer<void>();
    final future = batch.future;
    future.then<void>((_) {}, onError: (Object _) {});
    _ensureLifecycleObserver();
    final settingsVersion = settings._changeVersion;
    final searchVersion = _searchChangeVersion;
    final changed =
        settingsVersion != _scheduledSettingsVersion ||
        searchVersion != _scheduledSearchVersion;
    if (_saveTimer == null || changed) {
      _saveTimer?.cancel();
      _saveTimer = Timer(_nextSaveDelay(), _flushPendingSave);
      _scheduledSettingsVersion = settingsVersion;
      _scheduledSearchVersion = searchVersion;
    }
    _maxSaveTimer ??= Timer(_maxSaveDelay, () {
      _maxSaveTimer = null;
      _flushPendingSave();
    });
    return future;
  }

  Duration _nextSaveDelay() {
    final keys = settings._changedKeys;
    if (!_searchChangedSinceFlush &&
        keys.isNotEmpty &&
        keys.every(_highFrequencySettingKeys.contains)) {
      return _highFrequencyDebounce;
    }
    return _writeDebounce;
  }

  void _flushPendingSave() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _maxSaveTimer?.cancel();
    _maxSaveTimer = null;
    final batch = _pendingBatch;
    if (batch == null) return;
    _pendingBatch = null;
    final sync = _pendingSync;
    _pendingSync = false;
    settings._changedKeys.clear();
    _searchChangedSinceFlush = false;
    final queued = _queuedAppDataWrite;
    if (queued != null) {
      queued.sync |= sync;
      queued.batches.add(batch);
      return;
    }
    final job = _QueuedAppDataWrite(sync, [batch]);
    _enqueueAppDataJob(job);
  }

  void _enqueueAppDataJob(_QueuedAppDataWrite job) {
    _queuedAppDataWrite = job;
    _pendingSave = Zone.root.run(() {
      final write = _enqueueWrite(() => _runQueuedAppDataWrite(job));
      final handled = write.then<void>((_) {}, onError: (Object _) {});
      write.then(
        (_) {
          for (final pending in job.batches) {
            if (!pending.isCompleted) pending.complete();
          }
        },
        onError: (Object error, StackTrace stack) {
          for (final pending in job.batches) {
            if (!pending.isCompleted) pending.completeError(error, stack);
          }
        },
      );
      return handled;
    });
  }

  Future<void> _runQueuedAppDataWrite(_QueuedAppDataWrite job) async {
    _activeAppDataWrites++;
    if (identical(_queuedAppDataWrite, job)) _queuedAppDataWrite = null;
    try {
      await _writeData(job.sync);
    } catch (error, stack) {
      try {
        Log.error("Appdata", "Failed to write app data: $error", stack);
      } catch (_) {
        // ignore: empty_catches
      }
      rethrow;
    } finally {
      _activeAppDataWrites--;
    }
  }

  /// Writes any queued save immediately instead of waiting for the debounce
  /// window, and completes after the batch has reached disk. A failed write
  /// that is still dirty is retried once per call.
  @visibleForTesting
  Future<void> flushPendingWrites() {
    _flushPendingSave();
    if (_pendingBatch == null &&
        _queuedAppDataWrite == null &&
        _activeAppDataWrites == 0 &&
        _dirty) {
      final retrySync = _dirtySync;
      _dirty = false;
      _dirtySync = false;
      _enqueueAppDataJob(_QueuedAppDataWrite(retrySync, []));
    }
    return _pendingSave;
  }

  Future<void> _writeData(bool sync) async {
    debugWriteCount++;
    final shouldSync = sync || _pendingSync;
    if (shouldSync) _pendingSync = false;
    final dataPath = App.dataPath;
    final json = toJson();
    final snapshot = AppDataSnapshot(
      dataPath: dataPath,
      json: _snapshotJson(json),
      baseDisabledSyncFields: _disableSync,
      readerScopedSettingContainers: _readerScopedSettingContainers,
      previousAppDigest: _persisted?.dataPath == dataPath
          ? _persisted!.appDigest
          : null,
      previousSyncDigest: _persisted?.dataPath == dataPath
          ? _persisted!.syncDigest
          : null,
    );
    final executor =
        debugWriteExecutor ??
        (debugUseIsolateWriter
            ? writeAppDataSnapshot
            : writeAppDataSnapshotInline);
    final AppDataWriteResult result;
    try {
      result = await executor(snapshot);
    } catch (_) {
      _dirty = true;
      if (shouldSync) _dirtySync = true;
      rethrow;
    }
    _persisted = _PersistedAppData(
      dataPath,
      result.appDigest,
      result.syncDigest,
    );
    if (result.wroteAppData) debugPersistCount++;
    if (result.wroteSyncData) debugPersistCount++;
    if (_pendingBatch == null && _queuedAppDataWrite == null) {
      _dirty = false;
      _dirtySync = false;
    }
    if (shouldSync && result.changed) {
      DataSync().uploadData();
    }
  }

  Map<String, dynamic> _snapshotJson(Map<String, dynamic> json) {
    final rawSettings = json['settings'];
    final history = json['searchHistory'];
    final records = json['searchRecords'];
    return <String, dynamic>{
      ...json,
      'settings': rawSettings is Map
          ? Map<String, dynamic>.from(rawSettings)
          : rawSettings,
      'searchHistory': history is List ? List<String>.from(history) : history,
      'searchRecords': records is List
          ? [
              for (final record in records)
                record is Map ? Map<String, dynamic>.from(record) : record,
            ]
          : records,
    };
  }

  void removeSearchHistory(String keyword) {
    searchHistory.remove(keyword);
    searchRecords.removeWhere((e) => e.keyword == keyword);
    _markSearchChanged();
    saveData();
  }

  void clearSearchHistory() {
    searchHistory.clear();
    _restoreSearchRecords(null);
    saveData();
  }

  Map<String, dynamic> toJson() {
    return {
      'settings': settings._data,
      'searchHistory': searchHistory,
      'searchRecords': searchRecords.map((e) => e.toJson()).toList(),
    };
  }

  /// Only for restoring an in-process snapshot after a failed import.
  /// External backup input must go through syncData's validation instead.
  void restoreMemorySnapshot(Map<String, dynamic> snapshot) {
    settings._restoreSnapshot(Map<String, dynamic>.from(snapshot['settings']));
    searchHistory = List<String>.from(snapshot['searchHistory']);
    _markSearchChanged();
    _restoreSearchRecords(snapshot['searchRecords']);
  }

  List<String> splitField(String merged) {
    return merged
        .split(',')
        .map((field) => field.trim())
        .where((field) => field.isNotEmpty)
        .toList();
  }

  bool isSyncFieldDisabled(String field) {
    return splitField(
      settings["disableSyncFields"]?.toString() ?? '',
    ).contains(field);
  }

  void setSyncFieldDisabled(String field, bool disabled) {
    var fields = splitField(settings["disableSyncFields"]?.toString() ?? '');
    if (disabled) {
      if (!fields.contains(field)) {
        fields.add(field);
      }
    } else {
      fields.remove(field);
    }
    settings["disableSyncFields"] = fields.join(", ");
  }

  static const _readerScopedSettingContainers = [
    "comicSpecificSettings",
    "deviceSpecificSettings",
  ];

  static void _removeSyncDisabledFields(
    Map<String, dynamic> settings,
    List<String> disabledFields,
  ) {
    for (final field in settings.keys.toList()) {
      if (disabledFields.contains(field)) {
        settings.remove(field);
      }
    }
    for (var containerKey in _readerScopedSettingContainers) {
      var container = settings[containerKey];
      if (container is Map) {
        for (var scopedSettings in container.values) {
          if (scopedSettings is Map) {
            for (final field in scopedSettings.keys.toList()) {
              if (disabledFields.contains(field)) {
                scopedSettings.remove(field);
              }
            }
          }
        }
      }
    }
  }

  Map<String, dynamic> _mergeSyncDisabledReaderScopedSettings(
    Map current,
    Map incoming,
    List<String> disabledFields,
  ) {
    var result = <String, dynamic>{};
    for (var entry in incoming.entries) {
      var incomingSettings = entry.value;
      if (incomingSettings is Map) {
        var scopedSettings = Map<String, dynamic>.from(incomingSettings);
        var currentSettings = current[entry.key];
        if (currentSettings is Map) {
          for (var field in disabledFields) {
            if (currentSettings.containsKey(field)) {
              scopedSettings[field] = currentSettings[field];
            }
          }
        }
        result[entry.key.toString()] = scopedSettings;
      } else {
        result[entry.key.toString()] = incomingSettings;
      }
    }
    for (var entry in current.entries) {
      if (result.containsKey(entry.key)) {
        continue;
      }
      var currentSettings = entry.value;
      if (currentSettings is Map) {
        var scopedSettings = <String, dynamic>{};
        for (var field in disabledFields) {
          if (currentSettings.containsKey(field)) {
            scopedSettings[field] = currentSettings[field];
          }
        }
        if (scopedSettings.isNotEmpty) {
          result[entry.key.toString()] = scopedSettings;
        }
      }
    }
    return result;
  }

  static const _disableSync = [
    "proxy",
    "authorizationRequired",
    "customImageProcessing",
    "webdav",
    "disableSyncFields",
    "deviceId",
    archiveLimitSettingKey,
    "rememberReaderOrientation",
    "rememberReaderOrientationPerComic",
    ReaderOrientationBehavior.settingKey,
  ];

  void syncData(
    Map<String, dynamic> data, {
    bool persist = true,
    bool restoreWebdav = false,
  }) {
    if (data['settings'] is Map) {
      var settings = _sanitizeSettings(data['settings'] as Map);

      List<String> customDisableSync = splitField(
        this.settings["disableSyncFields"]?.toString() ?? '',
      );
      _removeSyncDisabledFields(settings, customDisableSync);

      for (var key in settings.keys) {
        if ((!_disableSync.contains(key) ||
                (restoreWebdav && key == 'webdav')) &&
            !customDisableSync.contains(key)) {
          if (_readerScopedSettingContainers.contains(key) &&
              settings[key] is Map &&
              customDisableSync.isNotEmpty) {
            this.settings[key] = _mergeSyncDisabledReaderScopedSettings(
              this.settings[key] is Map ? this.settings[key] : {},
              settings[key],
              customDisableSync,
            );
          } else {
            this.settings[key] = settings[key];
          }
        }
      }
    }
    // Remote files may be partially written or produced by an older version.
    // Ignore malformed history instead of crashing during startup sync.
    final remoteHistory = data['searchHistory'];
    if (remoteHistory is List) {
      searchHistory = remoteHistory
          .whereType<String>()
          .where((value) => value.length <= 4096)
          .take(50)
          .toList();
      _markSearchChanged();
    }
    if (data.containsKey('searchRecords')) {
      _restoreSearchRecords(data['searchRecords']);
    }
    if (persist) {
      saveData();
    }
  }

  var implicitData = <String, dynamic>{};

  Future<void> writeImplicitData() => _enqueueWrite(() async {
    var file = File(FilePath.join(App.dataPath, 'implicitData.json'));
    await atomicWriteString(file, jsonEncode(implicitData));
  });

  @override
  Future<void> doInit() async {
    var dataPath = (await getApplicationSupportDirectory()).path;
    var file = File(FilePath.join(dataPath, 'appdata.json'));
    if (!await file.exists()) {
      return;
    }
    var shouldSaveSettings = false;
    try {
      var json = jsonDecode(await file.readAsString());
      final rawSettings = json is Map ? json['settings'] : null;
      if (rawSettings is Map) {
        for (var entry in _sanitizeSettings(rawSettings).entries) {
          if (entry.value != null) settings[entry.key] = entry.value;
        }
        if (!rawSettings.containsKey(ReaderOrientationBehavior.settingKey)) {
          settings._data[ReaderOrientationBehavior.settingKey] =
              ReaderOrientationBehavior.fromLegacySettings(
                rememberOrientation:
                    rawSettings['rememberReaderOrientation'] == true,
                rememberPerComic:
                    rawSettings['rememberReaderOrientationPerComic'] == true,
              ).storageValue;
          shouldSaveSettings = true;
        } else {
          final normalizedBehavior = ReaderOrientationBehavior.fromStorage(
            settings._data[ReaderOrientationBehavior.settingKey],
          ).storageValue;
          if (settings._data[ReaderOrientationBehavior.settingKey] !=
              normalizedBehavior) {
            settings._data[ReaderOrientationBehavior.settingKey] =
                normalizedBehavior;
            shouldSaveSettings = true;
          }
        }
      }
      _restoreSearchRecords(json is Map ? json['searchRecords'] : null);
      final loadedHistory = json is Map ? json['searchHistory'] : null;
      if (loadedHistory is List) {
        searchHistory = loadedHistory
            .whereType<String>()
            .where((value) => value.length <= 4096)
            .take(50)
            .toList();
      }
    } catch (e, s) {
      Log.error("Appdata", "Failed to load appdata", e);
      final corrupt = File(
        '${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}',
      );
      try {
        await file.rename(corrupt.path);
        Log.info("Appdata", "Moved invalid appdata to ${corrupt.path}");
      } catch (renameError, renameStack) {
        Log.error(
          "Appdata",
          "Failed to preserve invalid appdata: $renameError",
          renameStack,
        );
        Log.error("Appdata", "Original appdata error: $e", s);
      }
    }
    if (settings["deviceId"]?.toString().isEmpty ?? true) {
      settings._data["deviceId"] = const Uuid().v4();
      shouldSaveSettings = true;
    }
    if (shouldSaveSettings) {
      final pending = saveData(false);
      _flushPendingSave();
      await pending;
    }
    try {
      var implicitDataFile = File(FilePath.join(dataPath, 'implicitData.json'));
      if (await implicitDataFile.exists()) {
        final decoded = jsonDecode(await implicitDataFile.readAsString());
        if (decoded is Map) {
          implicitData = decoded.map(
            (key, value) => MapEntry(key.toString(), value),
          );
        } else {
          throw const FormatException('implicit data must be an object');
        }
      }
    } catch (e) {
      Log.error("Appdata", "Failed to load implicit data", e);
      Log.info("Appdata", "Resetting implicit data");
      var implicitDataFile = File(FilePath.join(dataPath, 'implicitData.json'));
      implicitDataFile.deleteIgnoreError();
      implicitData = <String, dynamic>{};
    }
  }
}

final appdata = Appdata._create();

class _QueuedAppDataWrite {
  _QueuedAppDataWrite(this.sync, this.batches);

  bool sync;
  final List<Completer<void>> batches;
}

class _PersistedAppData {
  const _PersistedAppData(this.dataPath, this.appDigest, this.syncDigest);

  final String dataPath;
  final String appDigest;
  final String syncDigest;
}

class Settings with ChangeNotifier {
  Settings._create();

  final Map<String, _SettingsKeyNotifier> _keyNotifiers = {};
  final Map<String, Listenable> _mergedListenables = {};
  final Set<String> _changedKeys = <String>{};
  int _changeVersion = 0;

  _SettingsKeyNotifier _keyNotifier(String key) =>
      _keyNotifiers.putIfAbsent(key, _SettingsKeyNotifier.new);

  ValueListenable<T> listen<T>(String key) => _KeyListenable<T>(this, key);

  Listenable listenKeys(Iterable<String> keys) {
    final sorted = keys.toSet().toList()..sort();
    return _mergedListenables.putIfAbsent(
      sorted.join('\u0000'),
      () => Listenable.merge([for (final key in sorted) _keyNotifier(key)]),
    );
  }

  void _notifyKeyChanged(String key) {
    _keyNotifiers[key]?.notifyListeners();
  }

  void _recordChange(String key) {
    _changedKeys.add(key);
    _changeVersion++;
  }

  void _restoreSnapshot(Map<String, dynamic> snapshot) {
    final previous = Map<String, dynamic>.from(_data);
    _data
      ..clear()
      ..addAll(snapshot);
    for (final key in {...previous.keys, ...snapshot.keys}) {
      if (!_settingsValueEquals(previous[key], snapshot[key])) {
        _recordChange(key);
        _notifyKeyChanged(key);
      }
    }
    notifyListeners();
  }

  static final Map<String, dynamic> _defaults = <String, dynamic>{
    'comicDisplayMode': 'detailed',
    'homeLayout': <String, dynamic>{},
    'comicTileScale': 1.00,
    'color': 'system',
    'customThemeColor': 0xff2196f3,
    'theme_mode': 'system',
    Appdata.mainSidebarCollapsedSettingKey: false,
    'newFavoriteAddTo': 'end',
    'moveFavoriteAfterRead': 'none',
    'proxy': 'system',
    'explore_pages': [],
    'categories': [],
    'favorites': [],
    'searchSources': null,
    'showFavoriteStatusOnTile': true,
    'showOnlineFavoriteStatusOnTile': true,
    'showHistoryStatusOnTile': false,
    'blockedWords': [],
    'blockedCommentWords': [],
    'defaultSearchTarget': null,
    'autoPageTurningInterval': 5,
    'readerMode': 'galleryLeftToRight',
    'readerTwoPageSpread': false,
    'readerSpreadOverrides': <String, dynamic>{},
    'readerScreenPicNumberForLandscape': 1,
    'readerScreenPicNumberForPortrait': 1,
    'enableTapToTurnPages': true,
    'reverseTapToTurnPages': false,
    'enablePageAnimation': true,
    'flashWhiteScreenOnPageTurn': false,
    'convertTraditionalToSimplified': false,
    'language': 'system',
    'cacheSize': 2048,
    'cacheRetentionDays': 7,
    Appdata.archiveLimitSettingKey: 1024,
    'autoUpdateComicSources': false,
    'autoCompressDownloads': false,
    'downloadThreads': 5,
    'enableLongPressToZoom': true,
    'longPressZoomPosition': "press",
    'checkUpdateOnStart': true,
    'limitImageWidth': true,
    'readerWaterfall': false,
    'webdav': [],
    "disableSyncFields": "",
    'dataVersion': 0,
    'quickFavorite': null,
    'enableTurnPageByVolumeKey': true,
    'enableClockAndBatteryInfoInReader': true,
    'quickCollectImage': 'No',
    'authorizationRequired': false,
    'onClickFavorite': 'viewDetail',
    'enableDnsOverrides': false,
    'dnsOverrides': {},
    'enableCustomImageProcessing': false,
    'customImageProcessing': defaultCustomImageProcessing,
    'sni': true,
    'autoAddLanguageFilter': 'none',
    'comicSourceListUrl': _defaultSourceListUrl,
    'comicSourceLibraries': <Map<String, dynamic>>[],
    'comicSourceProvenance': <String, dynamic>{},
    'comicSourceOrder': <String>[],
    'preloadImageCount': 4,
    'initialPage': '0',
    'comicListDisplayMode': 'paging',
    'showPageNumberInReader': true,
    'showSingleImageOnFirstPage': false,
    'enableDoubleTapToZoom': true,
    'reverseChapterOrder': false,
    'comicChapterOrder': <String, dynamic>{},
    'comicChapterReadingOrder': <String, dynamic>{},
    'detectedChapterReadingOrder': <String, dynamic>{},
    'showSystemStatusBar': false,
    ReaderOrientationBehavior.settingKey: 'keepAfterExit',
    'rememberReaderOrientation': false,
    'rememberReaderOrientationPerComic': false,
    'comicSpecificSettings': <String, Map<String, dynamic>>{},
    'deviceSpecificSettings': <String, Map<String, dynamic>>{},
    'deviceId': '',
    'ignoreBadCertificate': false,
    'readerScrollSpeed': 1.0,
    'localFavoritesFirst': true,
    'autoCloseFavoritePanel': false,
    'showChapterComments': true,
    'showChapterCommentsAtEnd': false,
    'readerBackground': 'theme',
    'readerNightMode': 'none',
    'readerNightModeIntensity': 0.25,
    'removeReadLaterOnComplete': true,
    'hideDuplicateChapters': true,
  };

  final Map<String, dynamic> _data =
      _cloneSettingValue(_defaults) as Map<String, dynamic>;

  static bool hasDefault(String key) => _defaults.containsKey(key);

  static Object? defaultValueFor(String key) {
    return _cloneSettingValue(_defaults[key]);
  }

  static bool isDefaultValueFor(String key, Object? value) {
    return _settingsValueEquals(_defaults[key], value);
  }

  static Object? _cloneSettingValue(Object? value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _cloneSettingValue(entry.value),
      };
    }
    if (value is List) {
      return [for (final item in value) _cloneSettingValue(item)];
    }
    return value;
  }

  void resetKey(String key) {
    if (hasDefault(key)) {
      this[key] = defaultValueFor(key);
    }
  }

  void resetKeys(Iterable<String> keys) {
    for (final key in keys) {
      resetKey(key);
    }
  }

  dynamic operator [](String key) {
    return _data[key];
  }

  operator []=(String key, dynamic value) {
    final previous = _data[key];
    _data[key] = value;
    final changed = !_settingsValueEquals(previous, value);
    if (changed) _recordChange(key);
    if (key != "dataVersion") {
      if (changed) _notifyKeyChanged(key);
      notifyListeners();
    }
  }

  void remove(String key) {
    if (_data.remove(key) != null) {
      _recordChange(key);
      _notifyKeyChanged(key);
      notifyListeners();
    }
  }

  void setEnabledComicSpecificSettings(
    String comicId,
    String sourceKey,
    bool enabled,
  ) {
    setReaderSetting(comicId, sourceKey, "enabled", enabled);
  }

  bool isComicSpecificSettingsEnabled(String? comicId, String? sourceKey) {
    if (comicId == null || sourceKey == null) {
      return false;
    }
    return _data['comicSpecificSettings']["$comicId@$sourceKey"]?["enabled"] ==
        true;
  }

  dynamic getReaderSetting(String comicId, String sourceKey, String key) {
    if (isComicSpecificSettingsEnabled(comicId, sourceKey)) {
      var comicValue =
          _data['comicSpecificSettings']["$comicId@$sourceKey"]?[key];
      if (comicValue != null) {
        return comicValue;
      }
    }
    return getDeviceReaderSetting(key);
  }

  void setReaderSetting(
    String comicId,
    String sourceKey,
    String key,
    dynamic value,
  ) {
    final scopedKey = "$comicId@$sourceKey";
    final existing = _data['comicSpecificSettings'];
    final rawScoped = existing is Map ? existing[scopedKey] : null;
    final existingScoped = rawScoped is Map ? rawScoped : null;
    final hadKey = existingScoped != null && existingScoped.containsKey(key);
    final changed =
        !hadKey || !_settingsValueEquals(existingScoped[key], value);
    if (changed) {
      final container = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      final scoped = existingScoped != null
          ? Map<String, dynamic>.from(existingScoped)
          : <String, dynamic>{};
      scoped[key] = value;
      container[scopedKey] = scoped;
      _data['comicSpecificSettings'] = container;
      _recordChange('comicSpecificSettings');
      _notifyKeyChanged('comicSpecificSettings');
    }
    notifyListeners();
  }

  bool _hasScopedOverride(
    String containerKey,
    String scopeKey,
    String settingKey,
  ) {
    final scoped = _data[containerKey]?[scopeKey];
    return scoped is Map && scoped.containsKey(settingKey);
  }

  bool hasComicReaderOverride(String comicId, String sourceKey, String key) =>
      _hasScopedOverride('comicSpecificSettings', "$comicId@$sourceKey", key);

  void _removeScopedSetting(
    String containerKey,
    String scopeKey,
    String settingKey, {
    bool dropEmptyScope = true,
  }) {
    final existing = _data[containerKey];
    if (existing is! Map) return;
    final rawScoped = existing[scopeKey];
    if (rawScoped is! Map || !rawScoped.containsKey(settingKey)) return;
    final container = Map<String, dynamic>.from(existing);
    final scoped = Map<String, dynamic>.from(rawScoped)..remove(settingKey);
    if (scoped.isEmpty && dropEmptyScope) {
      container.remove(scopeKey);
    } else {
      container[scopeKey] = scoped;
    }
    _data[containerKey] = container;
    _recordChange(containerKey);
    _notifyKeyChanged(containerKey);
    notifyListeners();
  }

  void removeReaderSetting(String comicId, String sourceKey, String key) {
    _removeScopedSetting('comicSpecificSettings', "$comicId@$sourceKey", key);
  }

  void resetComicReaderSettings(String key) {
    if ((_data['comicSpecificSettings'] as Map).remove(key) != null) {
      _recordChange('comicSpecificSettings');
      _notifyKeyChanged('comicSpecificSettings');
    }
    notifyListeners();
  }

  void setEnabledDeviceSpecificSettings(bool enabled) {
    setDeviceReaderSetting("enabled", enabled);
  }

  bool isDeviceSpecificSettingsEnabled() {
    var deviceId = _data['deviceId'] as String;
    if (deviceId.isEmpty) {
      return false;
    }
    return _data['deviceSpecificSettings'][deviceId]?["enabled"] == true;
  }

  dynamic getDeviceReaderSetting(String key) {
    if (!isDeviceSpecificSettingsEnabled()) {
      return _data[key];
    }
    var deviceId = _data['deviceId'] as String;
    return _data['deviceSpecificSettings'][deviceId]?[key] ?? _data[key];
  }

  void setDeviceReaderSetting(String key, dynamic value) {
    final previousDeviceId = _data['deviceId'] as String;
    var deviceId = _getOrCreateDeviceId();
    final existing = _data['deviceSpecificSettings'];
    final rawScoped = existing is Map ? existing[deviceId] : null;
    final existingScoped = rawScoped is Map ? rawScoped : null;
    final hadKey = existingScoped != null && existingScoped.containsKey(key);
    final changed =
        !hadKey || !_settingsValueEquals(existingScoped[key], value);
    if (changed) {
      final container = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      final scoped = existingScoped != null
          ? Map<String, dynamic>.from(existingScoped)
          : <String, dynamic>{};
      scoped[key] = value;
      container[deviceId] = scoped;
      _data['deviceSpecificSettings'] = container;
      _recordChange('deviceSpecificSettings');
      _notifyKeyChanged('deviceSpecificSettings');
    }
    if (previousDeviceId != deviceId) _notifyKeyChanged('deviceId');
    notifyListeners();
  }

  bool hasDeviceReaderOverride(String key) {
    final deviceId = _data['deviceId'] as String;
    if (deviceId.isEmpty) return false;
    return _hasScopedOverride('deviceSpecificSettings', deviceId, key);
  }

  void removeDeviceReaderSetting(String key) {
    final deviceId = _data['deviceId'] as String;
    if (deviceId.isEmpty) return;
    _removeScopedSetting(
      'deviceSpecificSettings',
      deviceId,
      key,
      dropEmptyScope: false,
    );
  }

  void resetDeviceReaderSettings() {
    var deviceId = _data['deviceId'] as String;
    if (deviceId.isEmpty) {
      return;
    }
    if ((_data['deviceSpecificSettings'] as Map).remove(deviceId) != null) {
      _recordChange('deviceSpecificSettings');
      _notifyKeyChanged('deviceSpecificSettings');
    }
    notifyListeners();
  }

  String _getOrCreateDeviceId() {
    var deviceId = _data['deviceId'] as String;
    if (deviceId.isNotEmpty) {
      return deviceId;
    }
    var id = const Uuid().v4();
    _data['deviceId'] = id;
    _recordChange('deviceId');
    return id;
  }

  @override
  String toString() {
    return _data.toString();
  }
}

class _SettingsKeyNotifier extends ChangeNotifier {}

class _KeyListenable<T> implements ValueListenable<T> {
  _KeyListenable(this._settings, this._key);

  final Settings _settings;
  final String _key;

  @override
  T get value => _settings[_key] as T;

  @override
  void addListener(VoidCallback listener) {
    _settings._keyNotifier(_key).addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _settings._keyNotifier(_key).removeListener(listener);
  }
}

bool _settingsValueEquals(Object? a, Object? b) {
  if (identical(a, b)) return a is! Map && a is! List;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_settingsValueEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_settingsValueEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

const defaultCustomImageProcessing = '''
/**
 * Process an image
 * @param image {ArrayBuffer} - The image to process
 * @param cid {string} - The comic ID
 * @param eid {string} - The episode ID
 * @param page {number} - The page number
 * @param sourceKey {string} - The source key
 * @returns {Promise<ArrayBuffer> | {image: Promise<ArrayBuffer>, onCancel: () => void}} - The processed image
 */
async function processImage(image, cid, eid, page, sourceKey) {
    let futureImage = new Promise((resolve, reject) => {
        resolve(image);
    });
    return futureImage;
}
''';

const _defaultSourceListUrl =
    "https://cdn.jsdelivr.net/gh/venera-app/venera-configs@main/index.json";
