import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/motion.dart';
import 'package:venera/foundation/theme_colors.dart';
import 'package:venera/init.dart';
import 'package:venera/main.dart';
import 'package:venera/pages/settings/theme_color_dialog.dart';
import 'package:venera/utils/translations.dart';

class _ThemeCounter extends StatelessWidget {
  const _ThemeCounter({
    required this.label,
    required this.counts,
    required this.useTheme,
  });

  final String label;
  final Map<String, int> counts;
  final bool useTheme;

  @override
  Widget build(BuildContext context) {
    if (useTheme) {
      Theme.of(context);
    }
    counts[label] = (counts[label] ?? 0) + 1;
    return Text(label);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  Map<String, dynamic> snapshot() =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(appdata.toJson())));

  late Map<String, dynamic> initialSnapshot;
  setUp(() {
    initialSnapshot = snapshot();
  });
  tearDown(() {
    appdata.restoreMemorySnapshot(initialSnapshot);
  });

  test('settings key subscriptions isolate keys and keep ChangeNotifier', () {
    final home = appdata.settings.listen<dynamic>('homeLayout');
    final layout = appdata.settings.listenKeys(const ['homeLayout']);
    final explore = appdata.settings.listenKeys(const ['explore_pages']);
    var homeCount = 0;
    var layoutCount = 0;
    var exploreCount = 0;
    var globalCount = 0;
    void onHome() => homeCount++;
    void onLayout() => layoutCount++;
    void onExplore() => exploreCount++;
    void onGlobal() => globalCount++;
    home.addListener(onHome);
    layout.addListener(onLayout);
    explore.addListener(onExplore);
    appdata.settings.addListener(onGlobal);
    addTearDown(() {
      home.removeListener(onHome);
      layout.removeListener(onLayout);
      explore.removeListener(onExplore);
      appdata.settings.removeListener(onGlobal);
    });

    appdata.settings['readerScrollSpeed'] = 1.5;
    expect(homeCount, 0);
    expect(layoutCount, 0);
    expect(exploreCount, 0);
    expect(globalCount, 1);

    appdata.settings['homeLayout'] = <String, dynamic>{
      'order': ['search'],
    };
    expect(homeCount, 1);
    expect(layoutCount, 1);
    expect(exploreCount, 0);
    expect(globalCount, 2);

    appdata.settings['homeLayout'] = <String, dynamic>{
      'order': ['search'],
    };
    expect(homeCount, 1);
    expect(layoutCount, 1);
    expect(globalCount, 3);

    appdata.settings['explore_pages'] = ['Catalog'];
    expect(homeCount, 1);
    expect(layoutCount, 1);
    expect(exploreCount, 1);
    expect(globalCount, 4);
  });

  test('snapshot restore only notifies keys whose values changed', () {
    final home = appdata.settings.listenKeys(const ['homeLayout']);
    final explore = appdata.settings.listenKeys(const ['explore_pages']);
    var homeCount = 0;
    var exploreCount = 0;
    void onHome() => homeCount++;
    void onExplore() => exploreCount++;
    home.addListener(onHome);
    explore.addListener(onExplore);
    addTearDown(() {
      home.removeListener(onHome);
      explore.removeListener(onExplore);
    });

    final saved = snapshot();
    final restoredSettings = Map<String, dynamic>.from(
      saved['settings'] as Map,
    );
    restoredSettings['homeLayout'] = <String, dynamic>{
      'order': ['history'],
    };
    saved['settings'] = restoredSettings;
    appdata.restoreMemorySnapshot(saved);

    expect(homeCount, 1);
    expect(exploreCount, 0);
  });

  testWidgets('unrelated settings keys do not rebuild subscribed widgets', (
    tester,
  ) async {
    final layout = appdata.settings.listenKeys(const ['homeLayout']);
    final explore = appdata.settings.listenKeys(const ['explore_pages']);
    var layoutBuilds = 0;
    var exploreBuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            ListenableBuilder(
              listenable: layout,
              builder: (context, _) {
                layoutBuilds++;
                return const Text('layout');
              },
            ),
            ListenableBuilder(
              listenable: explore,
              builder: (context, _) {
                exploreBuilds++;
                return const Text('explore');
              },
            ),
          ],
        ),
      ),
    );
    expect(layoutBuilds, 1);
    expect(exploreBuilds, 1);

    appdata.settings['readerScrollSpeed'] = 2.0;
    await tester.pump();
    expect(layoutBuilds, 1);
    expect(exploreBuilds, 1);

    appdata.settings['homeLayout'] = <String, dynamic>{
      'order': ['history'],
    };
    await tester.pump();
    expect(layoutBuilds, 2);
    expect(exploreBuilds, 1);

    appdata.settings['explore_pages'] = ['Page'];
    await tester.pump();
    expect(layoutBuilds, 2);
    expect(exploreBuilds, 2);
  });

  test('theme memoizes by seeds, brightness and font configuration', () {
    resetThemeCacheStats();
    final light = buildAppTheme(
      const Color(0xff0000ff),
      null,
      null,
      Brightness.light,
    );
    final lightAgain = buildAppTheme(
      const Color(0xff0000ff),
      null,
      null,
      Brightness.light,
    );
    expect(identical(light, lightAgain), isTrue);
    expect(themeBuildCount, 1);

    final dark = buildAppTheme(
      const Color(0xff0000ff),
      null,
      null,
      Brightness.dark,
    );
    expect(identical(dark, light), isFalse);
    expect(themeBuildCount, 2);

    buildAppTheme(
      const Color(0xff0000ff),
      const Color(0xffff0000),
      null,
      Brightness.light,
    );
    expect(themeBuildCount, 3);

    final green = buildAppTheme(
      const Color(0xff00ff00),
      null,
      null,
      Brightness.light,
    );
    expect(themeBuildCount, 4);
    expect(green.colorScheme.primary, isNot(light.colorScheme.primary));

    appdata.settings['color'] = 'custom';
    appdata.settings['customThemeColor'] = 0xff123456;
    final first = buildAppTheme(
      resolveThemeColor(
        appdata.settings['color'],
        appdata.settings['customThemeColor'],
      ),
      null,
      null,
      Brightness.light,
    );
    appdata.settings['customThemeColor'] = 0xff00aa55;
    final second = buildAppTheme(
      resolveThemeColor(
        appdata.settings['color'],
        appdata.settings['customThemeColor'],
      ),
      null,
      null,
      Brightness.light,
    );
    expect(identical(first, second), isFalse);
    expect(second.colorScheme.primary, isNot(first.colorScheme.primary));
    expect(themeBuildCount, 6);
  });

  testWidgets('custom color preview recomputes when a slider is released', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  const ThemeColorDialog(initialColor: Color(0xff2196f3)),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    Color previewColor() {
      final container = tester
          .widgetList<Container>(find.byType(Container))
          .firstWhere(
            (widget) =>
                widget.decoration is BoxDecoration &&
                (widget.decoration! as BoxDecoration).borderRadius ==
                    BorderRadius.circular(12),
          );
      return (container.decoration! as BoxDecoration).color!;
    }

    final initial = previewColor();
    final slider = find.byType(Slider).first;
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(previewColor(), initial);
    await gesture.up();
    await tester.pump();
    expect(previewColor(), isNot(initial));
  });

  testWidgets(
    'theme changes propagate to Theme dependents without rebuilding others',
    (tester) async {
      final saved = snapshot();
      final previousErrorBuilder = ErrorWidget.builder;
      appdata.settings['color'] = 'system';
      appdata.settings['theme_mode'] = 'system';
      appdata.settings['language'] = 'en-US';
      final dynamicColor = ValueNotifier<ColorScheme?>(null);

      addTearDown(() {
        ErrorWidget.builder = previousErrorBuilder;
        appdata.restoreMemorySnapshot(saved);
      });

      await tester.pumpWidget(
        MyApp(
          initializationFailure: const InitializationFailure(
            stage: 'test',
            error: 'boom',
            stackTrace: StackTrace.empty,
          ),
          dynamicColor: dynamicColor,
        ),
      );
      await tester.pump();
      expect(find.text('Initialization failed'), findsOneWidget);

      final counts = <String, int>{};
      final page = Column(
        children: [
          _ThemeCounter(label: 'theme', counts: counts, useTheme: true),
          _ThemeCounter(label: 'plain', counts: counts, useTheme: false),
        ],
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => page)));
      await tester.pumpAndSettle();
      expect(counts['theme'], isNotNull);
      expect(counts['plain'], isNotNull);

      final plainBeforeTheme = counts['plain']!;
      final themeBeforeTheme = counts['theme']!;
      final blue = tester.widget<MaterialApp>(find.byType(MaterialApp)).theme;
      appdata.settings['color'] = 'red';
      await tester.pump();
      expect(
        tester
            .widget<MaterialApp>(find.byType(MaterialApp))
            .themeAnimationDuration,
        AppMotion.standardDuration,
      );
      await tester.pumpAndSettle();
      final red = tester.widget<MaterialApp>(find.byType(MaterialApp)).theme;
      expect(identical(red, blue), isFalse);
      expect(counts['theme'], greaterThan(themeBeforeTheme));
      expect(counts['plain'], plainBeforeTheme);

      appdata.settings['color'] = 'system';
      await tester.pumpAndSettle();
      final plainBeforeDynamic = counts['plain']!;
      final dynamicScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xff00aa55),
      );
      dynamicColor.value = dynamicScheme;
      await tester.pump();
      final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(materialApp.themeAnimationDuration, Duration.zero);
      final expected = buildAppTheme(
        dynamicScheme.primary,
        dynamicScheme.secondary,
        dynamicScheme.tertiary,
        Brightness.light,
      );
      expect(identical(materialApp.theme, expected), isTrue);
      expect(counts['plain'], plainBeforeDynamic);

      final plainBeforeLanguage = counts['plain']!;
      appdata.settings['language'] = 'zh-CN';
      await tester.pump();
      await tester.pump();
      expect(counts['plain'], greaterThan(plainBeforeLanguage));
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
        const Locale('zh', 'CN'),
      );

      await tester.pumpWidget(const SizedBox());
      dynamicColor.dispose();
      ErrorWidget.builder = previousErrorBuilder;
      appdata.restoreMemorySnapshot(saved);
    },
  );
}
