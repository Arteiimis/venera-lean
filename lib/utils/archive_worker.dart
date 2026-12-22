import 'dart:async';
import 'dart:isolate';

const _progressTag = 0;
const _resultTag = 1;
const _errorTag = 2;
const _controlTag = 3;

class ArchiveProgress {
  const ArchiveProgress({
    required this.completed,
    required this.total,
    this.entry,
    this.phase,
  });

  final int completed;

  final int total;

  final String? entry;

  final String? phase;

  double get fraction {
    if (total <= 0) return 0;
    return (completed / total).clamp(0.0, 1.0);
  }
}

typedef ArchiveProgressCallback = void Function(ArchiveProgress progress);

class ArchiveCancelledException implements Exception {
  const ArchiveCancelledException();

  @override
  String toString() => 'Archive operation cancelled';
}

class ArchiveCancelToken {
  bool _cancelled = false;
  final _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final listeners = List.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }

  void throwIfCancelled() {
    if (_cancelled) throw const ArchiveCancelledException();
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

class ArchiveWorkerStart {
  ArchiveWorkerStart(this.port, this.args, ReceivePort cancelPort)
    : _cancelPort = cancelPort {
    _cancelPort.listen((_) => _cancelled = true);
  }

  final SendPort port;
  final Object? args;
  final ReceivePort _cancelPort;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void throwIfCancelled() {
    if (_cancelled) throw const ArchiveCancelledException();
  }
}

class _ArchiveWorkerBootstrap {
  const _ArchiveWorkerBootstrap(this.port, this.args, this.entryPoint);

  final SendPort port;
  final Object? args;
  final FutureOr<void> Function(ArchiveWorkerStart start) entryPoint;
}

Future<void> _archiveWorkerBootstrap(_ArchiveWorkerBootstrap bootstrap) async {
  final cancelPort = ReceivePort();
  final start = ArchiveWorkerStart(bootstrap.port, bootstrap.args, cancelPort);
  bootstrap.port.send([_controlTag, cancelPort.sendPort]);
  try {
    await bootstrap.entryPoint(start);
  } catch (error, stack) {
    sendArchiveError(bootstrap.port, error, stack);
  } finally {
    cancelPort.close();
  }
}

void sendArchiveProgress(
  SendPort port, {
  required int completed,
  required int total,
  String? entry,
  String? phase,
}) {
  port.send([_progressTag, completed, total, entry, phase]);
}

void sendArchiveResult(SendPort port, Object? result) {
  port.send([_resultTag, result]);
}

void sendArchiveError(SendPort port, Object error, StackTrace stack) {
  try {
    port.send([_errorTag, error, stack]);
  } catch (_) {
    port.send([_errorTag, error.toString(), stack.toString()]);
  }
}

/// Runs a top-level worker entry point on a background isolate.
///
/// Cancellation is cooperative: the worker receives a control message and
/// unwinds its `finally` blocks so Windows file handles close before callers
/// remove staging directories. Workers check [ArchiveWorkerStart.throwIfCancelled]
/// between entries. Callers still remove their staging directories on
/// [ArchiveCancelledException].
Future<T> runArchiveWorker<T>({
  required FutureOr<void> Function(ArchiveWorkerStart start) entryPoint,
  Object? args,
  ArchiveProgressCallback? onProgress,
  ArchiveCancelToken? cancelToken,
}) {
  if (cancelToken?.isCancelled == true) {
    return Future<T>.error(const ArchiveCancelledException());
  }
  final receivePort = ReceivePort();
  final completer = Completer<T>();
  var closed = false;
  var cancelRequested = false;
  SendPort? cancelPort;
  Object? callbackError;
  StackTrace? callbackStack;

  late void Function() cleanup;

  void requestCancel() {
    if (cancelRequested) return;
    cancelRequested = true;
    cancelPort?.send(null);
  }

  void onCancel() {
    if (completer.isCompleted) return;
    requestCancel();
  }

  cleanup = () {
    if (closed) return;
    closed = true;
    cancelToken?.removeListener(onCancel);
    receivePort.close();
  };

  void fail(Object error, StackTrace stack) {
    if (!completer.isCompleted) {
      completer.completeError(error, stack);
    }
    cleanup();
  }

  void cancel() {
    if (!completer.isCompleted) {
      completer.completeError(const ArchiveCancelledException());
    }
    cleanup();
  }

  void succeed(T value) {
    if (!completer.isCompleted) {
      completer.complete(value);
    }
    cleanup();
  }

  cancelToken?.addListener(onCancel);
  if (cancelRequested) {
    cleanup();
    return Future<T>.error(const ArchiveCancelledException());
  }
  receivePort.listen(
    (message) {
      if (message == null) {
        if (callbackError != null) {
          fail(callbackError!, callbackStack!);
        } else if (cancelRequested) {
          cancel();
        } else if (!completer.isCompleted) {
          fail(
            StateError('Archive worker exited without a result'),
            StackTrace.current,
          );
        }
        return;
      }
      if (message is! List || message.isEmpty) return;
      final tag = message.first;
      if (tag == _controlTag) {
        final port = message[1];
        if (port is SendPort) {
          cancelPort = port;
          if (cancelRequested) port.send(null);
        }
        return;
      }
      if (tag == _progressTag) {
        final progress = ArchiveProgress(
          completed: message[1] as int,
          total: message[2] as int,
          entry: message[3] as String?,
          phase: message[4] as String?,
        );
        try {
          onProgress?.call(progress);
        } catch (error, stack) {
          callbackError = error;
          callbackStack = stack;
          requestCancel();
        }
        return;
      }
      if (tag == _resultTag) {
        if (callbackError != null) {
          fail(callbackError!, callbackStack!);
          return;
        }
        if (cancelRequested) {
          cancel();
          return;
        }
        final value = message[1];
        succeed(value == null ? (null as dynamic) : value as T);
        return;
      }
      if (tag == _errorTag) {
        if (callbackError != null) {
          fail(callbackError!, callbackStack!);
          return;
        }
        final error = message[1];
        final rawStack = message[2];
        final stack = rawStack is StackTrace
            ? rawStack
            : StackTrace.fromString('$rawStack');
        if (cancelRequested && error is! ArchiveCancelledException) {
          cancel();
          return;
        }
        if (error is String && rawStack is String) {
          fail(StateError(error), stack);
        } else {
          fail(error as Object, stack);
        }
        return;
      }
      // [error, stackTrace] from Isolate.spawn's onError port.
      if (message.length == 2) {
        final rawStack = message[1];
        final stack = rawStack is StackTrace
            ? rawStack
            : StackTrace.fromString('$rawStack');
        fail(message[0] as Object, stack);
      }
    },
    onDone: () {
      if (!completer.isCompleted) {
        fail(
          StateError('Archive worker exited without a result'),
          StackTrace.current,
        );
      }
    },
  );

  Isolate.spawn(
    _archiveWorkerBootstrap,
    _ArchiveWorkerBootstrap(receivePort.sendPort, args, entryPoint),
    onError: receivePort.sendPort,
    onExit: receivePort.sendPort,
  ).then(
    (spawned) {
      if (closed) {
        spawned.kill(priority: Isolate.immediate);
      }
    },
    onError: (Object error, StackTrace stack) {
      fail(error, stack);
    },
  );

  return completer.future;
}
