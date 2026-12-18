import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/pages/local_comics_page.dart';

import 'support/reader_fixture.dart' as fixture;

void main() {
  testWidgets('the local comic menu offers JPEG XL compression', (
    tester,
  ) async {
    await fixture.openReader(tester, 'galleryLeftToRight');
    await tester.pumpWidget(const SizedBox());
    await fixture.settle(tester);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => WindowFrame(child!),
        home: const LocalComicsPage(),
      ),
    );
    await fixture.settle(tester);
    await tester.tap(find.text('Reader fixture'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Compress to JPEG XL'), findsOneWidget);
    await tester.tap(find.text('Compress to JPEG XL'));
    await tester.pumpAndSettle();
    expect(find.textContaining('slightly lossy'), findsOneWidget);
    expect(find.text('Compress'), findsOneWidget);
    await tester.tap(find.text('Compress'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Dialog), findsNothing);
    expect(find.byKey(const Key('loading-dialog-continue')), findsNothing);
    final task = BackgroundTasks.instance.tasks.firstWhere(
      (task) => task.title.startsWith('Compressing to JPEG XL'),
    );
    expect(task.isRunning, isTrue);
    task.requestCancel();
    for (var i = 0; i < 100 && task.isRunning; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(task.isRunning, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }, skip: !JxlTranscodeService.supported);
}
