import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';

class _Source implements ComicSource {
  @override
  final String key = 'background-download-fixture';
  final started = Completer<void>();
  final response = Completer<Res<ComicDetails>>();
  @override
  LoadComicFunc get loadComicInfo => (_) {
    if (!started.isCompleted) started.complete();
    return response.future;
  };
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late _Source source;
  final manager = LocalManager();

  ComicDetails comic() => ComicDetails.fromJson({
    'comicId': 'fixture',
    'sourceKey': source.key,
    'title': 'Fixture',
    'cover': '',
    'tags': <String, dynamic>{},
  });

  setUp(() async {
    root = await Directory.systemTemp.createTemp('background-download-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    final local = Directory('${root.path}/local')..createSync();
    File('${root.path}/local_path').writeAsStringSync(local.path);
    manager.close();
    manager.downloadingTasks.clear();
    await manager.init();
    source = _Source();
    ComicSourceManager().add(source);
  });
  tearDown(() async {
    for (final task in List.of(manager.downloadingTasks)) {
      task.cancel();
    }
    if (!source.response.isCompleted) source.response.complete(Res(comic()));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await manager.saveCurrentDownloadingTasks();
    manager.close();
    ComicSourceManager().remove(source.key);
    await root.delete(recursive: true);
  });

  test('persists the per-download JPEG XL choice in both task types', () async {
    final images = ImagesDownloadTask(
      source: source,
      comicId: 'fixture',
      comic: comic(),
      convertToJxl: true,
    );
    final imagesJson = images.toJson();
    expect(imagesJson['convertToJxl'], isTrue);
    expect(ImagesDownloadTask.fromJson(imagesJson)!.convertToJxl, isTrue);

    final legacy = Map<String, dynamic>.from(imagesJson)
      ..remove('convertToJxl');
    expect(ImagesDownloadTask.fromJson(legacy)!.convertToJxl, isNull);

    final archive = ArchiveDownloadTask(
      'https://example.com/archive.zip',
      comic(),
      convertToJxl: false,
    );
    expect(
      ArchiveDownloadTask.fromJson(archive.toJson())!.convertToJxl,
      isFalse,
    );
  });

  test(
    'queue task stays active when paused and cancels through task center',
    () async {
      final download = ImagesDownloadTask(
        source: source,
        comicId: 'fixture',
        comicTitle: 'Fixture',
      );
      manager.addTask(download);
      await source.started.future;
      final tracked = BackgroundTasks.instance.latest(
        download.backgroundTaskKey,
      )!;
      expect(tracked.isRunning, isTrue);
      download.pause();
      expect(tracked.isRunning, isTrue);
      expect(tracked.message, 'Paused');
      tracked.requestCancel();
      source.response.complete(Res(comic()));
      for (var i = 0; i < 50 && tracked.isRunning; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(tracked.status, BackgroundTaskStatus.cancelled);
      expect(tracked.onCancel, isNull);
      expect(manager.downloadingTasks, isEmpty);
    },
  );

  test(
    'direct resume reports errors and retry creates a new tracked attempt',
    () async {
      final download = ImagesDownloadTask(
        source: source,
        comicId: 'fixture',
        comic: comic(),
      );
      download.path = root.path;
      Future<BackgroundTask> attempt() async {
        download.resume();
        for (var i = 0; i < 50 && !download.isError; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(download.isError, isTrue);
        final tracked = BackgroundTasks.instance.latest(
          download.backgroundTaskKey,
        )!;
        expect(tracked.status, BackgroundTaskStatus.failed);
        expect(tracked.onCancel, isNull);
        expect(tracked.errors, isNotEmpty);
        return tracked;
      }

      final first = await attempt();
      final retry = await attempt();
      expect(retry.id, greaterThan(first.id));
      download.dispose();
    },
  );

  test(
    'restored download queue appears without starting network requests',
    () async {
      manager.downloadingTasks.add(
        ImagesDownloadTask(source: source, comicId: 'restored', comic: comic()),
      );
      await manager.saveCurrentDownloadingTasks();
      manager.downloadingTasks.clear();
      manager.restoreDownloadingTasks();
      final restored = manager.downloadingTasks.single;
      final tracked = BackgroundTasks.instance.latest(
        restored.backgroundTaskKey,
      )!;
      expect(tracked.isRunning, isTrue);
      expect(tracked.message, 'Queued');
      expect(restored.isPaused, isTrue);
      expect(source.started.isCompleted, isFalse);
    },
  );

  test(
    'restored download keeps its title before comic info is loaded',
    () async {
      final original = ImagesDownloadTask(
        source: source,
        comicId: 'titled',
        comicTitle: 'Saved title',
      );
      final json = original.toJson();
      expect(json['comicTitle'], 'Saved title');
      final restored = ImagesDownloadTask.fromJson(json)!;
      expect(restored.title, 'Saved title');

      manager.downloadingTasks.add(restored);
      await manager.saveCurrentDownloadingTasks();
      manager.downloadingTasks.clear();
      manager.restoreDownloadingTasks();
      final queued = manager.downloadingTasks.single;
      final tracked = BackgroundTasks.instance.latest(
        queued.backgroundTaskKey,
      )!;
      expect(tracked.title, 'Download: Saved title');
    },
  );

  test('download title updates after comic info loads', () async {
    final download = ImagesDownloadTask(
      source: source,
      comicId: 'loading-title',
    )..path = root.path;
    manager.addTask(download);
    await source.started.future;
    final tracked = BackgroundTasks.instance.latest(
      download.backgroundTaskKey,
    )!;
    expect(tracked.title, 'Download: Loading...');

    source.response.complete(Res(comic()));
    for (var i = 0; i < 50 && tracked.title != 'Download: Fixture'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(tracked.title, 'Download: Fixture');
    expect(download.title, 'Fixture');
  });

  test(
    'cancelling a failed download keeps a cancelled record and clears controls',
    () async {
      final download = ImagesDownloadTask(
        source: source,
        comicId: 'failed-cancel',
        comic: comic(),
        comicTitle: 'Fixture',
      )..path = root.path;
      manager.addTask(download);
      for (var i = 0; i < 50 && !download.isError; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(download.isError, isTrue);
      final failed = BackgroundTasks.instance.latest(
        download.backgroundTaskKey,
      )!;
      expect(failed.status, BackgroundTaskStatus.failed);
      expect(failed.pinned, isTrue);
      final staleRetry = failed.onAction!;

      BackgroundTasks.instance.clearFinished();
      expect(BackgroundTasks.instance.tasks, contains(failed));

      failed.actions
          .firstWhere((a) => a.kind == BackgroundTaskActionKind.cancel)
          .onPressed();
      expect(failed.actionLabel, isNull);
      expect(failed.onAction, isNull);
      expect(failed.actions, isEmpty);
      staleRetry();

      for (
        var i = 0;
        i < 50 && failed.status != BackgroundTaskStatus.cancelled;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(manager.downloadingTasks, isEmpty);
      expect(BackgroundTasks.instance.tasks.contains(failed), isTrue);
      expect(failed.status, BackgroundTaskStatus.cancelled);
      expect(failed.pinned, isFalse);
      expect(failed.actions, isEmpty);
      BackgroundTasks.instance.clearFinished();
      expect(BackgroundTasks.instance.tasks.contains(failed), isFalse);
      expect(download.isPaused, isTrue);
    },
  );
}
