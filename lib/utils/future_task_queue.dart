import 'dart:async';

class TaskCancelled implements Exception {
  const TaskCancelled();

  @override
  String toString() => 'TaskCancelled';
}

class FutureTaskQueue {
  FutureTaskQueue({this.maxConcurrent = 1}) : assert(maxConcurrent > 0);

  final int maxConcurrent;

  final List<_QueuedTask<dynamic>> _pending = [];

  int _active = 0;
  int _sequence = 0;
  bool _disposed = false;
  bool _pumping = false;

  int get activeCount => _active;

  int get pendingCount => _pending.length;

  bool get isDisposed => _disposed;

  Future<T> run<T>(
    FutureOr<T> Function() action, {
    int priority = 0,
    bool Function()? isCancelled,
  }) {
    final completer = Completer<T>();
    if (_disposed || (isCancelled?.call() ?? false)) {
      completer.completeError(const TaskCancelled());
      return completer.future;
    }
    _pending.add(
      _QueuedTask<T>(action, priority, _sequence++, isCancelled, completer),
    );
    _pump();
    return completer.future;
  }

  void _pump() {
    if (_disposed || _pumping) return;
    _pumping = true;
    try {
      while (_active < maxConcurrent) {
        for (var i = _pending.length - 1; i >= 0; i--) {
          final task = _pending[i];
          if (task.isCancelled?.call() ?? false) {
            _pending.removeAt(i);
            task.completer.completeError(const TaskCancelled());
          }
        }
        if (_pending.isEmpty) return;
        var nextIndex = 0;
        for (var i = 1; i < _pending.length; i++) {
          final candidate = _pending[i];
          final current = _pending[nextIndex];
          if (candidate.priority < current.priority ||
              (candidate.priority == current.priority &&
                  candidate.sequence < current.sequence)) {
            nextIndex = i;
          }
        }
        _start(_pending.removeAt(nextIndex));
      }
    } finally {
      _pumping = false;
    }
  }

  void _start(_QueuedTask<dynamic> task) {
    _active++;
    Future<dynamic> future;
    try {
      final result = task.action();
      future = result is Future ? result : Future<dynamic>.value(result);
    } catch (error, stack) {
      _finishError(task, error, stack);
      return;
    }
    future.then<void>(
      (value) {
        if (_disposed || (task.isCancelled?.call() ?? false)) {
          task.completer.completeError(const TaskCancelled());
        } else {
          task.completer.complete(value);
        }
        _active--;
        _pump();
      },
      onError: (Object error, StackTrace stack) {
        _finishError(task, error, stack);
      },
    );
  }

  void _finishError(_QueuedTask<dynamic> task, Object error, StackTrace stack) {
    if (_disposed || (task.isCancelled?.call() ?? false)) {
      task.completer.completeError(const TaskCancelled());
    } else {
      task.completer.completeError(error, stack);
    }
    _active--;
    _pump();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final task in _pending) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(const TaskCancelled());
      }
    }
    _pending.clear();
  }
}

class _QueuedTask<T> {
  _QueuedTask(
    this.action,
    this.priority,
    this.sequence,
    this.isCancelled,
    this.completer,
  );

  final FutureOr<T> Function() action;
  final int priority;
  final int sequence;
  final bool Function()? isCancelled;
  final Completer<T> completer;
}
