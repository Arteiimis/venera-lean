import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/download.dart';
import 'package:venera/utils/archive_security.dart';

import 'support/test_translations.dart';

class _Source implements ComicSource {
  @override
  String get key => 'archive-limit-test';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uint8List _zip(int bytes) {
  final archive = Archive()
    ..addFile(
      ArchiveFile.bytes(
        '0.png',
        List<int>.generate(bytes, (index) => index % 251),
      ),
    );
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

Future<HttpServer> _serve(Uint8List body, List<String> methods) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    methods.add(request.method);
    request.response.headers.contentLength = body.length;
    if (request.method != 'HEAD') {
      request.response.add(body);
    }
    await request.response.close();
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTestTranslations);

  late Directory root;
  late Directory library;
  late LocalManager manager;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('archive-limit-');
    library = Directory('${root.path}/local')..createSync();
    App.dataPath = root.path;
    App.cachePath = '${root.path}/cache';
    File('${root.path}/local_path').writeAsStringSync(library.path);
    manager = LocalManager();
    manager.close();
    manager.downloadingTasks.clear();
    await manager.init();
    ComicSourceManager().add(_Source());
  });

  tearDown(() async {
    for (final task in List.of(manager.downloadingTasks)) {
      task.cancel();
    }
    BackgroundTasks.instance.clearFinished();
    manager.close();
    ComicSourceManager().remove('archive-limit-test');
    await root.delete(recursive: true);
  });

  ArchiveDownloadTask taskFor(String url, ArchiveLimits limits) {
    final comic = ComicDetails.fromJson({
      'comicId': 'fixture',
      'sourceKey': 'archive-limit-test',
      'title': 'Fixture',
      'cover': '',
      'tags': <String, dynamic>{},
    });
    return ArchiveDownloadTask(url, comic, limits: limits);
  }

  List<File> stagedArchives() => root
      .listSync()
      .whereType<File>()
      .where(
        (file) => file.uri.pathSegments.last.startsWith('archive_downloading_'),
      )
      .toList();

  test('an oversized archive parks and extracts after one approval', () async {
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    final methods = <String>[];
    final server = await _serve(_zip(64 * 1024), methods);
    final limits = ArchiveLimits(
      maxTotalBytes: 8 * 1024,
      maxSingleFileBytes: 1024 * 1024,
      maxArchiveBytes: 4 * 1024 * 1024,
    );
    try {
      final task = taskFor(
        'http://127.0.0.1:${server.port}/archive.zip',
        limits,
      )..resume();
      await task.settled.timeout(const Duration(seconds: 15));

      expect(task.isError, isFalse);
      expect(task.awaitingArchiveLimitApproval, isTrue);
      expect(task.pendingArchiveLimitKind, ArchiveLimitKind.totalExpanded);
      expect(task.pendingArchiveRequiredBytes, 64 * 1024);
      expect(task.pendingArchiveLimitBytes, 8 * 1024);
      expect(task.path, isNull);
      final archiveFile = stagedArchives().single;
      expect(archiveFile.existsSync(), isTrue);
      expect(methods.where((method) => method == 'GET').length, 1);

      final parked = BackgroundTasks.instance.latest(task.backgroundTaskKey)!;
      expect(parked.isWaiting, isTrue);
      expect(parked.actionLabel, 'Allow once');
      expect(parked.onAction, isNotNull);
      expect(parked.pinned, isTrue);
      expect(parked.detailSuffix, isNull);

      task.allowArchiveLimitOnce();
      await task.settled.timeout(const Duration(seconds: 15));

      expect(task.isError, isFalse);
      expect(task.awaitingArchiveLimitApproval, isFalse);
      expect(manager.downloadingTasks, isEmpty);
      final extracted = Directory(library.path)
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('0.png'));
      expect(extracted, isNotEmpty);
      expect(archiveFile.existsSync(), isFalse);
      expect(methods.where((method) => method == 'GET').length, 1);
      expect(parked.actionLabel, isNull);
      expect(parked.onAction, isNull);
      expect(parked.isWaiting, isFalse);
      expect(parked.status, BackgroundTaskStatus.completed);
      task.dispose();
    } finally {
      await server.close(force: true);
      HttpOverrides.global = previousOverrides;
    }
  });

  test('cancelling a parked archive removes it and the queue row', () async {
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    final methods = <String>[];
    final server = await _serve(_zip(64 * 1024), methods);
    final limits = ArchiveLimits(
      maxTotalBytes: 8 * 1024,
      maxSingleFileBytes: 1024 * 1024,
      maxArchiveBytes: 4 * 1024 * 1024,
    );
    try {
      final task = taskFor(
        'http://127.0.0.1:${server.port}/archive.zip',
        limits,
      );
      manager.addTask(task);
      await task.settled.timeout(const Duration(seconds: 15));
      expect(task.awaitingArchiveLimitApproval, isTrue);
      final tracked = BackgroundTasks.instance.latest(task.backgroundTaskKey)!;

      task.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(task.awaitingArchiveLimitApproval, isFalse);
      expect(manager.downloadingTasks, isEmpty);
      expect(tracked.status, BackgroundTaskStatus.cancelled);
      expect(tracked.pinned, isFalse);
      expect(stagedArchives(), isEmpty);
      task.dispose();
    } finally {
      await server.close(force: true);
      HttpOverrides.global = previousOverrides;
    }
  });

  test(
    'a compression bomb still fails instead of asking for approval',
    () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final methods = <String>[];
      final zeros = Archive()
        ..addFile(
          ArchiveFile.bytes('bomb.bin', List<int>.filled(1024 * 1024, 0)),
        );
      final body = Uint8List.fromList(
        ZipEncoder().encodeBytes(zeros, level: 9),
      );
      final server = await _serve(body, methods);
      final limits = ArchiveLimits(
        maxTotalBytes: 1024 * 1024 * 1024,
        maxSingleFileBytes: 1024 * 1024 * 1024,
        maxArchiveBytes: 1024 * 1024 * 1024,
        maxCompressionRatio: 2,
      );
      try {
        final task = taskFor(
          'http://127.0.0.1:${server.port}/archive.zip',
          limits,
        )..resume();
        await task.settled.timeout(const Duration(seconds: 15));

        expect(task.isError, isTrue);
        expect(task.awaitingArchiveLimitApproval, isFalse);
        expect(task.message, contains('compression ratio is unsafe'));
        task.dispose();
      } finally {
        await server.close(force: true);
        HttpOverrides.global = previousOverrides;
      }
    },
  );
}
