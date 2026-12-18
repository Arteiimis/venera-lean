import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/utils/translations.dart';

class BackgroundTaskEntryIcon extends StatefulWidget {
  const BackgroundTaskEntryIcon({super.key});

  @override
  State<BackgroundTaskEntryIcon> createState() =>
      _BackgroundTaskEntryIconState();
}

class _BackgroundTaskEntryIconState extends State<BackgroundTaskEntryIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  /// The sync glyph circulates counter-clockwise, so the rotation has to run
  /// the same way instead of fighting the arrows.
  late final Animation<double> _counterClockwise = ReverseAnimation(_spin);
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    BackgroundTasks.instance.activeCountListenable.addListener(_handleChange);
    BackgroundTasks.instance.attentionListenable.addListener(_handleChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _updateSpin();
  }

  @override
  void dispose() {
    BackgroundTasks.instance.activeCountListenable.removeListener(
      _handleChange,
    );
    BackgroundTasks.instance.attentionListenable.removeListener(_handleChange);
    _spin.dispose();
    super.dispose();
  }

  void _handleChange() {
    if (!mounted) return;
    setState(_updateSpin);
  }

  /// Rotation is the only motion in the app chrome, so it stops as soon as no
  /// job runs, attention takes over, or the system asks for reduced motion.
  /// An offstage route mutes the ticker on its own.
  void _updateSpin() {
    final manager = BackgroundTasks.instance;
    final spinning =
        manager.activeCount > 0 &&
        manager.attentionListenable.value == null &&
        !_reduceMotion;
    if (spinning) {
      if (!_spin.isAnimating) _spin.repeat();
      return;
    }
    if (_spin.isAnimating) {
      _spin.stop();
      _spin.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = BackgroundTasks.instance;
    final colors = Theme.of(context).colorScheme;
    final running = manager.activeCount > 0;
    final (state, label, current) = switch (manager.attentionListenable.value) {
      BackgroundTaskAttention.failed => (
        'failed',
        'Background tasks: update installation failed'.tl,
        Icon(Icons.upgrade, color: colors.error),
      ),
      BackgroundTaskAttention.result => (
        'result',
        'Background tasks: update ready to install'.tl,
        Icon(Icons.upgrade, color: colors.tertiary),
      ),
      null when running => (
        'running',
        'Background tasks: @count running'.tlParams({
          'count': manager.activeCount,
        }),
        RotationTransition(
          turns: _counterClockwise,
          child: Icon(Icons.sync, color: colors.primary),
        ),
      ),
      null => ('idle', 'Background tasks'.tl, const Icon(Icons.task_alt)),
    };
    return Semantics(
      label: label,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: KeyedSubtree(key: ValueKey(state), child: current),
      ),
    );
  }
}

String _title(BackgroundTask task) {
  if (task.title.startsWith('Download: ')) {
    return 'Download: @name'.tlParams({'name': task.title.substring(10)});
  }
  return task.title.tl;
}

BuildContext _navigationContext(BuildContext context) =>
    Navigator.maybeOf(context) == null ? App.rootContext : context;

/// A running task with a message already describes itself and its progress,
/// so the generic status line above the bar would only repeat it.
bool _showsStatus(BackgroundTask task) =>
    !task.isRunning || task.cancelRequested || task.message.isEmpty;

String _status(BackgroundTask task) => switch (task.status) {
  BackgroundTaskStatus.running =>
    task.cancelRequested
        ? 'Cancelling'.tl
        : task.message == 'Paused'
        ? 'Paused'.tl
        : 'Running in background'.tl,
  BackgroundTaskStatus.waiting => 'Waiting for approval'.tl,
  BackgroundTaskStatus.completed =>
    task.onOpenResult != null
        ? (task.resultLabel ?? 'View result').tl
        : 'Finished'.tl,
  BackgroundTaskStatus.failed => 'Finished with errors'.tl,
  BackgroundTaskStatus.cancelled => 'Cancelled'.tl,
};

class TaskStatusText extends StatelessWidget {
  const TaskStatusText({super.key, required this.taskKey});
  final String taskKey;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: BackgroundTasks.instance,
    builder: (context, _) {
      final manager = BackgroundTasks.instance;
      final task = manager.latest(taskKey);
      final time = manager.lastFinished(taskKey);
      final record = manager.history[taskKey];
      final status =
          task?.status.name ?? (record is Map ? record['status'] : null);
      final lastLabel = status == 'failed'
          ? 'Last failed: @time'
          : status == 'cancelled'
          ? 'Last cancelled: @time'
          : 'Last completed: @time';
      final text = task?.isRunning == true
          ? _status(task!)
          : time == null
          ? 'Never checked'.tl
          : lastLabel.tlParams({
              'time': time.toLocal().toString().substring(0, 16),
            });
      return Text(
        text,
        style: Theme.of(context).textTheme.bodySmall!.secondary(context),
      );
    },
  );
}

