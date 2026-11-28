import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/pages/favorites/favorites_page.dart';

import 'support/test_translations.dart';

void main() {
  testWidgets('a long folder name is ellipsized in the folder list', (
    tester,
  ) async {
    await ensureTestTranslations();
    const folderName =
        'A very long favorite folder name that cannot fit in the sidebar';
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('favorite-long-name-'),
    ))!;
    App.dataPath = root.path;
    App.cachePath = root.path;
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    final previousImplicit = Map<String, dynamic>.from(appdata.implicitData);
    appdata.settings['favorites'] = <String>[];
    appdata.implicitData.remove('favoriteFolder');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) async => call.method == 'isMaximized' ? false : null,
    );
    final manager = LocalFavoritesManager();
    manager.close();
    await tester.runAsync(() => manager.init());
    manager.createFolder(folderName);

    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => WindowFrame(child!),
          home: const Scaffold(body: FavoritesPage()),
        ),
      );
      await tester.pumpAndSettle();

      final text = find.byKey(
        const ValueKey('favorites-sidebar-folder-$folderName'),
      );
      expect(text, findsOneWidget);
      final widget = tester.widget<Text>(text);
      expect(widget.maxLines, 1);
      expect(widget.overflow, TextOverflow.ellipsis);
      expect(tester.getSize(text).height, lessThan(30));
    } finally {
      await tester.pumpWidget(const SizedBox());
      manager.close();
      appdata.restoreMemorySnapshot(snapshot);
      appdata.implicitData
        ..clear()
        ..addAll(previousImplicit);
      await tester.runAsync(() => root.delete(recursive: true));
    }
  });
}
