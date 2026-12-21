import 'dart:async';
import 'package:flutter/foundation.dart';

enum BackgroundTaskStatus { running, waiting, completed, failed, cancelled }

enum BackgroundTaskAttention { result, failed }

enum BackgroundTaskActionKind { cancel, moveToFirst }

class BackgroundTaskAction {
  const BackgroundTaskAction({
    required this.kind,
    required this.label,
    required this.onPressed,
  });

  final BackgroundTaskActionKind kind;

  /// Translation key resolved by the panel when it renders the action.
  final String label;
  final VoidCallback onPressed;

  @override
  bool operator ==(Object other) =>
      other is BackgroundTaskAction &&
      other.kind == kind &&
      other.label == label &&
      other.onPressed == onPressed;

  @override
  int get hashCode => Object.hash(kind, label, onPressed);
}

class BackgroundTask extends ChangeNotifier {
  BackgroundTask._(
    this.id,
    this.key,
    this._title,
    this.cancellable,
    this._pinned,
    this._changed,
  );
  final int id;
  final String key;
  String _title;
  String get title => _title;
  final bool cancellable;
  final VoidCallback _changed;
  DateTime? finishedAt;
  BackgroundTaskStatus status = BackgroundTaskStatus.running;
  String message = '';
  String? progressLabel;
  int completed = 0;
  int? total;
  final List<String> errors = [];
  bool cancelRequested = false;
  VoidCallback? onCancel;
  VoidCallback? onOpenResult;
  String? resultLabel;

  String? actionLabel;
  VoidCallback? onAction;
  bool _pinned;
  bool _needsAttention = false;
  bool _paused = false;
  bool _queued = false;
  int? _order;
  List<BackgroundTaskAction> _actions = const [];
  String? _detailSuffix;

  bool get pinned => _pinned;
  bool get needsAttention => _needsAttention;
  bool get isPaused => _paused;
  bool get isQueued => _queued;
  int? get order => _order;
  List<BackgroundTaskAction> get actions => _actions;
  String? get detailSuffix => _detailSuffix;

  void setTitle(String title) {
    if (title == _title) return;
    _title = title;
    _notify();
  }

  /// Presentation can change after work finishes, for example while a
  /// downloaded update waits for installation.
  void setPresentation({bool? pinned, bool? needsAttention, String? message}) {
    if ((pinned == null || pinned == _pinned) &&
        (needsAttention == null || needsAttention == _needsAttention) &&
        (message == null || message == this.message)) {
      return;
    }
    if (pinned != null) _pinned = pinned;
    if (needsAttention != null) _needsAttention = needsAttention;
    if (message != null) this.message = message;
    _notify();
  }

  void setActions(List<BackgroundTaskAction> actions) {
    final next = List<BackgroundTaskAction>.unmodifiable(actions);
    if (listEquals(next, _actions)) return;
    _actions = next;
    _notify();
  }

  void setOrder(int? order) {
    if (order == _order) return;
    _order = order;
    _notify();
  }

  bool get isRunning => status == BackgroundTaskStatus.running;

  /// Parked on a user decision. Nothing is progressing, so the entry stops
  /// spinning, but the job is neither finished nor failed yet.
  bool get isWaiting => status == BackgroundTaskStatus.waiting;
  double? get progress => total == null || total! <= 0
      ? null
      : (completed / total!).clamp(0.0, 1.0);

  void update({
    int? completed,
    int? total,
    String? message,
    String? progressLabel,
    String? detailSuffix,
    bool? paused,
    bool? queued,
    List<BackgroundTaskAction>? actions,
  }) {
    if (!isRunning) return;
    final nextLabel = progressLabel == null
        ? this.progressLabel
        : progressLabel.isEmpty
        ? null
        : progressLabel;
    final nextSuffix = detailSuffix == null
        ? _detailSuffix
        : detailSuffix.isEmpty
        ? null
        : detailSuffix;
    final nextPaused = paused ?? _paused;
    final nextQueued = queued ?? _queued;
    final nextActions = actions == null
        ? _actions
        : List<BackgroundTaskAction>.unmodifiable(actions);
    final actionsChanged =
        actions != null && !listEquals(nextActions, _actions);
    if ((completed == null || completed == this.completed) &&
        (total == null || total == this.total) &&
        (message == null || message == this.message) &&
        nextLabel == this.progressLabel &&
        nextSuffix == _detailSuffix &&
        nextPaused == _paused &&
        nextQueued == _queued &&
        !actionsChanged) {
      return;
    }
    if (completed != null) this.completed = completed;
    if (total != null) this.total = total;
    if (message != null) this.message = message;
    if (progressLabel != null) this.progressLabel = nextLabel;
    if (detailSuffix != null) _detailSuffix = nextSuffix;
    _paused = nextPaused;
    _queued = nextQueued;
    if (actions != null) _actions = nextActions;
    _notify();
  }

