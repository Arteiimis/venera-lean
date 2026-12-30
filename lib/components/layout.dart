part of 'components.dart';

class SliverGridViewWithFixedItemHeight extends StatelessWidget {
  const SliverGridViewWithFixedItemHeight({
    required this.delegate,
    required this.maxCrossAxisExtent,
    required this.itemHeight,
    this.crossAxisSpacing = 0,
    this.mainAxisSpacing = 0,
    super.key,
  });

  final SliverChildDelegate delegate;

  final double maxCrossAxisExtent;

  final double itemHeight;

  final double crossAxisSpacing;

  final double mainAxisSpacing;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) => SliverGrid(
        delegate: delegate,
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: maxCrossAxisExtent,
          crossAxisSpacing: crossAxisSpacing,
          mainAxisSpacing: mainAxisSpacing,
          childAspectRatio: calcChildAspectRatio(constraints.crossAxisExtent),
        ),
      ),
    );
  }

  double calcChildAspectRatio(double width) {
    final stride = maxCrossAxisExtent + crossAxisSpacing;
    final crossItems = (width / stride).ceil().clamp(1, 1 << 30);
    final itemWidth =
        (width - crossAxisSpacing * (crossItems - 1)) / crossItems;
    return itemWidth / itemHeight;
  }
}

class SliverGridDelegateWithFixedHeight extends SliverGridDelegate {
  const SliverGridDelegateWithFixedHeight({
    required this.maxCrossAxisExtent,
    required this.itemHeight,
  });

  final double maxCrossAxisExtent;

  final double itemHeight;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    var crossItems = width ~/ maxCrossAxisExtent;
    if (width % maxCrossAxisExtent != 0) {
      crossItems += 1;
    }
    return SliverGridRegularTileLayout(
      crossAxisCount: crossItems,
      mainAxisStride: itemHeight,
      crossAxisStride: width / crossItems,
      childMainAxisExtent: itemHeight,
      childCrossAxisExtent: width / crossItems,
      reverseCrossAxis: false,
    );
  }

  @override
  bool shouldRelayout(covariant SliverGridDelegate oldDelegate) {
    if (oldDelegate is! SliverGridDelegateWithFixedHeight) return true;
    if (oldDelegate.maxCrossAxisExtent != maxCrossAxisExtent ||
        oldDelegate.itemHeight != itemHeight) {
      return true;
    }
    return false;
  }
}

class SliverGridDelegateWithComics extends SliverGridDelegate {
  SliverGridDelegateWithComics();

  final bool useBriefMode = appdata.settings['comicDisplayMode'] == 'brief';

  final double scale = (appdata.settings['comicTileScale'] as num).toDouble();

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    if (useBriefMode) {
      return getBriefModeLayout(constraints, scale);
    } else {
      return getDetailedModeLayout(constraints, scale);
    }
  }

  SliverGridLayout getDetailedModeLayout(
    SliverConstraints constraints,
    double scale,
  ) {
    const minCrossAxisExtent = 360;
    final itemHeight = 152 * scale;
    final width = constraints.crossAxisExtent;
    var crossItems = width ~/ minCrossAxisExtent;
    crossItems = math.max(1, crossItems);
    return SliverGridRegularTileLayout(
      crossAxisCount: crossItems,
      mainAxisStride: itemHeight,
      crossAxisStride: width / crossItems,
      childMainAxisExtent: itemHeight,
      childCrossAxisExtent: width / crossItems,
      reverseCrossAxis: false,
    );
  }

  SliverGridLayout getBriefModeLayout(
    SliverConstraints constraints,
    double scale,
  ) {
    final maxCrossAxisExtent = 192.0 * scale;
    const childAspectRatio = 0.64;
    const crossAxisSpacing = 0.0;
    int crossAxisCount =
        (constraints.crossAxisExtent / (maxCrossAxisExtent + crossAxisSpacing))
            .ceil();
    crossAxisCount = math.max(1, crossAxisCount);
    final double usableCrossAxisExtent = math.max(
      0.0,
      constraints.crossAxisExtent - crossAxisSpacing * (crossAxisCount - 1),
    );
    final double childCrossAxisExtent = usableCrossAxisExtent / crossAxisCount;
    final double childMainAxisExtent = childCrossAxisExtent / childAspectRatio;
    return SliverGridRegularTileLayout(
      crossAxisCount: crossAxisCount,
      mainAxisStride: childMainAxisExtent,
      crossAxisStride: childCrossAxisExtent + crossAxisSpacing,
      childMainAxisExtent: childMainAxisExtent,
      childCrossAxisExtent: childCrossAxisExtent,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(covariant SliverGridDelegate oldDelegate) {
    if (oldDelegate is! SliverGridDelegateWithComics) return true;
    if (oldDelegate.scale != scale ||
        oldDelegate.useBriefMode != useBriefMode) {
      return true;
    }
    return false;
  }
}

class SliverLazyToBoxAdapter extends StatelessWidget {
  const SliverLazyToBoxAdapter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SliverList.list(children: [SizedBox(), child]);
  }
}

class SliverAnimatedVisibility extends StatelessWidget {
  const SliverAnimatedVisibility({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    var child = visible ? this.child : const SizedBox.shrink();

    return SliverToBoxAdapter(
      child: AnimatedSize(
        duration: AppMotion.standard(context),
        curve: AppMotion.standardCurve,
        alignment: Alignment.topCenter,
        child: child,
      ),
    );
  }
}

class ContentSizeScope extends InheritedWidget {
  const ContentSizeScope({super.key, required this.size, required super.child});

  final ContentSize size;

  static ContentSize? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ContentSizeScope>()?.size;
  }

  static ContentSize of(BuildContext context) {
    return maybeOf(context) ?? contentSizeFor(MediaQuery.sizeOf(context).width);
  }

  @override
  bool updateShouldNotify(ContentSizeScope oldWidget) => size != oldWidget.size;
}

extension ContentSizeContext on BuildContext {
  ContentSize get contentSize => ContentSizeScope.of(this);

  bool get contentIsCompact => contentSize == ContentSize.compact;

  double get pageGutter =>
      contentIsCompact ? AppLayout.pageGutterCompact : AppLayout.pageGutter;

  double get pageTopPadding =>
      contentIsCompact ? AppLayout.pageTopCompact : AppLayout.pageTop;

  double get pageBottomPadding =>
      (contentIsCompact ? 40 : 56) + MediaQuery.paddingOf(this).bottom;

  EdgeInsets get pagePadding => EdgeInsets.fromLTRB(
    pageGutter,
    pageTopPadding,
    pageGutter,
    pageBottomPadding,
  );
}

class ContentLayout extends StatefulWidget {
  const ContentLayout({super.key, required this.builder});

  final Widget Function(BuildContext context, ContentSize size) builder;

  @override
  State<ContentLayout> createState() => _ContentLayoutState();
}

class _ContentLayoutState extends State<ContentLayout> {
  ContentSize? _size;
  Widget Function(BuildContext context, ContentSize size)? _builder;
  Widget? _content;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = contentSizeFor(constraints.maxWidth);
        // Returning the identical subtree keeps Element.update from rebuilding
        // the page on every pixel of a resize; layout still gets new constraints.
        if (_content == null ||
            size != _size ||
            !identical(widget.builder, _builder)) {
          _size = size;
          _builder = widget.builder;
          final builder = widget.builder;
          _content = ContentSizeScope(
            size: size,
            child: Builder(builder: (context) => builder(context, size)),
          );
        }
        return _content!;
      },
    );
  }
}
