part of "components.dart";

const int _kMaxToastCount = 3;

void showToast({
  required String message,
  required BuildContext context,
  Widget? icon,
  Widget? trailing,
  int? seconds,
}) {
  final state = context.findAncestorStateOfType<OverlayWidgetState>();
  if (state == null) return;
  state.showToast(
    message: message,
    icon: icon,
    trailing: trailing,
    seconds: seconds ?? 2,
  );
}

class _ToastRecord {
  const _ToastRecord(this.message, this.entry);

  final String message;

  final OverlayEntry entry;
}

class _ToastOverlay extends StatefulWidget {
  const _ToastOverlay({
    required this.message,
    this.icon,
    this.trailing,
    required this.seconds,
    required this.onDismissed,
  });

  final String message;

  final Widget? icon;

  final Widget? trailing;

  final int seconds;

  final VoidCallback onDismissed;

  @override
  State<_ToastOverlay> createState() => _ToastOverlayState();
}

class _ToastOverlayState extends State<_ToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.route(AppMotion.microDuration),
    );
    _curve = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.microCurve,
      reverseCurve: AppMotion.reverseCurve,
    );
    _controller.forward();
    _dismissTimer = Timer(Duration(seconds: widget.seconds), _dismiss);
  }

  Future<void> _dismiss() async {
    if (!mounted) return;
    await _controller.reverse();
    if (mounted) widget.onDismissed();
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      bottom: 24 + MediaQuery.viewInsetsOf(context).bottom,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: FadeTransition(
          opacity: _curve,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.12),
              end: Offset.zero,
            ).animate(_curve),
            child: Material(
              color: Theme.of(context).colorScheme.inverseSurface,
              borderRadius: AppRadius.lgAll,
              elevation: 3,
              surfaceTintColor: Colors.transparent,
              textStyle: ts.withColor(
                Theme.of(context).colorScheme.onInverseSurface,
              ),
              child: IconTheme(
                data: IconThemeData(
                  color: Theme.of(context).colorScheme.onInverseSurface,
                ),
                child: IntrinsicWidth(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 16,
                    ),
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width - 32,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.icon != null) widget.icon!.paddingRight(10),
                        Expanded(
                          child: Text(
                            widget.message,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (widget.trailing != null)
                          TextButtonTheme(
                            data: TextButtonThemeData(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 28),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                            child: widget.trailing!.paddingLeft(10),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OverlayWidget extends StatefulWidget {
  const OverlayWidget(this.child, {super.key});

  final Widget child;

  @override
  State<OverlayWidget> createState() => OverlayWidgetState();
}

class OverlayWidgetState extends State<OverlayWidget> {
  final overlayKey = GlobalKey<OverlayState>();

  var entries = <OverlayEntry>[];

  final _toasts = <_ToastRecord>[];

  void addOverlay(OverlayEntry entry) {
    if (overlayKey.currentState != null) {
      overlayKey.currentState!.insert(entry);
      entries.add(entry);
    }
  }

  void remove(OverlayEntry entry) {
    if (entries.remove(entry)) {
      entry.remove();
    }
  }

  void showToast({
    required String message,
    Widget? icon,
    Widget? trailing,
    required int seconds,
  }) {
    if (_toasts.any((toast) => toast.message == message)) return;
    while (_toasts.length >= _kMaxToastCount) {
      _toasts.removeAt(0).entry.remove();
    }
    late final _ToastRecord record;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _ToastOverlay(
        message: message,
        icon: icon,
        trailing: trailing,
        seconds: seconds,
        onDismissed: () {
          if (_toasts.remove(record)) {
            entry.remove();
          }
        },
      ),
    );
    record = _ToastRecord(message, entry);
    if (overlayKey.currentState == null) return;
    overlayKey.currentState!.insert(entry);
    _toasts.add(record);
  }

  @override
  void dispose() {
    _toasts.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(
      key: overlayKey,
      initialEntries: [OverlayEntry(builder: (context) => widget.child)],
    );
  }
}

void showDialogMessage(BuildContext context, String title, String message) {
  showAppDialog(
    context: context,
    builder: (context) => ContentDialog(
      title: title,
      content: Text(message).paddingHorizontal(16),
      actions: [FilledButton(onPressed: context.pop, child: Text("OK".tl))],
    ),
  );
}

Future<void> showConfirmDialog({
  required BuildContext context,
  required String title,
  required String content,
  required void Function() onConfirm,
  String confirmText = "Confirm",
  Color? btnColor,
}) async {
  final animationStyle = AppMotion.standardStyleFor(context);
  final confirmed = await showAppDialog<bool>(
    context: context,
    animationStyle: animationStyle,
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return ContentDialog(
        title: title,
        content: Text(content).paddingHorizontal(16).paddingVertical(8),
        actions: [
          FilledButton(
            onPressed: () => context.pop(true),
            style: btnColor == null
                ? null
                : FilledButton.styleFrom(
                    backgroundColor: btnColor,
                    foregroundColor: btnColor == colors.error
                        ? colors.onError
                        : ThemeData.estimateBrightnessForColor(btnColor) ==
                              Brightness.dark
                        ? Colors.white
                        : Colors.black,
                  ),
            child: Text(confirmText.tl),
          ),
        ],
      );
    },
  );
  if (confirmed == true) {
    await Future<void>.delayed(animationStyle.reverseDuration ?? Duration.zero);
    onConfirm();
  }
}

class LoadingDialogController extends ChangeNotifier {
  LoadingDialogController({String? message, bool withProgress = false})
    : _title = message,
      _progress = withProgress ? 0 : null,
      progressListenable = ValueNotifier<double?>(withProgress ? 0 : null),
      messageListenable = ValueNotifier<String?>(null);

  double? _progress;
  final String? _title;
  String? _detail;
  final ValueNotifier<double?> progressListenable;
  final ValueNotifier<String?> messageListenable;
  VoidCallback? _closeDialog;
  VoidCallback? _onCancel;
  BackgroundTask? task;
  bool closed = false;
  bool viewClosed = false;
  bool _cancelRequested = false;

  double? get progress => _progress;
  String? get title => _title;
  String? get message => _detail;

  void close({String? message}) {
    if (closed) return;
    if (message != null) {
      _detail = message;
      task?.update(message: message);
    }
    closed = true;
    task?.finish();
    task?.onCancel = null;
    _dismissView();
  }

  void fail(Object error) {
    if (closed) return;
    task?.fail(error);
    close();
  }

  void addError(Object error) {
    if (!closed) task?.addError(error.toString());
  }

  void cancel() {
    if (closed || _onCancel == null) return;
    if (task != null) {
      task!.requestCancel();
    } else {
      _cancelOperation();
    }
  }

  void _cancelOperation() {
    if (closed || _cancelRequested) return;
    _cancelRequested = true;
    try {
      _onCancel?.call();
    } finally {
      _dismissView();
    }
  }

  /// Closing only the view keeps progress, callbacks and task ownership alive.
  void minimize() => _dismissView();

  void _dismissView() {
    viewClosed = true;
    final closeView = _closeDialog;
    _closeDialog = null;
    closeView?.call();
  }

  void setProgress(double? value, {String? progressLabel}) {
    if (closed) return;
    _progress = value?.clamp(0.0, 1.0);
    progressListenable.value = _progress;
    final tracked = task;
    if (tracked != null) {
      if (_progress == null) {
        tracked.update(completed: 0, total: 0, progressLabel: '');
      } else {
        final percent = (_progress! * 100).round();
        tracked.update(
          completed: percent,
          total: 100,
          progressLabel: progressLabel ?? '$percent%',
        );
      }
    }
    notifyListeners();
  }

  void setMessage(String message) {
    if (closed) return;
    _detail = message;
    messageListenable.value = message;
    task?.update(message: message);
    notifyListeners();
  }

  @override
  void dispose() {
    progressListenable.dispose();
    messageListenable.dispose();
    super.dispose();
  }
}

int _loadingTaskSequence = 0;

LoadingDialogController showLoadingDialog(
  BuildContext context, {
  void Function()? onCancel,
  bool barrierDismissible = true,
  bool allowCancel = true,
  bool allowBackground = false,
  bool trackTask = true,
  String? taskKey,
  String? message,
  String cancelButtonText = "Cancel",
  bool withProgress = false,
}) {
  final controller = LoadingDialogController(
    message: message,
    withProgress: withProgress,
  );
  final canCancel = allowCancel && onCancel != null;
  final canDismiss = allowBackground || canCancel;
  controller._onCancel = canCancel ? onCancel : null;
  if (trackTask) {
    controller.task = BackgroundTasks.instance.start(
      taskKey ?? 'loading-dialog:${++_loadingTaskSequence}',
      controller.title ?? 'Loading'.tl,
      cancellable: canCancel,
    );
    controller.task!.onCancel = canCancel ? controller._cancelOperation : null;
    if (withProgress) controller.setProgress(0);
  }

  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    animationStyle: AppMotion.standardStyleFor(context),
    barrierColor: AppScrim.colorFor(context),
    barrierDismissible: barrierDismissible && canDismiss,
    builder: (context) => PopScope(
      canPop: canDismiss,
      child: ContentDialog(
        title: controller.title ?? 'Loading'.tl,
        dismissible: canDismiss,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<String?>(
              valueListenable: controller.messageListenable,
              builder: (context, message, _) {
                if (message == null || message.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(message.tl),
                );
              },
            ),
            ValueListenableBuilder<double?>(
              valueListenable: controller.progressListenable,
              builder: (context, progress, _) => LinearProgressIndicator(
                value: progress,
                backgroundColor: context.colorScheme.surfaceContainerHighest,
              ).paddingHorizontal(16).paddingVertical(16),
            ),
          ],
        ),
        actions: [
          if (allowBackground)
            TextButton(
              key: const Key('loading-dialog-continue'),
              onPressed: controller.minimize,
              child: Text('Continue in background'.tl),
            ),
          if (canCancel)
            FilledButton(
              onPressed: controller.cancel,
              child: Text(cancelButtonText.tl),
            ),
        ],
      ),
    ),
  );
  controller._closeDialog = () {
    if (route.isActive) navigator.removeRoute(route);
  };
  navigator.push(route).then((_) {
    controller._closeDialog = null;
    controller.viewClosed = true;
    // With background mode, Back/X/barrier dismiss only the view. Otherwise
    // dismissal is a real cancel only when the operation supplied a callback.
    if (!controller.closed && !allowBackground && canCancel) {
      controller.cancel();
    }
  });
  return controller;
}

