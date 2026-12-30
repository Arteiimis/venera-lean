import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/background_tasks.dart';
import 'package:venera/components/components.dart';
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
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
    showBackgroundTask(
      tester.element(find.text('Open tasks')),
      BackgroundTasks.instance.latest('empty-check')!,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ContentDialog), findsOneWidget);
    expect(find.textContaining('0/0'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('clear action enables only when finished rows can be removed', (
    tester,
  ) async {
    BackgroundTasks.instance
        .start('clear-running', 'Running job')
        .update(completed: 1, total: 2);
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    final clear = find.byKey(const Key('background-task-clear'));
    expect(tester.widget<IconButton>(clear).onPressed, isNull);

    BackgroundTasks.instance.start('clear-done', 'Done job').finish();
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(clear).onPressed, isNotNull);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text('Done job'), findsNothing);
    expect(find.text('Running job'), findsOneWidget);
    expect(tester.widget<IconButton>(clear).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'cards stay within a readable width and expose expand affordance',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      BackgroundTasks.instance
          .start('plain-row', 'Plain job')
          .update(completed: 1, total: 2);
      BackgroundTasks.instance
          .start('expanded-row', 'Expandable job', cancellable: true)
          .update(completed: 1, total: 2);
      await tester.pumpWidget(_opener());
      await tester.tap(find.text('Open tasks'));
      await tester.pumpAndSettle();
      final card = find.ancestor(
        of: find.text('Expandable job'),
        matching: find.byType(AnimatedContainer),
      );
      expect(card, findsOneWidget);
      expect(tester.getRect(card).width, lessThanOrEqualTo(698));
      expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);

      await tester.tap(find.text('Plain job'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('background-task-expanded')), findsNothing);
      await tester.tap(find.text('Expandable job'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('background-task-expanded')), findsOneWidget);
      expect(find.byKey(const Key('background-task-cancel')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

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
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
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

  testWidgets('ready results stay on their action and plain rows ignore taps', (
    tester,
  ) async {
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
    expect(installs, 0);
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
    expect(find.text('Install'), findsOneWidget);
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(installs, 1);
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.text('Install'), findsNothing);

    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ordinary job'));
    await tester.pumpAndSettle();
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
    expect(installs, 1);
    expect(running.isRunning, isTrue);
    expect(running.cancelRequested, isFalse);
    await tester.pumpWidget(const SizedBox());
    running.finish();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a waiting task offers its action on the row without a detail dialog',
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

      await tester.tap(find.text('Parked job'));
      await tester.pumpAndSettle();
      expect(approvals, 0);
      expect(find.byType(ContentDialog), findsNothing);
      expect(find.byKey(const Key('background-task-expanded')), findsNothing);

      await tester.tap(find.byKey(const Key('background-task-action')));
      await tester.pumpAndSettle();
      expect(approvals, 1);
      expect(find.byType(ContentDialog), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a running cancellable task expands cancel inline', (
    tester,
  ) async {
    var cancels = 0;
    final task = BackgroundTasks.instance.start(
      'inline-cancel',
      'Cancelable job',
      cancellable: true,
    );
    task.onCancel = () => cancels++;
    task.update(completed: 1, total: 4);
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelable job'));
    await tester.pumpAndSettle();
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.byKey(const Key('background-task-expanded')), findsOneWidget);
    expect(find.byKey(const Key('background-task-cancel')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const Key('background-task-cancel'))).right,
      greaterThan(
        tester
            .getRect(find.byKey(const Key('background-task-expanded')))
            .center
            .dx,
      ),
    );
    await tester.tap(find.byKey(const Key('background-task-cancel')));
    await tester.pumpAndSettle();
    expect(cancels, 1);
    expect(task.cancelRequested, isTrue);
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
    task.finish();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('expanded task content aligns with the row text column', (
    tester,
  ) async {
    final failed = BackgroundTasks.instance.start('align-failed', 'Broken job');
    failed.addError('Page 1: HTTP 500');
    failed.addError('Page 2: timeout');
    failed.finish();
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();

    final title = tester.getRect(find.text('Broken job'));
    await tester.tap(find.text('Broken job'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Errors: 2')).left, title.left);
    expect(tester.getRect(find.text('Page 1: HTTP 500')).left, title.left);
    expect(find.text('Page 1: HTTP 500 (+1)'), findsNothing);
    expect(
      tester
          .getRect(find.byKey(const Key('background-task-copy-errors')))
          .right,
      tester.getRect(find.byKey(const Key('background-task-expanded'))).right -
          12,
    );

    await tester.tap(find.text('Broken job'));
    await tester.pumpAndSettle();
    final running = BackgroundTasks.instance.start(
      'align-cancel',
      'Cancelable job',
      cancellable: true,
    )..update(completed: 1, total: 4);
    await tester.pumpAndSettle();
    final runningTitle = tester.getRect(find.text('Cancelable job'));
    await tester.tap(find.text('Cancelable job'));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const Key('background-task-cancel'))).right,
      greaterThan(
        tester
            .getRect(find.byKey(const Key('background-task-expanded')))
            .center
            .dx,
      ),
    );
    expect(tester.getRect(find.text('1/4')).right, runningTitle.right);

    running.finish();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('download controls run from the row and expanded actions', (
    tester,
  ) async {
    var paused = 0;
    var moved = 0;
    var cancelled = 0;
    final task =
        BackgroundTasks.instance.start(
            'download-controls',
            'Download: Sample',
            cancellable: true,
          )
          ..actionLabel = 'Pause'
          ..onAction = () => paused++;
    task.update(
      completed: 1,
      total: 4,
      message: 'Downloading',
      detailSuffix: '1.0 MB/s',
      actions: [
        BackgroundTaskAction(
          kind: BackgroundTaskActionKind.moveToFirst,
          label: 'Move To First',
          onPressed: () => moved++,
        ),
        BackgroundTaskAction(
          kind: BackgroundTaskActionKind.cancel,
          label: 'Cancel',
          onPressed: () => cancelled++,
        ),
      ],
    );
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Downloading · 1.0 MB/s'), findsOneWidget);
    await tester.tap(find.byKey(const Key('background-task-action')));
    await tester.pumpAndSettle();
    expect(paused, 1);

    await tester.tap(find.text('Download: Sample'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('background-task-move-first')), findsOneWidget);
    expect(find.byKey(const Key('background-task-cancel')), findsOneWidget);
    await tester.tap(find.byKey(const Key('background-task-move-first')));
    await tester.pumpAndSettle();
    expect(moved, 1);

    await tester.tap(find.text('Download: Sample'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('background-task-cancel')));
    await tester.pumpAndSettle();
    expect(cancelled, 1);
    await tester.pumpWidget(const SizedBox());
    task.finish();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed task expands errors and copies them inline', (
    tester,
  ) async {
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
    final task = BackgroundTasks.instance.start('inline-failed', 'Broken job');
    task.addError('Page 1: HTTP 500');
    task.addError('Page 2: timeout');
    task.finish();
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Page 1: HTTP 500 (+1)'), findsOneWidget);

    await tester.tap(find.text('Broken job'));
    await tester.pumpAndSettle();
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.byKey(const Key('background-task-expanded')), findsOneWidget);
    expect(find.byType(SelectableText), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('background-task-copy-errors')));
    await tester.pump();
    expect(copied, 'Page 1: HTTP 500\n\nPage 2: timeout');

    await tester.tap(find.text('Broken job'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finished result opens from its row action', (tester) async {
    var opened = 0;
    BackgroundTasks.instance.start('inline-result', 'Result job')
      ..resultLabel = 'Open result'
      ..onOpenResult = () {
        opened++;
      }
      ..finish();
    await tester.pumpWidget(_opener());
    await tester.tap(find.text('Open tasks'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('background-task-result-action')),
      findsOneWidget,
    );
    await tester.tap(find.text('Result job'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
    await tester.tap(find.byKey(const Key('background-task-result-action')));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(ContentDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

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
      expect(
        tester
            .getRect(find.byKey(const Key('background-task-copy-errors')))
            .left,
        tester.getRect(find.byType(SelectableText)).left,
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
    expect(find.byType(ContentDialog), findsNothing);
    expect(find.byKey(const Key('background-task-expanded')), findsNothing);
    expect(find.text('Compressing page 3 of 10'), findsOneWidget);
    expect(find.textContaining('Running in background'), findsNothing);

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
    expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
