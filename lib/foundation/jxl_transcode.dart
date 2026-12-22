import 'dart:async';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:avif_native/avif_native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart';
import 'package:jxl_native/jxl_native.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/image_codec.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

/// A 10 second idle timeout dropped the encoder between slow page turns;
/// 60 seconds keeps it alive across normal reading.
const Duration _transcodeWorkerIdleTimeout = Duration(seconds: 60);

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
    String? resultError;
    StackTrace? resultStack;
    final errors = <String>[];
    final total = pages.length;
    onProgress?.call(0, total);

    final session = await _TranscodeWorkerConnection.instance.openSession([
      for (final page in pages) page.path,
    ]);
    SendPort? sessionCommands;
    Timer? cancelPoll;
    var cancelRequested = false;
    var cancelDelivered = false;
    void sendCancel() {
      cancelRequested = true;
      cancelPoll?.cancel();
      if (cancelDelivered) return;
      final commands = sessionCommands;
      if (commands == null) return;
      cancelDelivered = true;
      commands.send(['cancel']);
    }

    void pollCancellation() {
      if (isCancelled?.call() == true) sendCancel();
    }

    Future<void> approveNext() async {
      if (cancelRequested || isCancelled?.call() == true) {
        sendCancel();
        return;
      }
      final busy = _isUiBusy();
      if (busy) {
        await Future<void>.delayed(const Duration(milliseconds: 24));
        if (cancelRequested || isCancelled?.call() == true) {
          sendCancel();
          return;
        }
      }
      if (cancelRequested) return;
      sessionCommands?.send(['resume', busy]);
    }

    try {
      if (isCancelled != null) {
        cancelPoll = Timer.periodic(
          const Duration(milliseconds: 10),
          (_) => pollCancellation(),
        );
        pollCancellation();
      }
      await for (final raw in session.events) {
        final event = raw as List;
        switch (event[0]) {
          case 'ready':
            sessionCommands = event[1] as SendPort;
            if (cancelRequested || isCancelled?.call() == true) {
              sendCancel();
            } else {
              sessionCommands.send(['resume', _isUiBusy()]);
            }
          case 'decodeRequest':
            final requestId = event[1] as int;
            final bytes = (event[2] as TransferableTypedData)
                .materialize()
                .asUint8List();
            List<dynamic> reply;
            try {
              final decoded = await _decodeWithEngine(bytes);
              if (decoded == null) {
                reply = [
                  'decodeReply',
                  requestId,
                  null,
                  null,
                  true,
                  0,
                  0,
                  null,
                ];
              } else {
                reply = [
                  'decodeReply',
                  requestId,
                  null,
                  null,
                  false,
                  decoded.width,
                  decoded.height,
                  TransferableTypedData.fromList([decoded.rgba]),
                ];
              }
            } catch (error, stack) {
              reply = [
                'decodeReply',
                requestId,
                '$error',
                '$stack',
                false,
                0,
                0,
                null,
              ];
            }
            sessionCommands?.send(reply);
          case 'converted':
            converted++;
            originalBytes += event[1] as int;
            compressedBytes += event[2] as int;
            completed++;
            onProgress?.call(completed, total);
            if (completed < total) await approveNext();
          case 'skipped':
            skipped++;
            completed++;
            onProgress?.call(completed, total);
            if (completed < total) await approveNext();
          case 'failed':
            failed++;
            errors.add(event[1] as String);
            completed++;
            onProgress?.call(completed, total);
            if (completed < total) await approveNext();
          case 'done':
            cancelled = event[1] as bool;
          case 'sessionError':
            resultError = event[1] as String;
            resultStack = StackTrace.fromString(event[2] as String? ?? '');
          default:
            break;
        }
        if (event[0] == 'done' || event[0] == 'sessionError') break;
      }
    } finally {
      cancelPoll?.cancel();
      await session.close();
    }
    if (resultError != null) {
      Error.throwWithStackTrace(StateError(resultError), resultStack!);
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

  /// Stops the shared transcode worker isolate; later calls restart it.
  static Future<void> shutdownWorker() =>
      _TranscodeWorkerConnection.instance.shutdown();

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
}

