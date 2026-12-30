part of 'components.dart';

class Appbar extends StatefulWidget implements PreferredSizeWidget {
  const Appbar({
    required this.title,
    this.leading,
    this.actions,
    this.backgroundColor,
    this.style,
    super.key,
  });

  final Widget title;

  final Widget? leading;

  final List<Widget>? actions;

  final Color? backgroundColor;

  final AppbarStyle? style;

  @override
  State<Appbar> createState() => _AppbarState();

  @override
  Size get preferredSize => const Size.fromHeight(AppLayout.headerHeight);
}

AppbarStyle resolveAppbarStyle(BuildContext context, [AppbarStyle? style]) {
  return style ??
      (context.contentSize == ContentSize.compact
          ? AppbarStyle.shadow
          : AppbarStyle.blur);
}

Widget _defaultBackButton(VoidCallback onPressed) {
  return Tooltip(
    message: "Back".tl,
    child: IconButton(icon: const Icon(Icons.arrow_back), onPressed: onPressed),
  );
}

Widget? _resolveAppbarLeading(BuildContext context, Widget? leading) {
  if (leading != null) return leading;
  final detail = DetailPaneScope.maybeOf(context);
  if (detail != null) {
    final onBack = detail.onBack;
    return onBack == null ? null : _defaultBackButton(onBack);
  }
  return _defaultBackButton(() => Navigator.maybePop(context));
}

Widget? _resolveSliverLeading(BuildContext context, Widget? leading) {
  if (leading != null) return leading;
  final detail = DetailPaneScope.maybeOf(context);
  if (detail != null) {
    final onBack = detail.onBack;
    return onBack == null ? null : _defaultBackButton(onBack);
  }
  return Navigator.of(context).canPop()
      ? _defaultBackButton(() => Navigator.maybePop(context))
      : null;
}

class AppHeaderContent extends StatelessWidget {
  const AppHeaderContent({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
  });

  final Widget title;

  final Widget? leading;

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SizedBox(width: 8),
        if (leading != null) ...[
          SizedBox(height: AppLayout.navRowHeight, child: leading),
          const SizedBox(width: 8),
        ] else
          const SizedBox(width: 8),
        Expanded(
          child: DefaultTextStyle(
            style: DefaultTextStyle.of(
              context,
            ).style.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: title,
          ),
        ),
        ...actions,
        const SizedBox(width: 8),
      ],
    );
  }
}

class _AppbarState extends State<Appbar> {
  ScrollNotificationObserverState? _scrollNotificationObserver;
  bool _scrolledUnder = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollNotificationObserver?.removeListener(_handleScrollNotification);
    _scrollNotificationObserver = ScrollNotificationObserver.maybeOf(context);
    _scrollNotificationObserver?.addListener(_handleScrollNotification);
  }

  @override
  void dispose() {
    if (_scrollNotificationObserver != null) {
      _scrollNotificationObserver!.removeListener(_handleScrollNotification);
      _scrollNotificationObserver = null;
    }
    super.dispose();
  }

  void _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        defaultScrollNotificationPredicate(notification)) {
      final bool oldScrolledUnder = _scrolledUnder;
      final ScrollMetrics metrics = notification.metrics;
      switch (metrics.axisDirection) {
        case AxisDirection.up:
          _scrolledUnder = metrics.extentAfter > 0;
        case AxisDirection.down:
          _scrolledUnder = metrics.extentBefore > 0;
        case AxisDirection.right:
        case AxisDirection.left:
          // Scrolled under is only supported in the vertical axis, and should
          // not be altered based on horizontal notifications of the same
          // predicate since it could be a 2D scroller.
          break;
      }

      if (_scrolledUnder != oldScrolledUnder) {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = resolveAppbarStyle(context, widget.style);
    final surface = context.colorScheme.surface;
    final blurColor = widget.backgroundColor ?? surface.toOpacity(0.86);
    final shadowColor = widget.backgroundColor == null
        ? surface
        : Color.alphaBlend(widget.backgroundColor!, surface);
    final content = AppHeaderContent(
      leading: _resolveAppbarLeading(context, widget.leading),
      title: widget.title,
      actions: widget.actions ?? const [],
    ).paddingTop(context.padding.top);
    // Keep the header content as a separate stack layer so style switches do
    // not remount stateful actions such as menu buttons.
    return SizedBox(
      height: AppLayout.headerHeight + context.padding.top,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (style == AppbarStyle.shadow)
            Material(color: shadowColor, elevation: _scrolledUnder ? 2 : 0)
          else
            BlurEffect(
              blur: _scrolledUnder ? 15 : 0,
              child: Material(color: blurColor, elevation: 0),
            ),
          Material(type: MaterialType.transparency, child: content),
        ],
      ),
    );
  }
}

