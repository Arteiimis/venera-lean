import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/settings_tiles.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

import 'support/temp_dir.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> snapshot;
  late Directory root;

  setUp(() async {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    root = await Directory.systemTemp.createTemp('settings-scope-');
    App.dataPath = root.path;
    App.cachePath = '${root.path}/cache';
  });

  tearDown(() async {
    appdata.restoreMemorySnapshot(snapshot);
    await appdata.flushPendingWrites();
    await deleteEventually(root);
  });

  test('global reset restores the default value', () async {
    final settings = appdata.settings;
    settings['theme_mode'] = 'dark';
    final binding = const SettingBinding(key: 'theme_mode');
    expect(binding.isModified, isTrue);
    expect(binding.read(), 'dark');
    binding.reset();
    expect(binding.read(), 'system');
    expect(binding.isModified, isFalse);
    await appdata.flushPendingWrites();
  });

  test(
    'scoped reset removes overrides and falls back to the parent scope',
    () async {
      final settings = appdata.settings;
      const comicId = 'scope-test-comic';
      const sourceKey = 'scope-test-source';
      settings['deviceId'] = 'scope-test-device';
      settings.resetDeviceReaderSettings();
      settings.resetComicReaderSettings('$comicId@$sourceKey');
      settings['readerBackground'] = 'white';

      settings.setEnabledDeviceSpecificSettings(true);
      settings.setDeviceReaderSetting('readerBackground', 'gray');
      expect(settings.hasDeviceReaderOverride('readerBackground'), isTrue);

      settings.setEnabledComicSpecificSettings(comicId, sourceKey, true);
      settings.setReaderSetting(
        comicId,
        sourceKey,
        'readerBackground',
        'black',
      );
      expect(
        settings.hasComicReaderOverride(comicId, sourceKey, 'readerBackground'),
        isTrue,
      );

      final comicBinding = const SettingBinding(
        key: 'readerBackground',
        scope: SettingScope.comic,
        comicId: comicId,
        comicSource: sourceKey,
      );
      expect(comicBinding.read(), 'black');
      expect(comicBinding.isModified, isTrue);
      comicBinding.reset();
      expect(comicBinding.isModified, isFalse);
      expect(comicBinding.read(), 'gray');
      expect(
        settings.hasComicReaderOverride(comicId, sourceKey, 'readerBackground'),
        isFalse,
      );

      final deviceBinding = const SettingBinding(
        key: 'readerBackground',
        scope: SettingScope.device,
      );
      expect(deviceBinding.read(), 'gray');
      expect(deviceBinding.isModified, isTrue);
      deviceBinding.reset();
      expect(deviceBinding.isModified, isFalse);
      expect(deviceBinding.read(), 'white');
      expect(settings.hasDeviceReaderOverride('readerBackground'), isFalse);

      await appdata.flushPendingWrites();
    },
  );

  test('reader-scoped overrides resolve for every scoped reader key', () async {
    const keys = [
      'quickCollectImage',
      'enableLongPressToZoom',
      'longPressZoomPosition',
      'showPageNumberInReader',
      'hideDuplicateChapters',
      'preloadImageCount',
      'showSystemStatusBar',
      'reverseChapterOrder',
    ];
    const comicId = 'scope-keys-comic';
    const sourceKey = 'scope-keys-source';
    final settings = appdata.settings;
    settings['deviceId'] = 'scope-keys-device';
    settings.resetDeviceReaderSettings();
    settings.resetComicReaderSettings('$comicId@$sourceKey');
    settings.setEnabledDeviceSpecificSettings(true);
    settings.setEnabledComicSpecificSettings(comicId, sourceKey, true);

    for (final key in keys) {
      settings.setDeviceReaderSetting(key, 'device-$key');
      expect(settings.getDeviceReaderSetting(key), 'device-$key', reason: key);
      expect(
        settings.getReaderSetting(comicId, sourceKey, key),
        'device-$key',
        reason: key,
      );
      settings.setReaderSetting(comicId, sourceKey, key, 'comic-$key');
      expect(
        settings.getReaderSetting(comicId, sourceKey, key),
        'comic-$key',
        reason: key,
      );
    }
    await appdata.flushPendingWrites();
  });
}
