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

/// Only exceptional states need a text label; running jobs show their detail,
/// progress and count, while completed jobs are implied by the check icon.
String? _stateLabel(BackgroundTask task) {
  if (task.cancelRequested && task.status != BackgroundTaskStatus.cancelled) {
    return 'Cancelling'.tl;
  }
  if (task.isWaiting) return 'Waiting for approval'.tl;
  if (task.status == BackgroundTaskStatus.cancelled) return 'Cancelled'.tl;
  if (task.status == BackgroundTaskStatus.failed && task.errors.isEmpty) {
    return 'Failed'.tl;
  }
  return null;
}

String? _detailText(BackgroundTask task) {
  final suffix = task.detailSuffix;
  if (task.message.isEmpty) return suffix;
  final message = task.message.tl;
  if (suffix == null) return message;
  return '$message · $suffix';
}

String? _progressText(BackgroundTask task) {
  final label = task.progressLabel;
  if (label != null) return label;
  final total = task.total;
  if (total == null || total <= 0) return null;
  return '${task.completed}/$total';
}

String _errorSummary(BackgroundTask task) {
  final first = task.errors.first;
  if (task.errors.length == 1) return first;
  return '$first (+${task.errors.length - 1})';
}

Widget _taskProgress(BuildContext context, BackgroundTask task) {
  final label = _progressText(task);
  return Row(
    children: [
      Expanded(child: LinearProgressIndicator(value: task.progress)),
      if (label != null) ...[
        const SizedBox(width: 8),
        Text(label, style: ts.secondary(context)),
      ],
    ],
  );
}

TextStyle _errorStyle(BuildContext context) =>
    ts.secondary(context).copyWith(color: Theme.of(context).colorScheme.error);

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
                  if (_stateLabel(task) != null)
                    Text(_stateLabel(task)!, style: ts.secondary(context)),
                  if (_stateLabel(task) != null && _detailText(task) != null)
                    const SizedBox(height: 8),
                  if (_detailText(task) != null)
                    SelectableText(_detailText(task)!),
                  if (task.isRunning) ...[
                    const SizedBox(height: 12),
                    _taskProgress(context, task),
                  ],
                  if (task.errors.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    if (task.errors.length > 1) ...[
                      Text(
                        'Errors: @count'.tlParams({
                          'count': task.errors.length,
                        }),
                      ),
                      const SizedBox(height: 4),
                    ],
                    TextButton.icon(
                      key: const Key('background-task-copy-errors'),
                      style: TextButton.styleFrom(
                        // The dialog column has no horizontal inset; drop the
                        // button's leading padding so its icon starts on the
                        // same edge as the error lines below it.
                        padding: const EdgeInsetsDirectional.only(end: 16),
                      ),
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: task.errors.join('\n\n')),
                      ),
                      icon: const Icon(Icons.copy, size: 18),
                      label: Text(
                        task.errors.length == 1
                            ? 'Copy'.tl
                            : 'Copy all errors'.tl,
                      ),
                    ),
                    for (final error in task.errors)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: SelectableText(error),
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
                key: const Key('background-task-cancel'),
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

Future<void> _showBackgroundTasks(BuildContext context) =>
    showModalBottomSheet<void>(
      context: _navigationContext(context),
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const _BackgroundTasksPanel(),
    );

bool _showsActionButton(BackgroundTask task) =>
    task.actionLabel != null && task.onAction != null;

bool _showsTrailingResult(BackgroundTask task) =>
    !_showsActionButton(task) &&
    task.pinned &&
    task.status == BackgroundTaskStatus.completed &&
    task.onOpenResult != null;

bool _expandsCancel(BackgroundTask task) =>
    task.isRunning &&
    task.cancellable &&
    !task.cancelRequested &&
    !task.actions.any(
      (action) => action.kind == BackgroundTaskActionKind.cancel,
    );

bool _expandsResult(BackgroundTask task) =>
    !task.isRunning && task.onOpenResult != null && !_showsTrailingResult(task);

bool _hasExpandedContent(BackgroundTask task) =>
    task.errors.isNotEmpty ||
    task.actions.isNotEmpty ||
    _expandsCancel(task) ||
    _expandsResult(task);

Key _taskActionKey(BackgroundTaskActionKind kind) => switch (kind) {
  BackgroundTaskActionKind.cancel => const Key('background-task-cancel'),
  BackgroundTaskActionKind.moveToFirst => const Key(
    'background-task-move-first',
  ),
};

class _BackgroundTasksPanel extends StatefulWidget {
  const _BackgroundTasksPanel();