enum AppbarStyle { blur, shadow }

class SliverAppbar extends StatelessWidget {
  const SliverAppbar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    this.radius = 0,
    this.style,
  });

  final Widget? leading;

  final Widget title;

  final List<Widget>? actions;

  final double radius;

  final AppbarStyle? style;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _MySliverAppBarDelegate(
        leading: _resolveSliverLeading(context, leading),
        title: title,
        actions: actions,
        topPadding: MediaQuery.paddingOf(context).top,
        radius: radius,
        style: resolveAppbarStyle(context, style),
      ),
    );
  }
}

const _kAppBarHeight = AppLayout.headerHeight;

class _MySliverAppBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget? leading;

  final Widget title;

  final List<Widget>? actions;

  final double topPadding;

  final double radius;

  final AppbarStyle style;

  _MySliverAppBarDelegate({
    this.leading,
    required this.title,
    this.actions,
    required this.topPadding,
    required this.style,
    this.radius = 0,
  });

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final surface = context.colorScheme.surface;
    // At the top nothing overlaps the header, so the backdrop is the plain
    // scaffold surface: blurring it and blending 86% surface is the same as
    // painting opaque surface, without a BackdropFilter saveLayer.
    final blurActive = shrinkOffset > 0 || overlapsContent;
    final content = AppHeaderContent(
      leading: leading,
      title: title,
      actions: actions ?? const [],
    ).paddingTop(topPadding);

    // The content layer stays at the same stack index across style changes so
    // stateful actions keep their elements when crossing content widths.
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (style == AppbarStyle.blur)
            BlurEffect(
              blur: blurActive ? 15 : 0,
              child: Material(
                color: blurActive ? surface.toOpacity(0.86) : surface,
                elevation: 0,
                borderRadius: BorderRadius.circular(radius),
              ),
            )
          else
            Material(
              color: surface,
              elevation: shrinkOffset == 0 ? 0 : 2,
              borderRadius: BorderRadius.circular(radius),
            ),
          Material(type: MaterialType.transparency, child: content),
        ],
      ),
    );
  }

  @override
  double get maxExtent => _kAppBarHeight + topPadding;

  @override
  double get minExtent => _kAppBarHeight + topPadding;

  @override
  bool shouldRebuild(SliverPersistentHeaderDelegate oldDelegate) {
    return oldDelegate is! _MySliverAppBarDelegate ||
        leading != oldDelegate.leading ||
        title != oldDelegate.title ||
        actions != oldDelegate.actions ||
        topPadding != oldDelegate.topPadding ||
        radius != oldDelegate.radius ||
        style != oldDelegate.style;
  }
}

class AppTabBar extends StatefulWidget {
  const AppTabBar({
    super.key,
    this.controller,
    required this.tabs,
    this.actionButton,
    this.withUnderLine = true,
  });

  final TabController? controller;

  final List<Tab> tabs;

  final Widget? actionButton;

  final bool withUnderLine;

  @override
  State<AppTabBar> createState() => _AppTabBarState();
}

class _AppTabBarState extends State<AppTabBar> {
  late TabController _controller;

  late List<GlobalKey> keys;

  static const _kTabHeight = 48.0;

  static const tabPadding = EdgeInsets.symmetric(horizontal: 6, vertical: 6);

  static const tabRadius = 8.0;

  _IndicatorPainter? painter;

  var scrollController = ScrollController();

  var tabBarKey = GlobalKey();

  var offsets = <double>[];