  void addError(String error) {
    if (!isRunning) return;
    errors.add(error);
    _notify();
  }

  void requestCancel() {
    if (!isRunning || !cancellable || cancelRequested) return;
    cancelRequested = true;
    onCancel?.call();
    _notify();
  }

  void beginCancellation() {
    cancelRequested = true;
    actionLabel = null;
    onAction = null;
    _actions = const [];
    if (isRunning) {
      message = '';
      _paused = false;
      _queued = false;
      _detailSuffix = null;
    }
    _notify();
  }

  /// Parks the task until the user confirms. [actionLabel] and [onAction] are
  /// set by the owner and must be cleared once the decision is made.
  void markWaiting({
    String? message,
    String? actionLabel,
    VoidCallback? onAction,
    List<BackgroundTaskAction>? actions,
  }) {
    if (!isRunning) return;
    if (message != null) this.message = message;
    this.actionLabel = actionLabel ?? this.actionLabel;
    this.onAction = onAction ?? this.onAction;
    if (actions != null) {
      _actions = List<BackgroundTaskAction>.unmodifiable(actions);
    }
    _paused = false;
    _queued = false;
    _detailSuffix = null;
    status = BackgroundTaskStatus.waiting;
    _notify();
  }

  void finish({String? message}) {
    if (!isRunning &&
        !isWaiting &&
        !(cancelRequested && status == BackgroundTaskStatus.failed)) {
      return;
    }
    if (message != null) this.message = message;
    status = cancelRequested
        ? BackgroundTaskStatus.cancelled
        : errors.isEmpty
        ? BackgroundTaskStatus.completed
        : BackgroundTaskStatus.failed;
    if (status == BackgroundTaskStatus.cancelled && message == null) {
      this.message = '';
    }
    _paused = false;
    _queued = false;
    _detailSuffix = null;
    _actions = const [];
    finishedAt = DateTime.now();
    onCancel = null;
    _notify();
  }

  void fail(Object error, {List<BackgroundTaskAction>? actions}) {
    if (!isRunning && !isWaiting) return;
    errors.add(error.toString());
    message = '';
    status = cancelRequested
        ? BackgroundTaskStatus.cancelled
        : BackgroundTaskStatus.failed;
    if (status == BackgroundTaskStatus.cancelled) message = '';
    if (actions != null) {
      _actions = List<BackgroundTaskAction>.unmodifiable(actions);
    }
    _paused = false;
    _queued = false;
    _detailSuffix = null;
    finishedAt = DateTime.now();
    onCancel = null;
    _notify();
  }

  void _notify() {
    notifyListeners();
    _changed();
  }
}

/// App-owned jobs outlive their dialogs/routes. No promise of execution after
/// the OS terminates the application is made by this in-process registry.
class BackgroundTasks extends ChangeNotifier {
  static final instance = BackgroundTasks();
  BackgroundTasks();
  final List<BackgroundTask> _tasks = [];
  final ValueNotifier<int> activeCountListenable = ValueNotifier(0);

  /// Why the task center asks for the user's attention, or `null` when it does
  /// not. Distinguishing the two cases lets the entry change colour without a
  /// second ornament.
  final ValueNotifier<BackgroundTaskAttention?> attentionListenable =
      ValueNotifier(null);

  final Map<String, Future<dynamic>> _running = {};
  Map<String, dynamic> _history = {};
  VoidCallback? _persist;
  int _id = 0;

