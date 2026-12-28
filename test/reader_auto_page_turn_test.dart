import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/reader_fixture.dart' as fixture;

void main() {
  testWidgets('space toggles auto page turning and shows its state', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
    );
    const indicator = ValueKey('auto-page-turn-indicator');
    double opacity() =>
        tester.widget<AnimatedOpacity>(find.byKey(indicator)).opacity;

    expect(state.autoPageTurningTimer, isNull);
    expect(opacity(), 0);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(state.autoPageTurningTimer, isNotNull);
    expect(opacity(), 1);
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(state.autoPageTurningTimer, isNull);
    expect(opacity(), 1);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(opacity(), 0);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('manual page turn restarts auto page turn countdown', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {'autoPageTurningInterval': 5},
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(state.page, 10);

    await tester.pump(const Duration(seconds: 3));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(state.page, 11);

    await tester.pump(const Duration(seconds: 3));
    expect(state.page, 11);

    await tester.pump(const Duration(seconds: 2));
    expect(state.page, 12);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });
}