  @override
  void initState() {
    keys = widget.tabs.map((e) => GlobalKey()).toList();
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  PageStorageBucket get bucket => PageStorage.of(context);

  @override
  void didChangeDependencies() {
    _controller = widget.controller ?? DefaultTabController.of(context);
    initPainter();
    super.didChangeDependencies();
    var prevIndex = bucket.readState(context) as int?;
    if (prevIndex != null &&
        prevIndex != _controller.index &&
        prevIndex >= 0 &&
        prevIndex < widget.tabs.length) {
      _controller.index = prevIndex;
    }
    _controller.animation!.addListener(onTabChanged);
  }

  @override
  void didUpdateWidget(covariant AppTabBar oldWidget) {
    if (widget.controller != oldWidget.controller) {
      _controller = widget.controller ?? DefaultTabController.of(context);
      _controller.animation!.addListener(onTabChanged);
      initPainter();
    }
    super.didUpdateWidget(oldWidget);
  }

  void initPainter() {
    var old = painter;
    painter = _IndicatorPainter(
      controller: _controller,
      color: context.colorScheme.primary,
      padding: tabPadding,
      radius: tabRadius,
    );
    if (old != null && old.offsets != null && old.itemHeight != null) {
      painter!.update(old.offsets!, old.itemHeight!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller.animation ?? _controller,
      builder: buildTabBar,
    );
  }

  void _tabLayoutCallback(List<double> offsets, double itemHeight) {
    painter!.update(offsets, itemHeight);
    this.offsets = offsets;
  }

  Widget buildTabBar(BuildContext context, Widget? _) {
    var child = SmoothScrollProvider(
      controller: scrollController,
      builder: (context, controller, physics) {
        return SingleChildScrollView(
          key: const PageStorageKey('scroll'),
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.zero,
          controller: controller,
          physics: physics is BouncingScrollPhysics
              ? const ClampingScrollPhysics()
              : physics,
          child: CustomPaint(
            painter: painter,
            child: _TabRow(
              callback: _tabLayoutCallback,
              children: List.generate(widget.tabs.length, buildTab)
                ..addIfNotNull(widget.actionButton?.padding(tabPadding)),
            ),
          ).paddingHorizontal(4),
        );
      },
    );
    return Container(
      key: tabBarKey,
      height: _kTabHeight,
      width: double.infinity,
      decoration: widget.withUnderLine
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: context.colorScheme.outlineVariant,
                  width: 0.6,
                ),
              ),
            )
          : null,
      child: widget.tabs.isEmpty ? const SizedBox() : child,
    );
  }

  int? previousIndex;

  void onTabChanged() {
    final int i = _controller.index;
    if (i == previousIndex) {
      return;
    }
    updateScrollOffset(i);
    previousIndex = i;
    bucket.writeState(context, i);
  }

  void updateScrollOffset(int i) {
    final RenderBox tabBarBox =
        tabBarKey.currentContext!.findRenderObject() as RenderBox;
    final double tabLeft = offsets[i];
    final double tabRight = offsets[i + 1];
    final double tabWidth = tabRight - tabLeft;
    final double tabCenter = tabLeft + tabWidth / 2;
    final double tabBarWidth = tabBarBox.size.width;
    double scrollOffset = tabCenter - tabBarWidth / 2;
    if (scrollOffset == scrollController.offset) {
      return;
    }
    scrollOffset = scrollOffset.clamp(
      0.0,
      scrollController.position.maxScrollExtent,
    );
    scrollController.animateTo(
      scrollOffset,
      duration: AppMotion.standard(context),
      curve: AppMotion.standardCurve,
    );
  }

  void onTabClicked(int i) {
    _controller.animateTo(
      i,
      duration: AppMotion.standard(context),
      curve: AppMotion.standardCurve,
    );
  }

  Widget buildTab(int i) {
    return InkWell(
      onTap: () => onTabClicked(i),
      borderRadius: BorderRadius.circular(tabRadius),
      child: KeyedSubtree(
        key: keys[i],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DefaultTextStyle(
            style: DefaultTextStyle.of(context).style.copyWith(
              color: i == _controller.animation?.value.round()
                  ? context.colorScheme.primary
                  : context.colorScheme.onSurface,
              fontWeight: FontWeight.w500,
            ),
            child: widget.tabs[i],
          ),
        ),
      ),
    ).padding(tabPadding);
  }
}

typedef _TabRenderCallback =
    void Function(List<double> offsets, double itemHeight);

