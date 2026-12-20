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

  /// Pages that were already JPEG XL, animated, or whose encoded result was
  /// not smaller than the original.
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

  /// Full-library sweep over 294 manga pages: effort 5 with decoding speed 2
  /// averaged 281 ms/page against 549 ms for effort 7 with speed 1, with the
  /// same total size (+0.01%) and faster decoding in the reader.
  static const int effort = 5;
  static const int decodingSpeed = 2;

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
    final worker = await _JxlEncodeWorker.start();
    Future<_DecodeOutcome>? pending;
    var pendingIndex = -1;
    try {
      for (var index = 0; index < pages.length; index++) {
        if (isCancelled?.call() == true) {
          cancelled = true;
          break;
        }
        final file = pages[index];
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
          final outcome = await (pendingIndex == index
              ? pending!
              : _decodeFileOutcome(file));
          pending = null;
          pendingIndex = -1;
          if (outcome.error != null) {
            Error.throwWithStackTrace(outcome.error!, outcome.stack!);
          }
          if (outcome.animated) {
            skipped++;
          } else {
            final nextIndex = index + 1;
            if (nextIndex < pages.length &&
                !pages[nextIndex].path.toLowerCase().endsWith('.jxl')) {
              pending = _decodeFileOutcome(pages[nextIndex]);
              pendingIndex = nextIndex;
            }
            final pixels = outcome.pixels!;
            final encoded = await worker.encode(
              pixels.rgba,
              pixels.width,
              pixels.height,
              distance: distance,
              effort: effort,
              decodingSpeed: decodingSpeed,
            );
            if (encoded.length >= before) {
              skipped++;
            } else {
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
            }
          }
        } catch (error) {
          failed++;
          errors.add('${file.name}: $error');
          await temporary.deleteIgnoreError();
        }
        completed++;
        onProgress?.call(completed, pages.length);
      }
    } finally {
      if (pending != null) {
        await pending;
      }
      await worker.close();
    }
    if (converted > 0) {
      final manager = LocalManager();
      await manager.refreshComic(comic);
      manager.invalidateMeasurements(comic);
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
      '${'Compressing to JPEG XL'.tl}: ${comic.title}',
      (task) async {
        final result = await transcodeComic(
          comic,
          isCancelled: () => task.cancelRequested,
          onProgress: (completed, total) {
            task.update(
              completed: completed,
              total: total,
              progressLabel: '$completed/$total',
            );
          },
        );
        for (final error in result.errors) {
          task.addError(error);
        }
        if (!result.cancelled && result.converted > 0) {
          final saved = result.savedBytes > 0 ? result.savedBytes : 0;
          task.update(
            message: 'Compressed @count pages, saved @size'.tlParams({
              'count': '${result.converted}',
              'size': bytesToReadableString(saved),
            }),
          );
        }
        return result;
      },
      cancellable: true,
    );
  }

  /// Runs a batch compression in one background task, one comic at a time.
  static Future<JxlTranscodeResult?> transcodeComicsInBackground(
    List<LocalComic> comics,
  ) {
    if (!supported || comics.isEmpty) return Future.value(null);
    if (comics.length == 1) return transcodeInBackground(comics.single);
    final selected = List<LocalComic>.of(comics);
    return BackgroundTasks.instance.run<JxlTranscodeResult>(
      _batchTaskKey(selected),
      'Compressing to JPEG XL'.tl,
      (task) async {
        var converted = 0;
        var skipped = 0;
        var failed = 0;
        var originalBytes = 0;
        var compressedBytes = 0;
        var cancelled = false;
        final errors = <String>[];
        for (final comic in selected) {
          if (task.cancelRequested) {
            cancelled = true;
            break;
          }
          task.update(message: comic.title);
          final result = await transcodeComic(
            comic,
            isCancelled: () => task.cancelRequested,
            onProgress: (completed, total) {
              task.update(
                completed: completed,
                total: total,
                progressLabel: '$completed/$total',
              );
            },
          );
          converted += result.converted;
          skipped += result.skipped;
          failed += result.failed;
          originalBytes += result.originalBytes;
          compressedBytes += result.compressedBytes;
          errors.addAll(result.errors);
          for (final error in result.errors) {
            task.addError(error);
          }
          if (result.cancelled) {
            cancelled = true;
            break;
          }
        }
        if (!cancelled && converted > 0) {
          final saved = originalBytes - compressedBytes;
          task.update(
            message: 'Compressed @count pages, saved @size'.tlParams({
              'count': '$converted',
              'size': bytesToReadableString(saved > 0 ? saved : 0),
            }),
          );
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
      },
      cancellable: true,
    );
  }

  static String _batchTaskKey(List<LocalComic> comics) {
    var hash = 0x811c9dc5;
    for (final comic in comics) {
      for (final unit in '${comic.comicType.value}:${comic.id}|'.codeUnits) {
        hash ^= unit;
        hash = (hash * 0x01000193) & 0x7fffffff;
      }
    }
    return 'jxl-transcode:batch:${comics.length}:${hash.toRadixString(16)}';
  }

  /// Starts an automatic pass after a download finishes when the user turned
  /// the setting on or requested it for that download.
  static Future<void> autoTranscode(LocalComic comic, {bool? enabled}) async {
    if (!supported || !(enabled ?? autoEnabled)) return;
    try {
      await transcodeInBackground(comic);
    } catch (error, stack) {
      Log.error('JXL Transcode', 'Automatic compression failed: $error', stack);
    }
  }

  static Future<_DecodedPixels?> _decodeFile(File file) async {
    final bytes = await file.readAsBytes();
    final codec = await decodeImageBytes(bytes);
    try {
      if (codec.frameCount > 1) return null;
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
}

Future<_DecodeOutcome> _decodeFileOutcome(File file) async {
  try {
    final decoded = await JxlTranscodeService._decodeFile(file);
    return decoded == null
        ? _DecodeOutcome.animated()
        : _DecodeOutcome.pixels(decoded);
  } on Object catch (error, stack) {
    return _DecodeOutcome.failure(error, stack);
  }
}

class _DecodeOutcome {
  _DecodeOutcome.pixels(_DecodedPixels this.pixels)
    : animated = false,
      error = null,
      stack = null;

  _DecodeOutcome.animated()
    : animated = true,
      pixels = null,
      error = null,
      stack = null;

  _DecodeOutcome.failure(Object this.error, StackTrace this.stack)
    : animated = false,
      pixels = null;

  final bool animated;
  final _DecodedPixels? pixels;
  final Object? error;
  final StackTrace? stack;
}

class _DecodedPixels {
  const _DecodedPixels(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}

class _JxlEncodeWorker {
  _JxlEncodeWorker._(this._commands);

  final SendPort _commands;
  bool _closed = false;

  static Future<_JxlEncodeWorker> start() async {
    final handshake = ReceivePort();
    try {
      await Isolate.spawn(
        _jxlEncodeWorkerMain,
        handshake.sendPort,
        debugName: 'JXL encoder',
      );
      final commands = await handshake.first as SendPort;
      return _JxlEncodeWorker._(commands);
    } finally {
      handshake.close();
    }
  }

  Future<Uint8List> encode(
    Uint8List rgba,
    int width,
    int height, {
    required double distance,
    required int effort,
    required int decodingSpeed,
  }) async {
    final reply = ReceivePort();
    try {
      _commands.send([
        'encode',
        TransferableTypedData.fromList([rgba]),
        width,
        height,
        reply.sendPort,
        distance,
        effort,
        decodingSpeed,
      ]);
      final response = await reply.first;
      if (response is List && response.length >= 2 && response[0] == null) {
        return (response[1] as TransferableTypedData)
            .materialize()
            .asUint8List();
      }
      throw StateError(
        response is List && response.isNotEmpty
            ? '${response[0]}'
            : 'JPEG XL encoder failed: $response',
      );
    } finally {
      reply.close();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _commands.send(['close']);
  }
}

void _jxlEncodeWorkerMain(SendPort setup) {
  final commands = ReceivePort();
  setup.send(commands.sendPort);
  commands.listen((message) {
    final request = message as List;
    final command = request[0] as String;
    if (command == 'close') {
      commands.close();
      releaseJxlResources();
      Isolate.exit();
    }
    if (command != 'encode') return;
    final reply = request[4] as SendPort;
    try {
      final rgba = (request[1] as TransferableTypedData)
          .materialize()
          .asUint8List();
      final width = request[2] as int;
      final height = request[3] as int;
      final session = openJxlEncoder(
        width: width,
        height: height,
        distance: request[5] as double,
        effort: request[6] as int,
        decodingSpeed: request[7] as int,
      );
      late Uint8List encoded;
      try {
        session.addFrame(rgba);
        encoded = session.finish();
      } finally {
        session.dispose();
      }
      reply.send([
        null,
        TransferableTypedData.fromList([encoded]),
      ]);
    } catch (error, stack) {
      reply.send(['$error', '$stack']);
    }
  });
}
