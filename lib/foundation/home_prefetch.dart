import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/read_later.dart';

class HomeHistorySnapshot {
  const HomeHistorySnapshot(this.recent, this.count);

  final List<History> recent;
  final int count;
}

class HomeLocalSnapshot {
  const HomeLocalSnapshot(this.recent, this.count);

  final List<LocalComic> recent;
  final int count;
}

class HomeFolderPreviewSnapshot {
  const HomeFolderPreviewSnapshot({required this.exists, required this.comics});

  final bool exists;
  final List<FavoriteItem> comics;
}

class HomePrefetchStore {
  HomePrefetchStore({
    HistoryManager? history,
    LocalManager? local,
    ReadLaterManager? readLater,
    LocalFavoritesManager? favorites,
    ImageFavoriteManager? imageFavorites,
    ComicSourceManager? comicSources,
    Future<ImageFavoritesComputed> Function()? computeImageFavorites,
  }) : _history = history ?? HistoryManager(),
       _local = local ?? LocalManager(),
       _readLater = readLater ?? ReadLaterManager(),
       _favorites = favorites ?? LocalFavoritesManager(),
       _imageFavorites = imageFavorites ?? ImageFavoriteManager(),
       _comicSources = comicSources ?? ComicSourceManager(),
       _computeImageFavorites =
           computeImageFavorites ?? ImageFavoriteManager.computeImageFavorites;

  // HistoryManager.getRecent() and LocalManager.getRecent() both cap at 20;
  // fewer rows means the count comes from the same scan.
  static const int _recentLimit = 20;
  static const int folderPreviewLimit = 10;

  final HistoryManager _history;
  final LocalManager _local;
  final ReadLaterManager _readLater;
  final LocalFavoritesManager _favorites;
  final ImageFavoriteManager _imageFavorites;
  final ComicSourceManager _comicSources;
  final Future<ImageFavoritesComputed> Function() _computeImageFavorites;

  final ValueNotifier<HomeHistorySnapshot?> history = ValueNotifier(null);
  final ValueNotifier<HomeLocalSnapshot?> local = ValueNotifier(null);
  final ValueNotifier<List<ReadLaterComic>?> readLater = ValueNotifier(null);
  final ValueNotifier<ImageFavoritesComputed?> imageFavorites = ValueNotifier(
    null,
  );

  final Map<String, ValueNotifier<HomeFolderPreviewSnapshot?>> _folders = {};
  final Map<String, (ValueListenable<int>, VoidCallback)>
  _folderRevisionBindings = {};

  final Set<String> _dirtyFolders = {};
  bool _started = false;
  bool _disposed = false;
  bool _flushScheduled = false;
  int? _frameCallbackId;

  bool _historyDirty = false;
  bool _localDirty = false;
  bool _readLaterDirty = false;
  bool _imageFavoritesDirty = false;
  bool _imageFavoritesInFlight = false;
  bool _watchingHistory = false;
  bool _watchingLocal = false;
  bool _watchingReadLater = false;
  bool _watchingImageFavorites = false;

  bool _favoritesPending = false;
  bool _favoritesFallback = false;

  bool _managerReady(bool Function() read) {
    try {
      return read();
    } on NoSuchMethodError {
      // Test doubles built against the older manager surface are ready.
      return true;
    } on TypeError {
      return true;
    }
  }

