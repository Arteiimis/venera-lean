import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/theme_colors.dart';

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

  testWidgets('destructive confirm keeps readable foreground on error fill', (
    tester,
  ) async {
    final theme = buildAppTheme(Colors.blue, null, null, Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showConfirmDialog(
                context: context,
                title: 'Delete',
                content: 'Delete it?',
                confirmText: 'Delete',
                btnColor: theme.colorScheme.error,
                onConfirm: () {},
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final style = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete'))
        .style!;
    expect(style.backgroundColor?.resolve({}), theme.colorScheme.error);
    expect(style.foregroundColor?.resolve({}), theme.colorScheme.onError);
  });
}
