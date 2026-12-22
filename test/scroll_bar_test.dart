import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

void main() {
  testWidgets('dragging without a label does not rebuild the scrollbar', (
    tester,
  ) async {
    final controller = ScrollController();
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is AppScrollBar) builds++;
    };
    addTearDown(() {
      debugOnRebuildDirtyWidget = previous;
      controller.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScrollBar(
            controller: controller,
            child: ListView.builder(
              controller: controller,
              itemExtent: 100,
              itemCount: 100,
              itemBuilder: (_, index) => Text('Item $index'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final thumb = find
        .ancestor(
          of: find.byIcon(Icons.arrow_drop_down),
          matching: find.byType(CustomPaint),
        )
        .first;
    final gesture = await tester.startGesture(tester.getCenter(thumb));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pumpAndSettle();
    final offsetBefore = controller.offset;
    builds = 0;
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(0, 5));
      await tester.pump();
      await tester.pump();
    }
    expect(controller.offset, greaterThan(offsetBefore));
    expect(builds, 0);
    await gesture.up();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the drag label only rebuilds when its date changes', (
    tester,
  ) async {
    final controller = ScrollController();
    var barBuilds = 0;
    var labelBuilds = 0;
    var labelCalls = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is AppScrollBar) barBuilds++;
      final widget = element.widget;
      if (widget is Text && widget.data == '2026-10-10') labelBuilds++;
    };
    addTearDown(() {
      debugOnRebuildDirtyWidget = previous;
      controller.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScrollBar(
            controller: controller,
            dragLabelBuilder: () {
              labelCalls++;
              return '2026-10-10';
            },
            child: ListView.builder(
              controller: controller,
              itemExtent: 100,
              itemCount: 100,
              itemBuilder: (_, index) => Text('Item $index'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.arrow_drop_down)),
    );
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await tester.pump();
    expect(find.text('2026-10-10'), findsOneWidget);
    barBuilds = 0;
    labelBuilds = 0;
    labelCalls = 0;
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 5));
      await tester.pump();
      await tester.pump();
    }
    expect(barBuilds, 0);
    expect(labelCalls, greaterThan(0));
    expect(labelBuilds, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('2026-10-10'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
