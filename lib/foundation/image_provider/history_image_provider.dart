import 'dart:async' show Future;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/images.dart';
import '../history.dart';
import 'base_image_provider.dart';
import 'history_image_provider.dart' as image_provider;

class HistoryImageProvider
    extends BaseImageProvider<image_provider.HistoryImageProvider> {
  HistoryImageProvider(
    this.history, {
    this.decodeBudget = ImageDecodeBudget.tileCover,
  }) : _key =
           "history${history.id}${history.type.value}${history.cover}@${decodeBudget.name}";

  final History history;

  @override
  final ImageDecodeBudget decodeBudget;

  final String _key;

  String? _loadedThumbnailUrl;

  static final _sourceRefreshAt = <String, DateTime>{};
  static const _sourceRefreshInterval = Duration(hours: 6);

  bool _claimSourceRefresh() {
    if (history.sourceKey == 'local' || history.type.comicSource == null) {
      return false;
    }
    final refreshKey = '${history.type.value}:${history.id}';
    final now = DateTime.now();
    final lastRefresh = _sourceRefreshAt[refreshKey];
    if (lastRefresh != null &&
        now.difference(lastRefresh) < _sourceRefreshInterval) {
      return false;
    }
    _sourceRefreshAt[refreshKey] = now;
    return true;
  }

  Future<Uint8List> _loadThumbnail(String url, chunkEvents, checkStop) async {
    return readImageProgress(
      ImageDownloader.loadThumbnail(url, history.type.sourceKey, history.id),
      chunkEvents,
      checkStop,
    );
  }

  String? _findFavoriteCover() {
    try {
      var folders = LocalFavoritesManager().find(history.id, history.type);
      if (folders.isEmpty) {
        return null;
      }
      return LocalFavoritesManager()
          .getComic(folders.first, history.id, history.type)
          .coverPath;
    } catch (_) {
      return null;
    }
  }

  Future<String> _refreshCoverFromSource() async {
    var comicSource =
        history.type.comicSource ?? (throw "Comic source not found.");
    var comic = await comicSource.loadComicInfo!(history.id);
    if (comic.error) {
      throw comic.errorMessage ?? "Failed to load comic info";
    }
    final title = comic.data.title;
    final subtitle = comic.data.subTitle ?? '';
    final cover = comic.data.cover;
    if (history.title != title ||
        history.subtitle != subtitle ||
        history.cover != cover) {
      history.title = title;
      history.subtitle = subtitle;
      history.cover = cover;
      HistoryManager().addHistory(history);
    }
    return cover;
  }

  void _saveCover(String cover) {
    if (cover.isEmpty || cover == history.cover) {
      return;
    }
    history.cover = cover;
    HistoryManager().addHistory(history);
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    var url = history.cover;
    if (!url.contains('/')) {
      var localComic = LocalManager().find(history.id, history.type);
      if (localComic != null) {
        return localComic.coverFile.readAsBytes();
      }
    }

    Object? lastError;
    var tried = <String>{};

    Future<Uint8List?> tryLoad(String? cover, {bool saveCover = false}) async {
      cover = cover?.trim();
      if (cover == null || cover.isEmpty || tried.contains(cover)) {
        return null;
      }
      tried.add(cover);
      try {
        var data = await _loadThumbnail(cover, chunkEvents, checkStop);
        _loadedThumbnailUrl = cover;
        if (saveCover) {
          _saveCover(cover);
        }
        return data;
      } catch (e) {
        lastError = e;
        return null;
      }
    }

    if (url.contains('/')) {
      var data = await tryLoad(url);
      if (data != null) {
        return data;
      }
    }

    var data = await tryLoad(_findFavoriteCover(), saveCover: true);
    if (data != null) {
      return data;
    }

    if (_claimSourceRefresh()) {
      try {
        data = await tryLoad(await _refreshCoverFromSource());
        if (data != null) {
          return data;
        }
      } catch (e) {
        lastError = e;
      }
    }

    data = await tryLoad(url);
    if (data != null) {
      return data;
    }

    throw lastError ?? "Error: Empty response body.";
  }

  @override
  Future<HistoryImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key => _key;

  @override
  Future<void> clearDiskCache() async {
    final url = _loadedThumbnailUrl;
    if (url == null) {
      return;
    }
    await CacheManager().delete(
      ImageDownloader.thumbnailCacheKey(
        url,
        history.type.sourceKey,
        history.id,
      ),
    );
  }
}
