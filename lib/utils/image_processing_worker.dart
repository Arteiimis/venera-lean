import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:avif_native/avif_native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:jxl_native/jxl_native.dart';
import 'package:venera/foundation/jxl_transcode.dart' as transcode;
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/future_task_queue.dart';
import 'package:venera/utils/image.dart';

typedef ModifyImageWorkerEntry = void Function(SendPort bootstrapPort);

class ImageProcessingException implements Exception {
  const ImageProcessingException(this.message, [this.stack]);

  final String message;

  final String? stack;

  @override
  String toString() => message;
}

class ImageProcessingWorker {
  ImageProcessingWorker({
    ModifyImageWorkerEntry workerEntry = modifyImageWorkerMain,
    Future<String> Function()? initJsLoader,
    FutureTaskQueue? queue,
  }) : _workerEntry = workerEntry,
       _initJsLoader = initJsLoader ?? _loadInitJs,
       _queue = queue ?? FutureTaskQueue(maxConcurrent: 1);

  static final ImageProcessingWorker instance = ImageProcessingWorker();

  final ModifyImageWorkerEntry _workerEntry;

  final Future<String> Function() _initJsLoader;

  final FutureTaskQueue _queue;

  ReceivePort? _replyPort;
  ReceivePort? _errorPort;
  SendPort? _commands;
  Future<SendPort>? _starting;
  void Function(Object error, StackTrace stack)? _startupFail;
  final _pending = <int, _PendingModifyRequest>{};
  int _nextId = 0;
  bool _shutdown = false;

  @visibleForTesting
  int debugScriptCompiles = 0;

  @visibleForTesting
  int get pendingRequestCount => _pending.length;

  @visibleForTesting
  void debugResetCounters() {
    debugScriptCompiles = 0;
  }

  Future<Uint8List> process(
    Uint8List data,
    String script, {
    int priority = 0,
    bool Function()? isCancelled,
  }) {
    return _queue.run(
      () => _processNow(data, script, isCancelled),
      priority: priority,
      isCancelled: isCancelled,
    );
  }

  Future<Uint8List> _processNow(
    Uint8List data,
    String script,
    bool Function()? isCancelled,
  ) async {
    if (_shutdown || (isCancelled?.call() ?? false)) {
      throw const TaskCancelled();
    }
    final commands = await _ensureStarted();
    if (_shutdown || (isCancelled?.call() ?? false)) {
      throw const TaskCancelled();
    }
    final id = _nextId++;
    final completer = Completer<Uint8List>();
    final pending = _PendingModifyRequest(data, isCancelled, completer);
    _pending[id] = pending;
    try {
      commands.send([
        'decode',
        id,
        TransferableTypedData.fromList([data]),
        script,
      ]);
    } catch (e, s) {
      _pending.remove(id);
      completer.completeError(e, s);
    }
    return completer.future;
  }

  Future<SendPort> _ensureStarted() {
    if (_shutdown) {
      return Future.error(StateError('Image processing worker is stopped'));
    }
    final existing = _commands;
    if (existing != null) return Future.value(existing);
    return _starting ??= _start();
  }

  Future<SendPort> _start() async {
    final replyPort = ReceivePort();
    final errorPort = ReceivePort();
    _replyPort = replyPort;
    _errorPort = errorPort;
    final ready = Completer<SendPort>();
    final initialized = Completer<void>();
    void failStartup(Object error, StackTrace stack) {
      if (!ready.isCompleted) ready.completeError(error, stack);
      if (!initialized.isCompleted) initialized.completeError(error, stack);
    }

    _startupFail = failStartup;
    replyPort.listen((message) {
      _onReply(message, ready, initialized);
    });
    errorPort.listen((message) {
      final error = _workerCrashError(message);
      _startupFail?.call(error, StackTrace.current);
      _handleWorkerLost(error, StackTrace.current);
    });
    try {
      final initJs = await _initJsLoader();
      if (_shutdown) {
        throw StateError('Image processing worker is stopped');
      }
      final isolate = await Isolate.spawn(
        _workerEntry,
        replyPort.sendPort,
        onError: errorPort.sendPort,
        onExit: errorPort.sendPort,
        debugName: 'Image processing worker',
      );
      if (_shutdown) {
        isolate.kill(priority: Isolate.immediate);
        throw StateError('Image processing worker is stopped');
      }
      final commands = await ready.future;
      if (_shutdown) {
        throw StateError('Image processing worker is stopped');
      }
      _commands = commands;
      commands.send(['init', initJs]);
      await initialized.future;
      if (_shutdown) {
        throw StateError('Image processing worker is stopped');
      }
      _startupFail = null;
      _starting = null;
      return commands;
    } catch (e, s) {
      _startupFail = null;
      _starting = null;
      _handleWorkerLost(e, s);
      rethrow;
    }
  }

