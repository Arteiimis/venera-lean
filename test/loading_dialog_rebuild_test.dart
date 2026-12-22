import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/background_tasks.dart';

import 'support/test_translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTestTranslations);
  tearDown(() => BackgroundTasks.instance.clearFinished());

  testWidgets('loading dialog only rebuilds its progress and message subtree', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) =>
                TextButton(onPressed: () {}, child: const Text('open')),
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    final controller = showLoadingDialog(
      context,
      message: 'Working',
      withProgress: true,
      allowBackground: true,
    );
    await tester.pumpAndSettle();

    var dialogBuilds = 0;
    var appbarBuilds = 0;
    var progressBuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is ContentDialog) dialogBuilds++;
      if (element.widget is Appbar) appbarBuilds++;
      if (element.widget is LinearProgressIndicator) progressBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    for (var i = 1; i <= 60; i++) {
      controller.setProgress(i / 60, progressLabel: '$i%');
      await tester.pump();
    }

    expect(progressBuilds, 60);
    expect(dialogBuilds, 0);
    expect(appbarBuilds, 0);

    for (var i = 0; i < 10; i++) {
      controller.setMessage('Batch $i');
      await tester.pump();
    }

    expect(find.text('Batch 9'), findsOneWidget);
    expect(dialogBuilds, 0);
    expect(appbarBuilds, 0);

    controller.close();
    await tester.pumpAndSettle();
    expect(find.byType(ContentDialog), findsNothing);
  });
}
