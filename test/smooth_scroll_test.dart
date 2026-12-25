import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';

Widget _buildScrollView(ScrollController controller) {
  return MaterialApp(
    home: SmoothScrollProvider(
      controller: controller,
      builder: (context, controller, physics) {
        return CustomScrollView(
          controller: controller,
          physics: physics,
          slivers: [
            SliverList.builder(
              itemCount: 200,
              itemBuilder: (context, index) {
                return SizedBox(height: 50, child: Text('item $index'));
              },
            ),
          ],
        );
      },
    ),
  );
}

Future<TestPointer> _hoverMouse(WidgetTester tester) async {
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(CustomScrollView))),
  );
  return pointer;
}

void main() {
  testWidgets('single wheel notch eases to target', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_buildScrollView(controller));
    final pointer = await _hoverMouse(tester);

    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    expect(controller.offset, 0);

    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.offset, greaterThan(0));
    expect(controller.offset, lessThan(100));

    await tester.pumpAndSettle();
    expect(controller.offset, moreOrLessEquals(100));
  });

  testWidgets('rapid wheel burst tracks accumulated input without overshoot', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_buildScrollView(controller));
    final pointer = await _hoverMouse(tester);

    for (var i = 0; i < 12; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.pump(const Duration(milliseconds: 8));
      expect(controller.offset, lessThanOrEqualTo(1200));
    }

    await tester.pumpAndSettle();
    expect(controller.offset, moreOrLessEquals(1200));
  });

  testWidgets('wheel beyond end settles at max scroll extent', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_buildScrollView(controller));
    final pointer = await _hoverMouse(tester);

    for (var i = 0; i < 250; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    }
    await tester.pumpAndSettle();
    expect(controller.offset, controller.position.maxScrollExtent);
  });
}
