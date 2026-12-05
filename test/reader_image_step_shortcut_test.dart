import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/pages/reader/reader.dart';

import 'support/reader_fixture.dart' as fixture;

(int, int) visibleRange(dynamic state) =>
    state.imageLayout.range(state.page) as (int, int);

void main() {
  testWidgets('Ctrl and the arrow keys step a single image', (tester) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {'readerScreenPicNumberForLandscape': 2},
    );
    await fixture.settle(tester);

    expect(visibleRange(state), (8, 10));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await fixture.settle(tester);
    expect(visibleRange(state), (10, 12));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture.settle(tester);
    expect(visibleRange(state), (9, 11));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture.settle(tester);
    expect(visibleRange(state), (8, 10));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('Ctrl arrows follow the reading direction', (tester) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryRightToLeft',
      settings: {'readerScreenPicNumberForLandscape': 2},
    );
    await fixture.settle(tester);

    expect(visibleRange(state), (8, 10));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture.settle(tester);
    expect(visibleRange(state), (9, 11));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture.settle(tester);
    expect(visibleRange(state), (8, 10));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('Ctrl arrows turn a page when only one image is shown', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
    );
    await fixture.settle(tester);

    expect(visibleRange(state), (9, 10));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture.settle(tester);
    expect(visibleRange(state), (10, 11));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('Ctrl steps from the visible screen while a turn animates', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {
        'readerScreenPicNumberForLandscape': 2,
        'enablePageAnimation': true,
      },
    );
    await fixture.settle(tester);
    expect(visibleRange(state), (8, 10));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.isPageAnimating, isTrue);
    final (beforeStart, beforeEnd) = visibleRange(state);
    expect(beforeEnd - beforeStart, 2);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture.settle(tester);

    expect(visibleRange(state), (beforeStart - 1, beforeEnd - 1));
    expect(state.isPageAnimating, isFalse);
    expect(
      find.byKey(ValueKey('reader-spread-image-$beforeStart')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('reader-spread-image-${beforeEnd - 1}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('reader-spread-image-$beforeEnd')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('reader shortcuts stay dormant while a text field is focused', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TextField(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(isTextInputFocused(), isFalse);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(isTextInputFocused(), isTrue);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(isTextInputFocused(), isFalse);

    await tester.pumpWidget(const SizedBox());
  });
}
