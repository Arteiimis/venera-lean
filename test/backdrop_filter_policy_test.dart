import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  void setSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(720, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('appbar backdrop filter exists only while scrolled under', (
    tester,
  ) async {
    setSize(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ContentLayout(
          builder: (context, size) => Scaffold(
            appBar: Appbar(title: const Text('Header')),
            body: ListView.builder(
              controller: controller,
              itemCount: 40,
              itemBuilder: (context, index) =>
                  SizedBox(height: 60, child: Text('row-$index')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(BlurEffect), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    controller.jumpTo(120);
    await tester.pump();
    expect(find.byType(BackdropFilter), findsOneWidget);

    controller.jumpTo(0);
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sliver appbar blur degrades to surface at scroll offset zero', (
    tester,
  ) async {
    setSize(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ContentLayout(
          builder: (context, size) => Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                const SliverAppbar(title: Text('Sliver')),
                SliverList.builder(
                  itemCount: 40,
                  itemBuilder: (context, index) =>
                      SizedBox(height: 60, child: Text('row-$index')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(BlurEffect), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    final surface = Theme.of(
      tester.element(find.byType(SliverAppbar)),
    ).colorScheme.surface;
    final idleMaterial = tester
        .widgetList<Material>(
          find.descendant(
            of: find.byType(SliverAppbar),
            matching: find.byType(Material),
          ),
        )
        .firstWhere((material) => material.type != MaterialType.transparency);
    expect(idleMaterial.color, surface);

    controller.jumpTo(80);
    await tester.pump();
    expect(find.byType(BackdropFilter), findsOneWidget);

    controller.jumpTo(0);
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('zero-sigma BlurEffect keeps clipping without BackdropFilter', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: BlurEffect(
            blur: 0,
            borderRadius: BorderRadius.all(Radius.circular(8)),
            child: SizedBox(width: 20, height: 20),
          ),
        ),
      ),
    );
    expect(find.byType(ClipRRect), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
