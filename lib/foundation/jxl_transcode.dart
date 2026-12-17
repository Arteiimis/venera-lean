import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:jxl_native/jxl_native.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/utils/image_codec.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

/// What a transcode pass changed, for the summary toast and tests.
class JxlTranscodeResult {
  JxlTranscodeResult({
    this.converted = 0,
    this.skipped = 0,
    this.failed = 0,
    this.originalBytes = 0,
    this.compressedBytes = 0,
    this.cancelled = false,
    List<String>? errors,
  }) : errors = errors ?? const [];

  final int converted;

  /// Pages that were already JPEG XL and were left alone.
  final int skipped;

  final int failed;

  /// Bytes of the pages that were replaced, before and after.
  final int originalBytes;
  final int compressedBytes;

  final bool cancelled;

  /// One message per page that could not be replaced.
  final List<String> errors;

  int get savedBytes => originalBytes - compressedBytes;

  bool get changed => converted > 0;
}

/// Replaces a comic's pages with JPEG XL files at butteraugli distance 1.
///
/// The originals are deleted page by page once the encoded file is complete,
/// so a cancelled or failed run leaves both kinds of file on disk and the
/// reader lists them in order; the lossy originals cannot be recovered from
/// the result.
class JxlTranscodeService {
  JxlTranscodeService._();

  /// Shift-click bait: the settings key for automatic compression.
  static const String settingKey = 'autoCompressDownloads';

  static const double distance = 1.0;
  static const int effort = 7;

  /// Decoding speed 1 costs about one percent of size for a library that
  /// has to open pages quickly on a phone.
  static const int decodingSpeed = 1;

  static bool get supported => jxlSupported;

  static bool get autoEnabled => appdata.settings[settingKey] == true;

  /// Pages of [comic] in reading order, resolved through the same listing
  /// the reader uses so a chaptered comic is covered chapter by chapter.
  static Future<List<File>> pageFiles(LocalComic comic) async {
    final manager = LocalManager();
    final urls = <String>[];
    if (comic.hasChapters) {
      for (final id in comic.downloadedChapters) {
        urls.addAll(await manager.getImages(comic.id, comic.comicType, id));
      }
    } else {
      urls.addAll(await manager.getImages(comic.id, comic.comicType, 1));
    }
    return [for (final url in urls) File(url.replaceFirst('file://', ''))];
  }

  static Future<JxlTranscodeResult> transcodeComic(
    LocalComic comic, {
    bool Function()? isCancelled,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (!supported) {
      throw StateError(
        'libjxl is not available on this platform'
        '${jxlUnavailableReason == null ? '' : ': $jxlUnavailableReason'}',
      );
    }
    final pages = await pageFiles(comic);
    var converted = 0;
    var skipped = 0;
    var failed = 0;
    var originalBytes = 0;
    var compressedBytes = 0;
    var completed = 0;
    var cancelled = false;
    final errors = <String>[];
    onProgress?.call(0, pages.length);
    for (final file in pages) {
      if (isCancelled?.call() == true) {
        cancelled = true;
        break;
      }
      if (file.path.toLowerCase().endsWith('.jxl')) {
        skipped++;
        completed++;
        onProgress?.call(completed, pages.length);
        continue;
      }
      final target = File(
        FilePath.join(file.parent.path, '${file.basenameWithoutExt}.jxl'),
      );
      final temporary = File('${target.path}.part');
      try {
        if (await target.exists()) {
          throw StateError('${target.name} already exists');
        }
        final before = await file.length();
        final pixels = await _decodeFile(file);
        final encoded = await _encodePixels(pixels);
        await temporary.writeAsBytes(encoded, flush: true);
        if (isCancelled?.call() == true) {
          await temporary.deleteIgnoreError();
          cancelled = true;
          break;
        }
        await temporary.rename(target.path);
        try {
          await file.delete();
        } catch (_) {
          await target.deleteIgnoreError();
          rethrow;
        }
        converted++;
        originalBytes += before;
        compressedBytes += encoded.length;
      } catch (error) {
        failed++;
        errors.add('${file.name}: $error');
        await temporary.deleteIgnoreError();
      }
      completed++;
      onProgress?.call(completed, pages.length);
    }
    if (converted > 0) {
      await LocalManager().refreshComic(comic);
    }
    return JxlTranscodeResult(
      converted: converted,
      skipped: skipped,
      failed: failed,
      originalBytes: originalBytes,
      compressedBytes: compressedBytes,
      cancelled: cancelled,
      errors: errors,
    );
  }

  /// Runs [transcodeComic] as a background task that survives leaving the
  /// page and can be cancelled from the task center.
  static Future<JxlTranscodeResult?> transcodeInBackground(LocalComic comic) {
    if (!supported) return Future.value(null);
    return BackgroundTasks.instance.run<JxlTranscodeResult>(
      'jxl-transcode:${comic.comicType.value}:${comic.id}',
      'Compressing to JPEG XL'.tl,
      (task) async {
        final result = await transcodeComic(
          comic,
          isCancelled: () => task.cancelRequested,
          onProgress: (completed, total) {
            task.update(
              completed: completed,
              total: total,
              message: 'Compressing to JPEG XL (@done/@total)'.tlParams({
                'done': '$completed',
                'total': '$total',
              }),
            );
          },
        );
        for (final error in result.errors) {
          task.addError(error);
        }
        return result;
      },
      cancellable: true,
    );
  }

  /// Starts an automatic pass after a download finishes when the user turned
  /// the setting on. Failure is logged: the download itself already succeeded.
  static Future<void> autoTranscode(LocalComic comic) async {
    if (!supported || !autoEnabled) return;
    try {
      await transcodeInBackground(comic);
    } catch (error, stack) {
      Log.error('JXL Transcode', 'Automatic compression failed: $error', stack);
    }
  }

  static Future<_DecodedPixels> _decodeFile(File file) async {
    final bytes = await file.readAsBytes();
    final codec = await decodeImageBytes(bytes);
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (data == null) {
          throw StateError('decoder returned no pixels');
        }
        return _DecodedPixels(
          image.width,
          image.height,
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<Uint8List> _encodePixels(_DecodedPixels pixels) {
    final rgba = pixels.rgba;
    final width = pixels.width;
    final height = pixels.height;
    return Isolate.run(
      () => encodeJxl(
        rgba,
        width,
        height,
        distance: distance,
        effort: effort,
        decodingSpeed: decodingSpeed,
      ),
    );
  }
}

class _DecodedPixels {
  const _DecodedPixels(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}