  Object _workerCrashError(Object? message) {
    if (message is List && message.isNotEmpty) {
      final detail = message.length > 1
          ? '${message[0]}\n${message[1]}'
          : '${message[0]}';
      return ImageProcessingException(
        'Image processing worker crashed: $detail',
      );
    }
    return const ImageProcessingException('Image processing worker exited');
  }

  void _handleWorkerLost(Object error, StackTrace stack) {
    final replyPort = _replyPort;
    final errorPort = _errorPort;
    _replyPort = null;
    _errorPort = null;
    _commands = null;
    _starting = null;
    _startupFail = null;
    replyPort?.close();
    errorPort?.close();
    final pending = _pending.values.toList();
    _pending.clear();
    for (final request in pending) {
      if (!request.completer.isCompleted) {
        request.completer.completeError(error, stack);
      }
    }
  }

  void _onReply(
    dynamic message,
    Completer<SendPort> ready,
    Completer<void> initialized,
  ) {
    if (message is SendPort) {
      if (!ready.isCompleted) ready.complete(message);
      return;
    }
    if (message is! List || message.isEmpty) return;
    final type = message[0];
    switch (type) {
      case 'initialized':
        if (!initialized.isCompleted) initialized.complete();
        break;
      case 'fatal':
        final error = ImageProcessingException(
          message.length > 1
              ? '${message[1]}'
              : 'Image processing worker failed',
          message.length > 2 ? (message[2] as String?) : null,
        );
        final stack = StackTrace.fromString(
          message.length > 2 ? '${message[2] ?? ''}' : '',
        );
        if (!ready.isCompleted) ready.completeError(error, stack);
        if (!initialized.isCompleted) initialized.completeError(error, stack);
        _startupFail?.call(error, stack);
        _handleWorkerLost(error, stack);
        break;
      case 'fallback':
        final id = message[1] as int;
        final pending = _pending[id];
        if (pending == null || pending.fallbackRequested) return;
        pending.fallbackRequested = true;
        unawaited(_decodeForFallback(id, pending));
        break;
      case 'result':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) return;
        if (message.length > 3 && message[3] == true) {
          debugScriptCompiles++;
        }
        final bytes = (message[2] as TransferableTypedData)
            .materialize()
            .asUint8List();
        pending.completer.complete(bytes);
        break;
      case 'unchanged':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) return;
        if (message.length > 2 && message[2] == true) {
          debugScriptCompiles++;
        }
        pending.completer.completeError(
          const ImageProcessingException(
            'modifyImage script did not evaluate to a function',
          ),
        );
        break;
      case 'error':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) return;
        final text = message.length > 2
            ? '${message[2]}'
            : 'Image processing failed';
        final stackText = message.length > 3 ? '${message[3] ?? ''}' : '';
        pending.completer.completeError(
          ImageProcessingException(text, stackText),
          StackTrace.fromString(stackText),
        );
        break;
    }
  }

  Future<void> _decodeForFallback(int id, _PendingModifyRequest pending) async {
    final commands = _commands;
    if (commands == null) return;
    if (pending.isCancelled?.call() ?? false) {
      commands.send(['abort', id]);
      _pending.remove(id);
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(const TaskCancelled());
      }
      return;
    }
    Image image;
    try {
      // dart:ui's image decoder registry only exists on the root isolate, so
      // non-PNG/JXL/AVIF or semi-transparent images decode here first.
      image = await Image.decodeImage(pending.data);
    } catch (e, s) {
      commands.send(['abort', id]);
      _pending.remove(id);
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(e, s);
      }
      return;
    }
    if (pending.isCancelled?.call() ?? false) {
      commands.send(['abort', id]);
      _pending.remove(id);
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(const TaskCancelled());
      }
      return;
    }
    try {
      final pixels = image.pixels;
      final bytes = Uint8List.view(
        pixels.buffer,
        pixels.offsetInBytes,
        pixels.lengthInBytes,
      );
      commands.send([
        'pixels',
        id,
        TransferableTypedData.fromList([bytes]),
        image.width,
        image.height,
      ]);
    } catch (e, s) {
      commands.send(['abort', id]);
      _pending.remove(id);
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(e, s);
      }
    }
  }

  Future<void> shutdown() async {
    if (_shutdown) return;
    _shutdown = true;
    final error = const TaskCancelled();
    final starting = _starting;
    _startupFail?.call(error, StackTrace.current);
    final commands = _commands;
    commands?.send(['exit']);
    _queue.dispose();
    _handleWorkerLost(error, StackTrace.current);
    try {
      await starting;
    } catch (_) {
      // ignore: empty_catches
    }
  }
}