  List<BackgroundTask> get tasks {
    final running = _tasks.reversed
        .where((task) => !task.pinned && task.isRunning)
        .toList();
    final ordered = running.where((task) => task.order != null).toList()
      ..sort((a, b) {
        final byOrder = a.order!.compareTo(b.order!);
        return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
      });
    final unordered = running.where((task) => task.order == null);
    return List.unmodifiable([
      ..._tasks.reversed.where((task) => task.pinned),
      ...ordered,
      ...unordered,
      ..._tasks.reversed.where((task) => !task.pinned && !task.isRunning),
    ]);
  }

  int get activeCount => _tasks.where((t) => t.isRunning).length;
  Map<String, dynamic> get history => _history;

  void configure({
    required Map<String, dynamic> history,
    VoidCallback? persist,
  }) {
    _history = history;
    _persist = persist;
  }

  BackgroundTask? latest(String key) {
    for (final task in _tasks.reversed) {
      if (task.key == key) return task;
    }
    return null;
  }

  DateTime? lastFinished(String key) {
    final record = _history[key];
    final value = record is Map ? record['finishedAt'] : null;
    return value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;
  }

  BackgroundTask start(
    String key,
    String title, {
    bool cancellable = false,
    bool pinned = false,
  }) {
    final previous = latest(key);
    if (previous != null && previous.isRunning) return previous;
    late final BackgroundTask task;
    var recorded = false;
    task = BackgroundTask._(++_id, key, title, cancellable, pinned, () {
      // Waiting is not terminal: it has no finishedAt and must not overwrite
      // the history of a completed attempt.
      if (task.finishedAt != null && !recorded) {
        recorded = true;
        if (!key.startsWith('loading-dialog:') &&
            !key.startsWith('local-delete:')) {
          _history[key] = {
            'finishedAt': task.finishedAt!.millisecondsSinceEpoch,
            'status': task.status.name,
          };
        }
        if (_history.length > 200) {
          final keys = _history.keys.toList()
            ..sort((a, b) {
              int time(String k) {
                final record = _history[k];
                return record is Map && record['finishedAt'] is int
                    ? record['finishedAt'] as int
                    : 0;
              }

              return time(a).compareTo(time(b));
            });
          for (final old in keys.take(_history.length - 200)) {
            _history.remove(old);
          }
        }
        _persist?.call();
      }
      _prune();
      _notifyState();
    });
    _tasks.add(task);
    _prune();
    _notifyState();
    return task;
  }

  Future<T> run<T>(
    String key,
    String title,
    Future<T> Function(BackgroundTask task) action, {
    bool cancellable = false,
  }) {
    final existing = _running[key];
    if (existing != null) return existing as Future<T>;
    final task = start(key, title, cancellable: cancellable);
    final completer = Completer<T>();
    _running[key] = completer.future;
    Future<void>(() async {
      try {
        final result = await action(task);
        task.finish();
        completer.complete(result);
      } catch (error, stack) {
        task.fail(error);
        completer.completeError(error, stack);
      } finally {
        if (identical(_running[key], completer.future)) _running.remove(key);
      }
    });
    return completer.future;
  }

  void _prune() {
    while (_tasks.where((t) => !t.isRunning && !t.pinned).length > 50) {
      _tasks.removeAt(_tasks.indexWhere((t) => !t.isRunning && !t.pinned));
    }
  }

  void clearFinished() {
    _tasks.removeWhere((t) => !t.isRunning && !t.pinned);
    _notifyState();
  }

  void discard(BackgroundTask task) {
    if (_tasks.remove(task)) {
      _notifyState();
    }
  }

  void discardFinished(String key) {
    final before = _tasks.length;
    _tasks.removeWhere(
      (task) => task.key == key && !task.isRunning && !task.isWaiting,
    );
    if (_tasks.length != before) _notifyState();
  }

  void _notifyState() {
    final attention = _tasks.where((task) => task.needsAttention).toList();
    activeCountListenable.value = activeCount;
    attentionListenable.value = attention.isEmpty
        ? null
        : attention.any(
            (task) =>
                task.errors.isNotEmpty ||
                task.status == BackgroundTaskStatus.failed,
          )
        ? BackgroundTaskAttention.failed
        : BackgroundTaskAttention.result;
    notifyListeners();
  }

  @override
  void dispose() {
    activeCountListenable.dispose();
    attentionListenable.dispose();
    super.dispose();
  }
}