class _TabRow extends Row {
  const _TabRow({required this.callback, required super.children});

  final _TabRenderCallback callback;

  @override
  RenderFlex createRenderObject(BuildContext context) {
    return _RenderTabFlex(
      direction: Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.center,
      textDirection: Directionality.of(context),
      verticalDirection: VerticalDirection.down,
      callback: callback,
    );
  }

  @override
  void updateRenderObject(BuildContext context, _RenderTabFlex renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject.callback = callback;
  }
}

class _RenderTabFlex extends RenderFlex {
  _RenderTabFlex({
    required super.direction,
    required super.mainAxisSize,
    required super.mainAxisAlignment,
    required super.crossAxisAlignment,
    required TextDirection super.textDirection,
    required super.verticalDirection,
    required this.callback,
  });

  _TabRenderCallback callback;

  @override
  void performLayout() {
    super.performLayout();
    RenderBox? child = firstChild;
    final List<double> xOffsets = <double>[];
    while (child != null) {
      final FlexParentData childParentData =
          child.parentData! as FlexParentData;
      xOffsets.add(childParentData.offset.dx);
      assert(child.parentData == childParentData);
      child = childParentData.nextSibling;
    }
    xOffsets.add(size.width);
    callback(xOffsets, firstChild!.size.height);
  }
}

class _IndicatorPainter extends CustomPainter {
  _IndicatorPainter({
    required this.controller,
    required this.color,
    required this.padding,
    this.radius = 4.0,
  }) : super(repaint: controller.animation);

  final TabController controller;
  final Color color;
  final EdgeInsets padding;
  final double radius;

  List<double>? offsets;
  double? itemHeight;
  Rect? _currentRect;

  void update(List<double> offsets, double itemHeight) {
    this.offsets = offsets;
    this.itemHeight = itemHeight;
  }

  int get maxTabIndex => offsets!.length - 2;

  Rect indicatorRect(Size tabBarSize, int tabIndex) {
    assert(offsets != null);
    assert(offsets!.isNotEmpty);
    assert(tabIndex >= 0);
    assert(tabIndex <= maxTabIndex);
    var (tabLeft, tabRight) = (offsets![tabIndex], offsets![tabIndex + 1]);

    const horizontalPadding = 12.0;

    var rect = Rect.fromLTWH(
      tabLeft + padding.left + horizontalPadding,
      _AppTabBarState._kTabHeight - 3.6,
      tabRight - tabLeft - padding.horizontal - horizontalPadding * 2,
      3,
    );

    return rect;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (offsets == null || itemHeight == null) {
      return;
    }
    final double index = controller.index.toDouble();
    final double value = controller.animation!.value;
    final bool ltr = index > value;
    final int from = (ltr ? value.floor() : value.ceil()).clamp(0, maxTabIndex);
    final int to = (ltr ? from + 1 : from - 1).clamp(0, maxTabIndex);
    final Rect fromRect = indicatorRect(size, from);
    final Rect toRect = indicatorRect(size, to);
    _currentRect = Rect.lerp(fromRect, toRect, (value - from).abs());
    final Paint paint = Paint()..color = color;
    final RRect rrect = RRect.fromRectAndCorners(
      _currentRect!,
      topLeft: Radius.circular(radius),
      topRight: Radius.circular(radius),
    );
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return false;
  }
}

class TabViewBody extends StatefulWidget {
  const TabViewBody({super.key, required this.children, this.controller});

  final List<Widget> children;

  final TabController? controller;

  @override
  State<TabViewBody> createState() => _TabViewBodyState();
}

class _TabViewBodyState extends State<TabViewBody> {
  late TabController _controller;

  int _currentIndex = 0;

