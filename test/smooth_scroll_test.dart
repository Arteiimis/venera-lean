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

  testWidgets('reversing at the edge after idle does not jump to target', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_buildScrollView(controller));
    final pointer = await _hoverMouse(tester);

    for (var i = 0; i < 40; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await tester.pumpAndSettle();
    final max = controller.position.maxScrollExtent;
    expect(controller.offset, max);

    // 帧时间戳只在出帧时更新，空闲期间不产生帧，下一帧的间隔包含整段空闲。
    (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
      const Duration(milliseconds: 500),
    );

    for (var i = 0; i < 3; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
    }
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.offset, greaterThan(max - 100));

    await tester.pumpAndSettle();
    expect(controller.offset, moreOrLessEquals(max - 300));
  });
}
