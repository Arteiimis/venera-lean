import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/settings_tiles.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_layout.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> snapshot;

  setUpAll(AppTranslation.init);

  setUp(() {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    appdata.settings['language'] = 'en-US';
    appdata.settings['proxy'] = 'system';
  });

  tearDown(() {
    appdata.restoreMemorySnapshot(snapshot);
  });

  testWidgets('settings content fills the wide detail pane', (tester) async {
    const screenWidth = 1600.0;
    tester.view.physicalSize = const Size(screenWidth, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const SettingsPage(initialCategory: 'reading'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettings), findsOneWidget);

    final detailWidth = screenWidth - AppLayout.secondaryPaneWidth;
    final gutter = AppLayout.pageGutter;
    final categoryTile = find
        .descendant(
          of: find.byType(ReaderSettings),
          matching: find.byType(SettingsSwitchTile),
        )
        .first;
    expect(tester.getSize(categoryTile).width, detailWidth - 2 * gutter);
    expect(
      tester.getTopLeft(categoryTile).dx,
      AppLayout.secondaryPaneWidth + gutter,
    );

    await tester.tap(find.text('Network & Security'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proxy'));
    await tester.pumpAndSettle();
    expect(find.byType(ProxySettingsPage), findsOneWidget);

    final content = find.descendant(
      of: find.byType(ProxySettingsPage),
      matching: find.byType(RadioGroup<String>),
    );
    expect(content, findsOneWidget);
    expect(tester.getSize(content).width, detailWidth - 2 * gutter);
    expect(
      tester.getTopLeft(content).dx,
      AppLayout.secondaryPaneWidth + gutter,
    );
    expect(tester.takeException(), isNull);
  });
}
