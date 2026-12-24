import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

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
    appdata.settings['proxy'] = 'system';
  });

  tearDown(() {
    appdata.restoreMemorySnapshot(snapshot);
    appdata.implicitData
      ..clear()
      ..addAll(implicitSnapshot);
  });

  testWidgets('leaving a modified form asks before discarding changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const SettingsPage(initialCategory: 'network'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Proxy'));
    await tester.pumpAndSettle();
    expect(find.byType(ProxySettingsPage), findsOneWidget);

    await tester.tap(find.text('Manual').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Host'),
      'proxy.example.com',
    );
    await tester.pump();

    await tester.tap(
      find.descendant(
        of: find.byType(ProxySettingsPage),
        matching: find.byTooltip('Back'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Discard changes?'.tl), findsOneWidget);

    await tester.tap(find.text('Cancel'.tl));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ProxySettingsPage), findsOneWidget);
    expect(appdata.settings['proxy'], 'system');

    await tester.tap(
      find.descendant(
        of: find.byType(ProxySettingsPage),
        matching: find.byTooltip('Back'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Discard'.tl));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ProxySettingsPage), findsNothing);
    expect(appdata.settings['proxy'], 'system');
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline category switch confirms before discarding a subpage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const SettingsPage(initialCategory: 'network'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Proxy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Host'),
      'proxy.example.com',
    );
    await tester.pump();

    await tester.tap(find.text('Appearance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Discard changes?'.tl), findsOneWidget);
    await tester.tap(find.text('Cancel'.tl));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ProxySettingsPage), findsOneWidget);

    await tester.tap(find.text('Appearance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Discard'.tl));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ProxySettingsPage), findsNothing);
    expect(find.byType(AppearanceSettings), findsOneWidget);
    expect(appdata.settings['proxy'], 'system');
    expect(tester.takeException(), isNull);
  });
}
