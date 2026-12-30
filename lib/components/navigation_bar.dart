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

  int currentPage = 0;

  final _headerOwners = <Object, int>{};
  bool _notifyScheduled = false;
  bool _disposed = false;

  ShellChrome(this.mode);

  bool get showsTopBar =>
      mode == ShellMode.compact && !hidesHeaderFor(currentPage);

  bool hidesHeaderFor(int page) => _headerOwners.containsValue(page);

  void addHeaderOwner(Object owner, int page) {
    if (_headerOwners[owner] == page) return;
    _headerOwners[owner] = page;
    _scheduleNotify();
  }

  void removeHeaderOwner(Object owner) {
    if (_headerOwners.remove(owner) != null) _scheduleNotify();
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

class ShellPageScope extends InheritedWidget {
  const ShellPageScope({super.key, required this.index, required super.child});

  final int index;

  static int? maybeIndexOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ShellPageScope>()?.index;
  }

  @override
  bool updateShouldNotify(ShellPageScope oldWidget) => index != oldWidget.index;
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
  int? _page;

  void _sync(ShellChrome? chrome, int? page) {
    if (identical(chrome, _chrome) && page == _page) {
      if (page == null) return;
      if (widget.active) {
        chrome?.addHeaderOwner(this, page);
      } else {
        chrome?.removeHeaderOwner(this);
      }
      return;
    }
    _chrome?.removeHeaderOwner(this);
    _chrome = chrome;
    _page = page;
    if (widget.active && page != null) {
      chrome?.addHeaderOwner(this, page);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(
      ShellScope.maybeOf(context)?.chrome,
      ShellPageScope.maybeIndexOf(context),
    );
  }

  @override
  void didUpdateWidget(covariant ShellHeaderOverride oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync(_chrome, _page);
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
    this.collapseSidebarLabel = 'Collapse sidebar',
    this.expandSidebarLabel = 'Expand sidebar',
    required this.observer,
    required this.navigatorKey,
    super.key,
  });

  final List<PaneItemEntry> paneItems;

  final List<PaneActionEntry> paneActions;

  final Widget Function(int page) pageBuilder;

  final void Function(int index)? onPageChanged;

  final int initialPage;

  final String collapseSidebarLabel;

  final String expandSidebarLabel;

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

  late final _sidebarCollapsed = appdata.settings.listen<bool>(
    Appdata.mainSidebarCollapsedSettingKey,
  );

  late List<NavigatorObserver> _observers;

  Widget? _cachedContent;
  ShellMode? _cachedMode;
  EdgeInsets? _cachedSideInsets;

  late int _currentPage = widget.initialPage;

  @override
  void initState() {
    super.initState();
    _pageIndex = ValueNotifier<int>(_currentPage);
    _chrome.currentPage = _currentPage;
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
    _chrome.currentPage = value;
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

  bool _instantPageSwitch = false;

  void updatePage(int index) {
    for (var listener in _naviItemTapListeners) {
      listener(index);
    }
    final popsRoute = widget.observer.routes.length > 1;
    if (popsRoute) {
      widget.navigatorKey.currentState!.popUntil((route) => route.isFirst);
    }
    if (currentPage == index) {
      return;
    }
    // The fading-out route covers the tab cross-fade, so the old tab would
    // show through while the overlay fades away.
    _instantPageSwitch = popsRoute;
    setState(() {
      currentPage = index;
    });
    mainViewUpdateHandler?.call();
  }

  void _setSidebarCollapsed(bool collapsed) {
    appdata.settings[Appdata.mainSidebarCollapsedSettingKey] = collapsed;
    unawaited(appdata.saveData());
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
    // Both slots stay mounted at fixed stack indices so switching shell
    // modes reparents nothing and keeps page navigation state.
    Widget content = ValueListenableBuilder<bool>(
      valueListenable: _sidebarCollapsed,
      builder: (context, collapsed, child) {
        final sidebarWidth = shellSidebarWidth(mode, collapsed: collapsed);
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: sidebarWidth,
              top: 0,
              right: 0,
              bottom: 0,
              child: child!,
            ),
            // The inner Navigator's modal barrier blocks the semantics of
            // everything painted before it, so the non-overlapping rail is
            // painted after the main view to stay reachable by screen readers.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: sidebarWidth,
              child: mode == ShellMode.compact
                  ? const SizedBox.shrink()
                  : SizedBox(
                      key: const ValueKey('shell-side-rail'),
                      child: buildLeft(mode, collapsed: collapsed),
                    ),
            ),
          ],
        );
      },
      // Only the sidebar chrome rebuilds on collapse; the main view subtree
      // keeps its Navigator and page states.
      child: buildMainView(),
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

  Widget buildLeft(ShellMode mode, {required bool collapsed}) {
    final showTitle = shellSidebarShowsTitles(mode, collapsed: collapsed);
    final showToggle = mode == ShellMode.expanded;
    return Builder(
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        final media = MediaQuery.of(context);
        final topPadding = math.max(media.padding.top, media.viewPadding.top);
        final bottomPadding = math.max(
          media.padding.bottom,
          media.viewPadding.bottom,
        );
        return Material(
          color: colorScheme.surfaceContainerLow,
          child: ValueListenableBuilder<int>(
            valueListenable: _pageIndex,
            builder: (context, page, _) => Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: topPadding,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      key: const ValueKey('shell-side-border'),
                      width: 1,
                      color: colorScheme.outlineVariant,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(top: topPadding),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final minHeight =
                            32.0 +
                            bottomPadding +
                            AppLayout.navRowHeight *
                                (widget.paneItems.length +
                                    widget.paneActions.length +
                                    (showToggle ? 1 : 0));
                        final needsScroll = constraints.maxHeight < minHeight;
                        final children = <Widget>[
                          const SizedBox(height: 16),
                          if (showToggle)
                            _SidebarToggleWidget(
                              collapsed: collapsed,
                              collapseLabel: widget.collapseSidebarLabel,
                              expandLabel: widget.expandSidebarLabel,
                              showTitle: showTitle,
                              onTap: () => _setSidebarCollapsed(
                                !_sidebarCollapsed.value,
                              ),
                            ),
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
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SidebarLabelRow extends StatelessWidget {
  const _SidebarLabelRow({
    required this.icon,
    required this.label,
    required this.showTitle,
  });

  final Widget icon;

  final String label;

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    if (!showTitle) return Align(alignment: Alignment.centerLeft, child: icon);
    return Row(
      children: [
        icon,
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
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
      child: _SidebarLabelRow(
        icon: icon,
        label: entry.label,
        showTitle: showTitle,
      ),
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
      child: _SidebarLabelRow(
        icon: icon,
        label: entry.label,
        showTitle: showTitle,
      ),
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

class _SidebarToggleWidget extends StatelessWidget {
  const _SidebarToggleWidget({
    required this.collapsed,
    required this.collapseLabel,
    required this.expandLabel,
    required this.showTitle,
    required this.onTap,
  });

  final bool collapsed;

  final String collapseLabel;

  final String expandLabel;

  final bool showTitle;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = collapsed ? expandLabel : collapseLabel;
    final icon = Icon(
      collapsed
          ? Icons.keyboard_double_arrow_right
          : Icons.keyboard_double_arrow_left,
    );
    final content = SizedBox(
      height: AppLayout.navRowHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: _SidebarLabelRow(icon: icon, label: label, showTitle: showTitle),
      ),
    );
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      child: Tooltip(
        message: label,
        child: InkWell(
          key: const ValueKey('shell-sidebar-toggle'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ExcludeSemantics(child: content),
        ),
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
        // The top bar overlays the page host so showing or hiding it never
        // resizes the pages; each slot pads its own content for the bar.
        return Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _NaviPageHost(
                    currentPage: state.currentPage,
                    instantSwitch: state._instantPageSwitch,
                    pageBuilder: state.widget.pageBuilder,
                  ),
                  if (showTopBar)
                    Positioned(
                      left: 0,
                      top: 0,
                      right: 0,
                      child: Padding(
                        padding: EdgeInsets.only(top: context.padding.top),
                        child: state.buildTop(),
                      ),
                    ),
                ],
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

class _NaviPageHost extends StatefulWidget {
  const _NaviPageHost({
    required this.currentPage,
    required this.pageBuilder,
    this.instantSwitch = false,
  });

  final int currentPage;

  final Widget Function(int page) pageBuilder;

  final bool instantSwitch;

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
      _switchTo(widget.currentPage, animate: !widget.instantSwitch);
    }
  }

  void _switchTo(int index, {bool animate = true}) {
    final previous = _entries[_currentPage];
    final next = _entries.putIfAbsent(index, () => _createEntry(index));
    _currentPage = index;
    for (final entry in _entries.values) {
      if (identical(entry, previous) || identical(entry, next)) continue;
      entry.visible = false;
      entry.controller.stop();
      entry.controller.value = 0;
    }
    final duration = animate
        ? (_duration ?? AppMotion.standardDuration)
        : Duration.zero;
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
    final shell = ShellScope.of(context);
    final compact = shell.mode == ShellMode.compact;
    final media = MediaQuery.of(context);
    final current = _entries[_currentPage]!;
    return Stack(
      alignment: Alignment.center,
      children: [
        for (final entry in _entries.values)
          if (!identical(entry, current))
            _buildSlot(entry, current: false, compact: compact, media: media),
        _buildSlot(current, current: true, compact: compact, media: media),
      ],
    );
  }

  Widget _buildSlot(
    _NaviPageEntry entry, {
    required bool current,
    required bool compact,
    required MediaQueryData media,
  }) {
    final chrome = ShellScope.of(context).chrome;
    final hidesHeader = chrome.hidesHeaderFor(entry.index);
    final topPadding =
        media.padding.top +
        (compact && !hidesHeader ? AppLayout.headerHeight : 0);
    return Offstage(
      key: ValueKey('shell-page-${entry.index}'),
      offstage: !entry.visible,
      child: TickerMode(
        enabled: current,
        child: IgnorePointer(
          ignoring: !current,
          child: ExcludeSemantics(
            excluding: !current,
            child: MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(top: topPadding),
              ),
              child: FadeTransition(
                opacity: entry.opacity,
                child: ShellPageScope(index: entry.index, child: entry.page),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
