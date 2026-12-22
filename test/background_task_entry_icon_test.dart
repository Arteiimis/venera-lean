import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/background_tasks.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/utils/translations.dart';

import 'support/test_translations.dart';

Widget _host({bool reduceMotion = false}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: child!,
  ),
  home: const Scaffold(body: Center(child: BackgroundTaskEntryIcon())),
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

  testWidgets('idle entry keeps a static task glyph and no ornament', (
    tester,
  ) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.task_alt), findsOneWidget);
    expect(find.byIcon(Icons.sync), findsNothing);
    expect(find.byIcon(Icons.upgrade), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('running jobs spin the glyph and stop when the last one ends', (
    tester,
  ) async {
    final task = BackgroundTasks.instance.start('spin', 'Spin');
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.sync), findsOneWidget);
    expect(find.byIcon(Icons.task_alt), findsNothing);
    final turn = find.descendant(
      of: find.byType(BackgroundTaskEntryIcon),
      matching: find.byType(RotationTransition),
    );
    expect(turn, findsOneWidget);
    final boundary = find.descendant(
      of: find.byType(BackgroundTaskEntryIcon),
      matching: find.byType(RepaintBoundary),
    );
    expect(boundary, findsOneWidget);
    expect(
      find.descendant(of: boundary, matching: find.byType(RotationTransition)),
      findsOneWidget,
    );
    final before = tester.widget<RotationTransition>(turn).turns.value;
    await tester.pump(const Duration(milliseconds: 600));
    final after = tester.widget<RotationTransition>(turn).turns.value;
    expect(after, lessThan(before));

    task.finish();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.task_alt), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BackgroundTaskEntryIcon),
        matching: find.byType(RotationTransition),
      ),
      findsNothing,
    );
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a waiting job does not keep the entry spinning', (tester) async {
    final task = BackgroundTasks.instance.start('waiting', 'Waiting')
      ..markWaiting(actionLabel: 'Allow once', onAction: () {});
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.sync), findsNothing);
    expect(find.byIcon(Icons.task_alt), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BackgroundTaskEntryIcon),
        matching: find.byType(RotationTransition),
      ),
      findsNothing,
    );
    expect(tester.binding.transientCallbackCount, 0);
    task.finish();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion keeps the running glyph still', (tester) async {
    BackgroundTasks.instance.start('still', 'Still');
    await tester.pumpWidget(_host(reduceMotion: true));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.sync), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a ready result becomes an upgrade glyph for the user to act on',
    (tester) async {
      final task = BackgroundTasks.instance.start(
        'ready',
        'Ready',
        pinned: true,
      )..finish();
      task.setPresentation(needsAttention: true);
      await tester.pumpWidget(_host());
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(Icons.upgrade), findsOneWidget);
      final scheme = Theme.of(
        tester.element(find.byIcon(Icons.upgrade)),
      ).colorScheme;
      expect(
        tester.widget<Icon>(find.byIcon(Icons.upgrade)).color,
        scheme.tertiary,
      );
      expect(
        find.descendant(
          of: find.byType(BackgroundTaskEntryIcon),
          matching: find.byType(RotationTransition),
        ),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a failed result turns the same glyph red', (tester) async {
    final task = BackgroundTasks.instance.start(
      'failed-update',
      'Update',
      pinned: true,
    );
    task.addError('HTTP 503');
    task.finish();
    task.setPresentation(needsAttention: true);
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.upgrade), findsOneWidget);
    final scheme = Theme.of(
      tester.element(find.byIcon(Icons.upgrade)),
    ).colorScheme;
    expect(tester.widget<Icon>(find.byIcon(Icons.upgrade)).color, scheme.error);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('running tasks announce their count to assistive tech', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    BackgroundTasks.instance.start('announce-a', 'First');
    BackgroundTasks.instance.start('announce-b', 'Second');
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.bySemanticsLabel(
        'Background tasks: @count running'.tlParams({'count': 2}),
      ),
      findsOneWidget,
    );
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });
}
