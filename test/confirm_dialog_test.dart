import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

import 'support/test_translations.dart';

void main() {
  setUpAll(ensureTestTranslations);

  testWidgets('confirm dialog fades out before running its action', (
    tester,
  ) async {
    var confirmed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showConfirmDialog(
                context: context,
                title: 'Confirm title',
                content: 'Confirm content',
                onConfirm: () => confirmed++,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(dialog.clipBehavior, Clip.antiAlias);
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    expect(find.byType(Dialog), findsOneWidget);
    expect(confirmed, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(confirmed, 0);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.pumpAndSettle();
    expect(confirmed, 1);
    expect(find.byType(Dialog), findsNothing);
  });
}
