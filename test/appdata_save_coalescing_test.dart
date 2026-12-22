import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

import 'support/temp_dir.dart';

void main() {
  test(
    'rapid saveData calls share one write and keep the final state',
    () async {
      final root = await Directory.systemTemp.createTemp('appdata-coalesce-');
      final previousSettings = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(appdata.toJson())) as Map<String, dynamic>,
      );
      App.dataPath = root.path;
      try {
        appdata.settings['disableSyncFields'] = 'customField';
        appdata.settings['proxy'] = 'secret-proxy';
        appdata.settings['deviceId'] = 'device-x';
        appdata.settings['customField'] = 'not-synced';
        appdata.settings['comicSpecificSettings'] = {
          'c1@src': {
            'enabled': true,
            'customField': 'hidden',
            'readerMode': 'gallery',
          },
        };
        appdata.settings['deviceSpecificSettings'] = {
          'device-x': {'customField': 'hidden2', 'readerMode': 'webtoon'},
        };
        appdata.debugSaveCallCount = 0;
        appdata.debugWriteCount = 0;
        final futures = <Future<void>>[];
        for (var i = 0; i < 50; i++) {
          appdata.settings['downloadThreads'] = i;
          futures.add(appdata.saveData(false));
        }
        await Future.wait(futures);
        expect(appdata.debugSaveCallCount, 50);
        expect(appdata.debugWriteCount, 1);

        final appJson =
            jsonDecode(await File('${root.path}/appdata.json').readAsString())
                as Map<String, dynamic>;
        final syncJson =
            jsonDecode(await File('${root.path}/syncdata.json').readAsString())
                as Map<String, dynamic>;
        final appSettings = appJson['settings'] as Map<String, dynamic>;
        final syncSettings = syncJson['settings'] as Map<String, dynamic>;
        expect(appSettings['downloadThreads'], 49);
        expect(appSettings['customField'], 'not-synced');
        expect(syncSettings['downloadThreads'], 49);
        for (final disabled in [
          'proxy',
          'deviceId',
          'disableSyncFields',
          'customField',
        ]) {
          expect(syncSettings.containsKey(disabled), isFalse, reason: disabled);
        }
        final scoped =
            (syncSettings['comicSpecificSettings'] as Map)['c1@src'] as Map;
        expect(scoped['enabled'], isTrue);
        expect(scoped['readerMode'], 'gallery');
        expect(scoped.containsKey('customField'), isFalse);
        final deviceScoped =
            (syncSettings['deviceSpecificSettings'] as Map)['device-x'] as Map;
        expect(deviceScoped['readerMode'], 'webtoon');
        expect(deviceScoped.containsKey('customField'), isFalse);
        expect(
          (appSettings['comicSpecificSettings']
              as Map)['c1@src']['customField'],
          'hidden',
        );
        expect(syncJson['searchHistory'], appJson['searchHistory']);
        expect(syncJson['searchRecords'], appJson['searchRecords']);
      } finally {
        appdata.restoreMemorySnapshot(previousSettings);
        App.dataPath = root.path;
        appdata.debugSaveCallCount = 0;
        appdata.debugWriteCount = 0;
        await deleteEventually(root);
      }
    },
  );

  test('separate saves outside the debounce window each write', () async {
    final root = await Directory.systemTemp.createTemp('appdata-batches-');
    final previousSettings = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())) as Map<String, dynamic>,
    );
    App.dataPath = root.path;
    try {
      appdata.debugWriteCount = 0;
      await appdata.saveData(false);
      expect(appdata.debugWriteCount, 1);
      await appdata.saveData(false);
      expect(appdata.debugWriteCount, 2);
    } finally {
      appdata.restoreMemorySnapshot(previousSettings);
      await deleteEventually(root);
    }
  });

  test('a failed write does not block later saves', () async {
    final root = await Directory.systemTemp.createTemp('appdata-failure-');
    final previousSettings = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())) as Map<String, dynamic>,
    );
    final blocker = File('${root.path}/blocker')..writeAsStringSync('file');
    final validPath = '${root.path}/data';
    try {
      appdata.debugWriteCount = 0;
      App.dataPath = '${blocker.path}/nested';
      await expectLater(
        appdata.saveData(false),
        throwsA(isA<FileSystemException>()),
      );
      expect(appdata.debugWriteCount, 1);
      App.dataPath = validPath;
      appdata.settings['downloadThreads'] = 7;
      await appdata.saveData(false);
      expect(appdata.debugWriteCount, 2);
      final saved =
          jsonDecode(
                await File('$validPath/appdata.json').readAsString(),
              )['settings']
              as Map<String, dynamic>;
      expect(saved['downloadThreads'], 7);
    } finally {
      appdata.restoreMemorySnapshot(previousSettings);
      await deleteEventually(root);
    }
  });
}
