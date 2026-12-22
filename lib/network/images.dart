import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/image_config_cache.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/future_task_queue.dart';
import 'package:venera/utils/image.dart' hide JsEngine;

import 'app_dio.dart';

abstract class ImageDownloader {
  static String thumbnailCacheKey(
    String url,
    String? sourceKey, [
    String? cid,
  ]) => "$url@$sourceKey${cid != null ? '@$cid' : ''}";

  static Map<String, dynamic> _copyConfig(Map<String, dynamic> source) {
    final copy = Map<String, dynamic>.from(source);
    final headers = copy['headers'];
    if (headers is Map) {
      copy['headers'] = Map<String, dynamic>.from(headers);
    }
    return copy;
  }

  static Future<ImageConfigLease> _acquireThumbnailConfig(
    String? sourceKey,
    String url,
  ) async {
    if (sourceKey == null) return ImageConfigLease.empty;
    final source = ComicSource.find(sourceKey);
    final loader = source?.getThumbnailLoadingConfig;
    if (source == null || loader == null) return ImageConfigLease.empty;
    return ImageConfigCache.instance.acquire(
      thumbnail: true,
      key: '$sourceKey\u0000$url',
      sourceIdentity: source,
      runtimeIdentity: JsEngine(),
      revision: ImageConfigCache.revisionOf(source),
      loader: () => loader(url),
    );
  }

  static Stream<ImageDownloadProgress> loadThumbnail(
    String url,
    String? sourceKey, [
    String? cid,
  ]) async* {
    final cacheKey = thumbnailCacheKey(url, sourceKey, cid);
    final data = await CacheManager().readCache(cacheKey);

    if (data != null) {
      if (detectFileType(data).mime.startsWith('image/')) {
        yield ImageDownloadProgress(
          currentBytes: data.length,
          totalBytes: data.length,
          imageBytes: data,
        );
        return;
      } else {
        await CacheManager().delete(cacheKey);
      }
    }

    final lease = await _acquireThumbnailConfig(sourceKey, url);
    try {
      final configs = _copyConfig(lease.config);
      configs['headers'] ??= <String, dynamic>{};
      if (configs['headers']['user-agent'] == null &&
          configs['headers']['User-Agent'] == null) {
        configs['headers']['user-agent'] = webUA;
      }

      if (((configs['url'] as String?) ?? url).startsWith('cover.') &&
          sourceKey != null) {
        var comicSource = ComicSource.find(sourceKey);
        if (comicSource != null) {
          var comicInfo = await comicSource.loadComicInfo!(cid!);
          yield* loadThumbnail(comicInfo.data.cover, sourceKey);
          return;
        }
      }

      var dio = AppDio(
        BaseOptions(
          headers: Map<String, dynamic>.from(configs['headers']),
          method: configs['method'] ?? 'GET',
          responseType: ResponseType.stream,
        ),
      );

      String requestUrl = configs['url'] ?? url;
      if (requestUrl.startsWith('//')) {
        requestUrl = 'https:$requestUrl';
      }
      var req = await dio.request<ResponseBody>(
        requestUrl,
        data: configs['data'],
      );
      if ((req.statusCode ?? 0) >= 400) {
        throw Exception("Invalid Status Code: ${req.statusCode}");
      }
      var stream = req.data?.stream ?? (throw "Error: Empty response body.");
      int? expectedBytes = req.data!.contentLength;
      if (expectedBytes == -1) {
        expectedBytes = null;
      }
      final buffer = BytesBuilder(copy: false);
      var receivedBytes = 0;
      await for (var data in stream) {
        buffer.add(data);
        receivedBytes += data.length;
        if (expectedBytes != null) {
          yield ImageDownloadProgress(
            currentBytes: receivedBytes,
            totalBytes: expectedBytes,
          );
        }
      }

      var imageBytes = buffer.takeBytes();

      if (configs['onResponse'] is JSInvokable) {
        final result = (configs['onResponse'] as JSInvokable)([imageBytes]);
        if (result is! List<int>) {
          throw "Error: Invalid onResponse result.";
        }
        imageBytes = result is Uint8List ? result : Uint8List.fromList(result);
      }

      await CacheManager().writeCache(cacheKey, imageBytes);
      yield ImageDownloadProgress(
        currentBytes: imageBytes.length,
        totalBytes: imageBytes.length,
        imageBytes: imageBytes,
      );
    } finally {
      lease.release();
    }
  }

