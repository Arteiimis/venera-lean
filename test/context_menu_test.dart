import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

Future<void> _secondaryClick(WidgetTester tester, Finder target) async {
  final gesture = await tester.startGesture(
    tester.getCenter(target),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('selectable text uses the app context menu style', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectableText(
            'hello world',
            contextMenuBuilder: appTextSelectionContextMenuBuilder,
          ),
        ),
      ),
    );
    await _secondaryClick(tester, find.text('hello world'));
    expect(find.text('Select all'), findsOneWidget);
    final tile = find.ancestor(
      of: find.text('Select all'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(tile.first).height, 35);
  });

  testWidgets('selection area uses the app context menu style', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectionArea(
            contextMenuBuilder: appSelectableRegionContextMenuBuilder,
            child: const Text('selectable area'),
          ),
        ),
      ),
    );
    await _secondaryClick(tester, find.text('selectable area'));
    expect(find.text('Select all'), findsOneWidget);
  });
}
