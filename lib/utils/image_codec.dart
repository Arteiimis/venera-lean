import 'dart:async';
import 'dart:isolate';
import 'dart:io' show File, RandomAccessFile, ZLibEncoder;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:avif_native/avif_native.dart';
import 'package:flutter/painting.dart'
    show ImageDecoderCallback, PaintingBinding;
import 'package:jxl_native/jxl_native.dart';
import 'package:venera/utils/file_type.dart';

/// A 10 second idle timeout dropped the decoder between slow page turns;
/// 60 seconds keeps it alive across normal reading.
const Duration _codecWorkerIdleTimeout = Duration(seconds: 60);

/// Keep Flutter's normal codec/cache sizing for other formats. AVIF needs a
/// bundled decoder: Flutter's platform fallback is not available on all OSes.
Future<ui.Codec> decodeImageBytes(
  Uint8List bytes, {
  ImageDecoderCallback decode = ui.instantiateImageCodecWithSize,
  ui.TargetImageSizeCallback? getTargetSize,
}) async {
  final fileType = detectFileType(bytes);
  if (fileType.mime == 'image/jxl') {
    return _jxlCodec(bytes, decode, getTargetSize);
  }
  if (fileType.mime != 'image/avif') {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer, getTargetSize: getTargetSize);
  }

  // ResizeImage and other wrappers express their sizing through this callback.
  // Preserve it with a lossless PNG frame only for custom callbacks; ordinary
  // providers use raw pixels without a PNG encode/decode round trip.
  final customDecode = _usesCustomDecode(decode);
  final connection = _AvifWorkerConnection.instance;
  final handle = await connection.open(bytes, encodePng: customDecode);
  return _avifCodec(
    connection,
    handle,
    decode,
    getTargetSize,
    customDecode: customDecode,
  );
}

/// Decodes a local image file without materialising compressed bytes in the
/// UI isolate. Ordinary formats let the engine read the file directly; the
/// JXL/AVIF workers read the path on their own isolate.
Future<ui.Codec> decodeImageFile(
  String path, {
  ImageDecoderCallback decode = ui.instantiateImageCodecWithSize,
  ui.TargetImageSizeCallback? getTargetSize,
}) async {
  final extension = _fileExtension(path);
  final format = await _detectLocalFormat(path, extension);
  if (format == 'jxl') {
    final customDecode = _usesCustomDecode(decode);
    final result = await _JxlStillWorker.instance.decodeFile(
      path,
      encodePng: customDecode,
      getTargetSize: customDecode ? null : getTargetSize,
    );
    return _jxlFrameCodec(
      result.frame,
      customDecode,
      decode,
      result.target,
      getTargetSize,
    );
  }
  if (format == 'avif') {
    final customDecode = _usesCustomDecode(decode);
    final connection = _AvifWorkerConnection.instance;
    final handle = await connection.openFile(path, encodePng: customDecode);
    return _avifCodec(
      connection,
      handle,
      decode,
      getTargetSize,
      customDecode: customDecode,
    );
  }
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  return decode(buffer, getTargetSize: getTargetSize);
}

bool _usesCustomDecode(ImageDecoderCallback decode) =>
    decode != ui.instantiateImageCodecWithSize &&
    decode != PaintingBinding.instance.instantiateImageCodecWithSize;

/// Routes by the file header because a misnamed page still decides which
/// worker reads it; a small read avoids materialising ordinary pages.
Future<String> _detectLocalFormat(String path, String extension) async {
  RandomAccessFile? file;
  try {
    file = await File(path).open();
    final header = await file.read(4096);
    final mime = detectFileType(header).mime;
    if (mime == 'image/jxl') return 'jxl';
    if (mime == 'image/avif') return 'avif';
    if (mime == 'application/octet-stream') return extension;
    return 'engine';
  } catch (_) {
    return extension;
  } finally {
    await file?.close();
  }
}