  void updateIndex() {
    if (_controller.index != _currentIndex) {
      setState(() {
        _currentIndex = _controller.index;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = widget.controller ?? DefaultTabController.of(context);
    _currentIndex = _controller.index;
    _controller.addListener(updateIndex);
  }

  @override
  void dispose() {
    super.dispose();
    _controller.removeListener(updateIndex);
  }

  @override
  Widget build(BuildContext context) {
    return widget.children[_currentIndex];
  }
}

Widget _tabPageHost({
  required String prefix,
  required int index,
  required bool visible,
  required bool active,
  required Widget child,
}) {
  return Offstage(
    key: ValueKey('$prefix-slot-$index'),
    offstage: !visible,
    child: TickerMode(
      enabled: active,
      child: IgnorePointer(
        ignoring: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: ExcludeFocus(excluding: !active, child: child),
        ),
      ),
    ),
  );
}

class FadeTabBarView extends StatefulWidget {
  const FadeTabBarView({
    super.key,
    required this.controller,
    required this.children,
  });

  final TabController controller;

  final List<Widget> children;

  @override
  State<FadeTabBarView> createState() => _FadeTabBarViewState();
}

class _FadeTabBarViewState extends State<FadeTabBarView>
    with SingleTickerProviderStateMixin {
  late TabController _controller;
  late final AnimationController _fadeController;
  final _built = <int>{};
  int _currentIndex = 0;
  int? _fromIndex;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: AppMotion.standardDuration,
      value: 1,
    )..addStatusListener(_onFadeStatus);
    _attach(widget.controller);
  }

  void _attach(TabController controller) {
    _controller = controller;
    _currentIndex = controller.index.clamp(0, _maxIndex);
    _fromIndex = null;
    _fadeController.stop();
    _fadeController.value = 1;
    _built
      ..clear()
      ..add(_currentIndex);
    _controller.addListener(_onControllerChanged);
  }

  void _detach() {
    _controller.removeListener(_onControllerChanged);
  }

  int get _maxIndex => widget.children.isEmpty ? 0 : widget.children.length - 1;

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _fromIndex != null && mounted) {
      setState(() => _fromIndex = null);
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final index = _controller.index.clamp(0, _maxIndex);
    if (index == _currentIndex) return;
    final previous = _currentIndex;
    _currentIndex = index;
    _built.add(index);
    if (_fromIndex == index) {
      _fromIndex = null;
      _fadeController.stop();
      _fadeController.value = 1;
    } else if (_controller.indexIsChanging) {
      _fromIndex = previous;
      _fadeController.forward(from: 0);
    } else {
      _fromIndex = null;
      _fadeController.stop();
      _fadeController.value = 1;
    }
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = AppMotion.standard(context);
    _fadeController.duration = duration;
    if (duration == Duration.zero && _fromIndex != null) {
      _fadeController.stop();
      _fadeController.value = 1;
      _fromIndex = null;
    }
  }

  @override
  void didUpdateWidget(covariant FadeTabBarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detach();
      _attach(widget.controller);
    } else if (oldWidget.children.length != widget.children.length) {
      _built.removeWhere((index) => index > _maxIndex);
      _currentIndex = _controller.index.clamp(0, _maxIndex);
      _fromIndex = null;
      _fadeController.stop();
      _fadeController.value = 1;
      _built.add(_currentIndex);
    }
  }

  @override
  void dispose() {
    _detach();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _fadeController,
      builder: (context, _) => _buildPages(),
    );
  }

  Widget _buildPages() {
    final children = widget.children;
    if (children.isEmpty) return const SizedBox.shrink();
    final from = _fromIndex;
    final fading = from != null && from != _currentIndex;
    final opacity = fading
        ? AppMotion.standardCurve.transform(_fadeController.value)
        : 1.0;
    _built
      ..removeWhere((index) => index < 0 || index >= children.length)
      ..add(_currentIndex);
    if (fading) _built.add(from);
    final hidden = [
      for (final index in _built)
        if (index != _currentIndex && (!fading || index != from)) index,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final index in hidden) _buildPage(index, visible: false),
        if (fading) _buildPage(from, visible: true, active: false),
        _buildPage(
          _currentIndex,
          visible: true,
          opacity: opacity,
          active: true,
        ),
      ],
    );
  }

  Widget _buildPage(
    int index, {
    required bool visible,
    double opacity = 1,
    bool active = false,
  }) {
    Widget child = KeyedSubtree(
      key: ValueKey('fade-tab-page-$index'),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: widget.children[index],
      ),
    );
    child = Opacity(opacity: opacity, child: child);
    return _tabPageHost(
      prefix: 'fade-tab',
      index: index,
      visible: visible,
      active: active,
      child: child,
    );
  }
}

class SlideTabBarView extends StatefulWidget {
  const SlideTabBarView({
    super.key,
    required this.controller,
    required this.children,
  });

