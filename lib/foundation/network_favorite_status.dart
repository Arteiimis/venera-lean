import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/utils/atomic_file.dart';

/// Online favorite status is only learned from data the app already fetched.
/// Querying `FavoriteData.loadFolders` for every tile would make sources such
/// as e-hentai request favorites.php and a full gallery page per visible card.
class NetworkFavoriteStatusManager {
  NetworkFavoriteStatusManager._();

  static final NetworkFavoriteStatusManager instance =
      NetworkFavoriteStatusManager._();

  factory NetworkFavoriteStatusManager() => instance;

  final _favorites = <String, Set<String>>{};

  final _notifiers = <(String, String), _EntryNotifier>{};

  final _revisions = <String, int>{};

  String? _path;

  Future<void> _saveQueue = Future.value();

  void init(String path) {
    _path = path;
    _favorites.clear();
    try {
      final file = File(path);
      if (file.existsSync()) {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is Map && decoded['sources'] is Map) {
          final sources = decoded['sources'] as Map;
          for (final entry in sources.entries) {
            if (entry.value is! List) continue;
            final ids = <String>{};
            for (final id in entry.value as List) {
              if (id is String && id.isNotEmpty) ids.add(id);
            }
            if (ids.isNotEmpty) _favorites[entry.key as String] = ids;
          }
        }
      }
    } catch (error, stack) {
      Log.error('Network favorites', 'Failed to load cache: $error', stack);
    }
    for (final entry in _notifiers.entries) {
      final (sourceKey, comicId) = entry.key;
      entry.value.value = isFavorite(sourceKey, comicId);
    }
  }

  bool isFavorite(String sourceKey, String comicId) =>
      _favorites[sourceKey]?.contains(comicId) ?? false;

  int revisionOf(String sourceKey) => _revisions[sourceKey] ?? 0;

  ValueListenable<bool> listenable(String sourceKey, String comicId) {
    final key = (sourceKey, comicId);
    return _notifiers.putIfAbsent(key, () {
      late final _EntryNotifier notifier;
      notifier = _EntryNotifier(isFavorite(sourceKey, comicId), () {
        if (identical(_notifiers[key], notifier)) _notifiers.remove(key);
      });
      return notifier;
    });
  }

  void setFavorite(String sourceKey, String comicId, bool isFavorite) {
    if (sourceKey.isEmpty || comicId.isEmpty || sourceKey == 'local') return;
    final changed = isFavorite
        ? _add(sourceKey, comicId)
        : _remove(sourceKey, comicId);
    if (!changed) return;
    _bump(sourceKey);
    _notifiers[(sourceKey, comicId)]?.value = isFavorite;
    _persist();
  }

  void markFavorites(String sourceKey, Iterable<String> comicIds) {
    if (sourceKey.isEmpty || sourceKey == 'local') return;
    var changed = false;
    for (final comicId in comicIds) {
      if (comicId.isEmpty) continue;
      if (_add(sourceKey, comicId)) {
        changed = true;
        _notifiers[(sourceKey, comicId)]?.value = true;
      }
    }
    if (!changed) return;
    _bump(sourceKey);
    _persist();
  }

  void clearSource(String sourceKey) {
    _bump(sourceKey);
    final ids = _favorites.remove(sourceKey);
    if (ids == null) return;
    for (final id in ids) {
      _notifiers[(sourceKey, id)]?.value = false;
    }
    _persist();
  }

  void replaceSource(String sourceKey, Iterable<String> favoriteIds) {
    if (sourceKey.isEmpty || sourceKey == 'local') return;
    final next = favoriteIds.where((id) => id.isNotEmpty).toSet();
    final previous = _favorites[sourceKey] ?? const <String>{};
    if (setEquals(previous, next)) return;
    if (next.isEmpty) {
      _favorites.remove(sourceKey);
    } else {
      _favorites[sourceKey] = next;
    }
    _bump(sourceKey);
    for (final id in previous.difference(next)) {
      _notifiers[(sourceKey, id)]?.value = false;
    }
    for (final id in next.difference(previous)) {
      _notifiers[(sourceKey, id)]?.value = true;
    }
    _persist();
  }

  @visibleForTesting
  void reset() {
    _favorites.clear();
    _revisions.clear();
    for (final notifier in _notifiers.values) {
      notifier.value = false;
    }
    _path = null;
  }

  @visibleForTesting
  Future<void> get pendingSave => _saveQueue;

  void _bump(String sourceKey) {
    _revisions[sourceKey] = (_revisions[sourceKey] ?? 0) + 1;
  }

  bool _add(String sourceKey, String comicId) =>
      _favorites.putIfAbsent(sourceKey, () => <String>{}).add(comicId);

  bool _remove(String sourceKey, String comicId) {
    final ids = _favorites[sourceKey];
    if (ids == null || !ids.remove(comicId)) return false;
    if (ids.isEmpty) _favorites.remove(sourceKey);
    return true;
  }

  void _persist() {
    final path = _path;
    if (path == null) return;
    final payload = jsonEncode({
      'version': 1,
      'sources': {
        for (final entry in _favorites.entries) entry.key: entry.value.toList(),
      },
    });
    _saveQueue = _saveQueue.then((_) async {
      try {
        await atomicWriteString(File(path), payload);
      } catch (error, stack) {
        Log.error('Network favorites', 'Failed to save cache: $error', stack);
      }
    });
  }
}

class _EntryNotifier extends ValueNotifier<bool> {
  _EntryNotifier(super.value, this._onReleased);

  final VoidCallback _onReleased;

  int _listeners = 0;

  @override
  void addListener(VoidCallback listener) {
    _listeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (--_listeners <= 0) {
      _listeners = 0;
      _onReleased();
    }
  }
}
