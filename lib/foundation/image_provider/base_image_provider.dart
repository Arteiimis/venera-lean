import 'dart:async' show Future, Stream, StreamController, scheduleMicrotask;
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui show Codec;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/image_codec.dart';

/// Decode pixel budgets for images that are only rendered small.
///
/// Budgets are the logical display size multiplied by a device pixel ratio of
/// 3 (the highest common Android density; desktop is 1-2):
/// - [avatar]: 36x36 avatar -> 108x108, budgeted at 144x144 for DPR 4.
/// - [thumbnail]: 100x100 comment image -> 300x300, budgeted at 320x320.
/// - [favoritesTile]: 96x128 image favorites tile -> 288x384, budgeted at
///   320x448.
/// - [tileCover]: a detailed grid cover is about 92x136 at tile scale 1 and
///   139x204 at the 1.5 maximum; 400x600 covers it at DPR 2 and stays within
///   3% at DPR 3, so 36 covers take roughly 33 MiB of the 100 MiB image cache.
/// - [briefCover]: brief grid covers are 192x300 at tile scale 1 and 288x450
///   at the 1.5 maximum, and the details thumbnail grid is up to 200x294;
///   576x900 covers brief tiles at scale 1 / DPR 3 and scale 1.5 / DPR 2 and
///   keeps 36 covers around 75 MiB instead of 118 MiB at 800x1200.
enum ImageDecodeBudget {
  original(0),
  avatar(144 * 144),
  thumbnail(320 * 320),
  favoritesTile(320 * 448),
  tileCover(BaseImageProvider.tileCoverPixelBudget),
  briefCover(BaseImageProvider.briefCoverPixelBudget);

  const ImageDecodeBudget(this.maxPixels);

  final int maxPixels;

  bool get isOriginal => this == original;
}

