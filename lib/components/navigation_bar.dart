part of 'components.dart';

class PaneItemEntry {
  String label;

  IconData icon;

  IconData activeIcon;

  PaneItemEntry({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

class PaneActionEntry {
  String label;

  IconData icon;

  VoidCallback onTap;

  /// Replaces [icon] so the entry can react to app state without rebuilding
  /// the whole pane.
  Widget Function()? iconBuilder;

  PaneActionEntry({
    required this.label,
    required this.icon,
    required this.onTap,
    this.iconBuilder,
  });
}

class ShellChrome extends ChangeNotifier {
  ShellMode mode;
  final _headerOwners = <Object>{};
  bool _notifyScheduled = false;
  bool _disposed = false;

  ShellChrome(this.mode);

  bool get showsTopBar => mode == ShellMode.compact && _headerOwners.isEmpty;

  void addHeaderOwner(Object owner) {
    if (_headerOwners.add(owner)) _scheduleNotify();
  }

  void removeHeaderOwner(Object owner) {
    if (_headerOwners.remove(owner)) _scheduleNotify();
  }

  void _scheduleNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ShellScope extends InheritedWidget {
  const ShellScope({
    super.key,
    required this.mode,
    required this.chrome,
    required super.child,
  });

  final ShellMode mode;
  final ShellChrome chrome;

  static ShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ShellScope>();
  }

  static ShellMode? modeOf(BuildContext context) => maybeOf(context)?.mode;

  static ShellScope of(BuildContext context) => maybeOf(context)!;

  @override
  bool updateShouldNotify(ShellScope oldWidget) {
    return mode != oldWidget.mode || chrome != oldWidget.chrome;
  }
}

class ShellHeaderOverride extends StatefulWidget {
  const ShellHeaderOverride({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  State<ShellHeaderOverride> createState() => _ShellHeaderOverrideState();
}

class _ShellHeaderOverrideState extends State<ShellHeaderOverride> {
  ShellChrome? _chrome;

  void _sync(ShellChrome? chrome) {
    if (identical(chrome, _chrome)) {
      if (widget.active) {
        _chrome?.addHeaderOwner(this);
      } else {
        _chrome?.removeHeaderOwner(this);
      }
      return;
    }
    _chrome?.removeHeaderOwner(this);
    _chrome = chrome;
    if (widget.active) _chrome?.addHeaderOwner(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(ShellScope.maybeOf(context)?.chrome);
  }

  @override
  void didUpdateWidget(covariant ShellHeaderOverride oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync(_chrome);
  }

  @override
  void dispose() {
    _chrome?.removeHeaderOwner(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class NaviPane extends StatefulWidget {
  const NaviPane({
    required this.paneItems,
    required this.paneActions,
    required this.pageBuilder,
    this.initialPage = 0,
    this.onPageChanged,
    required this.observer,
    required this.navigatorKey,
    super.key,
  });

  final List<PaneItemEntry> paneItems;

  final List<PaneActionEntry> paneActions;

  final Widget Function(int page) pageBuilder;

  final void Function(int index)? onPageChanged;

  final int initialPage;

  final NaviObserver observer;

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<NaviPane> createState() => NaviPaneState();

  static NaviPaneState of(BuildContext context) {
    return context.findAncestorStateOfType<NaviPaneState>()!;
  }
}

typedef NaviItemTapListener = void Function(int);

class NaviPaneState extends State<NaviPane> {
  final _canPop = ValueNotifier<bool>(true);

  late final ValueNotifier<int> _pageIndex;

  late List<NavigatorObserver> _observers;

  Widget? _cachedContent;
  ShellMode? _cachedMode;
  EdgeInsets? _cachedSideInsets;

  late int _currentPage = widget.initialPage;

  @override
  void initState() {
    super.initState();
    _pageIndex = ValueNotifier<int>(_currentPage);
    _observers = [widget.observer];
  }

  @override
  void didUpdateWidget(covariant NaviPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.observer, widget.observer)) {
      _observers = [widget.observer];
    }
    _cachedContent = null;
  }

  int get currentPage => _currentPage;

  set currentPage(int value) {
    if (value == _currentPage) return;
    _currentPage = value;
    _pageIndex.value = value;
    widget.onPageChanged?.call(value);
  }

  void Function()? mainViewUpdateHandler;

  final _naviItemTapListeners = <NaviItemTapListener>[];

  void addNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.add(listener);
  }

  void removeNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.remove(listener);
  }

  final _chrome = ShellChrome(ShellMode.compact);

  ShellMode? _mode;

  void updatePage(int index) {
    for (var listener in _naviItemTapListeners) {
      listener(index);
    }
    if (widget.observer.routes.length > 1) {
      widget.navigatorKey.currentState!.popUntil((route) => route.isFirst);
    }
    if (currentPage == index) {
      return;
    }
    setState(() {
      currentPage = index;
    });
    mainViewUpdateHandler?.call();
  }

  @override
  void dispose() {
    _chrome.dispose();
    _canPop.dispose();
    _pageIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mode = resolveShellMode(constraints.maxWidth, previous: _mode);
        _mode = mode;
        _chrome.mode = mode;
        final landscape =
            App.isMobile &&
            MediaQuery.orientationOf(context) == Orientation.landscape;
        final EdgeInsets sideInsets;
        if (landscape) {
          final viewPadding = MediaQuery.viewPaddingOf(context);
          final gesture = MediaQuery.systemGestureInsetsOf(context);
          sideInsets = EdgeInsets.only(
            left: math.max(viewPadding.left, gesture.left),
            right: math.max(viewPadding.right, gesture.right),
          );
        } else {
          sideInsets = EdgeInsets.zero;
        }
        if (_cachedContent == null ||
            mode != _cachedMode ||
            sideInsets != _cachedSideInsets) {
          _cachedMode = mode;
          _cachedSideInsets = sideInsets;
          _cachedContent = _buildShellContent(mode, sideInsets);
        }
        return _cachedContent!;
      },
    );
  }

  Widget _buildShellContent(ShellMode mode, EdgeInsets sideInsets) {
    final railWidth = switch (mode) {
      ShellMode.compact => 0.0,
      ShellMode.rail => AppLayout.railFoldedWidth,
      ShellMode.expanded => AppLayout.railExpandedWidth,
    };
    // Both slots stay mounted at fixed stack indices so switching shell
    // modes reparents nothing and keeps page navigation state.
    Widget content = Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: railWidth,
          child: mode == ShellMode.compact
              ? const SizedBox.shrink()
              : SizedBox(
                  key: const ValueKey('shell-side-rail'),
                  child: buildLeft(mode),
                ),
        ),
        Positioned(
          left: railWidth,
          top: 0,
          right: 0,
          bottom: 0,
          child: buildMainView(),
        ),
      ],
    );
    if (sideInsets != EdgeInsets.zero) {
      content = Padding(padding: sideInsets, child: content);
    }
    return _NaviPopScope(
      action: () {
        if (App.mainNavigatorKey!.currentState!.canPop()) {
          App.mainNavigatorKey!.currentState!.maybePop();
        } else {
          SystemNavigator.pop();
        }
      },
      popGesture: App.isIOS && mode != ShellMode.compact,
      child: ShellScope(mode: mode, chrome: _chrome, child: content),
    );
  }

