import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/covered_scrim.dart';

Widget _host({required Brightness brightness, required Widget child}) {
  return MaterialApp(
    theme: ThemeData(brightness: brightness),
    home: Scaffold(body: child),
  );
}

Finder _scrimFade() {
  return find.descendant(
    of: find.byType(CoveredScrim),
    matching: find.byWidgetPredicate(
      (widget) => widget is FadeTransition && widget.child is ColoredBox,
    ),
  );
}

double _scrimOpacity(WidgetTester tester) {
  final fade = _scrimFade();
  expect(fade, findsOneWidget);
  return tester.widget<FadeTransition>(fade).opacity.value;
}

Color _scrimColor(WidgetTester tester) {
  final box = find.descendant(
    of: _scrimFade(),
    matching: find.byType(ColoredBox),
  );
  expect(box, findsOneWidget);
  return tester.widget<ColoredBox>(box).color;
}

void main() {
  for (final (brightness, expected) in [
    (Brightness.light, 0.28),
    (Brightness.dark, 0.42),
  ]) {
    testWidgets('max scrim opacity follows $brightness', (tester) async {
      await tester.pumpWidget(
        _host(
          brightness: brightness,
          child: const CoveredScrim(progress: AlwaysStoppedAnimation(1.0)),
        ),
      );
      final color = _scrimColor(tester);
      expect(color.r, 0);
      expect(color.g, 0);
      expect(color.b, 0);
      expect(color.a, closeTo(expected, 0.0001));
      expect(_scrimOpacity(tester), 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('zero progress leaves the scrim transparent', (tester) async {
    await tester.pumpWidget(
      _host(
        brightness: Brightness.light,
        child: const CoveredScrim(progress: AlwaysStoppedAnimation(0.0)),
      ),
    );
    expect(_scrimOpacity(tester), 0);
    expect(_scrimColor(tester).a, closeTo(0.28, 0.0001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('standalone scrim fills a positioned overlay', (tester) async {
    await tester.pumpWidget(
      _host(
        brightness: Brightness.light,
        child: Stack(
          children: [
            const Positioned.fill(
              child: CoveredScrim(progress: AlwaysStoppedAnimation(1.0)),
            ),
          ],
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(CoveredScrim),
        matching: find.byType(Stack),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(CoveredScrim),
        matching: find.byType(IgnorePointer),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(CoveredScrim)), const Size(800, 600));
    expect(tester.takeException(), isNull);
  });

  testWidgets('child wrapper tracks progress and lets pointers through', (
    tester,
  ) async {
    final controller = AnimationController(vsync: const TestVSync(), value: 0);
    addTearDown(controller.dispose);
    var taps = 0;
    await tester.pumpWidget(
      _host(
        brightness: Brightness.dark,
        child: CoveredScrim(
          progress: controller,
          child: Center(
            child: TextButton(
              onPressed: () => taps++,
              child: const Text('under scrim'),
            ),
          ),
        ),
      ),
    );
    expect(_scrimOpacity(tester), 0);

    controller.value = 0.5;
    await tester.pump();
    expect(_scrimOpacity(tester), closeTo(0.5, 0.0001));

    controller.value = 1;
    await tester.pump();
    expect(_scrimOpacity(tester), 1);

    final stack = tester.widget<Stack>(
      find.descendant(
        of: find.byType(CoveredScrim),
        matching: find.byType(Stack),
      ),
    );
    expect(stack.fit, StackFit.expand);
    expect(stack.children, hasLength(2));
    expect(stack.children.first, isA<Center>());
    expect(stack.children.last, isA<IgnorePointer>());
    expect(
      find.descendant(
        of: find.byType(CoveredScrim),
        matching: find.byWidgetPredicate(
          (widget) => widget is IgnorePointer && widget.ignoring,
        ),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('under scrim'));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