class ContentDialog extends StatelessWidget {
  const ContentDialog({
    super.key,
    this.title,
    required this.content,
    this.dismissible = true,
    this.actions = const [],
  });

  final String? title;

  final Widget content;

  final List<Widget> actions;

  final bool dismissible;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    // The dialog keeps 24px above and below on every screen; a long body
    // scrolls inside the card instead of pushing the actions off screen.
    final maxHeight = math.max(160.0, size.height - padding.vertical - 48);
    final inset = size.width < AppLayout.dialogCompactMax
        ? const EdgeInsets.symmetric(horizontal: 4, vertical: 24)
        : const EdgeInsets.symmetric(horizontal: 16, vertical: 24);
    final dialogWidth = math.min(600.0, size.width - inset.horizontal);
    Widget card = ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: dialogWidth,
        maxWidth: dialogWidth,
        maxHeight: maxHeight,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Appbar(
              leading: dismissible
                  ? IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Close'.tl,
                      onPressed: context.pop,
                    )
                  : const SizedBox(width: 48, height: 48),
              title: Text(title!),
              backgroundColor: context.colorScheme.surfaceContainerHigh,
            ),
          Flexible(
            child: DefaultTextStyle(
              style:
                  Theme.of(context).dialogTheme.contentTextStyle ??
                  Theme.of(context).textTheme.bodyMedium!,
              child: SmoothScrollProvider(
                builder: (context, controller, physics) =>
                    SingleChildScrollView(
                      controller: controller,
                      physics: physics,
                      child: Padding(
                        padding: EdgeInsets.only(top: title == null ? 0 : 12),
                        child: content,
                      ),
                    ),
              ),
            ),
          ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
              child: Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: actions,
                ),
              ),
            ),
        ],
      ),
    );
    if (padding.top > 0 || padding.bottom > 0) {
      card = MediaQuery.removePadding(
        removeTop: true,
        removeBottom: true,
        context: context,
        child: card,
      );
    }
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: inset,
      child: card,
    );
  }
}