  final TabController controller;

  final List<Widget> children;

  @override
  State<SlideTabBarView> createState() => _SlideTabBarViewState();
}

class _SlideMotion {
  const _SlideMotion(this.from, this.to);

  final double from;
  final double to;
}

class _SlideTabBarViewState extends State<SlideTabBarView>
    with SingleTickerProviderStateMixin {
  // Hidden pages keep the exact widget shape of visible ones so their element
  // tree survives slot changes; this never-notifying animation keeps them
  // unsubscribed from the slide ticker.
  static const _idleAnimation = AlwaysStoppedAnimation<double>(1.0);

  late TabController _controller;
  late final AnimationController _slideController;
  final _built = <int>{};
  final _motions = <int, _SlideMotion>{};
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      vsync: this,
      duration: AppMotion.standardDuration,
      value: 1,
    )..addStatusListener(_onSlideStatus);
    _attach(widget.controller);
  }

  int get _maxIndex => widget.children.isEmpty ? 0 : widget.children.length - 1;

  void _attach(TabController controller) {
    _controller = controller;
    _currentIndex = controller.index.clamp(0, _maxIndex);
    _clearSlide();
    _built
      ..clear()
      ..add(_currentIndex);
    _controller.addListener(_onControllerChanged);
  }

  void _detach() {
    _controller.removeListener(_onControllerChanged);
  }

  void _clearSlide() {
    _motions.clear();
    _slideController.stop();
    _slideController.value = 1;
  }

  void _onSlideStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _motions.isNotEmpty && mounted) {
      setState(() => _motions.clear());
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final index = _controller.index.clamp(0, _maxIndex);
    if (index == _currentIndex) return;
    final previous = _currentIndex;
    _currentIndex = index;
    _built.add(index);
    if (_controller.indexIsChanging &&
        _slideController.duration != Duration.zero) {
      _startSlide(previous: previous, target: index);
    } else {
      _clearSlide();
    }
    setState(() {});
  }

  double _slideOffset(int index) {
    final motion = _motions[index];
    if (motion == null) return 0;
    final progress = AppMotion.standardCurve.transform(_slideController.value);
    return motion.from + (motion.to - motion.from) * progress;
  }

  void _startSlide({required int previous, required int target}) {
    // TabController.animation sweeps through every intermediate index, which
    // would mount unvisited tabs; a private 0..1 progress keeps a distant jump
    // to one viewport and lets retargets resume from each visible page's offset.
    final current = <int, double>{
      for (final index in _motions.keys) index: _slideOffset(index),
    };
    if (current.isEmpty) current[previous] = 0;
    final next = <int, _SlideMotion>{};
    for (final entry in current.entries) {
      final index = entry.key;
      final offset = entry.value;
      if (offset.abs() >= 1) continue;
      next[index] = index == target
          ? _SlideMotion(offset, 0)
          : _SlideMotion(offset, index < target ? -1 : 1);
    }
    next.putIfAbsent(target, () => _SlideMotion(target > previous ? 1 : -1, 0));
    _motions
      ..clear()
      ..addAll(next);
    _slideController.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = AppMotion.standard(context);
    _slideController.duration = duration;
    if (duration == Duration.zero && _motions.isNotEmpty) {
      _clearSlide();
    }
  }

  @override
  void didUpdateWidget(covariant SlideTabBarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detach();
      _attach(widget.controller);
    } else if (oldWidget.children.length != widget.children.length) {
      _built.removeWhere((index) => index > _maxIndex);
      _currentIndex = _controller.index.clamp(0, _maxIndex);
      _clearSlide();
      _built.add(_currentIndex);
    }
  }

  @override
  void dispose() {
    _detach();
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final children = widget.children;
    if (children.isEmpty) return const SizedBox.shrink();
    final flip = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    _built
      ..removeWhere((index) => index < 0 || index >= children.length)
      ..add(_currentIndex);
    final visible = <int>{_currentIndex, ..._motions.keys};
    final hidden = [
      for (final index in _built)
        if (!visible.contains(index)) index,
    ]..sort();
    final leaving = [
      for (final index in _motions.keys)
        if (index != _currentIndex) index,
    ]..sort();
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final index in hidden)
            _buildPage(index, flip: flip, visible: false, active: false),
          for (final index in leaving)
            _buildPage(index, flip: flip, visible: true, active: false),
          _buildPage(_currentIndex, flip: flip, visible: true, active: true),
        ],
      ),
    );
  }

  Widget _buildPage(
    int index, {
    required double flip,
    required bool visible,
    required bool active,
  }) {
    final animated = _motions.containsKey(index);
    return _tabPageHost(
      prefix: 'slide-tab',
      index: index,
      visible: visible,
      active: active,
      child: AnimatedBuilder(
        animation: animated ? _slideController : _idleAnimation,
        // The boundary sits under the translation so each frame only moves the
        // cached page layer instead of repainting it.
        child: RepaintBoundary(
          child: KeyedSubtree(
            key: ValueKey('slide-tab-page-$index'),
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: widget.children[index],
            ),
          ),
        ),
        builder: (context, child) => FractionalTranslation(
          key: ValueKey('slide-tab-translation-$index'),
          translation: Offset((animated ? _slideOffset(index) : 0) * flip, 0),
          child: child,
        ),
      ),
    );
  }
}

