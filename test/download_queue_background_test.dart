import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/download.dart';

class _FakeDownloadTask extends DownloadTask {
  _FakeDownloadTask(this.id, this.title);

  @override
  final String id;

  @override
  final String title;

  bool _running = false;
  bool _error = false;
  bool _awaitingApproval = false;
  int _speed = 0;
  String _message = 'Fetching comic info';

  @override
  ComicType get comicType => ComicType(id.hashCode);

  @override
  String? get cover => null;

  @override
  bool get isPaused => !_running;

  @override
  bool get isError => _error;

  @override
  int get speed => _speed;

  @override
  String get message => _message;

  @override
  double get progress => 0.25;

  @override
  int get completedUnits => 1;

  @override
  int get totalUnits => 4;

  @override
  bool get awaitingArchiveLimitApproval => _awaitingApproval;

  @override
  void resume() {
    if (_running) return;
    _running = true;
    _error = false;
    _awaitingApproval = false;
    _message = 'Downloading';
    _speed = 1024 * 1024;
    trackBackgroundTask();
    notifyListeners();
  }

  @override
  void pause() {
    if (!_running) return;
    _running = false;
    _message = 'Paused';
    _speed = 0;
    notifyListeners();
  }

  void failDownload(String error) {
    _running = false;
    _error = true;
    _speed = 0;
    _message = error;
    notifyListeners();
  }

  void parkForApproval() {
    _running = false;
    _awaitingApproval = true;
    _message = 'Archive expands to 2 MB, above the 1 MB limit';
    notifyListeners();
  }

  @override
  void cancel() {
    final bg = BackgroundTasks.instance.latest(backgroundTaskKey);
    if (bg != null && (bg.isRunning || bg.isWaiting)) {
      bg.cancelRequested = true;
      bg.actionLabel = null;
      bg.onAction = null;
      bg.setActions(const []);
    }
    _running = false;
    _speed = 0;
    LocalManager().removeTask(this);
    bg?.finish();
  }

  @override
  void allowArchiveLimitOnce() {
    if (!_awaitingApproval) return;
    _awaitingApproval = false;
    resume();
  }

  @override
  Map<String, dynamic> toJson() => {};

  @override
  LocalComic toLocalComic() => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final manager = LocalManager();
  late Directory root;

  BackgroundTask tracked(_FakeDownloadTask task) =>
      BackgroundTasks.instance.latest(task.backgroundTaskKey)!;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('download-queue-bg-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    for (final task in BackgroundTasks.instance.tasks) {
      task.setPresentation(pinned: false, needsAttention: false);
      task.finish();
    }
    BackgroundTasks.instance.clearFinished();
    BackgroundTasks.instance.configure(history: {});
    manager.downloadingTasks.clear();
  });

  tearDown(() async {
    manager.downloadingTasks.clear();
    for (final task in BackgroundTasks.instance.tasks) {
      task.setPresentation(pinned: false, needsAttention: false);
      task.finish();
    }
    BackgroundTasks.instance.clearFinished();
    await manager.saveCurrentDownloadingTasks();
    await root.delete(recursive: true);
  });

  test('download row exposes pause and start controls and live speed', () {
    final task = _FakeDownloadTask('one', 'First comic');
    manager.addTask(task);
    final active = tracked(task);
    expect(active.actionLabel, 'Pause');
    expect(active.isPaused, isFalse);
    expect(active.message, contains('Downloading'));
    expect(active.message, contains('/s'));
    expect(active.actions.map((action) => action.kind), [
      BackgroundTaskActionKind.cancel,
    ]);

    active.onAction!();
    expect(task.isPaused, isTrue);
    expect(active.message, 'Paused');
    expect(active.actionLabel, 'Start');
    expect(active.isPaused, isTrue);

    active.onAction!();
    expect(task.isPaused, isFalse);
    expect(active.actionLabel, 'Pause');
    expect(active.isPaused, isFalse);
  });

  test('queued download moves to first and cancels from the panel', () {
    final first = _FakeDownloadTask('first', 'First');
    final second = _FakeDownloadTask('second', 'Second');
    manager.addTask(first);
    manager.addTask(second);
    final secondTracked = tracked(second);
    expect(secondTracked.actionLabel, isNull);
    expect(secondTracked.message, 'Queued');
    expect(secondTracked.isQueued, isTrue);
    expect(secondTracked.order, 1);
    expect(secondTracked.actions.map((action) => action.kind), [
      BackgroundTaskActionKind.moveToFirst,
      BackgroundTaskActionKind.cancel,
    ]);

    secondTracked.actions.first.onPressed();
    expect(manager.downloadingTasks, [second, first]);
    expect(tracked(second).order, 0);
    expect(tracked(second).actionLabel, 'Pause');
    expect(tracked(second).isQueued, isFalse);
    expect(tracked(first).order, 1);
    expect(tracked(first).actionLabel, isNull);
    expect(tracked(first).isQueued, isTrue);
    expect(tracked(first).actions.map((action) => action.kind), [
      BackgroundTaskActionKind.moveToFirst,
      BackgroundTaskActionKind.cancel,
    ]);

    tracked(second).actions
        .firstWhere((action) => action.kind == BackgroundTaskActionKind.cancel)
        .onPressed();
    expect(manager.downloadingTasks, [first]);
    expect(tracked(second).status, BackgroundTaskStatus.cancelled);
  });

  test('failed download retries into one tracked attempt', () {
    final task = _FakeDownloadTask('failed', 'Broken');
    manager.addTask(task);
    task.failDownload('Page 1: HTTP 500');
    final failed = tracked(task);
    final previousId = failed.id;
    expect(failed.status, BackgroundTaskStatus.failed);
    expect(failed.actionLabel, 'Retry');
    expect(failed.errors, ['Page 1: HTTP 500']);
    expect(failed.actions.map((action) => action.kind), [
      BackgroundTaskActionKind.cancel,
    ]);

    failed.onAction!();
    final retried = tracked(task);
    expect(retried.id, greaterThan(previousId));
    expect(BackgroundTasks.instance.tasks.contains(failed), isFalse);
    expect(retried.status, BackgroundTaskStatus.running);
    expect(retried.actionLabel, 'Pause');
    expect(manager.downloadingTasks, contains(task));
  });

  test('parked download can be approved or cancelled from the panel', () {
    final task = _FakeDownloadTask('archive', 'Archive');
    manager.addTask(task);
    task.parkForApproval();
    final parked = tracked(task);
    expect(parked.isWaiting, isTrue);
    expect(parked.pinned, isTrue);
    expect(parked.actionLabel, 'Allow once');
    expect(parked.message, contains('Archive expands'));

    parked.actions
        .firstWhere((action) => action.kind == BackgroundTaskActionKind.cancel)
        .onPressed();
    expect(manager.downloadingTasks, isEmpty);
    expect(tracked(task).status, BackgroundTaskStatus.cancelled);
  });
}