  static final _loadingImages =
      <String, _StreamWrapper<ImageDownloadProgress>>{};

  static void cancelAllLoadingImages() {
    for (var wrapper in _loadingImages.values) {
      wrapper.cancel();
    }
    _loadingImages.clear();
  }

  static Future<void> invalidateComicImage(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid,
  ) async {
    final key = '$imageKey@$sourceKey@$cid@$eid';
    _loadingImages.remove(key)?.cancel();
    await CacheManager().delete(key);
  }

  static Stream<ImageDownloadProgress> loadComicImage(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid, {
    int priority = 1,
  }) {
    final cacheKey = "$imageKey@$sourceKey@$cid@$eid";
    if (_loadingImages.containsKey(cacheKey)) {
      return _loadingImages[cacheKey]!.stream;
    }
    late final _StreamWrapper<ImageDownloadProgress> stream;
    stream = _StreamWrapper<ImageDownloadProgress>(
      _loadComicImage(
        imageKey,
        sourceKey,
        cid,
        eid,
        priority: priority,
        isCurrent: () =>
            identical(_loadingImages[cacheKey], stream) && !stream.isClosed,
      ),
      (wrapper) {
        if (identical(_loadingImages[cacheKey], wrapper)) {
          _loadingImages.remove(cacheKey);
        }
      },
    );
    _loadingImages[cacheKey] = stream;
    return stream.stream;
  }

  static Stream<ImageDownloadProgress> loadComicImageUnwrapped(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid, {
    bool cacheResult = true,
    bool useCache = true,
  }) {
    return _loadComicImage(
      imageKey,
      sourceKey,
      cid,
      eid,
      cacheResult: cacheResult,
      useCache: useCache,
    );
  }