class SearchBarController extends TextEditingController {
  final void Function(String text)? onSearch;

  SearchBarController({this.onSearch, String currentText = ''})
    : super(text: currentText);

  @override
  set text(String newText) {
    value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
  }

  void setText(String text) {
    this.text = text;
  }
}

class SearchField extends StatefulWidget {
  const SearchField({
    super.key,
    required this.controller,
    this.focusNode,
    this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.onKeyEvent,
    this.autofocus = false,
    this.textInputAction,
    this.decoration,
    this.inputPadding = EdgeInsets.zero,
    this.leading,
    this.actions = const [],
    this.showClear = true,
  });

  final SearchBarController controller;

  final FocusNode? focusNode;

  final String? hintText;

  final ValueChanged<String>? onChanged;

  final ValueChanged<String>? onSubmitted;

  final KeyEventResult Function(KeyEvent event)? onKeyEvent;

  final bool autofocus;

  final TextInputAction? textInputAction;

  final InputDecoration? decoration;

  final EdgeInsetsGeometry inputPadding;

  final Widget? leading;

  final List<Widget> actions;

  final bool showClear;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late FocusNode _focusNode;

  late bool _ownsFocusNode;

  @override
  void initState() {
    super.initState();
    _bindFocusNode();
  }

  void _bindFocusNode() {
    final focusNode = widget.focusNode;
    if (focusNode != null) {
      _focusNode = focusNode;
      _ownsFocusNode = false;
    } else {
      _focusNode = FocusNode();
      _ownsFocusNode = true;
    }
  }

  @override
  void didUpdateWidget(covariant SearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      if (_ownsFocusNode) {
        _focusNode.dispose();
      }
      _bindFocusNode();
    }
  }

  @override
  void dispose() {
    if (_ownsFocusNode) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  void _submit(String value) {
    final onSubmitted = widget.onSubmitted;
    if (onSubmitted != null) {
      onSubmitted(value);
    } else {
      widget.controller.onSearch?.call(value);
    }
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final decoration =
        widget.decoration ??
        InputDecoration(
          hintText: widget.hintText ?? "Search".tl,
          border: InputBorder.none,
        ).borderless;
    Widget field = TextField(
      controller: widget.controller,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      textInputAction: widget.textInputAction ?? TextInputAction.search,
      decoration: widget.hintText == null || widget.decoration == null
          ? decoration
          : decoration.copyWith(hintText: widget.hintText),
      onChanged: widget.onChanged,
      onSubmitted: _submit,
    );
    final onKeyEvent = widget.onKeyEvent;
    if (onKeyEvent != null) {
      field = Focus(
        canRequestFocus: false,
        onKeyEvent: (node, event) => onKeyEvent(event),
        child: field,
      );
    }
    return Row(
      children: [
        ?widget.leading,
        Expanded(
          child: Padding(padding: widget.inputPadding, child: field),
        ),
        if (widget.showClear)
          ListenableBuilder(
            listenable: widget.controller,
            builder: (context, child) {
              return widget.controller.text.isEmpty
                  ? const SizedBox()
                  : IconButton(
                      iconSize: 20,
                      icon: const Icon(Icons.clear),
                      onPressed: _clear,
                    );
            },
          ),
        ...widget.actions,
      ],
    );
  }
}