  @override
  State<_BackgroundTasksPanel> createState() => _BackgroundTasksPanelState();
}

class _BackgroundTasksPanelState extends State<_BackgroundTasksPanel> {
  int? _expandedTaskId;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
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
                        itemBuilder: (context, i) =>
                            _buildTask(context, tasks[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTask(BuildContext context, BackgroundTask task) {
    final canExpand = _hasExpandedContent(task);
    final expanded = canExpand && _expandedTaskId == task.id;
    final state = _stateLabel(task);
    final detail = _detailText(task);
    final subtitle = <Widget>[];
    if (state != null) {
      subtitle.add(Text(state, style: ts.secondary(context)));
    }
    if (detail != null) {
      if (subtitle.isNotEmpty) {
        subtitle.add(const SizedBox(height: 2));
      }
      subtitle.add(Text(detail, maxLines: 3, overflow: TextOverflow.ellipsis));
    }
    if (task.isRunning) {
      if (subtitle.isNotEmpty) {
        subtitle.add(const SizedBox(height: 6));
      }
      subtitle.add(_taskProgress(context, task));
    }
    if (task.errors.isNotEmpty) {
      if (subtitle.isNotEmpty) {
        subtitle.add(const SizedBox(height: 4));
      }
      subtitle.add(
        Text(
          _errorSummary(task),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _errorStyle(context),
        ),
      );
    }
    return Column(
      children: [
        ListTile(
          leading: Icon(
            task.isWaiting
                ? Icons.hourglass_empty
                : task.isPaused
                ? Icons.pause_circle_outline
                : task.isQueued
                ? Icons.schedule
                : task.isRunning
                ? Icons.sync
                : task.status == BackgroundTaskStatus.failed ||
                      task.errors.isNotEmpty
                ? Icons.error_outline
                : task.status == BackgroundTaskStatus.cancelled
                ? Icons.cancel_outlined
                : Icons.check_circle_outline,
          ),
          title: Text(
            _title(task),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: subtitle.isEmpty
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: subtitle,
                ),
          trailing: _showsActionButton(task)
              ? TextButton(
                  key: const Key('background-task-action'),
                  onPressed: task.onAction,
                  child: Text(task.actionLabel!.tl),
                )
              : _showsTrailingResult(task)
              ? TextButton(
                  key: const Key('background-task-result-action'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    task.onOpenResult?.call();
                  },
                  child: Text((task.resultLabel ?? 'View result').tl),
                )
              : null,
          onTap: canExpand
              ? () {
                  setState(() {
                    _expandedTaskId = expanded ? null : task.id;
                  });
                }
              : null,
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded
              ? _buildExpanded(context, task)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _buildExpanded(BuildContext context, BackgroundTask task) {
    final colors = Theme.of(context).colorScheme;
    final showCancel = _expandsCancel(task);
    final showResult = _expandsResult(task);
    return Container(
      key: const Key('background-task-expanded'),
      // ListTile starts its title 40px into the content box (24px leading
      // slot + 16px gap) and ends it 24px from the tile edge; keep the
      // expanded body on that same column.
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(40, 4, 8, 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (task.errors.isNotEmpty) ...[
            Row(
              children: [
                if (task.errors.length > 1)
                  Expanded(
                    child: Text(
                      'Errors: @count'.tlParams({'count': task.errors.length}),
                    ),
                  )
                else
                  const Spacer(),
                TextButton.icon(
                  key: const Key('background-task-copy-errors'),
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: task.errors.join('\n\n')),
                  ),
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(
                    task.errors.length == 1 ? 'Copy'.tl : 'Copy all errors'.tl,
                  ),
                ),
              ],
            ),
            for (final error in task.errors)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SelectableText(error),
              ),
          ],
          if (showCancel || showResult || task.actions.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final action in task.actions)
                    OutlinedButton(
                      key: _taskActionKey(action.kind),
                      onPressed: () {
                        setState(() {
                          _expandedTaskId = null;
                        });
                        action.onPressed();
                      },
                      child: Text(action.label.tl),
                    ),
                  if (showCancel)
                    OutlinedButton(
                      key: const Key('background-task-cancel'),
                      onPressed: () {
                        task.requestCancel();
                        setState(() {
                          _expandedTaskId = null;
                        });
                      },
                      child: Text('Cancel'.tl),
                    ),
                  if (showResult)
                    FilledButton(
                      key: const Key('background-task-open-result'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        task.onOpenResult?.call();
                      },
                      child: Text((task.resultLabel ?? 'View result').tl),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