Future<void> showBackgroundTask(
  BuildContext context,
  BackgroundTask task, {
  bool openResultOnCompletion = false,
}) {
  var resultOpened = false;
  return showDialog<void>(
    context: _navigationContext(context),
    builder: (context) => AnimatedBuilder(
      animation: task,
      builder: (context, _) {
        if (openResultOnCompletion &&
            !resultOpened &&
            task.status == BackgroundTaskStatus.completed &&
            task.onOpenResult != null) {
          resultOpened = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            // A dismissed/backgrounded check must not pop another route.
            if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
              return;
            }
            Navigator.of(context).pop();
            task.onOpenResult?.call();
          });
        }
        return AlertDialog(
          title: Text(
            _title(task),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          scrollable: true,
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_showsStatus(task))
                    Text(_status(task), style: ts.secondary(context)),
                  const SizedBox(height: 12),
                  if (task.isRunning)
                    LinearProgressIndicator(value: task.progress),
                  if (task.total != null && task.total! > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${task.completed}/${task.total}',
                        style: ts.secondary(context),
                      ),
                    ),
                  if (task.message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SelectableText(task.message.tl),
                    ),
                  if (task.errors.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Errors: @count'.tlParams({'count': task.errors.length}),
                    ),
                    TextButton.icon(
                      key: const Key('background-task-copy-errors'),
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: task.errors.join('\n\n')),
                      ),
                      icon: const Icon(Icons.copy),
                      label: Text('Copy all errors'.tl),
                    ),
                    for (var i = 0; i < task.errors.length; i++)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: SelectableText(task.errors[i])),
                          IconButton(
                            tooltip: 'Copy'.tl,
                            icon: const Icon(Icons.copy, size: 18),
                            onPressed: () => Clipboard.setData(
                              ClipboardData(text: task.errors[i]),
                            ),
                          ),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (task.actionLabel != null && task.onAction != null)
              FilledButton(
                key: const Key('background-task-action'),
                onPressed: () {
                  Navigator.of(context).pop();
                  task.onAction?.call();
                },
                child: Text(task.actionLabel!.tl),
              ),
            if (task.isRunning && task.cancellable)
              TextButton(
                onPressed: task.cancelRequested ? null : task.requestCancel,
                child: Text('Cancel'.tl),
              ),
            if (!task.isRunning && task.onOpenResult != null) ...[
              TextButton(
                key: const Key('background-task-continue'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text('Close'.tl),
              ),
              FilledButton(
                key: const Key('background-task-open-result'),
                onPressed: () {
                  Navigator.of(context).pop();
                  task.onOpenResult?.call();
                },
                child: Text((task.resultLabel ?? 'View result').tl),
              ),
            ] else
              FilledButton(
                key: const Key('background-task-continue'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  task.isRunning ? 'Continue in background'.tl : 'Close'.tl,
                ),
              ),
          ],
        );
      },
    ),
  );
}

final _backgroundTaskPanels = Expando<Future<void>>();

Future<void> showBackgroundTasks(BuildContext context) {
  final navigationContext = _navigationContext(context);
  final navigator = Navigator.of(navigationContext, rootNavigator: true);
  return _backgroundTaskPanels[navigator] ??=
      _showBackgroundTasks(navigationContext).whenComplete(() {
        _backgroundTaskPanels[navigator] = null;
      });
}

Future<void> _showBackgroundTasks(
  BuildContext context,
) => showModalBottomSheet<void>(
  context: _navigationContext(context),
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .8,
    child: ListenableBuilder(
      listenable: BackgroundTasks.instance,
      builder: (context, _) {
        final manager = BackgroundTasks.instance;
        final tasks = manager.tasks;
        return Column(
          children: [
            ListTile(
              title: Text('Background tasks'.tl),
              subtitle: Text('Tasks continue when you leave their pages.'.tl),
              trailing: IconButton(
                tooltip: 'Clear finished tasks'.tl,
                icon: const Icon(Icons.clear_all),
                onPressed: manager.clearFinished,
              ),
            ),
            Expanded(
              child: tasks.isEmpty
                  ? Center(child: Text('No background tasks'.tl))
                  : ListView.builder(
                      itemCount: tasks.length,
                      itemBuilder: (context, i) {
                        final task = tasks[i];
                        final openResult =
                            task.pinned &&
                            task.status == BackgroundTaskStatus.completed &&
                            task.onOpenResult != null;
                        return ListTile(
                          leading: Icon(
                            task.isRunning
                                ? Icons.sync
                                : task.isWaiting
                                ? Icons.hourglass_empty
                                : task.status == BackgroundTaskStatus.failed
                                ? Icons.error_outline
                                : Icons.check_circle_outline,
                          ),
                          title: Text(
                            _title(task),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_showsStatus(task))
                                Text(
                                  openResult
                                      ? (task.resultLabel ?? 'View result').tl
                                      : '${_status(task)}${task.total == null || task.total! <= 0 ? '' : '  ${task.completed}/${task.total}'}',
                                ),
                              if (task.isRunning)
                                LinearProgressIndicator(value: task.progress),
                              if (task.message.isNotEmpty)
                                Text(
                                  task.message.tl,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              if (task.errors.isNotEmpty)
                                Text(
                                  'Errors: @count'.tlParams({
                                    'count': task.errors.length,
                                  }),
                                ),
                            ],
                          ),
                          trailing:
                              task.actionLabel != null && task.onAction != null
                              ? TextButton(
                                  key: const Key('background-task-action'),
                                  onPressed: task.onAction,
                                  child: Text(task.actionLabel!.tl),
                                )
                              : openResult
                              ? IconButton(
                                  tooltip: 'View task'.tl,
                                  icon: const Icon(Icons.info_outline),
                                  onPressed: () =>
                                      showBackgroundTask(context, task),
                                )
                              : null,
                          onTap: () {
                            if (openResult) {
                              Navigator.of(context).pop();
                              task.onOpenResult?.call();
                            } else {
                              showBackgroundTask(context, task);
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        );
      },
    ),
  ),
);