class SliverSearchBar extends StatelessWidget {
  const SliverSearchBar({
    super.key,
    required this.controller,
    this.onChanged,
    this.onSubmitted,
    this.onKeyEvent,
    this.action,
    this.focusNode,
    this.embedded = false,
    this.autofocus = false,
  });

  final SearchBarController controller;

  final void Function(String)? onChanged;

  final void Function(String)? onSubmitted;

  final KeyEventResult Function(KeyEvent event)? onKeyEvent;

  final Widget? action;

  final FocusNode? focusNode;

  final bool embedded;

  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _SliverSearchBarDelegate(
        controller: controller,
        topPadding: embedded ? 0 : MediaQuery.paddingOf(context).top,
        embedded: embedded,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        onKeyEvent: onKeyEvent,
        action: action,
        focusNode: focusNode,
        autofocus: autofocus,
      ),
    );
  }
}

class _SliverSearchBarDelegate extends SliverPersistentHeaderDelegate {
  final SearchBarController controller;

  final double topPadding;

  final void Function(String)? onChanged;

  final void Function(String)? onSubmitted;

  final KeyEventResult Function(KeyEvent event)? onKeyEvent;

  final Widget? action;

  final FocusNode? focusNode;

  final bool embedded;

  final bool autofocus;

  const _SliverSearchBarDelegate({
    required this.controller,
    required this.topPadding,
    required this.embedded,
    this.onChanged,
    this.onSubmitted,
    this.onKeyEvent,
    this.action,
    this.focusNode,
    this.autofocus = false,
  });

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      height: _kAppBarHeight + topPadding,
      width: double.infinity,
      padding: EdgeInsets.only(top: topPadding),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SearchField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          inputPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: embedded ? null : const BackButton(),
          actions: [?action],
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          onKeyEvent: onKeyEvent,
        ),
      ),
    );
  }

  @override
  double get maxExtent => _kAppBarHeight + topPadding;

  @override
  double get minExtent => _kAppBarHeight + topPadding;

  @override
  bool shouldRebuild(covariant SliverPersistentHeaderDelegate oldDelegate) {
    return oldDelegate is! _SliverSearchBarDelegate ||
        controller != oldDelegate.controller ||
        topPadding != oldDelegate.topPadding ||
        embedded != oldDelegate.embedded ||
        onChanged != oldDelegate.onChanged ||
        onSubmitted != oldDelegate.onSubmitted ||
        onKeyEvent != oldDelegate.onKeyEvent ||
        action != oldDelegate.action ||
        focusNode != oldDelegate.focusNode ||
        autofocus != oldDelegate.autofocus;
  }
}

class AppSearchBar extends StatelessWidget {
  const AppSearchBar({
    super.key,
    required this.controller,
    this.action,
    this.onChanged,
    this.onSubmitted,
    this.onKeyEvent,
    this.focusNode,
    this.autofocus = false,
  });

  final SearchBarController controller;

  final Widget? action;

  final ValueChanged<String>? onChanged;

  final ValueChanged<String>? onSubmitted;

  final KeyEventResult Function(KeyEvent event)? onKeyEvent;

  final FocusNode? focusNode;

  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    return Container(
      height: _kAppBarHeight + topPadding,
      width: double.infinity,
      padding: EdgeInsets.only(top: topPadding),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SearchField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          inputPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: const BackButton(),
          actions: [?action],
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          onKeyEvent: onKeyEvent,
        ),
      ),
    );
  }
}

class TabActionButton extends StatelessWidget {
  const TabActionButton({
    super.key,
    required this.icon,
    required this.text,
    required this.onPressed,
  });

  final Icon icon;

  final String text;

  final void Function() onPressed;

  static const _kTabHeight = 46.0;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: _kTabHeight,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: IconTheme(
          data: IconThemeData(size: 20, color: context.colorScheme.primary),
          child: Row(
            children: [
              icon,
              const SizedBox(width: 8),
              Text(text, style: ts.withColor(context.colorScheme.primary)),
            ],
          ),
        ),
      ),
    );
  }
}
