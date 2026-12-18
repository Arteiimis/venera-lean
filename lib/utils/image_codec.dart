import 'dart:async';
import 'dart:isolate';
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:avif_native/avif_native.dart';
import 'package:flutter/painting.dart'
    show ImageDecoderCallback, PaintingBinding;
import 'package:jxl_native/jxl_native.dart';
import 'package:venera/utils/file_type.dart';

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
  final customDecode =
      decode != ui.instantiateImageCodecWithSize &&
      decode != PaintingBinding.instance.instantiateImageCodecWithSize;
  final worker = await _AvifWorker.open(bytes, encodePng: customDecode);
  try {
    final target = customDecode
        ? null
        : getTargetSize?.call(worker.width, worker.height);
    Future<ui.Codec> frameCodec(_DecodedFrame frame) async {
      if (!customDecode) return _rawCodec(frame, target);
      final buffer = await ui.ImmutableBuffer.fromUint8List(frame.bytes);
      return decode(buffer, getTargetSize: getTargetSize);
    }

    if (worker.frameCount == 1) {
      // A still image must not retain a worker/isolate while in ImageCache.
      final frame = await worker.next();
      worker.dispose();
      return await frameCodec(frame);
    }
    return _AnimatedAvifCodec(worker, frameCodec);
  } catch (_) {
    worker.dispose();
    rethrow;
  }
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
  final customDecode =
      decode != ui.instantiateImageCodecWithSize &&
      decode != PaintingBinding.instance.instantiateImageCodecWithSize;
  final result = await _JxlStillWorker.instance.decode(
    bytes,
    encodePng: customDecode,
  );
  final frame = _DecodedFrame([result[0], result[1], result[2], 0]);
  return _jxlFrameCodec(frame, customDecode, decode, getTargetSize);
}

