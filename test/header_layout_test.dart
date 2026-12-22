import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/utils/translations.dart';

Future<void> _pumpAppbar(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: ContentLayout(
        builder: (context, size) => Scaffold(
          appBar: Appbar(title: Text('Header')),
          body: Text(size.name),
        ),
      ),
    ),
  );
}

Future<void> _pumpSliver(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: ContentLayout(
        builder: (context, size) => Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverAppbar(title: const Text('Sliver')),
              SliverFillRemaining(child: Text(size.name)),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('appbar is 52px and switches style at content breakpoints', (
    tester,
  ) async {
    await _pumpAppbar(tester, 500);
    expect(tester.getSize(find.byType(Appbar)).height, 52);
    expect(find.text(ContentSize.compact.name), findsOneWidget);
    expect(find.byType(BlurEffect), findsNothing);

    tester.view.physicalSize = const Size(600, 800);
    await tester.pump();
    expect(tester.getSize(find.byType(Appbar)).height, 52);
    expect(find.text(ContentSize.regular.name), findsOneWidget);
    expect(find.byType(BlurEffect), findsOneWidget);

    tester.view.physicalSize = const Size(720, 800);
    await tester.pump();
    expect(tester.getSize(find.byType(Appbar)).height, 52);
    expect(find.text(ContentSize.wide.name), findsOneWidget);
    expect(find.byType(BlurEffect), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'sliver appbar is 52px and switches style at content breakpoints',
    (tester) async {
      await _pumpSliver(tester, 500);
      expect(tester.getSize(find.byType(AppHeaderContent)).height, 52);
      expect(find.text(ContentSize.compact.name), findsOneWidget);
      expect(find.byType(BlurEffect), findsNothing);

      tester.view.physicalSize = const Size(720, 800);
      await tester.pump();
      expect(tester.getSize(find.byType(AppHeaderContent)).height, 52);
      expect(find.text(ContentSize.wide.name), findsOneWidget);
      expect(find.byType(BlurEffect), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('detail scope controls automatic back buttons', (tester) async {
    var backs = 0;
    tester.view.physicalSize = const Size(800, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: Appbar(title: const Text('Detail'), leading: null),
          body: const SizedBox(),
        ),
      ),
    );
    expect(find.byTooltip('Back'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: DetailPaneScope(
          onBack: () => backs++,
          child: Scaffold(
            appBar: const Appbar(title: Text('Detail')),
            body: CustomScrollView(
              slivers: [
                const SliverAppbar(title: Text('Sliver Detail')),
                SliverFillRemaining(child: const SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('Back'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Back').first);
    expect(backs, 1);

    await tester.pumpWidget(
      MaterialApp(
        home: DetailPaneScope(
          onBack: null,
          child: Scaffold(
            appBar: const Appbar(title: Text('Detail')),
            body: CustomScrollView(
              slivers: [
                const SliverAppbar(title: Text('Sliver Detail')),
                SliverFillRemaining(child: const SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('Back'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('appbar keeps explicit background colors in blur and shadow', (
    tester,
  ) async {
    const customColor = Color(0xFF112233);
    tester.view.physicalSize = const Size(800, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<Color?> pump(Color? backgroundColor) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ContentLayout(
            builder: (context, _) => Scaffold(
              appBar: Appbar(
                title: const Text('Dialog'),
                backgroundColor: backgroundColor,
              ),
              body: const SizedBox(),
            ),
          ),
        ),
      );
      final materials = find.descendant(
        of: find.byType(Appbar),
        matching: find.byType(Material),
      );
      return tester
          .widgetList<Material>(materials)
          .firstWhere((m) => m.type != MaterialType.transparency)
          .color;
    }

    expect(await pump(Colors.transparent), Colors.transparent);
    expect(await pump(customColor), customColor);

    tester.view.physicalSize = const Size(500, 800);
    await tester.pump();
    expect(await pump(Colors.transparent), isNot(Colors.transparent));
    expect(await pump(customColor), customColor);
  });
}
