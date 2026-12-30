import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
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

  bool _changePending = false;

  void _handleChange() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      // Background task state can change synchronously while widgets are
      // being built or laid out (for example when a task is started from an
      // initState). Defer the rebuild to the end of the frame so setState is
      // never called during build/layout.
      if (_changePending) return;
      _changePending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _changePending = false;
        if (mounted) setState(_updateSpin);
      });
      return;
    }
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
        RepaintBoundary(
          child: RotationTransition(
            turns: _counterClockwise,
            child: Icon(Icons.sync, color: colors.primary),
          ),
        ),
      ),
      null => ('idle', 'Background tasks'.tl, const Icon(Icons.task_alt)),
    };
    return Semantics(
      label: label,
      child: AnimatedSwitcher(
        duration: _reduceMotion ? Duration.zero : AppMotion.microDuration,
        switchInCurve: AppMotion.microCurve,
        switchOutCurve: AppMotion.reverseCurve,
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
  final colors = Theme.of(context).colorScheme;
  return Row(
    children: [
      Expanded(
        child: LinearProgressIndicator(
          value: task.progress,
          minHeight: 5,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: colors.onSurface.withValues(alpha: 0.08),
        ),
      ),
      if (label != null) ...[
        const SizedBox(width: 10),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: colors.textSecondary),
        ),
      ],
    ],
  );
}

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
  return showAppDialog<void>(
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
            child: SmoothScrollProvider(
              builder: (context, controller, physics) => SingleChildScrollView(
                controller: controller,
                physics: physics,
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
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      sheetAnimationStyle: AppMotion.standardStyleFor(context),
      builder: (context) => const _BackgroundTasksPanel(),
    );

bool _showsActionButton(BackgroundTask task) =>
    task.actionLabel != null && task.onAction != null;

bool _showsResultAction(BackgroundTask task) =>
    !_showsActionButton(task) && !task.isRunning && task.onOpenResult != null;

bool _expandsCancel(BackgroundTask task) =>
    task.isRunning &&
    task.cancellable &&
    !task.cancelRequested &&
    !task.actions.any(
      (action) => action.kind == BackgroundTaskActionKind.cancel,
    );

bool _hasExpandedContent(BackgroundTask task) =>
    task.errors.isNotEmpty || task.actions.isNotEmpty || _expandsCancel(task);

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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: ListenableBuilder(
        listenable: BackgroundTasks.instance,
        builder: (context, _) {
          final manager = BackgroundTasks.instance;
          final tasks = manager.tasks;
          final canClear = tasks.any((task) => !task.isRunning && !task.pinned);
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  const _SheetHandle(),
                  _buildHeader(context, canClear),
                  Expanded(
                    child: tasks.isEmpty
                        ? const _EmptyTasks()
                        : SmoothScrollProvider(
                            builder: (context, controller, physics) =>
                                ListView.separated(
                                  controller: controller,
                                  physics: physics,
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    4,
                                    12,
                                    24,
                                  ),
                                  itemCount: tasks.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, i) => _buildTask(
                                    context,
                                    tasks[i],
                                    reduceMotion: reduceMotion,
                                  ),
                                ),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool canClear) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Background tasks'.tl,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tasks continue when you leave their pages.'.tl,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            key: const Key('background-task-clear'),
            tooltip: 'Clear finished tasks'.tl,
            onPressed: canClear ? BackgroundTasks.instance.clearFinished : null,
            icon: const Icon(Icons.clear_all_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildTask(
    BuildContext context,
    BackgroundTask task, {
    required bool reduceMotion,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canExpand = _hasExpandedContent(task);
    final expanded = canExpand && _expandedTaskId == task.id;
    final stateLabel = _stateLabel(task);
    final detail = _detailText(task);
    final showErrorSummary = task.errors.isNotEmpty && !expanded;

    Widget? primary;
    if (_showsActionButton(task)) {
      primary = FilledButton.tonal(
        key: const Key('background-task-action'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
        onPressed: task.onAction,
        child: Text(
          task.actionLabel!.tl,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    } else if (_showsResultAction(task)) {
      primary = FilledButton.tonal(
        key: const Key('background-task-result-action'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
        onPressed: () {
          Navigator.of(context).pop();
          task.onOpenResult?.call();
        },
        child: Text(
          (task.resultLabel ?? 'View result').tl,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : AppMotion.microDuration,
      curve: AppMotion.microCurve,
      decoration: BoxDecoration(
        color: expanded ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: expanded
              ? colors.primary.withValues(alpha: 0.4)
              : colors.outlineVariant,
          width: AppStroke.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: canExpand,
              expanded: canExpand ? expanded : null,
              child: InkWell(
                onTap: canExpand
                    ? () {
                        setState(() {
                          _expandedTaskId = expanded ? null : task.id;
                        });
                      }
                    : null,
                mouseCursor: canExpand
                    ? SystemMouseCursors.click
                    : MouseCursor.defer,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Row(
                    children: [
                      _TaskStatusBadge(task: task),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _title(task),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                height: 1.25,
                              ),
                            ),
                            if (stateLabel != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  stateLabel,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            if (detail != null)
                              Padding(
                                padding: EdgeInsets.only(
                                  top: stateLabel != null ? 1 : 2,
                                ),
                                child: Text(
                                  detail,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.textSecondary,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            if (task.isRunning)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: _taskProgress(context, task),
                              ),
                            if (showErrorSummary)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  _errorSummary(task),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.error,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (primary != null || canExpand) ...[
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ?primary,
                            if (canExpand)
                              AnimatedRotation(
                                turns: expanded ? 0.5 : 0,
                                duration: reduceMotion
                                    ? Duration.zero
                                    : AppMotion.microDuration,
                                curve: AppMotion.microCurve,
                                child: Icon(
                                  Icons.expand_more_rounded,
                                  size: 22,
                                  color: colors.textTertiary,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: reduceMotion ? Duration.zero : AppMotion.microDuration,
              curve: AppMotion.microCurve,
              alignment: Alignment.topCenter,
              child: expanded
                  ? _buildExpanded(context, task)
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpanded(BuildContext context, BackgroundTask task) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final errors = task.errors;
    final actions = task.actions;
    final showCancel = _expandsCancel(task);
    final hasFooter = actions.isNotEmpty || showCancel;
    return Column(
      key: const Key('background-task-expanded'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(
          height: 1,
          thickness: 1,
          color: colors.outlineVariant.withValues(alpha: 0.55),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(64, 10, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (errors.isNotEmpty) ...[
                Row(
                  children: [
                    if (errors.length > 1)
                      Expanded(
                        child: Text(
                          'Errors: @count'.tlParams({'count': errors.length}),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    TextButton.icon(
                      key: const Key('background-task-copy-errors'),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.error,
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: errors.join('\n\n')),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(
                        errors.length == 1 ? 'Copy'.tl : 'Copy all errors'.tl,
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
                for (var i = 0; i < errors.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == errors.length - 1 ? 0 : 6,
                    ),
                    child: SelectableText(
                      errors[i],
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                    ),
                  ),
              ],
              if (errors.isNotEmpty && hasFooter) const SizedBox(height: 10),
              if (hasFooter)
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final action in actions)
                        _SecondaryActionButton(
                          key: _taskActionKey(action.kind),
                          label: action.label,
                          icon:
                              action.kind ==
                                  BackgroundTaskActionKind.moveToFirst
                              ? Icons.vertical_align_top_rounded
                              : null,
                          destructive:
                              action.kind == BackgroundTaskActionKind.cancel,
                          onPressed: () {
                            setState(() {
                              _expandedTaskId = null;
                            });
                            action.onPressed();
                          },
                        ),
                      if (showCancel)
                        _SecondaryActionButton(
                          key: const Key('background-task-cancel'),
                          label: 'Cancel',
                          destructive: true,
                          onPressed: () {
                            task.requestCancel();
                            setState(() {
                              _expandedTaskId = null;
                            });
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: colors.onSurface.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyTasks extends StatelessWidget {
  const _EmptyTasks();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.task_alt_rounded,
              size: 28,
              color: colors.textTertiary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'No background tasks'.tl,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskStatusBadge extends StatelessWidget {
  const _TaskStatusBadge({required this.task});

  final BackgroundTask task;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, icon) = _stateVisual(context, task);
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Icon(icon, size: 21, color: foreground),
    );
  }
}

(Color, Color, IconData) _stateVisual(
  BuildContext context,
  BackgroundTask task,
) {
  final colors = Theme.of(context).colorScheme;
  final neutral = colors.surfaceContainerHighest;
  if (task.status == BackgroundTaskStatus.cancelled) {
    return (
      neutral,
      colors.onSurface.withValues(alpha: 0.6),
      Icons.cancel_outlined,
    );
  }
  if (task.isWaiting) {
    return (
      colors.tertiaryContainer,
      colors.onTertiaryContainer,
      Icons.hourglass_empty_rounded,
    );
  }
  if (task.status == BackgroundTaskStatus.failed || task.errors.isNotEmpty) {
    return (
      colors.errorContainer,
      colors.onErrorContainer,
      Icons.error_outline_rounded,
    );
  }
  if (task.needsAttention) {
    return (
      colors.tertiaryContainer,
      colors.onTertiaryContainer,
      Icons.check_circle_outline_rounded,
    );
  }
  if (task.isRunning) {
    if (task.isPaused) {
      return (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
        Icons.pause_circle_outline_rounded,
      );
    }
    if (task.isQueued) {
      return (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
        Icons.schedule_rounded,
      );
    }
    return (
      colors.primaryContainer,
      colors.onPrimaryContainer,
      Icons.sync_rounded,
    );
  }
  return (
    neutral,
    colors.onSurface.withValues(alpha: 0.65),
    Icons.check_circle_outline_rounded,
  );
}

class _SecondaryActionButton extends StatelessWidget {
  const _SecondaryActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = TextButton.styleFrom(
      foregroundColor: destructive
          ? colors.error
          : colors.onSurface.withValues(alpha: 0.78),
      visualDensity: VisualDensity.compact,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: theme.textTheme.labelLarge,
    );
    final child = Text(label.tl);
    if (icon != null) {
      return TextButton.icon(
        style: style,
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: child,
      );
    }
    return TextButton(style: style, onPressed: onPressed, child: child);
  }
}
