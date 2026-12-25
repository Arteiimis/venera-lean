import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/theme_colors.dart';
import 'package:venera/pages/categories_page.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/pages/main_page.dart';
import 'package:venera/pages/settings/settings_page.dart';

import 'support/test_translations.dart';

Future<void> _openSettings(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(Colors.blue, null, null, Brightness.light),
      home: const MainPage(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.settings).hitTestable());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

void main() {
  late Map<String, dynamic> snapshot;
  late Map<String, dynamic> implicitSnapshot;

  setUpAll(ensureTestTranslations);

  setUp(() {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    implicitSnapshot = Map<String, dynamic>.from(appdata.implicitData);
    appdata.settings['initialPage'] = '3';
    appdata.settings['categories'] = <String>[];
    appdata.settings['explore_pages'] = <String>[];
  });

  tearDown(() {
    appdata.restoreMemorySnapshot(snapshot);
    appdata.implicitData
      ..clear()
      ..addAll(implicitSnapshot);
  });

  testWidgets('shell only exposes background tasks and settings actions', (
    tester,
  ) async {
    appdata.settings['initialPage'] = '0';
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: MainPage()));
    await tester.pumpAndSettle();
    for (final width in [1200.0, 360.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Background tasks'), findsOneWidget);
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(find.byTooltip('Customize home'), findsNothing);
      expect(find.byTooltip('Search'), findsNothing);
    }
    await tester.tap(find.byIcon(Icons.explore_outlined).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Background tasks'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.byTooltip('Search'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide MainPage starts on Home without missing Material', (
    tester,
  ) async {
    appdata.settings['initialPage'] = '0';
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Colors.blue, null, null, Brightness.light),
        home: const MainPage(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(HomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide sidebar settings action fades into the content pane', (
    tester,
  ) async {
    await _openSettings(tester, 1200);
    final page = find.byType(SettingsPage);
    expect(page, findsOneWidget);
    final fades = find
        .ancestor(of: page, matching: find.byType(FadeTransition))
        .evaluate()
        .map((element) => element.widget as FadeTransition);
    expect(
      fades.any((fade) => fade.opacity.value > 0 && fade.opacity.value < 1),
      isTrue,
    );
    final slides = find
        .ancestor(of: page, matching: find.byType(SlideTransition))
        .evaluate()
        .map((element) => element.widget as SlideTransition);
    expect(slides.every((slide) => slide.position.value.dx == 0), isTrue);
    final rootSlides = find
        .ancestor(
          of: find.byType(CategoriesPage),
          matching: find.byType(SlideTransition),
        )
        .evaluate()
        .map((element) => (element.widget as SlideTransition).position.value);
    expect(rootSlides.every((offset) => offset.dx == 0), isTrue);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching from sidebar page back to a main tab only fades', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Colors.blue, null, null, Brightness.light),
        home: const MainPage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);

    await tester.tap(find.byIcon(Icons.explore_outlined).hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(SettingsPage), findsOneWidget);
    final slides = find
        .byType(SlideTransition)
        .evaluate()
        .map((element) => element.widget as SlideTransition);
    expect(slides.every((slide) => slide.position.value.dx == 0), isTrue);
    final fades = find
        .ancestor(
          of: find.byType(SettingsPage),
          matching: find.byType(FadeTransition),
        )
        .evaluate()
        .map((element) => element.widget as FadeTransition);
    expect(
      fades.any((fade) => fade.opacity.value > 0 && fade.opacity.value < 1),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.byType(ExplorePage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'switching tabs from a sidebar page skips the old tab cross-fade',
    (tester) async {
      appdata.settings['initialPage'] = '2';
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Colors.blue, null, null, Brightness.light),
          home: const MainPage(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExplorePage), findsOneWidget);
      await tester.tap(find.byIcon(Icons.settings).hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);

      await tester.tap(find.byIcon(Icons.category_outlined).hitTestable());
      await tester.pump();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.byType(ExplorePage), findsNothing);
      final categoriesFade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byType(CategoriesPage),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(categoriesFade.opacity.value, 1);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byType(CategoriesPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact sidebar settings action still slides in', (
    tester,
  ) async {
    await _openSettings(tester, 360);
    final page = find.byType(SettingsPage);
    expect(page, findsOneWidget);
    final slides = find
        .ancestor(of: page, matching: find.byType(SlideTransition))
        .evaluate()
        .map((element) => element.widget as SlideTransition);
    expect(
      slides.any(
        (slide) => slide.position.value.dx > 0 && slide.position.value.dx < 1,
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
