import 'dart:async' show Future, StreamController;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/future_semaphore.dart';
import 'package:venera/utils/io.dart';
import 'base_image_provider.dart';
import 'cached_image.dart' as image_provider;

export 'base_image_provider.dart' show ImageDecodeBudget;

class CachedImageProvider
    extends BaseImageProvider<image_provider.CachedImageProvider> {
  const CachedImageProvider(
    this.url, {
    this.headers,
    this.sourceKey,
    this.cid,
    this.fallbackToLocalCover = false,
    this.decodeBudget = ImageDecodeBudget.original,
  });

  final String url;

  final Map<String, String>? headers;

  final String? sourceKey;

  final String? cid;

  final bool fallbackToLocalCover;

  @override
  final ImageDecodeBudget decodeBudget;

  static final FutureSemaphore _downloadSemaphore = FutureSemaphore(
    _kMaxLoadingCount,
  );

  static const _kMaxLoadingCount = 8;

  static int get loadingCount => _downloadSemaphore.active;

  Future<Uint8List?> _loadLocalFallback() async {
    if (!fallbackToLocalCover || sourceKey == null || cid == null) {
      return null;
    }
    final localComic = LocalManager().find(cid!, ComicType.fromKey(sourceKey!));
    if (localComic != null) {
      var file = localComic.coverFile;
      if (await file.exists()) {
        var data = await file.readAsBytes();
        if (data.isNotEmpty) {
          return data;
        }
      }
    }
    return null;
  }

  Future<Uint8List> _loadNetwork(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
  ) async {
    final cacheKey = ImageDownloader.thumbnailCacheKey(url, sourceKey, cid);
    final cached = await CacheManager().readCache(cacheKey);
    if (cached != null && detectFileType(cached).mime.startsWith('image/')) {
      return cached;
    }
    return _downloadSemaphore.withPermit(() async {
      checkStop();
      return await readImageProgress(
        ImageDownloader.loadThumbnail(url, sourceKey, cid),
        chunkEvents,
        checkStop,
      );
    });
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    try {
      if (url.startsWith("file://")) {
        var file = File(url.substring(7));
        return await file.readAsBytes();
      }
      return await _loadNetwork(chunkEvents, checkStop);
    } catch (e) {
      final fallback = await _loadLocalFallback();
      if (fallback != null) {
        return fallback;
      }
      rethrow;
    }
  }

  @override
  Future<CachedImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key => "$url@${sourceKey ?? ''}@${cid ?? ''}@${decodeBudget.name}";

  @override
  String get diskCacheKey =>
      ImageDownloader.thumbnailCacheKey(url, sourceKey, cid);
}
