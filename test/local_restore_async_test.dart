import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';

class _RestoreSource implements ComicSource {
  @override
  final String key = 'local-io-restore-fixture';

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

  test('async restore reads the queue and keeps tasks paused', () async {
    final root = await Directory.systemTemp.createTemp('local-restore-async-');
    final manager = LocalManager();
    final source = _RestoreSource();
    try {
      App.dataPath = root.path;
      App.cachePath = root.path;
      final library = Directory('${root.path}/local')..createSync();
      File('${root.path}/local_path').writeAsStringSync(library.path);
      manager.close();
      manager.downloadingTasks.clear();
      await manager.init();
      ComicSourceManager().add(source);

      final original = ImagesDownloadTask(
        source: source,
        comicId: 'restored',
        comicTitle: 'Saved title',
      );
      manager.downloadingTasks.add(original);
      await manager.saveCurrentDownloadingTasks();
      manager.downloadingTasks.clear();

      await manager.restoreDownloadingTasksAsync();

      expect(manager.downloadingTasks, hasLength(1));
      final restored = manager.downloadingTasks.single;
      expect(restored.id, 'restored');
      expect(restored.isPaused, isTrue);
      expect(source.started.isCompleted, isFalse);
      final tracked = BackgroundTasks.instance.latest(
        restored.backgroundTaskKey,
      )!;
      expect(tracked.isRunning, isTrue);
      expect(tracked.message, 'Queued');
    } finally {
      for (final task in List.of(manager.downloadingTasks)) {
        task.cancel();
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await manager.saveCurrentDownloadingTasks();
      ComicSourceManager().remove(source.key);
      manager.close();
      await root.delete(recursive: true);
    }
  });
}