  Widget buildMainView() {
    return ValueListenableBuilder<bool>(
      valueListenable: _canPop,
      builder: (context, canPop, child) => PopScope(
        canPop: canPop,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) {
            return;
          }
          widget.navigatorKey.currentState?.maybePop(result);
        },
        child: child!,
      ),
      child: NotificationListener<NavigationNotification>(
        onNotification: (NavigationNotification notification) {
          final bool nextCanPop = !notification.canHandlePop;
          if (nextCanPop != _canPop.value) {
            _canPop.value = nextCanPop;
          }
          return false;
        },
        child: ContentLayout(
          builder: (context, _) => Navigator(
            observers: _observers,
            key: widget.navigatorKey,
            onGenerateRoute: (settings) => AppPageRoute(
              preventRebuild: false,
              transitionBuilder: const StaticPageTransitionBuilder(),
              builder: (context) {
                return _NaviMainView(state: this);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget buildMainViewContent() {
    return widget.pageBuilder(currentPage);
  }

  Widget buildTop() {
    return Material(
      key: const ValueKey('shell-top-bar'),
      color: Theme.of(context).colorScheme.surface,
      child: Container(
        height: AppLayout.headerHeight,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: AppHeaderContent(
          title: Text(widget.paneItems[currentPage].label),
          actions: [
            for (var action in widget.paneActions)
              Tooltip(
                message: action.label,
                child: IconButton(
                  icon: action.iconBuilder?.call() ?? Icon(action.icon),
                  onPressed: action.onTap,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget buildBottom() {
    return Material(
      key: const ValueKey('shell-bottom-bar'),
      textStyle: Theme.of(context).textTheme.labelSmall,
      elevation: 0,
      child: Container(
        height: AppLayout.bottomBarHeight,
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: 1,
            ),
          ),
        ),
        child: Row(
          children: List<Widget>.generate(widget.paneItems.length, (index) {
            return Expanded(
              child: _SingleBottomNaviWidget(
                enabled: currentPage == index,
                entry: widget.paneItems[index],
                onTap: () {
                  updatePage(index);
                },
                key: ValueKey(index),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget buildLeft(ShellMode mode) {
    final showTitle = mode == ShellMode.expanded;
    const paddingHorizontal = 12.0;
    return Builder(
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        return Material(
          color: colorScheme.surface,
          child: ValueListenableBuilder<int>(
            valueListenable: _pageIndex,
            builder: (context, page, _) => Container(
              height: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: paddingHorizontal,
              ),
              decoration: BoxDecoration(
                border: Border(
                  right: BorderSide(
                    color: colorScheme.outlineVariant,
                    width: 1.0,
                  ),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final padding = MediaQuery.paddingOf(context);
                  final viewPadding = MediaQuery.viewPaddingOf(context);
                  final topPadding = math.max(padding.top, viewPadding.top);
                  final bottomPadding = math.max(
                    padding.bottom,
                    viewPadding.bottom,
                  );
                  final minHeight =
                      32.0 +
                      topPadding +
                      bottomPadding +
                      AppLayout.navRowHeight *
                          (widget.paneItems.length + widget.paneActions.length);
                  final needsScroll = constraints.maxHeight < minHeight;
                  final children = <Widget>[
                    const SizedBox(height: 16),
                    SizedBox(height: topPadding),
                    ...List<Widget>.generate(
                      widget.paneItems.length,
                      (index) => _SideNaviWidget(
                        enabled: page == index,
                        entry: widget.paneItems[index],
                        showTitle: showTitle,
                        onTap: () {
                          updatePage(index);
                        },
                        key: ValueKey(index),
                      ),
                    ),
                    if (needsScroll)
                      const SizedBox(height: 16)
                    else
                      const Spacer(),
                    ...List<Widget>.generate(
                      widget.paneActions.length,
                      (index) => _PaneActionWidget(
                        entry: widget.paneActions[index],
                        showTitle: showTitle,
                        key: ValueKey(index + widget.paneItems.length),
                      ),
                    ),
                    SizedBox(height: 16 + bottomPadding),
                  ];
                  final column = Column(
                    mainAxisSize: needsScroll
                        ? MainAxisSize.min
                        : MainAxisSize.max,
                    children: children,
                  );
                  return needsScroll
                      ? SmoothScrollProvider(
                          builder: (context, controller, physics) =>
                              SingleChildScrollView(
                                controller: controller,
                                physics: physics,
                                child: column,
                              ),
                        )
                      : column;
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SideNaviWidget extends StatelessWidget {
  const _SideNaviWidget({
    required this.enabled,
    required this.entry,
    required this.onTap,
    required this.showTitle,
    super.key,
  });

  final bool enabled;

  final PaneItemEntry entry;

  final VoidCallback onTap;

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = Icon(enabled ? entry.activeIcon : entry.icon);
    final content = AnimatedContainer(
      duration: AppMotion.micro(context),
      curve: AppMotion.microCurve,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      height: AppLayout.navRowHeight,
      decoration: BoxDecoration(
        color: enabled ? colorScheme.primaryContainer : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: showTitle
          ? Row(
              children: [
                icon,
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            )
          : Align(alignment: Alignment.centerLeft, child: icon),
    );
    return Semantics(
      selected: enabled,
      button: true,
      child: Tooltip(
        message: entry.label,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: content,
        ),
      ),
    );
  }
}

class _PaneActionWidget extends StatelessWidget {
  const _PaneActionWidget({
    required this.entry,
    required this.showTitle,
    super.key,
  });

  final PaneActionEntry entry;

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final icon = entry.iconBuilder?.call() ?? Icon(entry.icon);
    final content = AnimatedContainer(
      duration: AppMotion.micro(context),
      curve: AppMotion.microCurve,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      height: AppLayout.navRowHeight,
      child: showTitle
          ? Row(
              children: [
                icon,
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            )
          : Align(alignment: Alignment.centerLeft, child: icon),
    );
    return Tooltip(
      message: entry.label,
      child: InkWell(
        onTap: entry.onTap,
        borderRadius: BorderRadius.circular(12),
        child: content,
      ),
    );
  }
}

class _SingleBottomNaviWidget extends StatefulWidget {
  const _SingleBottomNaviWidget({
    required this.enabled,
    required this.entry,
    required this.onTap,
    super.key,
  });

  final bool enabled;

  final PaneItemEntry entry;

  final VoidCallback onTap;

  @override
  State<_SingleBottomNaviWidget> createState() =>
      _SingleBottomNaviWidgetState();
}

class _SingleBottomNaviWidgetState extends State<_SingleBottomNaviWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController controller;
  late final CurvedAnimation _curve;

  bool isHovering = false;

  @override
  void dispose() {
    _curve.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = AppMotion.micro(context);
    controller.duration = duration;
    if (duration == Duration.zero) {
      controller.value = widget.enabled ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant _SingleBottomNaviWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      if (controller.duration == Duration.zero) {
        controller.value = widget.enabled ? 1 : 0;
      } else if (widget.enabled) {
        controller.forward(from: 0);
      } else {
        controller.reverse(from: 1);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      value: widget.enabled ? 1 : 0,
      vsync: this,
      duration: AppMotion.microDuration,
    );
    _curve = CurvedAnimation(parent: controller, curve: AppMotion.microCurve);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (details) => setState(() => isHovering = true),
          onExit: (details) => setState(() => isHovering = false),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onTap,
            child: buildContent(),
          ),
        );
      },
    );
  }

  Widget buildContent() {
    final value = controller.value;
    final colorScheme = Theme.of(context).colorScheme;
    final icon = Icon(
      widget.enabled ? widget.entry.activeIcon : widget.entry.icon,
    );
    return Center(
      child: Container(
        width: 64,
        height: 28,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(32)),
          color: isHovering ? colorScheme.surfaceContainer : Colors.transparent,
        ),
        child: Center(
          child: Container(
            width: 32 + value * 32,
            height: 28,
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.all(Radius.circular(32)),
              color: value != 0
                  ? colorScheme.secondaryContainer
                  : Colors.transparent,
            ),
            child: Center(child: icon),
          ),
        ),
      ),
    );
  }
}

class NaviObserver extends NavigatorObserver implements Listenable {
  var routes = Queue<Route>();

  @override
  void didPop(Route route, Route? previousRoute) {
    routes.removeLast();
    notifyListeners();
  }

  @override
  void didPush(Route route, Route? previousRoute) {
    routes.addLast(route);
    notifyListeners();
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    routes.remove(route);
    notifyListeners();
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    routes.remove(oldRoute);
    if (newRoute != null) {
      routes.add(newRoute);
    }
    notifyListeners();
  }

  List<VoidCallback> listeners = [];

  @override
  void addListener(VoidCallback listener) {
    listeners.add(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners.remove(listener);
  }

  void notifyListeners() {
    for (var listener in listeners) {
      listener();
    }
  }
}

class _NaviPopScope extends StatelessWidget {
  const _NaviPopScope({
    required this.child,
    this.popGesture = false,
    required this.action,
  });

  final Widget child;
  final bool popGesture;
  final VoidCallback action;

  static bool panStartAtEdge = false;

  @override
  Widget build(BuildContext context) {
    Widget res = child;
    if (popGesture) {
      res = GestureDetector(
        onPanStart: (details) {
          if (details.globalPosition.dx < 64) {
            panStartAtEdge = true;
          }
        },
        onPanEnd: (details) {
          if (details.velocity.pixelsPerSecond.dx < 0 ||
              details.velocity.pixelsPerSecond.dx > 0) {
            if (panStartAtEdge) {
              action();
            }
          }
          panStartAtEdge = false;
        },
        child: res,
      );
    }
    return res;
  }
}

class _NaviMainView extends StatefulWidget {
  const _NaviMainView({required this.state});

  final NaviPaneState state;

  @override
  State<_NaviMainView> createState() => _NaviMainViewState();
}

class _NaviMainViewState extends State<_NaviMainView> {
  NaviPaneState get state => widget.state;

  void _handleUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    state.mainViewUpdateHandler = _handleUpdate;
    super.initState();
  }

  @override
  void didUpdateWidget(covariant _NaviMainView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state, widget.state)) {
      if (oldWidget.state.mainViewUpdateHandler == _handleUpdate) {
        oldWidget.state.mainViewUpdateHandler = null;
      }
      state.mainViewUpdateHandler = _handleUpdate;
    }
  }

  @override
  void dispose() {
    if (state.mainViewUpdateHandler == _handleUpdate) {
      state.mainViewUpdateHandler = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.of(context);
    final compact = shell.mode == ShellMode.compact;
    return ListenableBuilder(
      listenable: shell.chrome,
      builder: (context, _) {
        final showTopBar = compact && shell.chrome.showsTopBar;
        // Slot wrappers keep the same widget types in every mode so the
        // middle page slot is not remounted when bars appear or disappear.
        return Column(
          children: [
            Padding(
              padding: EdgeInsets.only(
                top: showTopBar ? context.padding.top : 0,
              ),
              child: showTopBar ? state.buildTop() : const SizedBox.shrink(),
            ),
            Expanded(
              child: _MediaQueryChrome(
                removeTop: showTopBar,
                child: _NaviPageHost(
                  currentPage: state.currentPage,
                  pageBuilder: state.widget.pageBuilder,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(
                bottom: compact ? context.padding.bottom : 0,
              ),
              child: compact ? state.buildBottom() : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }
}

class _MediaQueryChrome extends StatelessWidget {
  const _MediaQueryChrome({required this.removeTop, required this.child});

  final bool removeTop;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.removePadding(
      context: context,
      removeTop: removeTop,
      child: child,
    );
  }
}

class _NaviPageHost extends StatefulWidget {
  const _NaviPageHost({required this.currentPage, required this.pageBuilder});

  final int currentPage;

  final Widget Function(int page) pageBuilder;

  @override
  State<_NaviPageHost> createState() => _NaviPageHostState();
}

class _NaviPageEntry {
  _NaviPageEntry({
    required this.index,
    required this.page,
    required this.controller,
    required this.opacity,
  });

  final int index;

  Widget page;

  final AnimationController controller;

  final CurvedAnimation opacity;

  bool visible = true;
}

class _NaviPageHostState extends State<_NaviPageHost>
    with TickerProviderStateMixin {
  final _entries = <int, _NaviPageEntry>{};

  late int _currentPage;

  Duration? _duration;

  @override
  void initState() {
    super.initState();
    _currentPage = widget.currentPage;
    _entries[_currentPage] = _createEntry(_currentPage, value: 1);
  }

  _NaviPageEntry _createEntry(int index, {double value = 0}) {
    final controller = AnimationController(
      vsync: this,
      duration: _duration ?? AppMotion.standardDuration,
      value: value,
    );
    final opacity = CurvedAnimation(
      parent: controller,
      curve: AppMotion.standardCurve,
      reverseCurve: AppMotion.reverseCurve,
    );
    final entry = _NaviPageEntry(
      index: index,
      page: widget.pageBuilder(index),
      controller: controller,
      opacity: opacity,
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.dismissed &&
          mounted &&
          index != _currentPage &&
          entry.visible) {
        setState(() => entry.visible = false);
      }
    });
    return entry;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = AppMotion.standard(context);
    _duration = duration;
    for (final entry in _entries.values) {
      entry.controller.duration = duration;
    }
    if (duration == Duration.zero) {
      for (final entry in _entries.values) {
        final current = entry.index == _currentPage;
        entry.visible = current;
        entry.controller.stop();
        entry.controller.value = current ? 1 : 0;
      }
    }
  }

  @override
  void didUpdateWidget(covariant _NaviPageHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.pageBuilder, widget.pageBuilder)) {
      for (final entry in _entries.values) {
        final page = widget.pageBuilder(entry.index);
        if (!identical(page, entry.page)) {
          entry.page = page;
        }
      }
    }
    if (widget.currentPage != _currentPage) {
      _switchTo(widget.currentPage);
    }
  }

  void _switchTo(int index) {
    final previous = _entries[_currentPage];
    final next = _entries.putIfAbsent(index, () => _createEntry(index));
    _currentPage = index;
    for (final entry in _entries.values) {
      if (identical(entry, previous) || identical(entry, next)) continue;
      entry.visible = false;
      entry.controller.stop();
      entry.controller.value = 0;
    }
    final duration = _duration ?? AppMotion.standardDuration;
    if (previous != null && !identical(previous, next)) {
      if (duration == Duration.zero || previous.controller.value == 0) {
        previous.visible = false;
        previous.controller.stop();
        previous.controller.value = 0;
      } else {
        previous.visible = true;
        previous.controller.reverse(from: previous.controller.value);
      }
    }
    next.visible = true;
    if (duration == Duration.zero) {
      next.controller.stop();
      next.controller.value = 1;
    } else if (next.controller.value < 1) {
      next.controller.forward(from: next.controller.value);
    }
  }

  @override
  void dispose() {
    for (final entry in _entries.values) {
      entry.opacity.dispose();
      entry.controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = _entries[_currentPage]!;
    return Stack(
      alignment: Alignment.center,
      children: [
        for (final entry in _entries.values)
          if (!identical(entry, current)) _buildSlot(entry, current: false),
        _buildSlot(current, current: true),
      ],
    );
  }

  Widget _buildSlot(_NaviPageEntry entry, {required bool current}) {
    return Offstage(
      key: ValueKey('shell-page-${entry.index}'),
      offstage: !entry.visible,
      child: TickerMode(
        enabled: current,
        child: IgnorePointer(
          ignoring: !current,
          child: ExcludeSemantics(
            excluding: !current,
            child: FadeTransition(opacity: entry.opacity, child: entry.page),
          ),
        ),
      ),
    );
  }
}