class DialogChoice<T> {
  const DialogChoice({required this.value, required this.title, this.subtitle});

  final T value;
  final String title;
  final String? subtitle;
}

Future<T?> showChoiceDialog<T>({
  required BuildContext context,
  required String title,
  String? message,
  required List<DialogChoice<T>> choices,
}) {
  return showAppDialog<T>(
    context: context,
    builder: (context) => ContentDialog(
      title: title,
      content: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(message),
                ),
              ),
            for (final choice in choices)
              ListTile(
                title: Text(
                  choice.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: choice.subtitle == null
                    ? null
                    : Text(choice.subtitle!),
                onTap: () => Navigator.of(context).pop(choice.value),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showInputDialog({
  required BuildContext context,
  required String title,
  String? hintText,
  required FutureOr<Object?> Function(String) onConfirm,
  String? initialValue,
  String confirmText = "Confirm",
  String cancelText = "Cancel",
  RegExp? inputValidator,
  String? image,
  Uint8List? imageData,
}) {
  var controller = TextEditingController(text: initialValue);
  bool isLoading = false;
  String? error;

  return showAppDialog(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return ContentDialog(
            title: title,
            content: Column(
              children: [
                if (image != null)
                  SizedBox(
                    height: 108,
                    child: Image.network(image, fit: BoxFit.none),
                  ).paddingBottom(8),
                if (image == null && imageData != null)
                  SizedBox(
                    height: 108,
                    child: Image.memory(imageData, fit: BoxFit.none),
                  ).paddingBottom(8),
                TextField(
                  contextMenuBuilder: appTextSelectionContextMenuBuilder,
                  controller: controller,
                  decoration: InputDecoration(
                    hintText: hintText,
                    border: const OutlineInputBorder(),
                    errorText: error,
                  ),
                ).paddingHorizontal(16),
              ],
            ),
            actions: [
              Button.filled(
                isLoading: isLoading,
                onPressed: () async {
                  if (inputValidator != null &&
                      !inputValidator.hasMatch(controller.text)) {
                    setState(() => error = "Invalid input");
                    return;
                  }
                  var futureOr = onConfirm(controller.text);
                  Object? result;
                  if (futureOr is Future) {
                    setState(() => isLoading = true);
                    result = await futureOr;
                    setState(() => isLoading = false);
                  } else {
                    result = futureOr;
                  }
                  if (result == null) {
                    context.pop();
                  } else {
                    setState(() => error = result.toString());
                  }
                },
                child: Text(confirmText.tl),
              ),
            ],
          );
        },
      );
    },
  );
}

void showInfoDialog({
  required BuildContext context,
  required String title,
  required String content,
  String confirmText = "OK",
}) {
  showAppDialog(
    context: context,
    builder: (context) {
      return ContentDialog(
        title: title,
        content: Text(content).paddingHorizontal(16).paddingVertical(8),
        actions: [
          Button.filled(onPressed: context.pop, child: Text(confirmText.tl)),
        ],
      );
    },
  );
}

Future<int?> showSelectDialog({
  required String title,
  required List<String> options,
  int? initialIndex,
}) async {
  int? current = initialIndex;

  await showAppDialog(
    context: App.rootContext,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return ContentDialog(
            title: title,
            content: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Select(
                    current: current == null ? "" : options[current!],
                    values: options,
                    minWidth: 156,
                    onTap: (i) {
                      setState(() {
                        current = i;
                      });
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  current = null;
                  context.pop();
                },
                child: Text('Cancel'.tl),
              ),
              FilledButton(
                onPressed: current == null ? null : context.pop,
                child: Text('Confirm'.tl),
              ),
            ],
          );
        },
      );
    },
  );

  return current;
}
