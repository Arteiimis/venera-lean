import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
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

Future<void> _pump(
  WidgetTester tester, {
  double width = 1100,
  double height = 900,
  String? initialCategory,
}) async {
  _setSize(tester, Size(width, height));
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      home: SettingsPage(initialCategory: initialCategory),
    ),
  );
  await tester.pumpAndSettle();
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

  testWidgets('inline desktop shows a default category beside the list', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(ReaderSettings), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('adaptive-detail-settings:reading')),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(ReaderSettings)).width, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact settings entering a category shifts master with parallax',
    (tester) async {
      await _pump(tester, width: 360);
      final masterList = find.byType(ListView);
      final before = tester.getTopLeft(masterList);

      await tester.tap(find.text('About'));
      await tester.pump();
      expect(tester.getTopLeft(masterList), before);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(masterList).dx, lessThan(before.dx));
      await tester.pumpAndSettle();
      expect(find.byType(AboutSettings), findsOneWidget);
      expect(tester.getTopLeft(masterList).dx, closeTo(before.dx - 144, 0.01));

      await tester.tap(find.byTooltip('Back').hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(masterList).dx, lessThan(before.dx));
      await tester.pumpAndSettle();
      expect(find.byType(AboutSettings), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.getTopLeft(masterList), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('inline switching categories replaces the detail pane', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(ReaderSettings), findsOneWidget);
    await tester.tap(find.text('Appearance').first);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettings), findsNothing);
    expect(find.byType(AppearanceSettings), findsOneWidget);

    await tester.tap(find.text('About').first);
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettings), findsOneWidget);
    expect(find.byType(ReaderSettings), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact settings pushes a category and back returns to list', (
    tester,
  ) async {
    await _pump(tester, width: 360);
    expect(find.byType(ReaderSettings), findsNothing);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettings), findsOneWidget);
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettings), findsNothing);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettings), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing preserves the selected category and detail element', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('About').first);
    await tester.pumpAndSettle();
    final detail = find.byType(AboutSettings);
    final before = tester.element(detail);

    tester.view.physicalSize = const Size(800, 900);
    await tester.pump();
    expect(find.byType(AboutSettings), findsOneWidget);
    expect(tester.element(detail), same(before));

    tester.view.physicalSize = const Size(500, 900);
    await tester.pump();
    expect(find.byType(AboutSettings), findsOneWidget);
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
    expect(tester.element(detail), same(before));

    tester.view.physicalSize = const Size(1100, 900);
    await tester.pump();
    expect(find.byType(AboutSettings), findsOneWidget);
    expect(tester.element(detail), same(before));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact back then widening falls back to the default category', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('About').first);
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettings), findsOneWidget);

    tester.view.physicalSize = const Size(500, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettings), findsNothing);
    expect(find.text('Settings'), findsOneWidget);

    tester.view.physicalSize = const Size(1100, 900);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettings), findsOneWidget);
    expect(find.byType(AboutSettings), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('initial category opens directly in compact mode', (
    tester,
  ) async {
    await _pump(tester, width: 360, initialCategory: 'about');
    expect(find.byType(AboutSettings), findsOneWidget);
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AboutSettings), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline detail fills the wide detail pane', (tester) async {
    await _pump(tester, width: 1600);
    final scroll = find.descendant(
      of: find.byType(ReaderSettings),
      matching: find.byType(CustomScrollView),
    );
    expect(tester.getSize(scroll).width, 1600 - AppLayout.secondaryPaneWidth);
    expect(tester.getTopLeft(scroll).dx, AppLayout.secondaryPaneWidth);
    expect(tester.takeException(), isNull);
  });

  testWidgets('default inline detail survives collapsing to compact', (
    tester,
  ) async {
    await _pump(tester);
    final detail = find.byType(ReaderSettings);
    final before = tester.element(detail);

    tester.view.physicalSize = const Size(500, 900);
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
    expect(tester.element(detail), same(before));
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(1100, 900);
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
    expect(tester.element(detail), same(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('category scroll offset survives resizing', (tester) async {
    await _pump(tester, width: 500, height: 320);
    final list = find.byType(ListView).hitTestable();
    await tester.drag(list, const Offset(0, -80));
    await tester.pumpAndSettle();
    final offset = tester.widget<ListView>(list).controller!.offset;
    expect(offset, greaterThan(0));

    tester.view.physicalSize = const Size(1100, 320);
    await tester.pumpAndSettle();
    final inlineList = find.byType(ListView).hitTestable();
    expect(
      tester.widget<ListView>(inlineList).controller!.offset,
      closeTo(offset, 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('category labels wrap at double text scale without overflow', (
    tester,
  ) async {
    _setSize(tester, const Size(1100, 900));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const SettingsPage(initialCategory: 'reading'),
      ),
    );
    await tester.pumpAndSettle();
    final label = find.text('Network & Security');
    expect(label, findsOneWidget);
    expect(tester.widget<Text>(label).maxLines, 2);
    final item = find.ancestor(
      of: label,
      matching: find.byType(SidebarNavItem),
    );
    expect(tester.getRect(item).height, greaterThan(48));
    expect(tester.takeException(), isNull);
  });
}
