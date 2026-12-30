import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/theme_colors.dart';

import 'support/test_translations.dart';

void main() {
  setUpAll(ensureTestTranslations);

  ThemeData theme() => buildAppTheme(Colors.blue, null, null, Brightness.light);

  testWidgets('dialog header labels its close action and insets the body', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAppDialog<void>(
                context: context,
                builder: (context) => const ContentDialog(
                  title: 'Dialog title',
                  content: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Body text'),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Dialog title'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(
      tester.widget<Dialog>(find.byType(Dialog)).clipBehavior,
      Clip.antiAlias,
    );

    final headerBottom = tester.getRect(find.byType(Appbar)).bottom;
    final bodyTop = tester.getRect(find.text('Body text')).top;
    expect(bodyTop - headerBottom, greaterThanOrEqualTo(12));

    final context = tester.element(find.text('Body text'));
    final contentStyle = Theme.of(context).dialogTheme.contentTextStyle!;
    expect(DefaultTextStyle.of(context).style.color, contentStyle.color);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('non-dismissible dialog exposes no close affordance', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAppDialog<void>(
                context: context,
                builder: (context) => const ContentDialog(
                  title: 'Blocking',
                  dismissible: false,
                  content: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Waiting'),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Close'), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('choice dialog shows message and returns the selected value', (
    tester,
  ) async {
    String? chosen = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                chosen = await showChoiceDialog<String>(
                  context: context,
                  title: 'Choose',
                  message: 'Pick one',
                  choices: const [
                    DialogChoice(value: 'a', title: 'Alpha'),
                    DialogChoice(value: 'b', title: 'Beta', subtitle: 'Second'),
                  ],
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Pick one'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(chosen, 'b');
    expect(find.byType(Dialog), findsNothing);
  });
}
