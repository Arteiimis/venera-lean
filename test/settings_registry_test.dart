import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  late Map<String, dynamic> snapshot;

  setUp(() {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
  });

  tearDown(() {
    appdata.restoreMemorySnapshot(snapshot);
  });

  test('registry has nine unique categories in stable order', () {
    expect(
      SettingsRegistry.categories.map((category) => category.id).toList(),
      [
        'reading',
        'appearance',
        'browse',
        'favorites',
        'storage',
        'backup',
        'network',
        'advanced',
        'about',
      ],
    );
    final ids = <String>{};
    for (final category in SettingsRegistry.categories) {
      expect(category.titleKey, isNotEmpty);
      for (final section in category.sections) {
        expect(ids.add(section.id), isTrue, reason: section.id);
        for (final entry in section.entries) {
          expect(ids.add(entry.id), isTrue, reason: entry.id);
          expect(entry.titleKey, isNotEmpty);
        }
      }
    }
  });

  test('registry keys are covered by zh_CN translations', () {
    final translations =
        (jsonDecode(File('assets/translation.json').readAsStringSync())
                as Map)['zh_CN']
            as Map;
    final missing = <String>{};
    void check(String? key) {
      if (key != null && !translations.containsKey(key)) missing.add(key);
    }

    for (final category in SettingsRegistry.categories) {
      check(category.titleKey);
      for (final section in category.sections) {
        check(section.titleKey);
        for (final entry in section.entries) {
          check(entry.titleKey);
          check(entry.subtitleKey);
          check(entry.helpKey);
          for (final label in entry.valueLabels.values) {
            check(label);
          }
        }
      }
    }
    expect(missing, isEmpty);
    expect(translations['On'], isNotEmpty);
    expect(translations['OK'], isNotEmpty);
  });

  test('every registry setting key exists in defaults and is unique', () {
    final keys = <String>{};
    for (final entry in SettingsRegistry.allEntries) {
      final key = entry.settingKey;
      if (key == null) continue;
      expect(Settings.hasDefault(key), isTrue, reason: entry.id);
      expect(keys.add(key), isTrue, reason: 'duplicate key $key');
    }
    expect(keys, contains(Appdata.mainSidebarCollapsedSettingKey));
    expect(
      Settings.defaultValueFor(Appdata.mainSidebarCollapsedSettingKey),
      isFalse,
    );
  });

  test('search matches title, keywords and requires all tokens', () {
    expect(
      SettingsRegistry.search('webdav').map((result) => result.entry.id),
      contains('backup.webdav'),
    );
    expect(
      SettingsRegistry.search('long press').map((result) => result.entry.id),
      containsAll(['reading.longPressZoom', 'reading.longPressZoomPosition']),
    );
    expect(
      SettingsRegistry.search('cache').map((result) => result.entry.id),
      containsAll([
        'storage.cacheSize',
        'storage.cacheLimit',
        'storage.cacheRetention',
        'storage.clearCache',
      ]),
    );
    expect(
      SettingsRegistry.search('sidebar').map((result) => result.entry.id),
      contains('appearance.collapseMainSidebar'),
    );
    expect(
      SettingsRegistry.search('rail').map((result) => result.entry.id),
      contains('appearance.collapseMainSidebar'),
    );
    expect(
      SettingsRegistry.search('侧栏').map((result) => result.entry.id),
      contains('appearance.collapseMainSidebar'),
    );
    expect(SettingsRegistry.search(''), isEmpty);
    expect(SettingsRegistry.search('   '), isEmpty);
    expect(SettingsRegistry.search('zzzz-no-match'), isEmpty);
    expect(SettingsRegistry.search('a', limit: 3), hasLength(3));
  });

  test('search result carries category, section and value label', () {
    final results = SettingsRegistry.search('theme mode');
    final result = results.firstWhere(
      (item) => item.entry.id == 'appearance.themeMode',
    );
    expect(result.category.id, 'appearance');
    expect(result.section.id, 'appearance.theme');
    expect(result.entry.currentValueLabel(), isNotNull);
  });

  test('search hides reading settings disabled by the current mode', () {
    final settings = appdata.settings;
    settings['readerMode'] = 'continuousTopToBottom';
    settings['readerNightMode'] = 'none';
    settings['showChapterComments'] = true;
    List<String> ids(String query) =>
        SettingsRegistry.search(query).map((r) => r.entry.id).toList();

    expect(ids('two-page spread'), isNot(contains('reading.twoPageSpread')));
    expect(
      ids('night mode intensity'),
      isNot(contains('reading.nightModeIntensity')),
    );
    expect(
      ids('comments at chapter end'),
      isNot(contains('reading.chapterCommentsAtEnd')),
    );

    settings['readerMode'] = 'galleryLeftToRight';
    settings['readerNightMode'] = 'dark';
    settings['readerTwoPageSpread'] = false;
    expect(ids('two-page spread'), contains('reading.twoPageSpread'));
    expect(ids('night mode intensity'), contains('reading.nightModeIntensity'));
    expect(
      ids('comments at chapter end'),
      contains('reading.chapterCommentsAtEnd'),
    );
  });

  test('reading search value label follows the effective device scope', () {
    final settings = appdata.settings;
    settings['deviceId'] = 'device-search';
    settings.resetDeviceReaderSettings();
    settings['readerMode'] = 'galleryLeftToRight';
    settings.setEnabledDeviceSpecificSettings(true);
    settings.setDeviceReaderSetting('readerMode', 'continuousTopToBottom');

    final result = SettingsRegistry.search(
      'reading mode',
    ).firstWhere((item) => item.entry.id == 'reading.mode');
    expect(result.entry.currentValueLabel(), 'Gallery (Left to Right)'.tl);
    expect(
      result.entry.currentValueLabel(readerScoped: true),
      'Continuous (Top to Bottom)'.tl,
    );
  });

  test('restorable keys reset preferences but keep identity and accounts', () {
    final settings = appdata.settings;
    final resettable = SettingsRegistry.resettableSettingKeys;
    expect(resettable, contains('theme_mode'));
    expect(resettable, contains('proxy'));
    expect(resettable, contains('customImageProcessing'));
    expect(resettable, contains(Appdata.mainSidebarCollapsedSettingKey));
    expect(resettable, isNot(contains('webdav')));
    expect(resettable, isNot(contains('deviceId')));
    expect(resettable, isNot(contains('dataVersion')));
    expect(resettable, isNot(contains('comicSourceListUrl')));
    expect(resettable, isNot(contains('searchSources')));
    expect(resettable, isNot(contains('explore_pages')));
    expect(resettable, isNot(contains('blockedWords')));
    expect(resettable, isNot(contains('blockedCommentWords')));

    settings['theme_mode'] = 'dark';
    settings['proxy'] = 'direct';
    settings['customImageProcessing'] = 'script';
    settings[Appdata.mainSidebarCollapsedSettingKey] = true;
    settings['readerMode'] = 'galleryTopToBottom';
    settings['webdav'] = ['https://example.invalid', 'user', 'pass'];
    settings['deviceId'] = 'device-keep';
    settings['dataVersion'] = 42;
    settings['comicSourceListUrl'] = 'https://example.invalid/list.json';
    settings['searchSources'] = ['a'];
    settings['blockedWords'] = ['spam'];
    settings['explore_pages'] = ['page'];

    settings.resetKeys(resettable);

    expect(settings['theme_mode'], 'system');
    expect(settings['proxy'], 'system');
    expect(settings['customImageProcessing'], defaultCustomImageProcessing);
    expect(settings[Appdata.mainSidebarCollapsedSettingKey], isFalse);
    expect(settings['readerMode'], 'galleryLeftToRight');
    expect(settings['webdav'], ['https://example.invalid', 'user', 'pass']);
    expect(settings['deviceId'], 'device-keep');
    expect(settings['dataVersion'], 42);
    expect(settings['comicSourceListUrl'], 'https://example.invalid/list.json');
    expect(settings['searchSources'], ['a']);
    expect(settings['blockedWords'], ['spam']);
    expect(settings['explore_pages'], ['page']);
  });

  test('restoring defaults clears this device reader overrides', () {
    final settings = appdata.settings;
    settings['deviceId'] = 'device-defaults';
    settings['readerBackground'] = 'theme';
    settings.resetDeviceReaderSettings();
    settings.setEnabledDeviceSpecificSettings(true);
    settings.setDeviceReaderSetting('readerBackground', 'black');
    settings.setDeviceReaderSetting('reverseChapterOrder', true);

    settings.resetKeys(SettingsRegistry.resettableSettingKeys);
    settings.resetDeviceReaderSettings();

    expect(settings.isDeviceSpecificSettingsEnabled(), isFalse);
    expect(settings.getDeviceReaderSetting('readerBackground'), 'theme');
    expect(settings.getDeviceReaderSetting('reverseChapterOrder'), false);
    expect(settings.hasDeviceReaderOverride('readerBackground'), isFalse);
  });

  test('default values are deep cloned', () {
    final list = Settings.defaultValueFor('blockedWords') as List;
    list.add('mutated');
    final freshList = Settings.defaultValueFor('blockedWords') as List;
    expect(identical(list, freshList), isFalse);
    expect(freshList, isNot(contains('mutated')));
    final map = Settings.defaultValueFor('dnsOverrides') as Map;
    map['example.invalid'] = '127.0.0.1';
    final freshMap = Settings.defaultValueFor('dnsOverrides') as Map;
    expect(identical(map, freshMap), isFalse);
    expect(freshMap, isNot(contains('example.invalid')));
  });
}
