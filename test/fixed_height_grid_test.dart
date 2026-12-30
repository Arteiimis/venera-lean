import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';

void main() {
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
