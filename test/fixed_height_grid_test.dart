import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';

void main() {
  testWidgets('fixed-height grid lays out delegate columns and gaps', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 313,
            height: 200,
            child: CustomScrollView(
              slivers: [
                SliverGridViewWithFixedItemHeight(
                  maxCrossAxisExtent: 300,
                  itemHeight: 64,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  delegate: SliverChildListDelegate([
                    for (var i = 0; i < 4; i++)
                      SizedBox(
                        key: ValueKey(i),
                        child: const ColoredBox(color: Colors.red),
                      ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final first = tester.getRect(find.byKey(const ValueKey(0)));
    final second = tester.getRect(find.byKey(const ValueKey(1)));
    final third = tester.getRect(find.byKey(const ValueKey(2)));
    expect(first.width, closeTo(150.5, 0.01));
    expect(first.height, 64);
    expect(second.left - first.right, closeTo(12, 0.01));
    expect(third.top - first.bottom, closeTo(12, 0.01));
  });
  test('fixed-height grid aspect ratio matches the delegate column count', () {
    final grid = SliverGridViewWithFixedItemHeight(
      delegate: SliverChildListDelegate(const []),
      maxCrossAxisExtent: 300,
      itemHeight: 64,
      crossAxisSpacing: 12,
    );
    expect(grid.calcChildAspectRatio(312), closeTo(312 / 64, 1e-9));
    expect(grid.calcChildAspectRatio(313), closeTo(150.5 / 64, 1e-9));
  });
}
