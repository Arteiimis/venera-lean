import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/utils/opencc.dart';
import 'package:venera/utils/tags_translation.dart';

import 'temp_dir.dart';
import 'test_translations.dart';

bool _searchAssetsLoaded = false;

class FavoritesTestHarness {
  FavoritesTestHarness._({
    required this.root,
    required this.manager,
    required Map<String, dynamic> snapshot,
    required Map<String, dynamic> implicit,
    required this.sourceKeys,
  }) : _snapshot = snapshot,
       _implicit = implicit;

  final Directory root;

  final LocalFavoritesManager manager;

  final Map<String, dynamic> _snapshot;

  final Map<String, dynamic> _implicit;

  final List<String> sourceKeys;

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (final key in sourceKeys) {
      ComicSourceManager().remove(key);
    }
    manager.close();
    appdata.restoreMemorySnapshot(_snapshot);
    appdata.implicitData
      ..clear()
      ..addAll(_implicit);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      null,
    );
    await deleteTempDirectory(tester, root);
  }
}

Future<FavoritesTestHarness> setUpFavoritesHarness(
  WidgetTester tester, {
  required double width,
  List<String> folders = const [],
  Map<String, dynamic> implicitData = const {},
  Map<String, dynamic> settings = const {},
  List<ComicSource> sources = const [],
}) async {
  await ensureTestTranslations();
  if (!_searchAssetsLoaded) {
    await tester.runAsync(OpenCC.init);
    await tester.runAsync(TagsTranslation.readData);
    _searchAssetsLoaded = true;
  }
  final root = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('favorites-test-'),
  ))!;
  App.dataPath = root.path;
  App.cachePath = root.path;
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final snapshot = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(appdata.toJson())),
  );
  final implicit = Map<String, dynamic>.from(appdata.implicitData);
  appdata.settings['favorites'] = <String>[];
  for (final entry in settings.entries) {
    appdata.settings[entry.key] = entry.value;
  }
  appdata.implicitData.remove('favoritesWideSelection');
  appdata.implicitData.addAll(implicitData);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => root.path,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('window_manager'),
    (call) async => call.method == 'isMaximized' ? false : null,
  );
  final manager = LocalFavoritesManager();
  manager.close();
  await tester.runAsync(manager.init);
  for (final folder in folders) {
    manager.createFolder(folder);
  }
  for (final source in sources) {
    ComicSourceManager().add(source);
  }
  return FavoritesTestHarness._(
    root: root,
    manager: manager,
    snapshot: snapshot,
    implicit: implicit,
    sourceKeys: [for (final source in sources) source.key],
  );
}
