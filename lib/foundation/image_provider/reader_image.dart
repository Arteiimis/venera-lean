import 'dart:async' show Future;
import 'dart:math' show max;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/custom_image_processing_worker.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/image_codec.dart';
import 'package:venera/utils/image_extensions.dart';
import 'package:venera/utils/io.dart';
import 'base_image_provider.dart';
import 'reader_image.dart' as image_provider;
import 'package:venera/foundation/appdata.dart';

class ReaderImageProvider
    extends BaseImageProvider<image_provider.ReaderImageProvider> {
  const ReaderImageProvider(
    this.imageKey,
    this.sourceKey,
    this.cid,
    this.eid,
    this.page, {
    this.enableResize = false,
    this.maxDecodedPixels = BaseImageProvider.galleryReaderPixelBudget,
  });

  /// libjxl has no reduced-resolution decode and AVIF resizes in Dart, so
  /// ordinary pages stay full size up to this limit; extreme ratios and
  /// explicit smaller budgets still use the page budget.
  static const int workerReaderNativePixelLimit = 16 * 1024 * 1024;

  /// Skia decodes PNG/WebP/GIF at full size before rescaling on the CPU, so
  /// ordinary pages stay full size up to this limit; extreme ratios and
  /// explicit smaller budgets still use the page budget.
  static const int linearReaderNativePixelLimit = 24 * 1024 * 1024;

  /// Above 6/8, libjpeg's scaled decode is not consistently faster than a
  /// full decode, so JPEGs shrink by at least 25% when a budget is hit.
  static const int _jpegMaxDctNumerator = 6;

  final String imageKey;

  final String? sourceKey;

  final String cid;

  final String eid;

  final int page;

  @override
  final bool enableResize;

  /// Pixel budget shared by gallery and continuous pages; see
  /// [BaseImageProvider.galleryReaderPixelBudget].
  final int maxDecodedPixels;

  @override
  int get maxDecodedPixel => maxDecodedPixels;

  @override
  int get maxExtremeRatioPixelBudget => maxDecodedPixels;

  @override
  ui.TargetImageSize getTargetSize(int width, int height) {
    if (!enableResize || width <= 0 || height <= 0) {
      return ui.TargetImageSize(width: width, height: height);
    }
    final imageRatio = width / height;
    final extremeRatio = imageRatio > 2 || imageRatio < 0.5;
    final limit = extremeRatio
        ? (resizeExtremeRatios ? maxDecodedPixel : maxExtremeRatioPixelBudget)
        : maxDecodedPixel;
    final useNativeLimit =
        !extremeRatio &&
        maxDecodedPixels == BaseImageProvider.galleryReaderPixelBudget;
    switch (_imageExtension()) {
      case 'jxl':
      case 'avif':
        return fitTargetSize(
          width,
          height,
          useNativeLimit ? workerReaderNativePixelLimit : limit,
        );
      case 'png':
      case 'webp':
      case 'gif':
      case 'bmp':
        return fitTargetSize(
          width,
          height,
          useNativeLimit ? linearReaderNativePixelLimit : limit,
        );
      case 'jpg':
      case 'jpeg':
      case 'jpe':
        return _jpegTargetSize(width, height, limit);
      default:
        return fitTargetSize(width, height, limit);
    }
  }

  ui.TargetImageSize _jpegTargetSize(int width, int height, int limit) {
    if (width * height <= limit &&
        max(width, height) <= BaseImageProvider.maxDecodedEdge) {
      return ui.TargetImageSize(width: width, height: height);
    }
    // libjpeg rounds tiny edges across its 1/8 steps, so DCT targets would
    // not match the decoded dimensions and would pay a second rescale.
    if (width < 16 || height < 16) {
      return fitTargetSize(width, height, limit);
    }
    for (var numerator = _jpegMaxDctNumerator; numerator >= 1; numerator--) {
      final scaledWidth = (width * numerator + 7) ~/ 8;
      final scaledHeight = (height * numerator + 7) ~/ 8;
      if (scaledWidth <= 0 || scaledHeight <= 0) continue;
      if (scaledWidth * scaledHeight > limit) continue;
      if (max(scaledWidth, scaledHeight) > BaseImageProvider.maxDecodedEdge) {
        continue;
      }
      return ui.TargetImageSize(width: scaledWidth, height: scaledHeight);
    }
    return fitTargetSize(width, height, limit);
  }

  String _imageExtension() {
    var key = imageKey;
    if (!key.startsWith('file://')) {
      final query = key.indexOf('?');
      if (query >= 0) key = key.substring(0, query);
      final fragment = key.indexOf('#');
      if (fragment >= 0) key = key.substring(0, fragment);
    }
    final slash = key.lastIndexOf('/');
    final backslash = key.lastIndexOf(r'\');
    final dot = key.lastIndexOf('.');
    if (dot <= slash || dot <= backslash) return '';
    return key.substring(dot + 1).toLowerCase();
  }

  @override
  Future<ui.Codec?> decodeDirect(ImageDecoderCallback decode) async {
    if (!imageKey.startsWith('file://') ||
        appdata.settings['enableCustomImageProcessing'] == true) {
      return null;
    }
    final path = imageKey.substring('file://'.length);
    if (!imageExtensions.contains(_imageExtension())) return null;
    try {
      return await decodeImageFile(
        path,
        decode: decode,
        getTargetSize: enableResize ? getTargetSize : null,
      );
    } catch (_) {
      // Let the byte path retry when the header was ambiguous or the direct
      // decode failed, so observed errors keep their normal logging.
      return null;
    }
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    Uint8List? imageBytes;
    if (imageKey.startsWith('file://')) {
      var file = File(imageKey.substring('file://'.length));
      if (await file.exists()) {
        imageBytes = await file.readAsBytes();
      } else {
        throw "Error: File not found.";
      }
    } else {
      // Current pages jump ahead of prefetched downloads in the script queue.
      await for (var event in ImageDownloader.loadComicImage(
        imageKey,
        sourceKey,
        cid,
        eid,
        priority: 0,
      )) {
        checkStop();
        chunkEvents.add(
          ImageChunkEvent(
            cumulativeBytesLoaded: event.currentBytes,
            expectedTotalBytes: event.totalBytes,
          ),
        );
        if (event.imageBytes != null) {
          imageBytes = event.imageBytes;
          break;
        }
      }
    }
    if (imageBytes == null) {
      throw "Error: Empty response body.";
    }
    if (appdata.settings['enableCustomImageProcessing']) {
      final script =
          appdata.settings['customImageProcessing']?.toString() ?? '';
      final cancelToken = CustomProcessingCancelToken();
      final previousOnCancel = chunkEvents.onCancel;
      void handleCancel() {
        previousOnCancel?.call();
        cancelToken.cancel();
      }

      chunkEvents.onCancel = handleCancel;
      try {
        imageBytes = await CustomImageProcessingWorker.instance.process(
          imageBytes: imageBytes,
          script: script,
          cid: cid,
          eid: eid,
          page: page,
          sourceKey: sourceKey,
          cancelToken: cancelToken,
        );
      } catch (e, s) {
        Log.error('Custom Image Processing', 'Failed to process image: $e', s);
      } finally {
        if (chunkEvents.onCancel == handleCancel) {
          chunkEvents.onCancel = previousOnCancel;
        }
      }
    }
    checkStop();
    return imageBytes!;
  }

  @override
  Future<ReaderImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get diskCacheKey => "$imageKey@$sourceKey@$cid@$eid";

  @override
  String get key =>
      "$imageKey@$sourceKey@$cid@$eid@$page@$enableResize@$maxDecodedPixels";
}
