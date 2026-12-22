import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

void main() {
  testWidgets('five dot loading animates inside its own repaint boundary', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: FiveDotLoadingAnimation())),
      ),
    );
    final boundary = find.descendant(
      of: find.byType(FiveDotLoadingAnimation),
      matching: find.byType(RepaintBoundary),
    );
    expect(boundary, findsOneWidget);
    expect(
      find.descendant(of: boundary, matching: find.byType(AnimatedBuilder)),
      findsOneWidget,
    );
    expect(
      tester.renderObject<RenderRepaintBoundary>(boundary).isRepaintBoundary,
      isTrue,
    );
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