bool _isUiBusy() {
  try {
    final binding = SchedulerBinding.instance;
    return binding.hasScheduledFrame ||
        binding.schedulerPhase != SchedulerPhase.idle;
  } catch (_) {
    // ignore: empty_catches
  }
  return false;
}

Future<_DecodedPixels?> _decodeWithEngine(Uint8List bytes) async {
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

class _DecodedPixels {
  const _DecodedPixels(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}

class _WorkerDecodeFailure implements Exception {
  const _WorkerDecodeFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

class _TranscodeSession {
  _TranscodeSession._(this._connection)
    : id = _connection._nextSessionId++,
      events = ReceivePort();

  final _TranscodeWorkerConnection _connection;
  final int id;
  final ReceivePort events;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _connection._sessions.remove(this);
    events.close();
  }
}

class _TranscodeWorkerConnection {
  _TranscodeWorkerConnection._();
  static final _TranscodeWorkerConnection instance =
      _TranscodeWorkerConnection._();

  SendPort? _commands;
  ReceivePort? _port;
  Future<SendPort>? _starting;
  int _nextSessionId = 0;
  final Set<_TranscodeSession> _sessions = {};

  Future<SendPort> _ensureStarted() {
    final existing = _commands;
    if (existing != null) return Future.value(existing);
    final starting = _starting;
    if (starting != null) return starting;
    final future = _spawn();
    _starting = future;
    return future;
  }

  Future<SendPort> _spawn() async {
    final port = ReceivePort();
    final ready = Completer<SendPort>();
    _port = port;
    port.listen((message) {
      if (message is SendPort) {
        _commands = message;
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is List && message.isNotEmpty && message[0] == 'idle') {
        if (_sessions.isEmpty && identical(_port, port)) {
          final commands = _commands;
          _commands = null;
          _starting = null;
          _port = null;
          port.close();
          commands?.send('exit');
        }
        return;
      }
      if (!identical(_port, port)) return;
      final error = message is List && message.isNotEmpty
          ? '${message[0]}'
          : 'JXL transcode worker stopped';
      final stack = message is List && message.length > 1
          ? '${message[1]}'
          : '';
      _commands = null;
      _starting = null;
      _port = null;
      port.close();
      if (!ready.isCompleted) ready.completeError(StateError(error));
      final sessions = _sessions.toList();
      _sessions.clear();
      for (final session in sessions) {
        session.events.sendPort.send(['sessionError', error, stack]);
      }
    });
    try {
      await Isolate.spawn(
        _transcodeWorkerMain,
        port.sendPort,
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'JXL transcode',
      );
      final commands = await ready.future;
      _starting = null;
      return commands;
    } catch (_) {
      _starting = null;
      if (identical(_port, port)) _port = null;
      port.close();
      rethrow;
    }
  }

  Future<_TranscodeSession> openSession(List<String> paths) async {
    final commands = await _ensureStarted();
    final session = _TranscodeSession._(this);
    _sessions.add(session);
    commands.send(['transcode', session.id, session.events.sendPort, paths]);
    return session;
  }

  Future<void> shutdown() async {
    final commands = _commands;
    final port = _port;
    _commands = null;
    _starting = null;
    _port = null;
    final sessions = _sessions.toList();
    _sessions.clear();
    for (final session in sessions) {
      session.events.sendPort.send([
        'sessionError',
        'JXL transcode worker stopped',
        '',
      ]);
    }
    port?.close();
    commands?.send('exit');
  }
}

Future<_DecodedPixels?> _decodePageInWorker(
  Uint8List bytes,
  Future<_DecodedPixels?> Function(Uint8List bytes) requestEngineDecode,
) async {
  final type = detectFileType(bytes);
  if (type.mime == 'image/png') {
    final decoded = decodePngPixels(bytes);
    if (decoded != null) {
      return _DecodedPixels(decoded.width, decoded.height, decoded.rgba);
    }
  } else if (type.mime == 'image/jxl') {
    final image = decodeJxl(bytes);
    return _DecodedPixels(image.width, image.height, image.rgba);
  } else if (type.mime == 'image/avif') {
    final decoder = AvifDecoder(bytes);
    try {
      if (decoder.frameCount > 1) return null;
      final frame = decoder.getNextFrameRaw();
      try {
        return _DecodedPixels(
          frame.width,
          frame.height,
          Uint8List.fromList(frame.rgba),
        );
      } finally {
        frame.dispose();
      }
    } finally {
      decoder.dispose();
    }
  }
  return requestEngineDecode(bytes);
}

void _transcodeWorkerMain(SendPort parent) {
  final commands = ReceivePort();
  parent.send(commands.sendPort);
  Timer? idle;
  var activeSessions = 0;
  var sessionTail = Future<void>.value();
  final runner = _TranscodeRunner();

  void scheduleIdle() {
    idle?.cancel();
    idle = Timer(_transcodeWorkerIdleTimeout, () {
      if (activeSessions == 0) parent.send(['idle']);
    });
  }

  commands.listen((message) {
    if (message == 'exit') {
      idle?.cancel();
      commands.close();
      releaseJxlResources();
      Isolate.exit();
    }
    final request = message as List;
    if (request[0] != 'transcode') return;
    final events = request[2] as SendPort;
    final paths = (request[3] as List).cast<String>();
    idle?.cancel();
    activeSessions++;
    final next = sessionTail.then(
      (_) => _runTranscodeSession(events, paths, runner),
    );
    sessionTail = next.then<void>(
      (_) {
        activeSessions--;
        if (activeSessions == 0) scheduleIdle();
      },
      onError: (Object _, StackTrace _) {
        activeSessions--;
        if (activeSessions == 0) scheduleIdle();
      },
    );
  });
}

Future<void> _runTranscodeSession(
  SendPort events,
  List<String> paths,
  _TranscodeRunner runner,
) async {
  final commands = ReceivePort();
  events.send(['ready', commands.sendPort]);
  var cancelled = false;
  var busy = false;
  var resumeReady = false;
  Completer<void>? resumeWaiter;
  final decodeWaiters = <int, Completer<List<dynamic>>>{};
  var nextDecodeRequest = 0;

  void signalResume() {
    final waiter = resumeWaiter;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
      resumeWaiter = null;
    } else {
      resumeReady = true;
    }
  }

  final subscription = commands.listen((message) {
    final event = message as List;
    switch (event[0]) {
      case 'cancel':
        cancelled = true;
        signalResume();
      case 'resume':
        busy = event.length > 1 && event[1] == true;
        signalResume();
      case 'decodeReply':
        decodeWaiters.remove(event[1] as int)?.complete(event);
    }
  });

  Future<void> waitResume() {
    if (resumeReady) {
      resumeReady = false;
      return Future.value();
    }
    final waiter = Completer<void>();
    resumeWaiter = waiter;
    return waiter.future;
  }

  Future<_DecodedPixels?> requestEngineDecode(Uint8List bytes) async {
    final requestId = nextDecodeRequest++;
    final waiter = Completer<List<dynamic>>();
    decodeWaiters[requestId] = waiter;
    events.send([
      'decodeRequest',
      requestId,
      TransferableTypedData.fromList([bytes]),
    ]);
    final reply = await waiter.future;
    final error = reply[2];
    if (error != null) {
      throw _WorkerDecodeFailure('$error');
    }
    if (reply[4] == true) return null;
    final rgba = (reply[7] as TransferableTypedData)
        .materialize()
        .asUint8List();
    return _DecodedPixels(reply[5] as int, reply[6] as int, rgba);
  }

  var cancelledOut = false;
  try {
    await waitResume();
    for (var index = 0; index < paths.length; index++) {
      if (cancelled) {
        cancelledOut = true;
        break;
      }
      final path = paths[index];
      final isLast = index == paths.length - 1;
      if (path.toLowerCase().endsWith('.jxl')) {
        events.send(['skipped']);
        if (!isLast) await waitResume();
        continue;
      }
      final file = File(path);
      final target = File(
        FilePath.join(file.parent.path, '${file.basenameWithoutExt}.jxl'),
      );
      final temporary = File('${target.path}.part');
      try {
        if (await target.exists()) {
          throw StateError('${target.name} already exists');
        }
        final before = await file.length();
        final bytes = await file.readAsBytes();
        final decoded = await _decodePageInWorker(bytes, requestEngineDecode);
        if (decoded == null) {
          events.send(['skipped']);
          if (!isLast) await waitResume();
          continue;
        }
        final encoded = runner.encode(
          decoded.rgba,
          decoded.width,
          decoded.height,
          busy: busy,
        );
        await Future<void>.delayed(Duration.zero);
        if (encoded.length >= before) {
          events.send(['skipped']);
          if (!isLast) await waitResume();
          continue;
        }
        if (cancelled) {
          cancelledOut = true;
          break;
        }
        await temporary.writeAsBytes(encoded, flush: true);
        await Future<void>.delayed(Duration.zero);
        if (cancelled) {
          await temporary.deleteIgnoreError();
          cancelledOut = true;
          break;
        }
        await temporary.rename(target.path);
        try {
          await file.delete();
        } catch (_) {
          await target.deleteIgnoreError();
          rethrow;
        }
        events.send(['converted', before, encoded.length]);
        if (!isLast) await waitResume();
      } catch (error) {
        events.send(['failed', '${file.name}: $error']);
        await temporary.deleteIgnoreError();
        if (!isLast) await waitResume();
      }
    }
    events.send(['done', cancelledOut]);
  } catch (error, stack) {
    events.send(['sessionError', '$error', '$stack']);
  } finally {
    final stopped = <dynamic>[
      'decodeReply',
      0,
      'worker stopped',
      '',
      false,
      0,
      0,
      null,
    ];
    for (final waiter in decodeWaiters.values) {
      if (!waiter.isCompleted) waiter.complete(stopped);
    }
    decodeWaiters.clear();
    await subscription.cancel();
    commands.close();
  }
}

class _TranscodeRunner {
  bool? _busy;

  Uint8List encode(
    Uint8List rgba,
    int width,
    int height, {
    required bool busy,
  }) {
    if (_busy != busy) {
      // libjxl keeps the first parallel runner created in an isolate, so the
      // encoder thread count only changes after releasing it; the worker has
      // no live decoder or encoder between pages.
      releaseJxlResources();
      _busy = busy;
    }
    return encodeJxl(
      rgba,
      width,
      height,
      distance: JxlTranscodeService.distance,
      effort: JxlTranscodeService.effort,
      decodingSpeed: JxlTranscodeService.decodingSpeed,
      threads: busy ? 1 : 0,
    );
  }
}

class _UnsupportedPngException implements Exception {}

class _PngDecoded {
  const _PngDecoded(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}

/// Decodes an 8-bit non-interlaced PNG to straight RGBA, or returns `null`
/// when the file should go through the platform decoder instead.
@visibleForTesting
({int width, int height, Uint8List rgba})? decodePngPixels(Uint8List bytes) {
  try {
    final decoded = _decodePngStraightRgba(bytes);
    return (width: decoded.width, height: decoded.height, rgba: decoded.rgba);
  } on Object {
    return null;
  }
}

const List<int> _pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];

bool _chunkIs(Uint8List bytes, int chunkOffset, String type) {
  for (var i = 0; i < 4; i++) {
    if (bytes[chunkOffset + 4 + i] != type.codeUnitAt(i)) return false;
  }
  return true;
}

_PngDecoded _decodePngStraightRgba(Uint8List bytes) {
  if (bytes.length < 8) throw _UnsupportedPngException();
  for (var i = 0; i < _pngSignature.length; i++) {
    if (bytes[i] != _pngSignature[i]) throw _UnsupportedPngException();
  }
  final view = ByteData.sublistView(bytes);
  var width = 0;
  var height = 0;
  var colorType = -1;
  Uint8List? palette;
  Uint8List? transparency;
  final idatChunks = <Uint8List>[];
  var sawHeader = false;
  var sawEnd = false;
  var offset = 8;
  while (offset + 12 <= bytes.length) {
    final length = view.getUint32(offset, Endian.big);
    final dataStart = offset + 8;
    final dataEnd = dataStart + length;
    if (dataEnd + 4 > bytes.length) {
      throw const FormatException('truncated PNG chunk');
    }
    if (_chunkIs(bytes, offset, 'IHDR')) {
      if (sawHeader || length != 13) {
        throw const FormatException('invalid IHDR');
      }
      width = view.getUint32(dataStart, Endian.big);
      height = view.getUint32(dataStart + 4, Endian.big);
      final bitDepth = bytes[dataStart + 8];
      colorType = bytes[dataStart + 9];
      final compression = bytes[dataStart + 10];
      final filter = bytes[dataStart + 11];
      final interlace = bytes[dataStart + 12];
      if (width == 0 || height == 0) {
        throw const FormatException('empty PNG');
      }
      if (bitDepth != 8 || compression != 0 || filter != 0 || interlace != 0) {
        throw _UnsupportedPngException();
      }
      if (colorType != 0 &&
          colorType != 2 &&
          colorType != 3 &&
          colorType != 4 &&
          colorType != 6) {
        throw _UnsupportedPngException();
      }
      sawHeader = true;
    } else if (!sawHeader) {
      throw const FormatException('PNG missing IHDR');
    } else if (_chunkIs(bytes, offset, 'PLTE')) {
      final data = Uint8List.sublistView(bytes, dataStart, dataEnd);
      if (data.length % 3 != 0) throw const FormatException('invalid PLTE');
      palette = data;
    } else if (_chunkIs(bytes, offset, 'tRNS')) {
      transparency = Uint8List.sublistView(bytes, dataStart, dataEnd);
    } else if (_chunkIs(bytes, offset, 'IDAT')) {
      idatChunks.add(Uint8List.sublistView(bytes, dataStart, dataEnd));
    } else if (_chunkIs(bytes, offset, 'acTL')) {
      throw _UnsupportedPngException();
    } else if (_chunkIs(bytes, offset, 'IEND')) {
      sawEnd = true;
      break;
    } else {
      final first = bytes[offset + 4];
      if (first >= 65 && first <= 90) throw _UnsupportedPngException();
    }
    offset = dataEnd + 4;
  }
  if (!sawHeader || !sawEnd || idatChunks.isEmpty) {
    throw const FormatException('PNG missing image data');
  }
  if ((colorType == 4 || colorType == 6) && transparency != null) {
    throw _UnsupportedPngException();
  }
  final channels = switch (colorType) {
    0 => 1,
    2 => 3,
    3 => 1,
    4 => 2,
    6 => 4,
    _ => throw _UnsupportedPngException(),
  };
  final stride = width * channels;
  var idatLength = 0;
  for (final chunk in idatChunks) {
    idatLength += chunk.length;
  }
  final idat = Uint8List(idatLength);
  var idatOffset = 0;
  for (final chunk in idatChunks) {
    idat.setRange(idatOffset, idatOffset + chunk.length, chunk);
    idatOffset += chunk.length;
  }
  final inflatedList = ZLibDecoder().convert(idat);
  final inflated = inflatedList is Uint8List
      ? inflatedList
      : Uint8List.fromList(inflatedList);
  if (inflated.length < height * (stride + 1)) {
    throw const FormatException('truncated PNG pixels');
  }
  if (colorType == 6) {
    final rgba = Uint8List(width * height * 4);
    _unfilterPngScanlines(inflated, stride, height, channels, rgba);
    return _PngDecoded(width, height, rgba);
  }
  final packed = Uint8List(height * stride);
  _unfilterPngScanlines(inflated, stride, height, channels, packed);
  final rgba = Uint8List(width * height * 4);
  if (colorType == 0) {
    int? transparentGray;
    if (transparency != null && transparency.length >= 2) {
      transparentGray = (transparency[0] << 8) | transparency[1];
    }
    for (var i = 0, p = 0; i < width * height; i++, p += 4) {
      final gray = packed[i];
      rgba[p] = gray;
      rgba[p + 1] = gray;
      rgba[p + 2] = gray;
      rgba[p + 3] = transparentGray == gray ? 0 : 255;
    }
  } else if (colorType == 2) {
    var transparent = false;
    var tr = 0;
    var tg = 0;
    var tb = 0;
    if (transparency != null && transparency.length >= 6) {
      tr = (transparency[0] << 8) | transparency[1];
      tg = (transparency[2] << 8) | transparency[3];
      tb = (transparency[4] << 8) | transparency[5];
      transparent = true;
    }
    for (var i = 0, p = 0; i < width * height; i++, p += 4) {
      final source = i * 3;
      final r = packed[source];
      final g = packed[source + 1];
      final b = packed[source + 2];
      rgba[p] = r;
      rgba[p + 1] = g;
      rgba[p + 2] = b;
      rgba[p + 3] = transparent && r == tr && g == tg && b == tb ? 0 : 255;
    }
  } else if (colorType == 3) {
    if (palette == null) throw const FormatException('PNG palette missing');
    for (var i = 0, p = 0; i < width * height; i++, p += 4) {
      final index = packed[i];
      final paletteOffset = index * 3;
      if (paletteOffset + 2 >= palette.length) {
        throw const FormatException('PNG palette index out of range');
      }
      rgba[p] = palette[paletteOffset];
      rgba[p + 1] = palette[paletteOffset + 1];
      rgba[p + 2] = palette[paletteOffset + 2];
      rgba[p + 3] = transparency != null && index < transparency.length
          ? transparency[index]
          : 255;
    }
  } else {
    for (var i = 0, p = 0; i < width * height; i++, p += 4) {
      final source = i * 2;
      final gray = packed[source];
      rgba[p] = gray;
      rgba[p + 1] = gray;
      rgba[p + 2] = gray;
      rgba[p + 3] = packed[source + 1];
    }
  }
  return _PngDecoded(width, height, rgba);
}

void _unfilterPngScanlines(
  Uint8List inflated,
  int stride,
  int height,
  int bpp,
  Uint8List output,
) {
  for (var y = 0; y < height; y++) {
    final source = y * (stride + 1);
    final filter = inflated[source];
    final row = y * stride;
    final prev = row - stride;
    switch (filter) {
      case 0:
        output.setRange(row, row + stride, inflated, source + 1);
      case 1:
        for (var x = 0; x < stride; x++) {
          final left = x >= bpp ? output[row + x - bpp] : 0;
          output[row + x] = (inflated[source + 1 + x] + left) & 0xff;
        }
      case 2:
        for (var x = 0; x < stride; x++) {
          final up = y > 0 ? output[prev + x] : 0;
          output[row + x] = (inflated[source + 1 + x] + up) & 0xff;
        }
      case 3:
        for (var x = 0; x < stride; x++) {
          final left = x >= bpp ? output[row + x - bpp] : 0;
          final up = y > 0 ? output[prev + x] : 0;
          output[row + x] =
              (inflated[source + 1 + x] + ((left + up) >> 1)) & 0xff;
        }
      case 4:
        for (var x = 0; x < stride; x++) {
          final left = x >= bpp ? output[row + x - bpp] : 0;
          final up = y > 0 ? output[prev + x] : 0;
          final upLeft = y > 0 && x >= bpp ? output[prev + x - bpp] : 0;
          output[row + x] =
              (inflated[source + 1 + x] + _paeth(left, up, upLeft)) & 0xff;
        }
      default:
        throw const FormatException('invalid PNG filter');
    }
  }
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}
