import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/utils/data_sync.dart';

import 'support/temp_dir.dart';

class _Sync extends Fake implements DataSync {
  int uploads = 0;

  @override
  Future<Res<bool>> uploadData({bool force = false}) async {
    uploads++;
    return const Res(true);
  }
}

Map<String, dynamic> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Map<String, dynamic> snapshot;
  late _Sync sync;
  late DataSync? previousSync;
  String? previousDataPath;

  Future<void> seed([Map<String, dynamic>? settings]) async {
    appdata.settings['downloadThreads'] = 5;
    appdata.settings['disableSyncFields'] = 'localOnly';
    appdata.settings['readerSpreadOverrides'] = <String, dynamic>{};
    appdata.settings['detectedChapterReadingOrder'] = <String, dynamic>{};
    appdata.settings['comicSpecificSettings'] = {
      'c1@src': {
        'enabled': true,
        'localOnly': 'hidden',
        'readerMode': 'gallery',
      },
    };
    if (settings != null) {
      for (final entry in settings.entries) {
        appdata.settings[entry.key] = entry.value;
      }
    }
    await appdata.saveData(false);
    appdata.debugSaveCallCount = 0;
    appdata.debugWriteCount = 0;
    appdata.debugPersistCount = 0;
    sync.uploads = 0;
  }

  setUp(() async {
    snapshot = jsonDecode(jsonEncode(appdata.toJson())) as Map<String, dynamic>;
    try {
      previousDataPath = App.dataPath;
    } catch (_) {
      previousDataPath = null;
    }
    root = await Directory.systemTemp.createTemp('appdata-pipeline-');
    App.dataPath = root.path;
    previousSync = DataSync.instance;
    sync = _Sync();
    DataSync.instance = sync;
    appdata.debugSaveCallCount = 0;
    appdata.debugWriteCount = 0;
    appdata.debugPersistCount = 0;
    appdata.debugWriteExecutor = null;
    appdata.debugUseIsolateWriter = true;
  });

  tearDown(() async {
    appdata.debugWriteExecutor = null;
    appdata.debugUseIsolateWriter = true;
    DataSync.instance = previousSync;
    appdata.restoreMemorySnapshot(snapshot);
    appdata.debugSaveCallCount = 0;
    appdata.debugWriteCount = 0;
    appdata.debugPersistCount = 0;
    if (previousDataPath != null) {
      App.dataPath = previousDataPath!;
    }
    await deleteEventually(root);
  });

  test(
    '100 rapid writes share one persist and one sync upload with final state',
    () async {
      await seed();
      final futures = <Future<void>>[];
      for (var i = 0; i < 100; i++) {
        appdata.settings['readerSpreadOverrides'] = {
          'c1@src@1': {'8': 'pair', '9': i},
        };
        futures.add(appdata.saveData());
      }
      final flushed = appdata.flushPendingWrites();
      await Future.wait([flushed, ...futures]);

      expect(appdata.debugSaveCallCount, 100);
      expect(appdata.debugWriteCount, 1);
      expect(appdata.debugPersistCount, 2);
      expect(sync.uploads, 1);

      final appJson = _readJson('${root.path}/appdata.json');
      final syncJson = _readJson('${root.path}/syncdata.json');
      final appSettings = appJson['settings'] as Map<String, dynamic>;
      final syncSettings = syncJson['settings'] as Map<String, dynamic>;
      expect(
        ((appSettings['readerSpreadOverrides'] as Map)['c1@src@1'] as Map)['9'],
        99,
      );
      expect(
        ((syncSettings['readerSpreadOverrides'] as Map)['c1@src@1']
            as Map)['9'],
        99,
      );
      expect(syncSettings.containsKey('localOnly'), isFalse);
      expect((syncSettings['comicSpecificSettings'] as Map)['c1@src'], {
        'enabled': true,
        'readerMode': 'gallery',
      });
      expect(appSettings['localOnly'], isNull);
      expect(syncJson['searchHistory'], appJson['searchHistory']);
      expect(syncJson['searchRecords'], appJson['searchRecords']);

      appdata.debugWriteCount = 0;
      appdata.debugPersistCount = 0;
      sync.uploads = 0;
      final unchanged = appdata.saveData();
      final flushUnchanged = appdata.flushPendingWrites();
      await Future.wait([unchanged, flushUnchanged]);
      expect(appdata.debugWriteCount, 1);
      expect(appdata.debugPersistCount, 0);
      expect(sync.uploads, 0);
    },
  );

  test(
    'unchanged accumulating fields skip encoding output and uploads',
    () async {
      await seed();
      final savedOverrides = appdata.settings['readerSpreadOverrides'];
      appdata.settings['readerSpreadOverrides'] = {
        for (final entry in (savedOverrides as Map).entries)
          entry.key.toString(): Map<String, dynamic>.from(entry.value as Map),
      };
      appdata.settings.setReaderSetting('c1', 'src', 'readerMode', 'gallery');
      final save = appdata.saveData();
      final flush = appdata.flushPendingWrites();
      await Future.wait([save, flush]);
      expect(appdata.debugWriteCount, 1);
      expect(appdata.debugPersistCount, 0);
      expect(sync.uploads, 0);

      appdata.settings['detectedChapterReadingOrder'] = {'c1@src@1': true};
      appdata.settings['detectedChapterReadingOrder'] = <String, dynamic>{};
      final reverted = appdata.saveData();
      final flushReverted = appdata.flushPendingWrites();
      await Future.wait([reverted, flushReverted]);
      expect(appdata.debugPersistCount, 0);
      expect(sync.uploads, 0);
    },
  );

  test(
    'async writer serializes batches and drops superseded snapshots',
    () async {
      await seed();
      final started = List.generate(2, (_) => Completer<void>());
      final release = List.generate(2, (_) => Completer<void>());
      final snapshots = <int>[];
      var calls = 0;
      appdata.debugWriteExecutor = (snapshot) async {
        final index = calls++;
        snapshots.add(
          (snapshot.json['settings'] as Map)['downloadThreads'] as int,
        );
        started[index].complete();
        await release[index].future;
        return writeAppDataSnapshotInline(snapshot);
      };

      appdata.settings['downloadThreads'] = 1;
      final firstSave = appdata.saveData(false);
      final firstFlush = appdata.flushPendingWrites();
      await started[0].future;
      expect(snapshots, [1]);

      appdata.settings['downloadThreads'] = 2;
      final secondSave = appdata.saveData(false);
      final secondFlush = appdata.flushPendingWrites();
      appdata.settings['downloadThreads'] = 3;
      final thirdSave = appdata.saveData(false);
      final thirdFlush = appdata.flushPendingWrites();
      expect(started[1].isCompleted, isFalse);
      expect(snapshots, [1]);

      release[0].complete();
      await started[1].future;
      expect(snapshots, [1, 3]);
      release[1].complete();
      await Future.wait([
        firstSave,
        secondSave,
        thirdSave,
        firstFlush,
        secondFlush,
        thirdFlush,
      ]);

      expect(calls, 2);
      expect(appdata.debugWriteCount, 2);
      expect(
        ((_readJson('${root.path}/appdata.json')['settings']
            as Map))['downloadThreads'],
        3,
      );
      expect(sync.uploads, 0);
    },
  );

  test('failed write keeps content dirty for flush and later saves', () async {
    await seed();
    var attempts = 0;
    var failNext = true;
    appdata.debugWriteExecutor = (snapshot) async {
      attempts++;
      if (failNext) {
        failNext = false;
        throw const FileSystemException('disk full');
      }
      return writeAppDataSnapshotInline(snapshot);
    };

    appdata.settings['downloadThreads'] = 9;
    await expectLater(
      appdata.saveData(false),
      throwsA(isA<FileSystemException>()),
    );
    expect(attempts, 1);
    expect(appdata.debugPersistCount, 0);
    expect(
      ((_readJson('${root.path}/appdata.json')['settings']
          as Map))['downloadThreads'],
      5,
    );

    await appdata.flushPendingWrites();
    expect(attempts, 2);
    expect(appdata.debugPersistCount, 2);
    expect(
      ((_readJson('${root.path}/appdata.json')['settings']
          as Map))['downloadThreads'],
      9,
    );

    failNext = true;
    appdata.settings['downloadThreads'] = 11;
    await expectLater(
      appdata.saveData(false),
      throwsA(isA<FileSystemException>()),
    );
    expect(attempts, 3);
    await appdata.saveData(false);
    expect(attempts, 4);
    expect(
      ((_readJson('${root.path}/appdata.json')['settings']
          as Map))['downloadThreads'],
      11,
    );
  });

  test(
    'flushPendingWrites drains pending high-frequency saves immediately',
    () async {
      await seed();
      appdata.settings['detectedChapterReadingOrder'] = {'c1@src@1': true};
      final save = appdata.saveData(false);
      await Future.wait([save, appdata.flushPendingWrites()]);
      expect(appdata.debugWriteCount, 1);
      expect(appdata.debugPersistCount, 2);
      expect(
        ((_readJson('${root.path}/appdata.json')['settings']
                as Map)['detectedChapterReadingOrder']
            as Map)['c1@src@1'],
        true,
      );
    },
  );

  test('lifecycle pause flushes pending debounced writes', () async {
    await seed();
    final started = Completer<void>();
    final release = Completer<void>();
    appdata.debugWriteExecutor = (snapshot) async {
      if (!started.isCompleted) started.complete();
      await release.future;
      return writeAppDataSnapshotInline(snapshot);
    };

    appdata.settings['readerSpreadOverrides'] = {
      'c1@src@1': {'8': 'pair'},
    };
    final save = appdata.saveData(false);
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.paused,
    );
    await pumpEventQueue();
    expect(started.isCompleted, isTrue);

    release.complete();
    await save;
    expect(appdata.debugPersistCount, 2);
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });

  test('inline fallback writes the same appdata and syncdata files', () async {
    appdata.debugUseIsolateWriter = false;
    await seed();
    appdata.settings['detectedChapterReadingOrder'] = {'c1@src@1': true};
    await appdata.saveData(false);

    final appJson = _readJson('${root.path}/appdata.json');
    final syncJson = _readJson('${root.path}/syncdata.json');
    expect(
      ((appJson['settings'] as Map)['detectedChapterReadingOrder']
          as Map)['c1@src@1'],
      true,
    );
    expect(
      ((syncJson['settings'] as Map)['detectedChapterReadingOrder']
          as Map)['c1@src@1'],
      true,
    );
    expect((syncJson['settings'] as Map)['comicSpecificSettings'], {
      'c1@src': {'enabled': true, 'readerMode': 'gallery'},
    });
  });

  test('scoped and accumulating settings still notify only changed keys', () {
    final listenable = appdata.settings.listenKeys(const [
      'comicSpecificSettings',
      'deviceSpecificSettings',
      'readerSpreadOverrides',
    ]);
    var count = 0;
    void listener() => count++;
    listenable.addListener(listener);
    addTearDown(() => listenable.removeListener(listener));

    appdata.settings.setReaderSetting('c2', 'src2', 'readerMode', 'gallery');
    expect(count, 1);
    appdata.settings.setReaderSetting('c2', 'src2', 'readerMode', 'gallery');
    expect(count, 1);

    appdata.settings['deviceId'] = '';
    appdata.settings.resetDeviceReaderSettings();
    appdata.settings.setDeviceReaderSetting('readerMode', 'webtoon');
    expect(count, 2);
    appdata.settings.setDeviceReaderSetting('readerMode', 'webtoon');
    expect(count, 2);

    appdata.settings['readerSpreadOverrides'] = {
      'c2@src2@1': {'1': 'pair'},
    };
    expect(count, 3);
    appdata.settings['readerSpreadOverrides'] = {
      'c2@src2@1': {'1': 'pair'},
    };
    expect(count, 3);
    expect(appdata.settings['readerSpreadOverrides'], {
      'c2@src2@1': {'1': 'pair'},
    });
  });
}
