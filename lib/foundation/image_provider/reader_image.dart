import 'dart:async' show Future;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/custom_image_processing_worker.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/images.dart';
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
    this.maxDecodedPixels,
  });

  final String imageKey;

  final String? sourceKey;

  final String cid;

  final String eid;

  final int page;

  @override
  final bool enableResize;

  /// Gallery pages stay sharp under zoom with
  /// [BaseImageProvider.galleryReaderPixelBudget]; continuous pages keep the
  /// default page and extreme-ratio budgets.
  final int? maxDecodedPixels;

  @override
  int get maxDecodedPixel => maxDecodedPixels ?? super.maxDecodedPixel;

  @override
  int get maxExtremeRatioPixelBudget =>
      maxDecodedPixels ?? super.maxExtremeRatioPixelBudget;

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
      "$imageKey@$sourceKey@$cid@$eid@$page@$enableResize@${maxDecodedPixels ?? 0}";
}
