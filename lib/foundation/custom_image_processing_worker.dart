import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/utils/future_task_queue.dart';

typedef CustomImageProcessingWorkerEntry =
    void Function(SendPort bootstrapPort);

class CustomImageProcessingException implements Exception {
  const CustomImageProcessingException(this.message, [this.stack]);

  final String message;

  final String? stack;

  @override
  String toString() => message;
}

class CustomProcessingCancelled implements Exception {
  const CustomProcessingCancelled();

  @override
  String toString() => 'CustomProcessingCancelled';
}

class CustomProcessingCancelToken {
  bool _cancelled = false;
  final _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final listeners = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }

  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () {
      _listeners.remove(listener);
    };
  }
}

class CustomImageProcessingWorker {
  CustomImageProcessingWorker({
    CustomImageProcessingWorkerEntry workerEntry =
        customImageProcessingWorkerMain,
    Future<Uint8List> Function()? initJsLoader,
    FutureTaskQueue? queue,
  }) : _workerEntry = workerEntry,
       _initJsLoader = initJsLoader ?? _loadInitJsBytes,
       _queue = queue ?? FutureTaskQueue(maxConcurrent: 1);

  static final CustomImageProcessingWorker instance =
      CustomImageProcessingWorker();

  final CustomImageProcessingWorkerEntry _workerEntry;
  final Future<Uint8List> Function() _initJsLoader;
  final FutureTaskQueue _queue;

  ReceivePort? _replyPort;
  ReceivePort? _errorPort;
  SendPort? _commands;
  Future<SendPort>? _starting;
  void Function(Object error, StackTrace stack)? _startupFail;
  final _pending = <int, _PendingCustomRequest>{};
  int _nextId = 0;
  bool _shutdown = false;

  @visibleForTesting
  int debugScriptCompiles = 0;

  @visibleForTesting
  void Function(int id)? debugOnRequestSent;

  @visibleForTesting
  int get pendingRequestCount => _pending.length;

  @visibleForTesting
  void debugResetCounters() {
    debugScriptCompiles = 0;
  }

  Future<Uint8List> process({
    required Uint8List imageBytes,
    required String script,
    required String cid,
    required String eid,
    required int page,
    required String? sourceKey,
    CustomProcessingCancelToken? cancelToken,
    int priority = 0,
  }) {
    final isCancelled = cancelToken == null
        ? null
        : () => cancelToken.isCancelled;
    return _queue.run(
      () => _processNow(
        imageBytes: imageBytes,
        script: script,
        cid: cid,
        eid: eid,
        page: page,
        sourceKey: sourceKey,
        cancelToken: cancelToken,
      ),
      priority: priority,
      isCancelled: isCancelled,
    );
  }

  Future<Uint8List> _processNow({
    required Uint8List imageBytes,
    required String script,
    required String cid,
    required String eid,
    required int page,
    required String? sourceKey,
    CustomProcessingCancelToken? cancelToken,
  }) async {
    if (_shutdown || (cancelToken?.isCancelled ?? false)) {
      throw const TaskCancelled();
    }
    final commands = await _ensureStarted();
    if (_shutdown || (cancelToken?.isCancelled ?? false)) {
      throw const TaskCancelled();
    }
    final id = _nextId++;
    final completer = Completer<Uint8List>();
    final pending = _PendingCustomRequest(imageBytes, completer);
    _pending[id] = pending;
    void sendCancel() {
      if (_pending.containsKey(id)) {
        try {
          commands.send(['cancel', id]);
        } catch (_) {
          // ignore: empty_catches
        }
      }
    }

    try {
      commands.send([
        'process',
        id,
        TransferableTypedData.fromList([imageBytes]),
        script,
        cid,
        eid,
        page,
        sourceKey,
      ]);
    } catch (e, s) {
      _pending.remove(id);
      completer.completeError(e, s);
    }
    pending.removeCancelListener = cancelToken?.addListener(sendCancel);
    debugOnRequestSent?.call(id);
    try {
      return await completer.future;
    } finally {
      pending.removeCancelListener?.call();
      if (identical(_pending[id], pending)) _pending.remove(id);
    }
  }

