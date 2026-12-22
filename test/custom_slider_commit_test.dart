import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/custom_slider.dart';

void main() {
  testWidgets('drag reports preview updates and commits once on release', (
    tester,
  ) async {
    var value = 5.0;
    final previews = <double>[];
    final commits = <double>[];
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 300,
                child: CustomSlider(
                  min: 1,
                  max: 10,
                  value: value,
                  divisions: 9,
                  focusNode: focusNode,
                  onChanged: (next) {
                    previews.add(next);
                  },
                  onChangeEnd: (next) {
                    commits.add(next);
                    setState(() {
                      value = next;
                    });
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byType(CustomSlider));
    final gesture = await tester.startGesture(
      Offset(rect.center.dx, rect.center.dy),
    );
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(previews, isNotEmpty);
    expect(commits, isEmpty);
    expect(value, 5.0);

    await gesture.up();
    await tester.pump();
    expect(commits, hasLength(1));
    expect(commits.single, previews.last);
    expect(commits.single, greaterThan(5.0));
    expect(value, commits.single);
  });

  testWidgets('tap commits the selected division once', (tester) async {
    final commits = <double>[];
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: CustomSlider(
                min: 1,
                max: 10,
                value: 5,
                divisions: 9,
                focusNode: focusNode,
                onChanged: (_) {},
                onChangeEnd: commits.add,
              ),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(CustomSlider));
    await tester.tapAt(Offset(rect.center.dx, rect.center.dy));
    await tester.pump();
    expect(commits, hasLength(1));
    expect(commits.single, closeTo(5.5, 0.6));
  });
}
