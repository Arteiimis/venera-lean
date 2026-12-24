import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

import 'support/temp_dir.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> snapshot;
  late Directory root;

  setUpAll(AppTranslation.init);

  setUp(() async {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    root = await Directory.systemTemp.createTemp('settings-slider-');
    App.dataPath = root.path;
    appdata.debugSaveCallCount = 0;
    appdata.debugWriteCount = 0;
  });

  tearDown(() async {
    appdata.restoreMemorySnapshot(snapshot);
    appdata.debugSaveCallCount = 0;
    appdata.debugWriteCount = 0;
    await deleteEventually(root);
  });

  testWidgets('slider drag keeps a local draft and commits once on release', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    appdata.settings['comicTileScale'] = 1.0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const SettingsPage(initialCategory: 'appearance'),
      ),
    );
    await tester.pumpAndSettle();
    final sliderFinder = find.byType(Slider);
    expect(sliderFinder, findsOneWidget);
    final rect = tester.getRect(sliderFinder);
    final gesture = await tester.startGesture(
      Offset(rect.center.dx, rect.center.dy),
    );
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(appdata.settings['comicTileScale'], 1.0);
    expect(appdata.debugSaveCallCount, 0);

    await gesture.up();
    await tester.pump();
    expect(appdata.settings['comicTileScale'], greaterThan(1.0));
    expect(appdata.debugSaveCallCount, 1);
    await tester.runAsync(() => appdata.flushPendingWrites());
    expect(appdata.debugWriteCount, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