  Future<SendPort> _ensureStarted() {
    if (_shutdown) {
      return Future.error(
        StateError('Custom image processing worker is stopped'),
      );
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
    replyPort.listen((message) => _onReply(message, ready, initialized));
    errorPort.listen((message) {
      final error = _workerCrashError(message);
      _startupFail?.call(error, StackTrace.current);
      _handleWorkerLost(error, StackTrace.current);
    });
    try {
      final initJs = await _initJsLoader();
      if (_shutdown) {
        throw StateError('Custom image processing worker is stopped');
      }
      final isolate = await Isolate.spawn(
        _workerEntry,
        replyPort.sendPort,
        onError: errorPort.sendPort,
        onExit: errorPort.sendPort,
        debugName: 'Custom image processing',
      );
      if (_shutdown) {
        isolate.kill(priority: Isolate.immediate);
        throw StateError('Custom image processing worker is stopped');
      }
      final commands = await ready.future;
      if (_shutdown) {
        throw StateError('Custom image processing worker is stopped');
      }
      _commands = commands;
      commands.send([
        'init',
        TransferableTypedData.fromList([initJs]),
      ]);
      await initialized.future;
      if (_shutdown) {
        throw StateError('Custom image processing worker is stopped');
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
      return CustomImageProcessingException(
        'Custom image processing worker crashed: $detail',
      );
    }
    return const CustomImageProcessingException(
      'Custom image processing worker exited',
    );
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
    switch (message[0]) {
      case 'initialized':
        if (!initialized.isCompleted) initialized.complete();
        break;
      case 'fatal':
        final error = CustomImageProcessingException(
          message.length > 1
              ? '${message[1]}'
              : 'Custom image processing worker failed',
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
      case 'result':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) break;
        if (message.length > 3 && message[3] == true) {
          debugScriptCompiles++;
        }
        final bytes = (message[2] as TransferableTypedData)
            .materialize()
            .asUint8List();
        pending.completer.complete(bytes);
        break;
      case 'empty':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) break;
        if (message.length > 2 && message[2] == true) {
          debugScriptCompiles++;
        }
        pending.completer.complete(Uint8List(0));
        break;
      case 'unchanged':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) break;
        if (message.length > 2 && message[2] == true) {
          debugScriptCompiles++;
        }
        pending.completer.complete(pending.originalBytes);
        break;
      case 'cancelled':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending != null && !pending.completer.isCompleted) {
          pending.completer.completeError(const CustomProcessingCancelled());
        }
        break;
      case 'error':
        final id = message[1] as int;
        final pending = _pending.remove(id);
        if (pending == null || pending.completer.isCompleted) break;
        final text = message.length > 2
            ? '${message[2]}'
            : 'Custom image processing failed';
        final stackText = message.length > 3 ? '${message[3] ?? ''}' : '';
        pending.completer.completeError(
          CustomImageProcessingException(text, stackText),
          StackTrace.fromString(stackText),
        );
        break;
    }
  }

  Future<void> shutdown() async {
    if (_shutdown) return;
    _shutdown = true;
    final error = const CustomProcessingCancelled();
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

Future<Uint8List> _loadInitJsBytes() async {
  final data = await rootBundle.load('assets/init.js');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

class _PendingCustomRequest {
  _PendingCustomRequest(this.originalBytes, this.completer);

  final Uint8List originalBytes;
  final Completer<Uint8List> completer;
  void Function()? removeCancelListener;
}

class _CompiledProcessImage {
  _CompiledProcessImage.function(JSInvokable this.function)
    : errorMessage = null,
      errorStack = null;

  const _CompiledProcessImage.unchanged()
    : function = null,
      errorMessage = null,
      errorStack = null;

  _CompiledProcessImage.error(this.errorMessage, this.errorStack)
    : function = null;

  final JSInvokable? function;
  final String? errorMessage;
  final String? errorStack;
}

class _RunningCustomRequest {
  bool cancelled = false;
  bool done = false;
  JSInvokable? onCancel;
  Completer<void>? cancelSignal;
}

final Object _customCancelMarker = Object();

void _freeCustomInvokable(JSInvokable? invokable) {
  if (invokable == null) return;
  try {
    invokable.free();
  } catch (_) {
    // ignore: empty_catches
  }
}

void customImageProcessingWorkerMain(SendPort bootstrapPort) {
  final commands = ReceivePort();
  bootstrapPort.send(commands.sendPort);
  final scripts = <String, _CompiledProcessImage>{};
  final running = <int, _RunningCustomRequest>{};
  JsEngine? engine;

  void send(List<dynamic> message) => bootstrapPort.send(message);

  void cancelRequest(int id) {
    final request = running[id];
    if (request == null || request.done) return;
    request.cancelled = true;
    final signal = request.cancelSignal;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  Future<void> handleProcess(List<dynamic> message) async {
    final js = engine;
    final id = message[1] as int;
    final request = _RunningCustomRequest();
    running[id] = request;

    void cleanup() {
      running.remove(id);
      request.done = true;
      request.cancelSignal = null;
      _freeCustomInvokable(request.onCancel);
      request.onCancel = null;
    }

    void sendError(Object error, StackTrace stack) {
      if (request.done) return;
      cleanup();
      send(['error', id, '$error', '$stack']);
    }

    void sendUnchanged({required bool compiledNow}) {
      if (request.done) return;
      cleanup();
      send(['unchanged', id, compiledNow]);
    }

    void sendResult(Uint8List bytes, {required bool compiledNow}) {
      if (request.done) return;
      cleanup();
      if (bytes.isEmpty) {
        send(['empty', id, compiledNow]);
      } else {
        send([
          'result',
          id,
          TransferableTypedData.fromList([bytes]),
          compiledNow,
        ]);
      }
    }

    void sendCancelled() {
      if (request.done) return;
      cleanup();
      send(['cancelled', id]);
    }

    try {
      if (js == null) {
        throw StateError('Custom image processing worker is not initialized');
      }
      final imageBytes = (message[2] as TransferableTypedData)
          .materialize()
          .asUint8List();
      final script = message[3] as String;
      final cid = message[4] as String;
      final eid = message[5] as String;
      final page = message[6] as int;
      final sourceKey = message[7] as String?;
      final lookup = _compileProcessScript(js, scripts, script);
      final compiled = lookup.script;
      final compiledNow = lookup.compiledNow;
      if (compiled.errorMessage != null) {
        sendError(
          CustomImageProcessingException(
            compiled.errorMessage!,
            compiled.errorStack,
          ),
          StackTrace.fromString(compiled.errorStack ?? ''),
        );
        return;
      }
      final function = compiled.function;
      if (function == null) {
        sendUnchanged(compiledNow: compiledNow);
        return;
      }
      dynamic result;
      try {
        result = function.invoke([imageBytes, cid, eid, page, sourceKey]);
      } catch (e, s) {
        sendError(e, s);
        return;
      }
      if (result is Uint8List) {
        sendResult(result, compiledNow: compiledNow);
        return;
      }
      if (result is Future) {
        dynamic value;
        try {
          value = await result;
        } catch (e, s) {
          sendError(e, s);
          return;
        }
        if (value is Uint8List) {
          sendResult(value, compiledNow: compiledNow);
        } else {
          sendUnchanged(compiledNow: compiledNow);
        }
        return;
      }
      if (result is Map) {
        final image = result['image'];
        final onCancelRaw = result['onCancel'];
        final onCancel = onCancelRaw is JSInvokable ? onCancelRaw : null;
        if (image is Uint8List) {
          _freeCustomInvokable(onCancel);
          sendResult(image, compiledNow: compiledNow);
          return;
        }
        if (image is Future) {
          if (onCancel == null) {
            try {
              final value = await image;
              if (value is Uint8List && value.isNotEmpty) {
                sendResult(value, compiledNow: compiledNow);
              } else {
                sendUnchanged(compiledNow: compiledNow);
              }
            } catch (e, s) {
              sendError(e, s);
            }
            return;
          }
          request.onCancel = onCancel;
          request.cancelSignal = Completer<void>();
          if (request.cancelled) {
            try {
              onCancel.invoke([]);
            } catch (_) {
              // ignore: empty_catches
            }
            sendCancelled();
            return;
          }
          dynamic outcome;
          try {
            outcome = await Future.any<dynamic>([
              image,
              request.cancelSignal!.future.then<dynamic>(
                (_) => _customCancelMarker,
              ),
            ]);
          } catch (e, s) {
            sendError(e, s);
            return;
          }
          if (identical(outcome, _customCancelMarker)) {
            try {
              onCancel.invoke([]);
            } catch (_) {
              // ignore: empty_catches
            }
            sendCancelled();
            return;
          }
          if (outcome is Uint8List && outcome.isNotEmpty) {
            sendResult(outcome, compiledNow: compiledNow);
          } else {
            sendUnchanged(compiledNow: compiledNow);
          }
          return;
        }
        _freeCustomInvokable(onCancel);
        sendUnchanged(compiledNow: compiledNow);
        return;
      }
      sendUnchanged(compiledNow: compiledNow);
    } catch (e, s) {
      sendError(e, s);
    }
  }

  commands.listen((message) async {
    if (message is! List || message.isEmpty) return;
    switch (message[0]) {
      case 'init':
        try {
          final initBytes = (message[1] as TransferableTypedData)
              .materialize()
              .asUint8List();
          JsEngine.cacheJsInit(initBytes);
          final js = JsEngine();
          await js.init();
          if (!js.isRunning) {
            throw StateError('JS engine initialization failed');
          }
          engine = js;
          send(['initialized']);
        } catch (e, s) {
          send(['fatal', '$e', '$s']);
        }
        break;
      case 'process':
        unawaited(handleProcess(message));
        break;
      case 'cancel':
        cancelRequest(message[1] as int);
        break;
      case 'exit':
        for (final request in running.values) {
          _freeCustomInvokable(request.onCancel);
          request.onCancel = null;
        }
        running.clear();
        for (final compiled in scripts.values) {
          _freeCustomInvokable(compiled.function);
        }
        scripts.clear();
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

({_CompiledProcessImage script, bool compiledNow}) _compileProcessScript(
  JsEngine engine,
  Map<String, _CompiledProcessImage> scripts,
  String script,
) {
  const maxCachedScripts = 8;
  final existing = scripts.remove(script);
  if (existing != null) {
    scripts[script] = existing;
    return (script: existing, compiledNow: false);
  }
  _CompiledProcessImage compiled;
  try {
    final dynamic func = engine.runCode('''(() => {
$script
return typeof processImage === "function" ? processImage : null;
})()''', '<processImage>');
    compiled = func is JSInvokable
        ? _CompiledProcessImage.function(func)
        : const _CompiledProcessImage.unchanged();
  } catch (e, s) {
    compiled = _CompiledProcessImage.error('$e', '$s');
  }
  scripts[script] = compiled;
  while (scripts.length > maxCachedScripts) {
    final oldestKey = scripts.keys.first;
    final oldest = scripts.remove(oldestKey);
    _freeCustomInvokable(oldest?.function);
  }
  return (script: compiled, compiledNow: true);
}