  static Stream<ImageDownloadProgress> _loadComicImage(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid, {
    bool cacheResult = true,
    bool useCache = true,
    bool Function()? isCurrent,
    int priority = 0,
  }) async* {
    final cacheKey = "$imageKey@$sourceKey@$cid@$eid";
    ImageConfigLease? configLease;
    var configs = <String, dynamic>{};
    var configsLoaded = false;
    var configsFromCache = false;

    Future<Map<String, dynamic>> loadConfigs() async {
      if (configsLoaded) return configs;
      configsLoaded = true;
      if (sourceKey == null) return configs;
      final source = ComicSource.find(sourceKey);
      final loader = source?.getImageLoadingConfig;
      if (source == null || loader == null) return configs;
      final lease = await ImageConfigCache.instance.acquire(
        thumbnail: false,
        key: '$sourceKey\u0000$imageKey\u0000$cid\u0000$eid',
        sourceIdentity: source,
        runtimeIdentity: JsEngine(),
        revision: ImageConfigCache.revisionOf(source),
        loader: () => loader(imageKey, cid, eid),
      );
      configLease = lease;
      configs = _copyConfig(lease.config);
      configsFromCache = true;
      return configs;
    }

    final currentCheck = isCurrent;
    bool cancelled() => currentCheck != null && !currentCheck();

    try {
      final data = useCache ? await CacheManager().readCache(cacheKey) : null;

      if (data != null) {
        // `modifyImageWithScript` always re-encodes to PNG, so a cached JPEG or
        // WebP for a source that rewrites images was stored by a build that never
        // ran the script and still holds the scrambled original.
        final type = detectFileType(data);
        if (type.mime.startsWith('image/') &&
            (type.mime == 'image/png' ||
                (await loadConfigs())['modifyImage'] == null)) {
          yield ImageDownloadProgress(
            currentBytes: data.length,
            totalBytes: data.length,
            imageBytes: data,
          );
          return;
        }
        await CacheManager().delete(cacheKey);
      }

      await loadConfigs();

      Future<Map<String, dynamic>?> Function()? onLoadFailed;
      var retryLimit = 5;
      while (true) {
        if (cancelled()) return;
        try {
          configs['headers'] ??= {'user-agent': webUA};

          if (configs['onLoadFailed'] is JSInvokable) {
            final callback = configs['onLoadFailed'] as JSInvokable;
            onLoadFailed = () async {
              dynamic result = callback([]);
              if (result is Future) {
                result = await result;
              }
              if (result is! Map<String, dynamic>) return null;
              return result;
            };
          }

          var dio = AppDio(
            BaseOptions(
              headers: configs['headers'],
              method: configs['method'] ?? 'GET',
              responseType: ResponseType.stream,
            ),
          );

          var req = await dio.request<ResponseBody>(
            configs['url'] ?? imageKey,
            data: configs['data'],
          );
          if ((req.statusCode ?? 0) >= 400) {
            throw Exception("Invalid Status Code: ${req.statusCode}");
          }
          var stream =
              req.data?.stream ?? (throw "Error: Empty response body.");
          int? expectedBytes = req.data!.contentLength;
          if (expectedBytes == -1) {
            expectedBytes = null;
          }
          final buffer = BytesBuilder(copy: false);
          var receivedBytes = 0;
          await for (var data in stream) {
            buffer.add(data);
            receivedBytes += data.length;
            yield ImageDownloadProgress(
              currentBytes: receivedBytes,
              totalBytes: expectedBytes,
            );
          }

          var imageData = buffer.takeBytes();
          if (cancelled()) return;

          if (configs['onResponse'] is JSInvokable) {
            final callback = configs.remove('onResponse') as JSInvokable;
            try {
              dynamic result = callback([imageData]);
              if (result is Future) result = await result;
              if (result is! List<int>) {
                throw "Error: Invalid onResponse result.";
              }
              imageData = result is Uint8List
                  ? result
                  : Uint8List.fromList(result);
            } finally {
              if (!configsFromCache) callback.free();
            }
          }

          if (configs['modifyImage'] != null) {
            if (cancelled()) return;
            try {
              imageData = await modifyImageWithScript(
                imageData,
                configs['modifyImage'] as String,
                priority: priority,
                isCancelled: currentCheck == null
                    ? null
                    : () => !currentCheck(),
              );
            } on TaskCancelled {
              return;
            }
          }

          if (!detectFileType(imageData).mime.startsWith('image/')) {
            throw const FormatException(
              'Image response or processing result is not an image',
            );
          }
          if (cacheResult && (isCurrent?.call() ?? true)) {
            await CacheManager().writeCache(cacheKey, imageData);
          }
          yield ImageDownloadProgress(
            currentBytes: imageData.length,
            totalBytes: imageData.length,
            imageBytes: imageData,
          );
          return;
        } catch (e) {
          if (retryLimit < 0 || onLoadFailed == null) {
            rethrow;
          }
          Map<String, dynamic>? newConfig;
          try {
            newConfig = await onLoadFailed();
          } finally {
            if (!configsFromCache) {
              (configs['onLoadFailed'] as JSInvokable).free();
            }
            onLoadFailed = null;
          }
          if (newConfig == null) {
            rethrow;
          }
          configs = newConfig;
          configsFromCache = false;
          retryLimit--;
        } finally {
          if (onLoadFailed != null && !configsFromCache) {
            (configs['onLoadFailed'] as JSInvokable).free();
          }
        }
      }
    } finally {
      configLease?.release();
    }
  }
}

class _StreamWrapper<T> {
  final Stream<T> _stream;

  final List<StreamController> controllers = [];

  final void Function(_StreamWrapper<T> wrapper) onClosed;

  bool isClosed = false;

  _StreamWrapper(this._stream, this.onClosed) {
    _listen();
  }

  void _listen() async {
    try {
      await for (var data in _stream) {
        if (isClosed) {
          break;
        }
        for (var controller in controllers) {
          if (!controller.isClosed) {
            controller.add(data);
          }
        }
      }
    } catch (e) {
      for (var controller in controllers) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      }
    } finally {
      for (var controller in controllers) {
        if (!controller.isClosed) {
          controller.close();
        }
      }
    }
    controllers.clear();
    isClosed = true;
    onClosed(this);
  }

  Stream<T> get stream {
    if (isClosed) {
      throw Exception('Stream is closed');
    }
    var controller = StreamController<T>();
    controllers.add(controller);
    controller.onCancel = () {
      controllers.remove(controller);
    };
    return controller.stream;
  }

  void cancel() {
    for (var controller in controllers) {
      controller.close();
    }
    controllers.clear();
    isClosed = true;
  }
}

class ImageDownloadProgress {
  final int currentBytes;

  final int? totalBytes;

  final Uint8List? imageBytes;

  const ImageDownloadProgress({
    required this.currentBytes,
    required this.totalBytes,
    this.imageBytes,
  });
}
