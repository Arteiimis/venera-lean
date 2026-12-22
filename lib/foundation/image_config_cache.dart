import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/js_engine.dart';

typedef ImageConfigLoader = FutureOr<Map<String, dynamic>> Function();

class ImageConfigLease {
  ImageConfigLease._(this.config, this._entry, this._cache);

  static final ImageConfigLease empty = ImageConfigLease._(
    const <String, dynamic>{},
    null,
    null,
  );

  final Map<String, dynamic> config;

  final _ConfigCacheEntry? _entry;

  final ImageConfigCache? _cache;

  bool _released = false;

  void release() {
    if (_released) return;
    _released = true;
    final entry = _entry;
    if (entry != null) {
      _cache!._release(entry);
    }
  }
}

class ImageConfigCache {
  ImageConfigCache({
    this.maxImageEntries = 128,
    this.maxThumbnailEntries = 128,
  });

  static final ImageConfigCache instance = ImageConfigCache();

  final int maxImageEntries;

  final int maxThumbnailEntries;

  final _imageEntries = <String, _ConfigCacheEntry>{};

  final _thumbnailEntries = <String, _ConfigCacheEntry>{};

  /// Settings and account data can change in place without replacing the
  /// [ComicSource] instance; other source data keys are assumed fixed for the
  /// lifetime of the instance.
  static Object revisionOf(ComicSource source) {
    return Object.hash(
      _valueHash(source.data['account'], 0),
      _valueHash(source.data['settings'], 0),
    );
  }

  static int _valueHash(Object? value, int depth) {
    if (value == null) return 0;
    if (value is num || value is bool || value is String) {
      return value.hashCode;
    }
    if (depth >= 4) return value.hashCode;
    if (value is Map) {
      var hash = 0;
      for (final entry in value.entries) {
        hash = Object.hash(
          hash,
          _valueHash(entry.key, depth + 1),
          _valueHash(entry.value, depth + 1),
        );
      }
      return hash;
    }
    if (value is TypedData) {
      return Object.hash(value.runtimeType, value.lengthInBytes);
    }
    if (value is Iterable) {
      var hash = 0;
      for (final item in value) {
        hash = Object.hash(hash, _valueHash(item, depth + 1));
      }
      return hash;
    }
    return value.hashCode;
  }

  @visibleForTesting
  int get imageEntryCount => _imageEntries.length;

  @visibleForTesting
  int get thumbnailEntryCount => _thumbnailEntries.length;

  Future<ImageConfigLease> acquire({
    required bool thumbnail,
    required String key,
    required Object? sourceIdentity,
    required Object runtimeIdentity,
    required Object? revision,
    required ImageConfigLoader loader,
  }) async {
    final entries = thumbnail ? _thumbnailEntries : _imageEntries;
    final maxEntries = thumbnail ? maxThumbnailEntries : maxImageEntries;
    final cached = entries.remove(key);
    if (cached != null) {
      if (!cached.retired &&
          identical(cached.sourceIdentity, sourceIdentity) &&
          identical(cached.runtimeIdentity, runtimeIdentity) &&
          cached.revision == revision) {
        entries[key] = cached;
        cached.active++;
        return ImageConfigLease._(cached.value, cached, this);
      }
      _retire(cached);
    }

    final loaded = Map<String, dynamic>.from(await loader());
    final existing = entries.remove(key);
    if (existing != null) {
      if (!existing.retired &&
          identical(existing.sourceIdentity, sourceIdentity) &&
          identical(existing.runtimeIdentity, runtimeIdentity) &&
          existing.revision == revision) {
        entries[key] = existing;
        existing.active++;
        _freeJsInvokables(loaded);
        return ImageConfigLease._(existing.value, existing, this);
      }
      _retire(existing);
    }

    final entry = _ConfigCacheEntry(
      loaded,
      sourceIdentity: sourceIdentity,
      runtimeIdentity: runtimeIdentity,
      revision: revision,
    );
    entries[key] = entry;
    entry.active++;
    while (entries.length > maxEntries) {
      final oldestKey = entries.keys.first;
      final oldest = entries.remove(oldestKey)!;
      _retire(oldest);
    }
    return ImageConfigLease._(entry.value, entry, this);
  }

  void clear() {
    for (final entries in [_imageEntries, _thumbnailEntries]) {
      final values = entries.values.toList();
      entries.clear();
      for (final entry in values) {
        _retire(entry);
      }
    }
  }

  void _release(_ConfigCacheEntry entry) {
    if (entry.active > 0) entry.active--;
    if (entry.retired && entry.active == 0 && !entry.freed) {
      entry.freed = true;
      _freeIfRuntimeAlive(entry);
    }
  }

  void _retire(_ConfigCacheEntry entry) {
    if (entry.retired) return;
    entry.retired = true;
    if (entry.active == 0 && !entry.freed) {
      entry.freed = true;
      _freeIfRuntimeAlive(entry);
    }
  }

  void _freeIfRuntimeAlive(_ConfigCacheEntry entry) {
    // After JsEngine.reset() the old runtime is already closed; freeing its
    // wrapped functions would touch a freed QuickJS context.
    if (!identical(entry.runtimeIdentity, JsEngine())) return;
    _freeJsInvokables(entry.value);
  }

  static void _freeJsInvokables(Object? value) {
    final visited = <Object>{};
    void visit(Object? current, int depth) {
      if (current == null || depth > 8) return;
      if (current is TypedData) return;
      if (current is JSInvokable) {
        if (visited.add(current)) current.free();
        return;
      }
      if (current is Map) {
        if (!visited.add(current)) return;
        for (final item in current.values) {
          visit(item, depth + 1);
        }
        return;
      }
      if (current is Iterable) {
        if (!visited.add(current)) return;
        for (final item in current) {
          visit(item, depth + 1);
        }
      }
    }

    visit(value, 0);
  }
}

class _ConfigCacheEntry {
  _ConfigCacheEntry(
    this.value, {
    required this.sourceIdentity,
    required this.runtimeIdentity,
    required this.revision,
  });

  final Map<String, dynamic> value;
  final Object? sourceIdentity;
  final Object runtimeIdentity;
  final Object? revision;
  int active = 0;
  bool retired = false;
  bool freed = false;
}