abstract class BaseImageProvider<T extends BaseImageProvider<T>>
    extends ImageProvider<T> {
  const BaseImageProvider();

  static const int maxImagePixel = 2560 * 1440;

  static const int tileCoverPixelBudget = 400 * 600;

  static const int briefCoverPixelBudget = 576 * 900;

  ImageDecodeBudget get decodeBudget => ImageDecodeBudget.original;

  /// Whether images are scaled down to [maxDecodedPixel] while decoding.
  bool get enableResize => !decodeBudget.isOriginal;

  /// Pixel budget for one decoded image; anything larger is scaled down while
  /// decoding. Providers that only ever render small override it.
  int get maxDecodedPixel =>
      decodeBudget.isOriginal ? maxImagePixel : decodeBudget.maxPixels;

  /// Whether images with an extreme aspect ratio are scaled down by the budget
  /// as well. Reader pages keep long strips at full resolution so they stay
  /// sharp across the viewport, but a cover is only ever shown as a small tile,
  /// so a banner- or strip-shaped cover must still respect the budget.
  bool get resizeExtremeRatios => !decodeBudget.isOriginal;

  TargetImageSize getTargetSize(int width, int height) {
    if (!enableResize) {
      return TargetImageSize(width: width, height: height);
    }
    // ignore invalid size
    if (width <= 0 || height <= 0) {
      return TargetImageSize(width: width, height: height);
    }
    // ignore too wide or too tall image
    final imageRatio = width / height;
    if (!resizeExtremeRatios && (imageRatio > 2 || imageRatio < 0.5)) {
      return TargetImageSize(width: width, height: height);
    }
    final limit = maxDecodedPixel;
    if (width * height > limit) {
      final ratio = sqrt(limit / (width * height));
      return TargetImageSize(
        width: (width * ratio).round(),
        height: (height * ratio).round(),
      );
    }
    return TargetImageSize(width: width, height: height);
  }

  @override
  ImageStreamCompleter loadImage(T key, ImageDecoderCallback decode) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    return _CancellableImageStreamCompleter(
      codec: _loadBufferAsync(key, chunkEvents, decode),
      chunkEvents: chunkEvents.stream,
      scale: 1.0,
      informationCollector: () sync* {
        yield DiagnosticsProperty<ImageProvider>(
          'Image provider: $this \n Image key: $key',
          this,
          style: DiagnosticsTreeStyle.errorProperty,
        );
      },
    );
  }

  Future<ui.Codec> _loadBufferAsync(
    T key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    try {
      int retryTime = 1;

      bool stop = false;

      chunkEvents.onCancel = () {
        stop = true;
      };

      Uint8List? data;

      while (data == null && !stop) {
        try {
          data = await load(chunkEvents, () {
            if (stop) {
              throw const _ImageLoadingStopException();
            }
          });
        } on _ImageLoadingStopException {
          rethrow;
        } catch (e) {
          if (e.toString().contains("Invalid Status Code: 404")) {
            rethrow;
          }
          if (e.toString().contains("Invalid Status Code: 403")) {
            rethrow;
          }
          if (e.toString().contains("handshake")) {
            if (retryTime < 5) {
              retryTime = 5;
            }
          }
          retryTime <<= 1;
          if (retryTime > (1 << 3) || stop) {
            rethrow;
          }
          await Future.delayed(Duration(seconds: retryTime));
        }
      }

      if (stop) {
        throw const _ImageLoadingStopException();
      }

      if (data!.isEmpty) {
        throw Exception("Empty image data");
      }

      try {
        return await decodeImageBytes(
          data,
          decode: decode,
          getTargetSize: enableResize ? getTargetSize : null,
        );
      } catch (e) {
        await clearDiskCache();
        if (data.length < 2 * 1024) {
          try {
            var text = const Utf8Codec(
              allowMalformed: false,
            ).decoder.convert(data);
            throw Exception("Expected image data, but got text: $text");
          } catch (e) {
            // ignore
          }
        }
        rethrow;
      }
    } on _ImageLoadingStopException {
      rethrow;
    } catch (e, s) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      Log.error("Image Loading", e, s);
      rethrow;
    } finally {
      chunkEvents.close();
    }
  }

  Future<Uint8List> load(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
  );

  String get key;

  String get diskCacheKey => key;

  Future<void> clearDiskCache() => CacheManager().delete(diskCacheKey);

  @override
  bool operator ==(Object other) {
    return other is BaseImageProvider<T> && key == other.key;
  }

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() {
    return "$runtimeType($key)";
  }
}

class _ImageLoadingStopException implements Exception {
  const _ImageLoadingStopException();
}

Future<Uint8List> readImageProgress(
  Stream<ImageDownloadProgress> stream,
  StreamController<ImageChunkEvent>? chunkEvents,
  void Function()? checkStop,
) async {
  await for (var progress in stream) {
    checkStop?.call();
    if (chunkEvents != null) {
      chunkEvents.add(
        ImageChunkEvent(
          cumulativeBytesLoaded: progress.currentBytes,
          expectedTotalBytes: progress.totalBytes,
        ),
      );
    }
    if (progress.imageBytes != null) {
      return progress.imageBytes!;
    }
  }
  throw "Error: Empty response body.";
}

/// Removing or refreshing an image is an expected cancellation, not a decode
/// failure to report globally after the last listener has detached.
class _CancellableImageStreamCompleter extends MultiFrameImageStreamCompleter {
  _CancellableImageStreamCompleter({
    required super.codec,
    required super.scale,
    super.chunkEvents,
    super.informationCollector,
  });

  @override
  void reportError({
    DiagnosticsNode? context,
    required Object exception,
    StackTrace? stack,
    InformationCollector? informationCollector,
    bool silent = false,
  }) {
    if (exception is _ImageLoadingStopException) return;
    super.reportError(
      context: context,
      exception: exception,
      stack: stack,
      informationCollector: informationCollector,
      silent: silent,
    );
  }
}