Future<String> _loadInitJs() => rootBundle.loadString('assets/init.js');

class _PendingModifyRequest {
  _PendingModifyRequest(this.data, this.isCancelled, this.completer);

  final Uint8List data;
  final bool Function()? isCancelled;
  final Completer<Uint8List> completer;
  bool fallbackRequested = false;
}

class _CompiledModifyScript {
  _CompiledModifyScript.function(JSInvokable this.function)
    : errorMessage = null,
      errorStack = null;

  _CompiledModifyScript.error(this.errorMessage, this.errorStack)
    : function = null;

  final JSInvokable? function;
  final String? errorMessage;
  final String? errorStack;
}

void modifyImageWorkerMain(SendPort bootstrapPort) {
  final commands = ReceivePort();
  bootstrapPort.send(commands.sendPort);
  final pendingScripts = <int, String>{};
  final scripts = <String, _CompiledModifyScript>{};
  JsEngine? engine;

  void send(List<dynamic> message) => bootstrapPort.send(message);

  List<dynamic> processPixels(
    int id,
    int width,
    int height,
    Uint8List rgba,
    String script,
  ) {
    final js = engine;
    if (js == null) {
      return ['error', id, 'Image processing worker is not initialized', ''];
    }
    try {
      final expected = width * height * 4;
      if (width <= 0 || height <= 0 || rgba.length != expected) {
        throw ArgumentError('Invalid image size or RGBA buffer');
      }
      final lookup = _compileScript(js, scripts, script);
      final compiled = lookup.script;
      if (compiled.errorMessage != null) {
        return ['error', id, compiled.errorMessage, compiled.errorStack ?? ''];
      }
      final func = compiled.function;
      if (func == null) {
        return ['unchanged', id, lookup.compiledNow];
      }
      final pixels = _asUint32List(rgba, width * height);
      final image = Image(pixels, width, height);
      final key = js.setImage(image);
      final dynamic result = func.invoke([key]);
      final int? resultKey = result is int ? result : null;
      final newImage = resultKey == null ? null : js.images[resultKey];
      if (newImage == null) {
        throw StateError('modifyImage did not return an Image');
      }
      final encoded = newImage.encodePng();
      final bytes = Uint8List.fromList(encoded);
      return [
        'result',
        id,
        TransferableTypedData.fromList([bytes]),
        lookup.compiledNow,
      ];
    } catch (e, s) {
      return ['error', id, '$e', '$s'];
    } finally {
      js.images.clear();
    }
  }

  commands.listen((message) {
    if (message is! List || message.isEmpty) return;
    switch (message[0]) {
      case 'init':
        try {
          final initJs = message[1] as String;
          final js = JsEngine();
          js.runCode(initJs, '<init>');
          engine = js;
          send(['initialized']);
        } catch (e, s) {
          send(['fatal', '$e', '$s']);
        }
        break;
      case 'decode':
        final id = message[1] as int;
        final bytes = (message[2] as TransferableTypedData)
            .materialize()
            .asUint8List();
        final script = message[3] as String;
        pendingScripts[id] = script;
        ({int width, int height, Uint8List rgba})? decoded;
        try {
          decoded = _decodeImageInWorker(bytes);
        } catch (_) {
          decoded = null;
        }
        if (decoded == null || _hasNonOpaqueAlpha(decoded.rgba)) {
          send(['fallback', id]);
        } else {
          pendingScripts.remove(id);
          send(
            processPixels(
              id,
              decoded.width,
              decoded.height,
              decoded.rgba,
              script,
            ),
          );
        }
        break;
      case 'pixels':
        final id = message[1] as int;
        final rgba = (message[2] as TransferableTypedData)
            .materialize()
            .asUint8List();
        final width = message[3] as int;
        final height = message[4] as int;
        final script = pendingScripts.remove(id);
        if (script == null) {
          send(['error', id, 'Missing pending image script', '']);
        } else {
          send(processPixels(id, width, height, rgba, script));
        }
        break;
      case 'abort':
        pendingScripts.remove(message[1] as int);
        break;
      case 'exit':
        for (final script in scripts.values) {
          try {
            script.function?.free();
          } catch (_) {
            // ignore: empty_catches
          }
        }
        scripts.clear();
        pendingScripts.clear();
        try {
          engine?.dispose();
        } catch (_) {
          // ignore: empty_catches
        }
        engine = null;
        commands.close();
        Isolate.exit();
    }
  });
}

