import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/background_tasks.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/utils/translations.dart';

import 'support/test_translations.dart';

Widget _opener() => MaterialApp(
  navigatorKey: App.rootNavigatorKey,
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => showBackgroundTasks(context),
          child: const Text('Open tasks'),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(ensureTestTranslations);
  setUp(() {
    for (final task in BackgroundTasks.instance.tasks) {
      task.setPresentation(pinned: false, needsAttention: false);
      task.finish();
    }
    BackgroundTasks.instance.clearFinished();
    BackgroundTasks.instance.configure(history: {});
  });

  testWidgets('empty task counts are hidden in the panel and details', (
    tester,
  ) async {
    BackgroundTasks.instance.start('empty-check', 'Empty check')
      ..update(completed: 0, total: 0)
      ..finish(message: 'No comics to check');
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(find.text('No comics to check'), findsOneWidget);
    expect(find.textContaining('0/0'), findsNothing);
    await tester.tap(find.text('Empty check'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('0/0'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('repeated requests share one task panel', (tester) async {
    final task = BackgroundTasks.instance.start('panel-reentry', 'Panel task')
      ..finish();
    await tester.pumpWidget(_opener());
    await tester.pumpAndSettle();
    final context = tester.element(find.text('Open tasks'));
    final panels = find.byType(BottomSheet, skipOffstage: false);

    final requests = [
      showBackgroundTasks(context),
      showBackgroundTasks(context),
      showBackgroundTasks(context),
    ];
    await tester.pumpAndSettle();
    expect(panels, findsOneWidget);

    await tester.tap(find.text(task.title));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    App.rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    App.rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(panels, findsNothing);
    expect(App.rootNavigatorKey.currentState!.canPop(), isFalse);
    await Future.wait(requests);

    final reopened = showBackgroundTasks(context);
    await tester.pumpAndSettle();
    expect(panels, findsOneWidget);
    App.rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(panels, findsNothing);
    await reopened;
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'ready task opens installation directly while normal tasks show details',
    (tester) async {
      var installs = 0;
      final task =
          BackgroundTasks.instance.start(
              'ready-open',
              'Update ready',
              pinned: true,
            )
            ..onOpenResult = () {
              installs++;
            }
            ..resultLabel = 'Install'
            ..finish();
      task.setPresentation(needsAttention: true);
      final running = BackgroundTasks.instance.start(
        'ordinary-open',
        'Ordinary job',
      );
      running.update(completed: 0, total: 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showBackgroundTasks(context),
                child: const Text('Open tasks'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Install'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Update ready')).dy,
        lessThan(tester.getTopLeft(find.text('Ordinary job')).dy),
      );
      await tester.tap(find.text('Update ready'));
      await tester.pumpAndSettle();
      expect(installs, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Install'), findsNothing);

      await tester.tap(find.text('Open tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ordinary job'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(installs, 1);
      await tester.tap(find.byKey(const Key('background-task-continue')));
      await tester.pumpAndSettle();
      expect(running.isRunning, isTrue);
      expect(running.cancelRequested, isFalse);
      running.finish();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a waiting task offers its action in the panel and in the details',
    (tester) async {
      var approvals = 0;
      BackgroundTasks.instance
          .start('waiting-job', 'Parked job')
          .markWaiting(
            message: 'Archive needs 3.00 GB (1.00 GB allowed)',
            actionLabel: 'Allow once',
            onAction: () => approvals++,
          );
      await tester.pumpWidget(_opener());
      await tester.tap(find.text('Open tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for approval'), findsOneWidget);
      expect(
        find.text('Archive needs 3.00 GB (1.00 GB allowed)'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('background-task-action')));
      await tester.pumpAndSettle();
      expect(approvals, 1);

      await tester.tap(find.text('Parked job'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byKey(const Key('background-task-action')),
        ),
      );
      await tester.pumpAndSettle();
      expect(approvals, 2);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'failed outcomes remain selectable and copyable in small dialogs',
    (tester) async {
      tester.view.physicalSize = const Size(640, 320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'];
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final task = BackgroundTasks.instance.start(
        'test-failed',
        'Long comic title ' * 20,
      );
      task.addError('日本語の作品名\nHTTP 503');
      task.finish();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  const TaskStatusText(taskKey: 'test-failed'),
                  TextButton(
                    onPressed: () => showBackgroundTask(context, task),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Last failed:'), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsWidgets);
      await tester.ensureVisible(
        find.byKey(const Key('background-task-copy-errors')),
      );
      await tester.tap(find.byKey(const Key('background-task-copy-errors')));
      await tester.pump();
      expect(copied, task.errors.single);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a running task message replaces the generic status line', (
    tester,
  ) async {
    final task = BackgroundTasks.instance.start(
      'compress-progress',
      'Compressing to JPEG XL',
    );
    task.update(completed: 3, total: 10, message: 'Compressing page 3 of 10');
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Compressing page 3 of 10'), findsOneWidget);
    expect(find.textContaining('Running in background'), findsNothing);

    await tester.tap(find.text('Compressing to JPEG XL'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Compressing page 3 of 10'), findsWidgets);
    expect(find.textContaining('Running in background'), findsNothing);

    await tester.tap(find.byKey(const Key('background-task-continue')));
    await tester.pumpAndSettle();
    App.rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    task.finish();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a running task without a message shows only its progress', (
    tester,
  ) async {
    final task = BackgroundTasks.instance.start('silent-progress', 'Silent job')
      ..update(completed: 1, total: 4);
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Running in background'), findsNothing);
    expect(find.text('1/4'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    task.finish();
    expect(tester.takeException(), isNull);
  });

  testWidgets('completed summaries are shown once without boilerplate', (
    tester,
  ) async {
    BackgroundTasks.instance.start('compress-done', 'Compressing to JPEG XL')
      ..update(
        completed: 10,
        total: 10,
        progressLabel: '10/10',
        message: 'Compressed 10 pages, saved 12.0 MB',
      )
      ..finish();
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Compressed 10 pages, saved 12.0 MB'), findsOneWidget);
    expect(find.textContaining('Finished'), findsNothing);
    expect(find.textContaining('10/10'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancelled and failed tasks avoid duplicate copy and icons', (
    tester,
  ) async {
    BackgroundTasks.instance
        .start('cancel-clean', 'Download: Sample')
        .finish(message: '');
    BackgroundTasks.instance
        .start('cancel-requested', 'Download: Requested', cancellable: true)
        .requestCancel();
    final cancelled = BackgroundTasks.instance.latest('cancel-requested')!;
    cancelled.finish();
    final failed = BackgroundTasks.instance.start('fail-clean', 'Download: Bad')
      ..update(completed: 2, total: 5, message: 'Downloading');
    failed.fail('Page 3: HTTP 500');
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'.tl), findsOneWidget);
    expect(find.text('Page 3: HTTP 500'), findsOneWidget);
    expect(find.textContaining('Finished with errors'), findsNothing);
    expect(find.text('Downloading'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.byIcon(Icons.cancel_outlined),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
