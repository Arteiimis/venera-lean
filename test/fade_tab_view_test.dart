import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

class _StatefulTab extends StatefulWidget {
  const _StatefulTab(this.label);

  final String label;

  @override
  State<_StatefulTab> createState() => _StatefulTabState();
}

class _StatefulTabState extends State<_StatefulTab> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: () => setState(() => count++),
        child: Text('${widget.label}-$count'),
      ),
    );
  }
}

void main() {
  testWidgets('tab switches keep page state', (tester) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FadeTabBarView(
            controller: controller,
            children: const [_StatefulTab('first'), _StatefulTab('second')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('first-0'));
    await tester.pump();
    expect(find.text('first-1'), findsOneWidget);

    controller.animateTo(
      1,
      duration: AppMotion.standardDuration,
      curve: AppMotion.standardCurve,
    );
    await tester.pumpAndSettle();
    expect(find.text('second-0'), findsOneWidget);
    controller.animateTo(
      0,
      duration: AppMotion.standardDuration,
      curve: AppMotion.standardCurve,
    );
    await tester.pumpAndSettle();
    expect(find.text('first-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tab switches crossfade without horizontal translation', (
    tester,
  ) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FadeTabBarView(
            controller: controller,
            children: const [
              Center(child: Text('first')),
              Center(child: Text('second')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsNothing);

    controller.animateTo(
      1,
      duration: AppMotion.standardDuration,
      curve: AppMotion.standardCurve,
    );
    await tester.pump();
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 80));
    final fade = tester.widget<Opacity>(
      find.ancestor(of: find.text('second'), matching: find.byType(Opacity)),
    );
    expect(fade.opacity, greaterThan(0));
    expect(fade.opacity, lessThan(1));
    expect(
      find.descendant(
        of: find.byType(FadeTabBarView),
        matching: find.byType(SlideTransition),
      ),
      findsNothing,
    );

    await tester.pumpAndSettle();
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tab pages paint an opaque surface while fading', (tester) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FadeTabBarView(
            controller: controller,
            children: const [
              Align(alignment: Alignment.topLeft, child: Text('first')),
              Align(alignment: Alignment.topLeft, child: Text('second')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsNothing);

    controller.animateTo(
      1,
      duration: AppMotion.standardDuration,
      curve: AppMotion.standardCurve,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final page = find.ancestor(
      of: find.text('second'),
      matching: find.byType(ColoredBox),
    );
    expect(page, findsWidgets);
    final colors = page.evaluate().map(
      (element) => (element.widget as ColoredBox).color,
    );
    expect(
      colors,
      contains(Theme.of(tester.element(page.first)).colorScheme.surface),
    );
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid tab switches restart the fade from transparent', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FadeTabBarView(
            controller: controller,
            children: const [
              Center(child: Text('first')),
              Center(child: Text('second')),
              Center(child: Text('third')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    controller.animateTo(
      1,
      duration: AppMotion.standardDuration,
      curve: AppMotion.standardCurve,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    controller.animateTo(
      2,
      duration: AppMotion.standardDuration,
      curve: AppMotion.standardCurve,
    );
    await tester.pump();
    double opacityOf(String text) {
      return tester
          .widget<Opacity>(
            find.ancestor(of: find.text(text), matching: find.byType(Opacity)),
          )
          .opacity;
    }

    expect(opacityOf('third'), lessThan(0.1));
    expect(opacityOf('second'), 1);
    expect(find.text('first'), findsNothing);
    await tester.pump(const Duration(milliseconds: 80));
    expect(opacityOf('third'), greaterThan(0));
    expect(opacityOf('third'), lessThan(1));

    await tester.pumpAndSettle();
    expect(find.text('third'), findsOneWidget);
    expect(find.text('second'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tab switch honors reduced motion', (tester) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: FadeTabBarView(
              controller: controller,
              children: const [
                Center(child: Text('first')),
                Center(child: Text('second')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.animateTo(
      1,
      duration: AppMotion.standardDuration,
      curve: AppMotion.standardCurve,
    );
    await tester.pump();
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