({_CompiledModifyScript script, bool compiledNow}) _compileScript(
  JsEngine engine,
  Map<String, _CompiledModifyScript> scripts,
  String script,
) {
  const maxCachedScripts = 64;
  final existing = scripts.remove(script);
  if (existing != null) {
    scripts[script] = existing;
    return (script: existing, compiledNow: false);
  }
  _CompiledModifyScript compiled;
  try {
    final value = engine.runCode('''((__Image) => {
$script
return (key) => {
  let image = new __Image(key);
  let result = modifyImage(image);
  return result.key;
};
})(Image)''', '<modifyImage>');
    if (value is JSInvokable) {
      compiled = _CompiledModifyScript.function(value);
    } else {
      compiled = _CompiledModifyScript.error(
        'modifyImage script did not evaluate to a function',
        '',
      );
    }
  } catch (e, s) {
    compiled = _CompiledModifyScript.error('$e', '$s');
  }
  scripts[script] = compiled;
  while (scripts.length > maxCachedScripts) {
    final oldestKey = scripts.keys.first;
    final oldest = scripts.remove(oldestKey);
    try {
      oldest?.function?.free();
    } catch (_) {
      // ignore: empty_catches
    }
  }
  return (script: compiled, compiledNow: true);
}

({int width, int height, Uint8List rgba})? _decodeImageInWorker(
  Uint8List bytes,
) {
  final type = detectFileType(bytes);
  switch (type.mime) {
    case 'image/png':
      // ignore: invalid_use_of_visible_for_testing_member
      final decoded = transcode.decodePngPixels(bytes);
      if (decoded == null) return null;
      return (width: decoded.width, height: decoded.height, rgba: decoded.rgba);
    case 'image/jxl':
      if (!jxlSupported) return null;
      final image = decodeJxl(bytes);
      return (width: image.width, height: image.height, rgba: image.rgba);
    case 'image/avif':
      if (!avifNativeCapabilities.canDecode) return null;
      final decoder = AvifDecoder(bytes);
      try {
        if (decoder.frameCount <= 0) return null;
        final frame = decoder.getNextFrameRaw();
        try {
          return (
            width: frame.width,
            height: frame.height,
            rgba: Uint8List.fromList(frame.rgba),
          );
        } finally {
          frame.dispose();
        }
      } finally {
        decoder.dispose();
      }
    default:
      return null;
  }
}

bool _hasNonOpaqueAlpha(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 255) return true;
  }
  return false;
}

Uint32List _asUint32List(Uint8List bytes, int count) {
  if (bytes.offsetInBytes % 4 == 0) {
    return bytes.buffer.asUint32List(bytes.offsetInBytes, count);
  }
  final aligned = Uint8List.fromList(bytes);
  return aligned.buffer.asUint32List(0, count);
}
