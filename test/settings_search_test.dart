import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> snapshot;
  late Map<String, dynamic> implicitSnapshot;

  setUpAll(AppTranslation.init);

  setUp(() {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    implicitSnapshot = Map<String, dynamic>.from(appdata.implicitData);
    appdata.settings['language'] = 'en-US';
  });

  tearDown(() {
    appdata.restoreMemorySnapshot(snapshot);
    appdata.implicitData
      ..clear()
      ..addAll(implicitSnapshot);
  });

  testWidgets('searching opens a category and expands the matched section', (
    tester,
  ) async {
    _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'preload');
    await tester.pumpAndSettle();
    final result = find.byKey(
      const ValueKey('settings-search-reading.preloadImages'),
    );
    expect(result, findsOneWidget);
    expect(find.textContaining('Reading › Advanced'), findsOneWidget);

    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettings), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-entry-reading.preloadImages')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-search-reading.preloadImages')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('search result switches category and shows empty state', (
    tester,
  ) async {
    _setSize(tester, const Size(1100, 800));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();

    final searchField = find.byType(TextField);
    await tester.enterText(searchField, 'webdav');
    await tester.pumpAndSettle();
    final webdav = find.byKey(const ValueKey('settings-search-backup.webdav'));
    expect(webdav, findsOneWidget);
    await tester.tap(webdav);
    await tester.pumpAndSettle();
    expect(find.byType(BackupSettings), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-entry-backup.webdav')),
      findsOneWidget,
    );

    await tester.enterText(searchField, 'no-such-setting');
    await tester.pumpAndSettle();
    expect(find.text('No matching settings'.tl), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl+F focuses the settings search field', (tester) async {
    _setSize(tester, const Size(1100, 800));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode?.hasFocus, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(field.focusNode?.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });
}