Future<ui.Codec> _jxlFrameCodec(
  _DecodedFrame frame,
  bool customDecode,
  ImageDecoderCallback decode,
  ui.TargetImageSizeCallback? getTargetSize,
) async {
  if (!customDecode) {
    return _rawCodec(frame, getTargetSize?.call(frame.width, frame.height));
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(frame.bytes);
  return decode(buffer, getTargetSize: getTargetSize);
}

class _JxlStillWorker {
  _JxlStillWorker._();
  static final _JxlStillWorker instance = _JxlStillWorker._();

  SendPort? _commands;
  ReceivePort? _port;
  Future<SendPort>? _starting;
  int _nextId = 0;
  final Map<int, Completer<List<dynamic>>> _pending = {};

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
      if (message[0] == 'idle') {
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
      final id = message[0] as int;
      final completer = _pending.remove(id);
      if (completer == null) return;
      if (message[1] != null) {
        completer.completeError(
          JxlDecodeException(message[1] as String),
          StackTrace.fromString(message[2] as String? ?? ''),
        );
      } else {
        completer.complete(message[2] as List<dynamic>);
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

  Future<List<dynamic>> decode(
    Uint8List bytes, {
    required bool encodePng,
  }) async {
    final commands = await _ensureStarted();
    final id = _nextId++;
    final completer = Completer<List<dynamic>>();
    _pending[id] = completer;
    commands.send([
      id,
      TransferableTypedData.fromList([bytes]),
      encodePng,
    ]);
    return completer.future;
  }
}

void _jxlStillWorkerMain(SendPort parent) {
  final commands = ReceivePort();
  parent.send(commands.sendPort);
  Timer? idle;
  void scheduleIdle() {
    idle?.cancel();
    idle = Timer(const Duration(seconds: 10), () => parent.send(['idle']));
  }

  commands.listen((message) {
    idle?.cancel();
    if (message == 'exit') {
      releaseJxlResources();
      commands.close();
      Isolate.exit();
    }
    final request = message as List;
    final id = request[0] as int;
    try {
      final bytes = (request[1] as TransferableTypedData)
          .materialize()
          .asUint8List();
      final encodePng = request[2] as bool;
      parent.send([id, null, _decodeJxlStill(bytes, encodePng)]);
    } catch (error, stack) {
      parent.send([id, '$error', '$stack']);
    }
    scheduleIdle();
  });
  scheduleIdle();
}

List<dynamic> _decodeJxlStill(Uint8List bytes, bool encodePng) {
  final decoder = openJxlFrameDecoder(bytes);
  try {
    final frame = decoder.nextFrame();
    if (frame == null) {
      throw JxlDecodeException('no frame in input');
    }
    var pixels = frame.rgba;
    if (encodePng) {
      pixels = _encodePng(pixels, frame.width, frame.height);
    } else if (decoder.hasAlpha) {
      pixels = _premultiply(pixels);
    }
    return [
      TransferableTypedData.fromList([pixels]),
      frame.width,
      frame.height,
    ];
  } finally {
    decoder.dispose();
  }
}

/// `ui.PixelFormat.rgba8888` is premultiplied, libjxl hands out straight alpha.
Uint8List _premultiply(Uint8List rgba) {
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
  return rgba;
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
  _DecodedFrame(List<dynamic> message)
    : bytes = (message[0] as TransferableTypedData).materialize().asUint8List(),
      width = message[1] as int,
      height = message[2] as int,
      duration = Duration(microseconds: message[3] as int);

  final Uint8List bytes;
  final int width;
  final int height;
  final Duration duration;
}

class _AvifWorker {
  _AvifWorker(List<dynamic> info)
    : commands = info[0] as SendPort,
      width = info[1] as int,
      height = info[2] as int,
      frameCount = info[3] as int,
      repetitionCount = info[4] as int;

  final SendPort commands;
  final int width;
  final int height;
  final int frameCount;
  final int repetitionCount;
  bool _disposed = false;

  static Future<_AvifWorker> open(
    Uint8List bytes, {
    required bool encodePng,
  }) async {
    final reply = ReceivePort();
    try {
      await Isolate.spawn(
        _decodeAvif,
        (TransferableTypedData.fromList([bytes]), reply.sendPort, encodePng),
        onError: reply.sendPort,
        debugName: 'AVIF decoder',
      );
      return _AvifWorker(_response(await reply.first));
    } finally {
      reply.close();
    }
  }

  static List<dynamic> _response(dynamic value) {
    if (value is! List || value.isEmpty || value.first is String) {
      throw FormatException('AVIF decoding failed: $value');
    }
    return value;
  }

  Future<_DecodedFrame> next() async {
    if (_disposed) throw StateError('AVIF codec has been disposed');
    final reply = ReceivePort();
    try {
      commands.send(('next', reply.sendPort));
      return _DecodedFrame(_response(await reply.first));
    } finally {
      reply.close();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    commands.send(('dispose', null));
  }
}

void _decodeAvif((TransferableTypedData, SendPort, bool) request) async {
  AvifDecoder? decoder;
  ReceivePort? commands;
  try {
    decoder = AvifDecoder(request.$1.materialize().asUint8List());
    commands = ReceivePort();
    request.$2.send([
      commands.sendPort,
      decoder.width,
      decoder.height,
      decoder.frameCount,
      decoder.repetitionCount < -1 ? 0 : decoder.repetitionCount,
    ]);
    var index = 0;
    await for (final message in commands) {
      final (command, reply) = message as (String, SendPort?);
      if (command == 'dispose') break;
      try {
        if (index == decoder.frameCount) {
          decoder.reset();
          index = 0;
        }
        final frame = decoder.getNextFrame();
        index++;
        final rgba = frame.rgba;
        for (var i = 0; !request.$3 && i < rgba.length; i += 4) {
          final alpha = rgba[i + 3];
          if (alpha == 255) continue;
          for (var channel = 0; channel < 3; channel++) {
            rgba[i + channel] = (rgba[i + channel] * alpha + 127) ~/ 255;
          }
        }
        reply!.send([
          TransferableTypedData.fromList([
            request.$3 ? _encodePng(rgba, frame.width, frame.height) : rgba,
          ]),
          frame.width,
          frame.height,
          frame.duration.inMicroseconds,
        ]);
        if (decoder.frameCount == 1) break;
      } catch (error, stack) {
        reply!.send([error.toString(), stack.toString()]);
        break;
      }
    }
  } catch (error, stack) {
    request.$2.send([error.toString(), stack.toString()]);
  } finally {
    decoder?.dispose();
    commands?.close();
  }
}

class _AnimatedAvifCodec implements ui.Codec {
  _AnimatedAvifCodec(this._worker, this._frameCodec);
  final _AvifWorker _worker;
  final Future<ui.Codec> Function(_DecodedFrame) _frameCodec;
  Future<void> _pending = Future.value();
  bool _disposed = false;

  @override
  int get frameCount => _worker.frameCount;
  @override
  int get repetitionCount => _worker.repetitionCount;

  @override
  Future<ui.FrameInfo> getNextFrame() {
    final result = _pending.then((_) => _next());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<ui.FrameInfo> _next() async {
    if (_disposed) throw StateError('AVIF codec has been disposed');
    try {
      final decoded = await _worker.next();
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
    _worker.dispose();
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