  bool _historyReady() => _managerReady(() => _history.isInitialized);
  bool _localReady() => _managerReady(() => _local.isInitialized);
  bool _readLaterReady() => _managerReady(() => _readLater.isInitialized);
  bool _favoritesReady() => _managerReady(() => _favorites.isInitialized);

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _history.addListener(_onHistoryChanged);
    _local.addListener(_onLocalChanged);
    _comicSources.addListener(_onLocalChanged);
    _readLater.addListener(_onReadLaterChanged);
    _favorites.addListener(_onFavoritesChanged);
    _imageFavorites.addListener(_onImageFavoritesChanged);
  }

  ValueListenable<HomeHistorySnapshot?> watchHistory() {
    if (!_started) start();
    if (!_watchingHistory) {
      _watchingHistory = true;
      _historyDirty = true;
      // The flush runs in the next frame's transient callback, so the first
      // frame renders placeholders without SQLite work and the next build sees
      // the snapshots.
      _scheduleFlush();
    }
    return history;
  }

  ValueListenable<HomeLocalSnapshot?> watchLocal() {
    if (!_started) start();
    if (!_watchingLocal) {
      _watchingLocal = true;
      _localDirty = true;
      _scheduleFlush();
    }
    return local;
  }

  ValueListenable<List<ReadLaterComic>?> watchReadLater() {
    if (!_started) start();
    if (!_watchingReadLater) {
      _watchingReadLater = true;
      _readLaterDirty = true;
      _scheduleFlush();
    }
    return readLater;
  }

  ValueListenable<ImageFavoritesComputed?> watchImageFavorites() {
    if (!_started) start();
    if (!_watchingImageFavorites) {
      _watchingImageFavorites = true;
      _imageFavoritesDirty = true;
      _scheduleFlush();
    }
    return imageFavorites;
  }

  ValueListenable<HomeFolderPreviewSnapshot?> watchFolder(String folder) {
    if (!_started) start();
    final notifier = _folders.putIfAbsent(
      folder,
      () => ValueNotifier<HomeFolderPreviewSnapshot?>(null),
    );
    if (!_folderRevisionBindings.containsKey(folder) && !_favoritesFallback) {
      final revision = _folderRevisionOrNull(folder);
      if (revision != null) {
        void onChange() => _markFolderDirty(folder);
        revision.addListener(onChange);
        _folderRevisionBindings[folder] = (revision, onChange);
      } else {
        _favoritesFallback = true;
      }
    }
    if (notifier.value == null) {
      _markFolderDirty(folder);
    }
    return notifier;
  }

  ValueListenable<int>? _folderRevisionOrNull(String folder) {
    try {
      return _favorites.folderRevision(folder);
    } on NoSuchMethodError {
      return null;
    } on TypeError {
      return null;
    }
  }

  void _markFolderDirty(String folder) {
    _dirtyFolders.add(folder);
    _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_flushScheduled || _disposed) return;
    _flushScheduled = true;
    // Coalesces back-to-back manager notifications and runs before the next
    // frame builds, so a single pump applies the new snapshots.
    _frameCallbackId = SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frameCallbackId = null;
      _flushScheduled = false;
      if (_disposed) return;
      _flush();
    });
  }

  void _onHistoryChanged() {
    if (_watchingHistory) _historyDirty = true;
    if (!_watchingHistory &&
        !(_watchingImageFavorites && _imageFavoritesDirty)) {
      return;
    }
    _scheduleFlush();
  }

  void _onLocalChanged() {
    if (!_watchingLocal) return;
    _localDirty = true;
    _scheduleFlush();
  }

  void _onReadLaterChanged() {
    if (!_watchingReadLater) return;
    _readLaterDirty = true;
    _scheduleFlush();
  }

  void _onImageFavoritesChanged() {
    if (!_watchingImageFavorites) return;
    _imageFavoritesDirty = true;
    _scheduleFlush();
  }

  void _onFavoritesChanged() {
    if (_folders.isEmpty) return;
    if (_favoritesFallback) {
      for (final folder in _folders.keys) {
        _dirtyFolders.add(folder);
      }
      _scheduleFlush();
      return;
    }
    if (!_favoritesReady()) {
      _favoritesPending = true;
      _scheduleFlush();
      return;
    }
    if (_favoritesPending) {
      _scheduleFlush();
    }
  }

  void _flush() {
    if (_disposed) return;
    if (_historyDirty && _historyReady()) {
      _historyDirty = false;
      _reloadHistory();
    }
    if (_localDirty && _localReady()) {
      _localDirty = false;
      _reloadLocal();
    }
    if (_readLaterDirty && _readLaterReady()) {
      _readLaterDirty = false;
      _reloadReadLater();
    }
    _flushFolders();
    if (_imageFavoritesDirty && !_imageFavoritesInFlight && _historyReady()) {
      _imageFavoritesDirty = false;
      unawaited(_reloadImageFavorites());
    }
  }

  void _reloadHistory() {
    try {
      final recent = _history.getRecent();
      final count = recent.length < _recentLimit
          ? recent.length
          : _history.count();
      history.value = HomeHistorySnapshot(recent, count);
    } catch (error, stackTrace) {
      Log.error('Home', 'Failed to load recent history: $error', stackTrace);
    }
  }

  void _reloadLocal() {
    try {
      final recent = _local.getRecent();
      final count = recent.length < _recentLimit ? recent.length : _local.count;
      local.value = HomeLocalSnapshot(recent, count);
    } catch (error, stackTrace) {
      Log.error('Home', 'Failed to load local comics: $error', stackTrace);
    }
  }

  void _reloadReadLater() {
    try {
      readLater.value = _readLater.getAll();
    } catch (error, stackTrace) {
      Log.error('Home', 'Failed to load read later: $error', stackTrace);
    }
  }

  void _flushFolders() {
    if (_favoritesPending && _favoritesReady()) {
      _favoritesPending = false;
      _dirtyFolders.addAll(_folders.keys);
    }
    if (_dirtyFolders.isEmpty) return;
    if (!_favoritesReady()) {
      _favoritesPending = true;
      return;
    }
    final folders = _dirtyFolders.toList();
    _dirtyFolders.clear();
    for (final folder in folders) {
      if (_folders.containsKey(folder)) {
        _reloadFolder(folder);
      }
    }
  }

  void _reloadFolder(String folder) {
    try {
      final exists = _favorites.existsFolder(folder);
      final comics = exists
          ? _loadFolderPreview(folder)
          : const <FavoriteItem>[];
      _folders[folder]?.value = HomeFolderPreviewSnapshot(
        exists: exists,
        comics: comics,
      );
    } catch (error, stackTrace) {
      Log.error(
        'Home',
        'Failed to load favorite folder $folder: $error',
        stackTrace,
      );
    }
  }

  List<FavoriteItem> _loadFolderPreview(String folder) {
    try {
      return _favorites.getFolderPreview(folder, limit: folderPreviewLimit);
    } on NoSuchMethodError {
      return _favorites
          .getFolderComics(folder)
          .take(folderPreviewLimit)
          .toList();
    } on TypeError {
      return _favorites
          .getFolderComics(folder)
          .take(folderPreviewLimit)
          .toList();
    }
  }

  Future<void> _reloadImageFavorites() async {
    _imageFavoritesInFlight = true;
    try {
      final computed = await _computeImageFavorites();
      if (_disposed) return;
      imageFavorites.value = computed;
    } catch (error, stackTrace) {
      Log.error('Home', 'Failed to load image favorites: $error', stackTrace);
    } finally {
      _imageFavoritesInFlight = false;
      if (!_disposed && _imageFavoritesDirty) {
        _scheduleFlush();
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_frameCallbackId != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_frameCallbackId!);
      _frameCallbackId = null;
    }
    _flushScheduled = false;
    if (_started) {
      _history.removeListener(_onHistoryChanged);
      _local.removeListener(_onLocalChanged);
      _comicSources.removeListener(_onLocalChanged);
      _readLater.removeListener(_onReadLaterChanged);
      _favorites.removeListener(_onFavoritesChanged);
      _imageFavorites.removeListener(_onImageFavoritesChanged);
    }
    for (final binding in _folderRevisionBindings.values) {
      binding.$1.removeListener(binding.$2);
    }
    _folderRevisionBindings.clear();
    _dirtyFolders.clear();
    _folders.clear();
    history.dispose();
    local.dispose();
    readLater.dispose();
    imageFavorites.dispose();
  }
}

class HomePrefetchScope extends InheritedWidget {
  const HomePrefetchScope({
    super.key,
    required this.store,
    required super.child,
  });

  final HomePrefetchStore store;

  static HomePrefetchStore? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomePrefetchScope>()?.store;

  static HomePrefetchStore of(BuildContext context) => maybeOf(context)!;

  @override
  bool updateShouldNotify(HomePrefetchScope oldWidget) =>
      !identical(store, oldWidget.store);
}
