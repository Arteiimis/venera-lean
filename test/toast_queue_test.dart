import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';

void main() {
  Future<BuildContext> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => OverlayWidget(child!),
        home: const Scaffold(
          body: TextButton(onPressed: null, child: Text('base')),
        ),
      ),
    );
    return tester.element(find.byType(Scaffold));
  }

  testWidgets('repeat toasts are not stacked and the active queue is capped', (
    tester,
  ) async {
    final context = await mount(tester);

    showToast(message: 'Toast A', context: context, seconds: 1);
    await tester.pump();
    expect(find.text('Toast A'), findsOneWidget);

    showToast(message: 'Toast A', context: context, seconds: 1);
    await tester.pump();
    expect(find.text('Toast A'), findsOneWidget);

    for (final message in ['Toast B', 'Toast C', 'Toast D']) {
      showToast(message: message, context: context, seconds: 1);
      await tester.pump();
    }
    expect(find.text('Toast A'), findsNothing);
    expect(find.text('Toast B'), findsOneWidget);
    expect(find.text('Toast C'), findsOneWidget);
    expect(find.text('Toast D'), findsOneWidget);

    showToast(message: 'Toast B', context: context, seconds: 1);
    await tester.pump();
    expect(find.text('Toast B'), findsOneWidget);
    expect(find.text('Toast C'), findsOneWidget);
    expect(find.text('Toast D'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Toast B'), findsNothing);
    expect(find.text('Toast C'), findsNothing);
    expect(find.text('Toast D'), findsNothing);

    showToast(message: 'Toast D', context: context, seconds: 1);
    await tester.pump();
    expect(find.text('Toast D'), findsOneWidget);
  });
}
