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

  /// Upper bound for either decoded edge. Android GPUs expose maximum texture
  /// sizes of 8192 or 16384; a narrow webtoon strip scaled uniformly to 8192
  /// would keep less than half of its readable width, so 16384 is used and the
  /// total pixel budget below is the primary limit. A 16384 edge costs up to
  /// 1024 MiB as RGBA if a square image ever reached it, which is why images
  /// with normal aspect ratios are still bounded by the pixel budgets.
  static const int maxDecodedEdge = 16384;

  /// Fallback budget for extreme aspect ratios when resizing is enabled but
  /// [resizeExtremeRatios] is off. A 1080x20000 strip would otherwise decode
  /// to ~82 MiB; 8 MiB keeps it near 670x12400 while a cover budget would
  /// shrink the width to a few hundred pixels.
  static const int maxExtremeRatioDecodedPixels = 8 * 1024 * 1024;

  /// Pixel budget shared by gallery and continuous reader pages. Gallery
  /// pages zoom up to 10x; continuous pages use the same limit because
  /// smaller budgets mostly triggered a full decode plus CPU/Dart rescale
  /// rather than a faster scaled decode. 12 MiB allows a 3000x4000 page
  /// untouched and keeps a 1080x20000 strip around 800x14900; RGBA is 48 MiB.
  static const int galleryReaderPixelBudget = 12 * 1024 * 1024;

  ImageDecodeBudget get decodeBudget => ImageDecodeBudget.original;

  /// Whether images are scaled down to [maxDecodedPixel] while decoding.
  bool get enableResize => !decodeBudget.isOriginal;

  /// Pixel budget for one decoded image; anything larger is scaled down while
  /// decoding. Providers that only ever render small override it.
  int get maxDecodedPixel =>
      decodeBudget.isOriginal ? maxImagePixel : decodeBudget.maxPixels;

  /// Extreme strips need a larger allowance than normal pages so readable
  /// width is not lost to the page budget.
  int get maxExtremeRatioPixelBudget => maxExtremeRatioDecodedPixels;

  /// Whether images with an extreme aspect ratio are scaled down by the budget
  /// as well. A cover is only ever shown as a small tile, so a banner- or
  /// strip-shaped cover must still respect the budget; reader pages instead
  /// use [maxExtremeRatioPixelBudget] to keep strips readable.
  bool get resizeExtremeRatios => !decodeBudget.isOriginal;

  TargetImageSize getTargetSize(int width, int height) {
    if (!enableResize) {
      return TargetImageSize(width: width, height: height);
    }
    // ignore invalid size
    if (width <= 0 || height <= 0) {
      return TargetImageSize(width: width, height: height);
    }
    final imageRatio = width / height;
    final extremeRatio = imageRatio > 2 || imageRatio < 0.5;
    final limit = extremeRatio
        ? (resizeExtremeRatios ? maxDecodedPixel : maxExtremeRatioPixelBudget)
        : maxDecodedPixel;
    return fitTargetSize(width, height, limit);
  }

  TargetImageSize fitTargetSize(int width, int height, int limit) {
    final pixels = _fitWithinPixels(width, height, limit);
    return _fitWithinEdge(pixels.width!, pixels.height!, maxDecodedEdge);
  }

  static TargetImageSize _fitWithinPixels(int width, int height, int limit) {
    final pixels = width * height;
    if (pixels <= limit) {
      return TargetImageSize(width: width, height: height);
    }
    final ratio = sqrt(limit / pixels);
    return TargetImageSize(
      width: max(1, (width * ratio).round()),
      height: max(1, (height * ratio).round()),
    );
  }

  static TargetImageSize _fitWithinEdge(int width, int height, int edge) {
    final longest = max(width, height);
    if (longest <= edge) {
      return TargetImageSize(width: width, height: height);
    }
    final ratio = edge / longest;
    return TargetImageSize(
      width: max(1, (width * ratio).round()),
      height: max(1, (height * ratio).round()),
    );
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

  /// Decodes a provider-specific source directly instead of materialising its
  /// compressed bytes through [load]. Returning null keeps the normal path.
  Future<ui.Codec?> decodeDirect(ImageDecoderCallback decode) async => null;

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

      ui.Codec? direct;
      try {
        direct = await decodeDirect(decode);
      } catch (_) {
        if (stop) throw const _ImageLoadingStopException();
        rethrow;
      }
      if (direct != null) {
        if (stop) {
          direct.dispose();
          throw const _ImageLoadingStopException();
        }
        return direct;
      }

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