String _fileExtension(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return '';
  final slash = path.lastIndexOf('/');
  final backslash = path.lastIndexOf(r'\');
  if (dot < slash || dot < backslash) return '';
  return path.substring(dot + 1).toLowerCase();
}

Future<ui.Codec> _avifCodec(
  _AvifWorkerConnection connection,
  _AvifHandle handle,
  ImageDecoderCallback decode,
  ui.TargetImageSizeCallback? getTargetSize, {
  required bool customDecode,
}) async {
  try {
    final target = customDecode
        ? null
        : getTargetSize?.call(handle.width, handle.height);
    Future<ui.Codec> frameCodec(_DecodedFrame frame) async {
      if (!customDecode) return _rawCodec(frame, target);
      final buffer = await ui.ImmutableBuffer.fromUint8List(frame.bytes);
      return decode(buffer, getTargetSize: getTargetSize);
    }

    if (handle.frameCount == 1) {
      final frame = await connection.next(handle, target: target);
      connection.close(handle.id);
      return await frameCodec(frame);
    }
    return _AnimatedAvifCodec(connection, handle, target, frameCodec);
  } catch (_) {
    connection.close(handle.id);
    rethrow;
  }
}

/// Stops the persistent decoder worker isolates started by [decodeImageBytes].
Future<void> shutdownImageCodecWorkers() async {
  await Future.wait([
    _JxlStillWorker.instance.shutdown(),
    _AvifWorkerConnection.instance.shutdown(),
  ]);
}

/// Decodes JPEG XL through a persistent worker isolate so the loaded library,
/// native bindings and libjxl thread pool survive between pages.
Future<ui.Codec> _jxlCodec(
  Uint8List bytes,
  ImageDecoderCallback decode,
  ui.TargetImageSizeCallback? getTargetSize,
) async {
  // ResizeImage and other wrappers replace the decoder callback, so the engine
  // has to receive a real image file rather than raw pixels.
  final customDecode = _usesCustomDecode(decode);
  final result = await _JxlStillWorker.instance.decode(
    bytes,
    encodePng: customDecode,
    getTargetSize: customDecode ? null : getTargetSize,
  );
  return _jxlFrameCodec(
    result.frame,
    customDecode,
    decode,
    result.target,
    getTargetSize,
  );
}

Future<ui.Codec> _jxlFrameCodec(
  _DecodedFrame frame,
  bool customDecode,
  ImageDecoderCallback decode,
  ui.TargetImageSize? target,
  ui.TargetImageSizeCallback? getTargetSize,
) async {
  if (!customDecode) {
    return _rawCodec(frame, target);
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(frame.bytes);
  return decode(buffer, getTargetSize: getTargetSize);
}

class _JxlWorkerResult {
  _JxlWorkerResult(this.frame, this.target);

  final _DecodedFrame frame;
  final ui.TargetImageSize? target;
}

class _JxlPending {
  _JxlPending(this.completer, this.getTargetSize);

  final Completer<_JxlWorkerResult> completer;
  final ui.TargetImageSizeCallback? getTargetSize;
  ui.TargetImageSize? target;
}

class _JxlStillWorker {
  _JxlStillWorker._();
  static final _JxlStillWorker instance = _JxlStillWorker._();

  SendPort? _commands;
  ReceivePort? _port;
  Future<SendPort>? _starting;
  int _nextId = 0;
  final Map<int, _JxlPending> _pending = {};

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
      if (message is! List || message.isEmpty) return;
      final type = message[0];
      if (type == 'idle') {
        if (_pending.isEmpty && identical(_port, port)) {
          final commands = _commands;
          _commands = null;
          _starting = null;
          _port = null;
          port.close();
          commands?.send('exit');
        }
        return;
      }
      if (type == 'info') {
        final id = message[1] as int;
        final pending = _pending[id];
        if (pending == null || pending.completer.isCompleted) return;
        final width = message[2] as int;
        final height = message[3] as int;
        try {
          final target = pending.getTargetSize?.call(width, height);
          pending.target = target;
          final targetWidth = target?.width;
          final targetHeight = target?.height;
          final commands = _commands;
          if (commands == null) {
            throw StateError('JXL worker is not running');
          }
          if (targetWidth != null &&
              targetHeight != null &&
              _canDownscale(width, height, targetWidth, targetHeight)) {
            commands.send(['go', id, targetWidth, targetHeight]);
          } else {
            commands.send(['go', id, 0, 0]);
          }
        } catch (error, stack) {
          _pending.remove(id);
          _commands?.send(['abort', id]);
          pending.completer.completeError(error, stack);
        }
        return;
      }
      if (type == 'result') {
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) return;
        final error = message[2];
        if (error != null) {
          pending.completer.completeError(
            JxlDecodeException(error as String),
            StackTrace.fromString(message[3] as String? ?? ''),
          );
          return;
        }
        final bytes = (message[4] as TransferableTypedData)
            .materialize()
            .asUint8List();
        pending.completer.complete(
          _JxlWorkerResult(
            _DecodedFrame.fromParts(
              bytes,
              message[5] as int,
              message[6] as int,
              Duration.zero,
            ),
            pending.target,
          ),
        );
      }
    });
    try {
      await Isolate.spawn(
        _jxlStillWorkerMain,
        port.sendPort,
        debugName: 'JXL decoder',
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

  Future<_JxlWorkerResult> decode(
    Uint8List bytes, {
    required bool encodePng,
    ui.TargetImageSizeCallback? getTargetSize,
  }) async {
    final commands = await _ensureStarted();
    final id = _nextId++;
    final completer = Completer<_JxlWorkerResult>();
    final negotiate = !encodePng && getTargetSize != null;
    _pending[id] = _JxlPending(completer, negotiate ? getTargetSize : null);
    commands.send([
      'decode',
      id,
      TransferableTypedData.fromList([bytes]),
      encodePng,
      negotiate,
    ]);
    return completer.future;
  }

  Future<_JxlWorkerResult> decodeFile(
    String path, {
    required bool encodePng,
    ui.TargetImageSizeCallback? getTargetSize,
  }) async {
    final commands = await _ensureStarted();
    final id = _nextId++;
    final completer = Completer<_JxlWorkerResult>();
    final negotiate = !encodePng && getTargetSize != null;
    _pending[id] = _JxlPending(completer, negotiate ? getTargetSize : null);
    commands.send(['decodeFile', id, path, encodePng, negotiate]);
    return completer.future;
  }

  Future<void> shutdown() async {
    final commands = _commands;
    final port = _port;
    _commands = null;
    _starting = null;
    _port = null;
    final error = StateError('image codec workers were stopped');
    final pending = _pending.values.toList();
    _pending.clear();
    for (final entry in pending) {
      if (!entry.completer.isCompleted) entry.completer.completeError(error);
    }
    port?.close();
    commands?.send('exit');
  }
}

void _jxlStillWorkerMain(SendPort parent) {
  final commands = ReceivePort();
  parent.send(commands.sendPort);
  Timer? idle;
  final pending = <int, ({JxlFrameDecoder decoder, bool encodePng})>{};

  void scheduleIdle() {
    idle?.cancel();
    idle = Timer(_codecWorkerIdleTimeout, () {
      if (pending.isEmpty) {
        parent.send(['idle']);
      } else {
        scheduleIdle();
      }
    });
  }

  void finish(
    int id,
    JxlFrameDecoder decoder,
    bool encodePng,
    int targetWidth,
    int targetHeight,
  ) {
    try {
      final frame = decoder.readFrame();
      if (frame == null) {
        throw JxlDecodeException('no frame in input');
      }
      final width = frame.width;
      final height = frame.height;
      final Uint8List pixels;
      final int outWidth;
      final int outHeight;
      if (encodePng) {
        pixels = _encodePng(frame.rgba, width, height);
        outWidth = width;
        outHeight = height;
      } else if (targetWidth > 0 &&
          targetHeight > 0 &&
          _canDownscale(width, height, targetWidth, targetHeight)) {
        pixels = _downscaleStraightRgba(
          frame.rgba,
          width,
          height,
          targetWidth,
          targetHeight,
          premultiply: decoder.hasAlpha,
        );
        outWidth = targetWidth;
        outHeight = targetHeight;
      } else {
        if (decoder.hasAlpha) _premultiply(frame.rgba);
        final transfer = TransferableTypedData.fromList([frame.rgba]);
        decoder.dispose();
        parent.send(['result', id, null, null, transfer, width, height]);
        return;
      }
      final transfer = TransferableTypedData.fromList([pixels]);
      decoder.dispose();
      parent.send(['result', id, null, null, transfer, outWidth, outHeight]);
    } catch (error, stack) {
      decoder.dispose();
      parent.send(['result', id, '$error', '$stack']);
    }
  }

  commands.listen((message) {
    if (message == 'exit') {
      idle?.cancel();
      for (final entry in pending.values) {
        entry.decoder.dispose();
      }
      pending.clear();
      commands.close();
      releaseJxlResources();
      Isolate.exit();
    }
    final request = message as List;
    final command = request[0] as String;
    idle?.cancel();
    if (command == 'decode' || command == 'decodeFile') {
      final id = request[1] as int;
      final bool encodePng = request[3] as bool;
      final bool negotiate = request[4] as bool;
      final JxlFrameDecoder decoder;
      try {
        final Uint8List bytes = command == 'decodeFile'
            ? File(request[2] as String).readAsBytesSync()
            : (request[2] as TransferableTypedData).materialize().asUint8List();
        decoder = openJxlFrameDecoder(bytes);
      } catch (error, stack) {
        parent.send(['result', id, '$error', '$stack']);
        scheduleIdle();
        return;
      }
      if (negotiate) {
        pending[id] = (decoder: decoder, encodePng: encodePng);
        parent.send(['info', id, decoder.width, decoder.height]);
      } else {
        finish(id, decoder, encodePng, 0, 0);
      }
    } else if (command == 'go') {
      final id = request[1] as int;
      final entry = pending.remove(id);
      if (entry != null) {
        finish(
          id,
          entry.decoder,
          entry.encodePng,
          request[2] as int,
          request[3] as int,
        );
      }
    } else if (command == 'abort') {
      pending.remove(request[1] as int)?.decoder.dispose();
    }
    scheduleIdle();
  });
  scheduleIdle();
}

/// Area-averaged downscale of straight RGBA pixels.
///
/// The result is premultiplied when [premultiply] is true, matching
/// `ui.PixelFormat.rgba8888`; straight inputs with alpha 255 are unaffected.
Uint8List _downscaleStraightRgba(
  Uint8List source,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight, {
  required bool premultiply,
}) {
  final xAxis = _AxisWeights(sourceWidth, targetWidth);
  final yAxis = _AxisWeights(sourceHeight, targetHeight);
  final dest = Uint8List(targetWidth * targetHeight * 4);
  final accum = Int64List(targetWidth * 4);
  final total = sourceWidth * sourceHeight;
  final rowStride = sourceWidth * 4;
  for (var dy = 0; dy < targetHeight; dy++) {
    accum.fillRange(0, accum.length, 0);
    final yStart = yAxis.starts[dy];
    final yCount = yAxis.counts[dy];
    final yOffset = yAxis.offsets[dy];
    for (var ky = 0; ky < yCount; ky++) {
      final sy = yStart + ky;
      final wy = yAxis.weights[yOffset + ky];
      final rowBase = sy * rowStride;
      for (var dx = 0; dx < targetWidth; dx++) {
        final xStart = xAxis.starts[dx];
        final xCount = xAxis.counts[dx];
        final xOffset = xAxis.offsets[dx];
        var r = 0;
        var g = 0;
        var b = 0;
        var a = 0;
        for (var kx = 0; kx < xCount; kx++) {
          final p = rowBase + (xStart + kx) * 4;
          final w = xAxis.weights[xOffset + kx] * wy;
          final alpha = source[p + 3];
          if (premultiply && alpha != 255) {
            r += ((source[p] * alpha + 127) ~/ 255) * w;
            g += ((source[p + 1] * alpha + 127) ~/ 255) * w;
            b += ((source[p + 2] * alpha + 127) ~/ 255) * w;
          } else {
            r += source[p] * w;
            g += source[p + 1] * w;
            b += source[p + 2] * w;
          }
          a += alpha * w;
        }
        final out = dx * 4;
        accum[out] += r;
        accum[out + 1] += g;
        accum[out + 2] += b;
        accum[out + 3] += a;
      }
    }
    final destBase = dy * targetWidth * 4;
    for (var i = 0; i < targetWidth * 4; i++) {
      dest[destBase + i] = (accum[i] + total ~/ 2) ~/ total;
    }
  }
  return dest;
}

class _AxisWeights {
  _AxisWeights(this.srcLength, this.dstLength)
    : starts = Int32List(dstLength),
      counts = Int32List(dstLength),
      offsets = Int32List(dstLength),
      weights = Int32List(srcLength + 2 * dstLength) {
    var offset = 0;
    for (var d = 0; d < dstLength; d++) {
      final spanStart = d * srcLength;
      final spanEnd = (d + 1) * srcLength;
      final start = spanStart ~/ dstLength;
      final end = (spanEnd + dstLength - 1) ~/ dstLength;
      starts[d] = start;
      offsets[d] = offset;
      for (var i = start; i < end; i++) {
        final left = i * dstLength;
        final right = (i + 1) * dstLength;
        final overlapStart = spanStart > left ? spanStart : left;
        final overlapEnd = spanEnd < right ? spanEnd : right;
        weights[offset++] = overlapEnd - overlapStart;
      }
      counts[d] = end - start;
    }
  }

  final int srcLength;
  final int dstLength;
  final Int32List starts;
  final Int32List counts;
  final Int32List offsets;
  final Int32List weights;
}

bool _canDownscale(int width, int height, int targetWidth, int targetHeight) {
  return targetWidth > 0 &&
      targetHeight > 0 &&
      targetWidth <= width &&
      targetHeight <= height &&
      (targetWidth < width || targetHeight < height);
}

/// `ui.PixelFormat.rgba8888` is premultiplied, libjxl and libavif hand out
/// straight alpha.
void _premultiply(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 255) {
      for (var pixel = 0; pixel < rgba.length; pixel += 4) {
        final alpha = rgba[pixel + 3];
        if (alpha == 255) continue;
        for (var channel = 0; channel < 3; channel++) {
          rgba[pixel + channel] = (rgba[pixel + channel] * alpha + 127) ~/ 255;
        }
      }
      break;
    }
  }
}

