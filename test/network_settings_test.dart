import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

import 'support/temp_dir.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('storage settings renders the JPEG XL switch with its default', (
    tester,
  ) async {
    expect(appdata.settings[JxlTranscodeService.settingKey], isFalse);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('settings-storage-'),
    ))!;
    App.dataPath = root.path;
    App.cachePath = Directory('${root.path}/cache').path;
    await tester.runAsync(() async {
      CacheManager.instance = null;
      CacheManager();
    });
    try {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: StorageSettings())),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.text('Compress downloaded comics to JPEG XL'.tl),
        findsOneWidget,
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    } finally {
      await tester.runAsync(() async {
        await CacheManager.instance?.close();
        CacheManager.instance = null;
      });
      await deleteTempDirectory(tester, root);
    }
  }, skip: !JxlTranscodeService.supported);
}