Future<ui.Codec> _rawCodec(
  _DecodedFrame frame,
  ui.TargetImageSize? size,
) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(frame.bytes);
  ui.ImageDescriptor? descriptor;
  try {
    descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: frame.width,
      height: frame.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec(
      targetWidth: size?.width,
      targetHeight: size?.height,
    );
    try {
      // Raw descriptors must stay alive until the pixels have been consumed.
      final frame = await codec.getNextFrame();
      return _StillAvifCodec(frame.image);
    } finally {
      codec.dispose();
    }
  } finally {
    descriptor?.dispose();
    buffer.dispose();
  }
}

class _DecodedFrame {
  _DecodedFrame.fromParts(this.bytes, this.width, this.height, this.duration);

  final Uint8List bytes;
  final int width;
  final int height;
  final Duration duration;
}

class _AvifHandle {
  _AvifHandle(
    this.id,
    this.width,
    this.height,
    this.frameCount,
    this.repetitionCount,
  );

  final int id;
  final int width;
  final int height;
  final int frameCount;
  final int repetitionCount;
}

class _AvifWorkerConnection {
  _AvifWorkerConnection._();
  static final _AvifWorkerConnection instance = _AvifWorkerConnection._();

  SendPort? _commands;
  ReceivePort? _port;
  Future<SendPort>? _starting;
  int _nextRequest = 0;
  final Map<int, Completer<List<dynamic>?>> _pending = {};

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
      if (message is List && message.isNotEmpty) {
        final type = message[0];
        if (type == 'idle') {
          if (_pending.isEmpty && identical(_port, port)) {
            final commands = _commands;
            _commands = null;
            _starting = null;
            _port = null;
            port.close();
            commands?.send('exit');
          }
          return;
        }
        if (type == 'response') {
          final id = message[1] as int;
          final completer = _pending.remove(id);
          if (completer == null || completer.isCompleted) return;
          if (message[2] != null) {
            completer.completeError(
              FormatException('AVIF decoding failed: ${message[2]}'),
              StackTrace.fromString(message[3] as String? ?? ''),
            );
          } else {
            completer.complete(message[4] as List<dynamic>?);
          }
          return;
        }
      }
      if (!identical(_port, port)) return;
      final error = FormatException('AVIF decoding failed: $message');
      _commands = null;
      _starting = null;
      _port = null;
      port.close();
      if (!ready.isCompleted) ready.completeError(error);
      final pending = _pending.values.toList();
      _pending.clear();
      for (final completer in pending) {
        if (!completer.isCompleted) completer.completeError(error);
      }
    });
    try {
      await Isolate.spawn(
        _avifWorkerMain,
        port.sendPort,
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'AVIF decoder',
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

  Future<List<dynamic>?> _send(List<dynamic> request) async {
    final commands = await _ensureStarted();
    final id = _nextRequest++;
    final completer = Completer<List<dynamic>?>();
    _pending[id] = completer;
    commands.send([id, ...request]);
    return completer.future;
  }

  Future<_AvifHandle> open(Uint8List bytes, {required bool encodePng}) async {
    final payload = await _send([
      'open',
      TransferableTypedData.fromList([bytes]),
      encodePng,
    ]);
    return _AvifHandle(
      payload![0] as int,
      payload[1] as int,
      payload[2] as int,
      payload[3] as int,
      payload[4] as int,
    );
  }

  Future<_AvifHandle> openFile(String path, {required bool encodePng}) async {
    final payload = await _send(['openFile', path, encodePng]);
    return _AvifHandle(
      payload![0] as int,
      payload[1] as int,
      payload[2] as int,
      payload[3] as int,
      payload[4] as int,
    );
  }

  Future<_DecodedFrame> next(
    _AvifHandle handle, {
    ui.TargetImageSize? target,
  }) async {
    final payload = await _send([
      'next',
      handle.id,
      target?.width,
      target?.height,
    ]);
    final bytes = (payload![0] as TransferableTypedData)
        .materialize()
        .asUint8List();
    return _DecodedFrame.fromParts(
      bytes,
      payload[1] as int,
      payload[2] as int,
      Duration(microseconds: payload[3] as int),
    );
  }

  void close(int handleId) {
    final commands = _commands;
    if (commands == null) return;
    commands.send([_nextRequest++, 'close', handleId]);
  }

  Future<void> shutdown() async {
    final commands = _commands;
    final port = _port;
    _commands = null;
    _starting = null;
    _port = null;
    final error = StateError('image codec workers were stopped');
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    port?.close();
    commands?.send('exit');
  }
}

class _AvifDecoderSlot {
  _AvifDecoderSlot(this.decoder, this.encodePng);

  final AvifDecoder decoder;
  final bool encodePng;
  int index = 0;

  void dispose() {
    decoder.dispose();
  }
}

void _avifWorkerMain(SendPort parent) {
  final commands = ReceivePort();
  parent.send(commands.sendPort);
  final handles = <int, _AvifDecoderSlot>{};
  var nextHandle = 0;
  Timer? idle;

  void scheduleIdle() {
    idle?.cancel();
    idle = Timer(_codecWorkerIdleTimeout, () {
      if (handles.isEmpty) {
        parent.send(['idle']);
      } else {
        scheduleIdle();
      }
    });
  }

  commands.listen((message) {
    if (message == 'exit') {
      idle?.cancel();
      for (final slot in handles.values) {
        slot.dispose();
      }
      handles.clear();
      commands.close();
      Isolate.exit();
    }
    final request = message as List;
    final requestId = request[0] as int;
    final command = request[1] as String;
    idle?.cancel();
    try {
      if (command == 'open' || command == 'openFile') {
        final encodePng = request[3] as bool;
        final bytes = command == 'openFile'
            ? File(request[2] as String).readAsBytesSync()
            : (request[2] as TransferableTypedData).materialize().asUint8List();
        final decoder = AvifDecoder(bytes);
        final handle = nextHandle++;
        handles[handle] = _AvifDecoderSlot(decoder, encodePng);
        parent.send([
          'response',
          requestId,
          null,
          null,
          [
            handle,
            decoder.width,
            decoder.height,
            decoder.frameCount,
            decoder.repetitionCount < -1 ? 0 : decoder.repetitionCount,
          ],
        ]);
      } else if (command == 'next') {
        final handle = request[2] as int;
        final targetWidth = request[3] as int?;
        final targetHeight = request[4] as int?;
        final slot = handles[handle];
        if (slot == null) {
          throw StateError('AVIF decoder handle $handle is closed');
        }
        final decoder = slot.decoder;
        if (slot.index == decoder.frameCount) {
          decoder.reset();
          slot.index = 0;
        }
        final raw = decoder.getNextFrameRaw();
        slot.index++;
        try {
          final width = raw.width;
          final height = raw.height;
          final Uint8List pixels;
          final int outWidth;
          final int outHeight;
          if (slot.encodePng) {
            pixels = _encodePng(raw.rgba, width, height);
            outWidth = width;
            outHeight = height;
          } else if (targetWidth != null &&
              targetHeight != null &&
              _canDownscale(width, height, targetWidth, targetHeight)) {
            pixels = _downscaleStraightRgba(
              raw.rgba,
              width,
              height,
              targetWidth,
              targetHeight,
              premultiply: true,
            );
            outWidth = targetWidth;
            outHeight = targetHeight;
          } else {
            _premultiply(raw.rgba);
            pixels = raw.rgba;
            outWidth = width;
            outHeight = height;
          }
          final transfer = TransferableTypedData.fromList([pixels]);
          parent.send([
            'response',
            requestId,
            null,
            null,
            [transfer, outWidth, outHeight, raw.duration.inMicroseconds],
          ]);
        } finally {
          raw.dispose();
        }
      } else if (command == 'close') {
        handles.remove(request[2] as int)?.dispose();
      } else {
        throw FormatException('unknown AVIF worker command $command');
      }
    } catch (error, stack) {
      parent.send(['response', requestId, '$error', '$stack', null]);
    }
    scheduleIdle();
  });
  scheduleIdle();
}

class _AnimatedAvifCodec implements ui.Codec {
  _AnimatedAvifCodec(
    this._connection,
    this._handle,
    this._target,
    this._frameCodec,
  );
  final _AvifWorkerConnection _connection;
  final _AvifHandle _handle;
  final ui.TargetImageSize? _target;
  final Future<ui.Codec> Function(_DecodedFrame) _frameCodec;
  Future<void> _pending = Future.value();
  bool _disposed = false;

  @override
  int get frameCount => _handle.frameCount;
  @override
  int get repetitionCount => _handle.repetitionCount;

  @override
  Future<ui.FrameInfo> getNextFrame() {
    final result = _pending.then((_) => _next());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<ui.FrameInfo> _next() async {
    if (_disposed) throw StateError('AVIF codec has been disposed');
    try {
      final decoded = await _connection.next(_handle, target: _target);
      if (_disposed) throw StateError('AVIF codec has been disposed');
      final codec = await _frameCodec(decoded);
      try {
        final frame = await codec.getNextFrame();
        if (_disposed) {
          frame.image.dispose();
          throw StateError('AVIF codec has been disposed');
        }
        return _AvifFrameInfo(frame.image, decoded.duration);
      } finally {
        codec.dispose();
      }
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _connection.close(_handle.id);
  }
}

class _AvifFrameInfo implements ui.FrameInfo {
  _AvifFrameInfo(this.image, this.duration);
  @override
  final ui.Image image;
  @override
  final Duration duration;
}

// Simple lossless RGBA PNG for the ImageDecoderCallback contract. Runs in the
// decoder isolate; ordinary (unwrapped) image providers never use this path.
Uint8List _encodePng(Uint8List rgba, int width, int height) {
  final result = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final typeBytes = type.codeUnits;
    final length = ByteData(4)..setUint32(0, data.length);
    final crc = ByteData(4)..setUint32(0, getCrc32(data, getCrc32(typeBytes)));
    result
      ..add(length.buffer.asUint8List())
      ..add(typeBytes)
      ..add(data)
      ..add(crc.buffer.asUint8List());
  }

  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  chunk('IHDR', header.buffer.asUint8List());
  final stride = width * 4;
  final scanlines = Uint8List((stride + 1) * height);
  for (var y = 0; y < height; y++) {
    scanlines.setRange(
      y * (stride + 1) + 1,
      (y + 1) * (stride + 1),
      rgba,
      y * stride,
    );
  }
  chunk('IDAT', ZLibEncoder().convert(scanlines));
  chunk('IEND', const []);
  return result.takeBytes();
}

class _StillAvifCodec implements ui.Codec {
  _StillAvifCodec(this._image);
  ui.Image? _image;
  @override
  int get frameCount => 1;
  @override
  int get repetitionCount => 0;
  @override
  Future<ui.FrameInfo> getNextFrame() async {
    final image = _image;
    if (image == null) throw StateError('AVIF codec has been disposed');
    return _AvifFrameInfo(image.clone(), Duration.zero);
  }

  @override
  void dispose() {
    _image?.dispose();
    _image = null;
  }
}
