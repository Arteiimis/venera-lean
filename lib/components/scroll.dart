part of 'components.dart';

class SmoothCustomScrollView extends StatelessWidget {
  const SmoothCustomScrollView({
    super.key,
    required this.slivers,
    this.controller,
    this.cacheExtent,
  });

  final ScrollController? controller;

  final double? cacheExtent;

  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    return SmoothScrollProvider(
      controller: controller,
      builder: (context, controller, physics) {
        return CustomScrollView(
          controller: controller,
          physics: physics,
          scrollCacheExtent: cacheExtent == null
              ? null
              : ScrollCacheExtent.pixels(cacheExtent!),
          slivers: [
            ...slivers,
            SliverPadding(
              padding: EdgeInsets.only(bottom: context.padding.bottom),
            ),
          ],
        );
      },
    );
  }
}

class SmoothScrollProvider extends StatefulWidget {
  const SmoothScrollProvider({
    super.key,
    this.controller,
    required this.builder,
  });

  final ScrollController? controller;

  final Widget Function(BuildContext, ScrollController, ScrollPhysics) builder;

  @override
  State<SmoothScrollProvider> createState() => _SmoothScrollProviderState();
}

class _SmoothScrollProviderState extends State<SmoothScrollProvider> {
  late ScrollController _controller;
  late bool _ownsController;

  double? _futurePosition;

  late int id;

  static int _id = 0;

  var activeChildren = <int>{};

  ScrollState? parent;

  @override
  void initState() {
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? ScrollController();
    super.initState();
    id = _id;
    _id++;
  }

  @override
  void didUpdateWidget(covariant SmoothScrollProvider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      final old = _controller;
      final disposeOld = _ownsController;
      _ownsController = widget.controller == null;
      _controller = widget.controller ?? ScrollController();
      _futurePosition = null;
      if (disposeOld) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    }
  }

  @override
  void didChangeDependencies() {
    parent = ScrollState.maybeOf(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    parent?.onChildInactive(id);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (App.isMacOS) {
      return widget.builder(
        context,
        _controller,
        const BouncingScrollPhysics(),
      );
    }
    var child = Listener(
      onPointerDown: (_) => _futurePosition = null,
      child: _PointerSignalInterceptor(
        onPointerSignal: (pointerSignal) {
          if (activeChildren.isNotEmpty) {
            return;
          }
          if (pointerSignal is PointerScrollEvent) {
            if (HardwareKeyboard.instance.isShiftPressed) {
              return;
            }
            var currentLocation = _controller.position.pixels;
            var old = _futurePosition;
            _futurePosition ??= currentLocation;
            double k = (_futurePosition! - currentLocation).abs() / 1600 + 1;
            _futurePosition =
                _futurePosition! + pointerSignal.scrollDelta.dy * k;
            var beforeOffset = (_futurePosition! - currentLocation).abs();
            _futurePosition = _futurePosition!.clamp(
              _controller.position.minScrollExtent,
              _controller.position.maxScrollExtent,
            );
            var afterOffset = (_futurePosition! - currentLocation).abs();
            if (_futurePosition == old) return;
            var target = _futurePosition!;
            var duration = const Duration(milliseconds: 160);
            if (afterOffset < beforeOffset) {
              duration = duration * (afterOffset / beforeOffset);
              if (duration < Duration(milliseconds: 10)) {
                duration = Duration(milliseconds: 10);
              }
            }
            GestureBinding.instance.pointerSignalResolver.register(
              pointerSignal,
              (_) {
                _controller
                    .animateTo(target, duration: duration, curve: Curves.linear)
                    .then((_) {
                      var current = _controller.position.pixels;
                      if (current == target && current == _futurePosition) {
                        _futurePosition = null;
                      }
                    });
              },
            );
          }
        },
        child: ScrollState._(
          controller: _controller,
          onChildActive: (id) {
            activeChildren.add(id);
          },
          onChildInactive: (id) {
            activeChildren.remove(id);
          },
          child: widget.builder(
            context,
            _controller,
            const BouncingScrollPhysics(),
          ),
        ),
      ),
    );

    if (parent != null) {
      return MouseRegion(
        onEnter: (_) {
          parent!.onChildActive(id);
        },
        onExit: (_) {
          parent!.onChildInactive(id);
        },
        child: child,
      );
    }

    return child;
  }
}

class _PointerSignalInterceptor extends SingleChildRenderObjectWidget {
  const _PointerSignalInterceptor({
    required this.onPointerSignal,
    required super.child,
  });

  final void Function(PointerSignalEvent) onPointerSignal;

  @override
  _RenderPointerSignalInterceptor createRenderObject(BuildContext context) {
    return _RenderPointerSignalInterceptor(onPointerSignal);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPointerSignalInterceptor renderObject,
  ) {
    renderObject.onPointerSignal = onPointerSignal;
  }
}

class _RenderPointerSignalInterceptor extends RenderProxyBox {
  _RenderPointerSignalInterceptor(this.onPointerSignal);

  void Function(PointerSignalEvent) onPointerSignal;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) {
      return false;
    }
    result.add(BoxHitTestEntry(this, position));
    hitTestChildren(result, position: position);
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerSignalEvent) {
      onPointerSignal(event);
    }
    super.handleEvent(event, entry);
  }
}

class ScrollState extends InheritedWidget {
  const ScrollState._({
    required this.controller,
    required super.child,
    required this.onChildActive,
    required this.onChildInactive,
  });

  final ScrollController controller;

  final void Function(int id) onChildActive;

  final void Function(int id) onChildInactive;

  static ScrollState of(BuildContext context) {
    final ScrollState? provider = context
        .dependOnInheritedWidgetOfExactType<ScrollState>();
    return provider!;
  }

  static ScrollState? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ScrollState>();
  }

  @override
  bool updateShouldNotify(ScrollState oldWidget) {
    return oldWidget.controller != controller;
  }
}

class AppScrollBar extends StatefulWidget {
  const AppScrollBar({
    super.key,
    required this.controller,
    required this.child,
    this.topPadding = 0,
    this.dragLabelBuilder,
  });

  final ScrollController controller;

  final Widget child;

  final double topPadding;

  final String? Function()? dragLabelBuilder;

  @override
  State<AppScrollBar> createState() => _AppScrollBarState();
}

typedef _ScrollMetrics = ({double min, double max, double position});

class _AppScrollBarState extends State<AppScrollBar> {
  late final ScrollController _scrollController;

  double minExtent = 0;
  double maxExtent = 0;
  double position = 0;

  double viewHeight = 0;

  final _scrollIndicatorSize = App.isDesktop ? 36.0 : 54.0;

  late final VerticalDragGestureRecognizer _dragGestureRecognizer;

  final _metrics = ValueNotifier<_ScrollMetrics?>(null);
  final _isVisible = ValueNotifier(false);
  final _dragLabel = ValueNotifier<String?>(null);

  bool _isDragging = false;
  Timer? _hideTimer;
  static const _hideDuration = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _scrollController = widget.controller;
    _scrollController.addListener(onChanged);
    Future.microtask(onChanged);
    _dragGestureRecognizer = VerticalDragGestureRecognizer()
      ..onUpdate = onUpdate
      ..onStart = (_) {
        _isDragging = true;
        _showScrollbar();
        _populateDragLabel();
      }
      ..onCancel = _endDrag
      ..onEnd = (_) => _endDrag();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _scrollController.removeListener(onChanged);
    _dragGestureRecognizer.dispose();
    _metrics.dispose();
    _isVisible.dispose();
    _dragLabel.dispose();
    super.dispose();
  }

  void _endDrag() {
    _isDragging = false;
    if (mounted) {
      _dragLabel.value = null;
    }
    _scheduleHide();
  }

  void _showScrollbar() {
    if (!_isVisible.value) _isVisible.value = true;
    _hideTimer?.cancel();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_isDragging) return;
    _hideTimer = Timer(_hideDuration, () {
      if (mounted) _isVisible.value = false;
    });
  }

  void onUpdate(DragUpdateDetails details) {
    if (maxExtent - minExtent <= 0 ||
        viewHeight <= _scrollIndicatorSize ||
        details.primaryDelta == null) {
      return;
    }
    var offset = details.primaryDelta!;
    var positionOffset =
        offset / (viewHeight - _scrollIndicatorSize) * (maxExtent - minExtent);
    _scrollController.jumpTo(
      (position + positionOffset).clamp(minExtent, maxExtent),
    );
  }

  void onChanged() {
    if (!mounted ||
        _scrollController.positions.isEmpty ||
        !_scrollController.position.hasContentDimensions) {
      return;
    }
    var position = _scrollController.position;

    if (position.minScrollExtent == minExtent &&
        position.maxScrollExtent == maxExtent &&
        position.pixels == this.position) {
      return;
    }
    minExtent = position.minScrollExtent;
    maxExtent = position.maxScrollExtent;
    this.position = position.pixels;
    _metrics.value = (min: minExtent, max: maxExtent, position: this.position);
    _showScrollbar();
    _scheduleHide();
    // The visible grid has not laid out the new offset until after this frame,
    // so the drag label is recomputed once layout has caught up.
    if (_isDragging && widget.dragLabelBuilder != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isDragging) _populateDragLabel();
      });
    }
  }

  void _populateDragLabel() {
    final label = widget.dragLabelBuilder?.call();
    if (_dragLabel.value != label) _dragLabel.value = label;
  }

  double? _thumbTop(_ScrollMetrics? metrics, double height) {
    if (metrics == null) return null;
    final scrollHeight = metrics.max - metrics.min;
    if (scrollHeight <= 0 || height <= _scrollIndicatorSize) return null;
    final track = height - _scrollIndicatorSize;
    final top = (metrics.position - metrics.min) / scrollHeight * track;
    return top.clamp(0.0, track);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constrains) {
        var height = constrains.maxHeight - widget.topPadding;
        viewHeight = height;
        final colors = context.colorScheme;
        final thumb = ValueListenableBuilder<bool>(
          valueListenable: _isVisible,
          builder: (context, visible, child) {
            return AnimatedOpacity(
              opacity: visible ? 1.0 : 0.0,
              duration: AppMotion.micro(context),
              curve: AppMotion.microCurve,
              child: child,
            );
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => _showScrollbar(),
            onExit: (_) => _scheduleHide(),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) {
                _dragGestureRecognizer.addPointer(event);
              },
              child: SizedBox(
                width: _scrollIndicatorSize / 2,
                height: _scrollIndicatorSize,
                child: CustomPaint(
                  painter: _ScrollIndicatorPainter(
                    backgroundColor: colors.surface,
                    shadowColor: colors.shadow,
                  ),
                  child: Column(
                    children: [
                      const Spacer(),
                      Icon(Icons.arrow_drop_up, size: 18),
                      Icon(Icons.arrow_drop_down, size: 18),
                      const Spacer(),
                    ],
                  ).paddingLeft(4),
                ),
              ),
            ),
          ),
        );
        final label = widget.dragLabelBuilder == null
            ? null
            : ValueListenableBuilder<String?>(
                valueListenable: _dragLabel,
                builder: (context, text, _) {
                  if (text == null) return const SizedBox.shrink();
                  return Material(
                    color: colors.inverseSurface,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        text,
                        style: TextStyle(color: colors.onInverseSurface),
                      ),
                    ),
                  );
                },
              );
        return Stack(
          children: [
            Positioned.fill(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => onChanged(),
                  );
                  return false;
                },
                child: widget.child,
              ),
            ),
            ValueListenableBuilder<_ScrollMetrics?>(
              valueListenable: _metrics,
              builder: (context, metrics, _) {
                final top = _thumbTop(metrics, height);
                return Positioned.fill(
                  child: Stack(
                    children: [
                      if (label != null)
                        Positioned(
                          top: (top ?? 0) + widget.topPadding,
                          right: _scrollIndicatorSize / 2 + 8,
                          child: IgnorePointer(child: label),
                        ),
                      if (top != null)
                        Positioned(
                          top: top + widget.topPadding,
                          right: 0,
                          child: RepaintBoundary(child: thumb),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _ScrollIndicatorPainter extends CustomPainter {
  final Color backgroundColor;

  final Color shadowColor;

  const _ScrollIndicatorPainter({
    required this.backgroundColor,
    required this.shadowColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    var path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..arcToPoint(Offset(size.width, 0), radius: Radius.circular(size.width));
    canvas.drawShadow(path, shadowColor, 2, true);
    var backgroundPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..arcToPoint(Offset(size.width, 0), radius: Radius.circular(size.width));
    canvas.drawPath(path, backgroundPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ScrollIndicatorPainter ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.shadowColor != shadowColor;
  }
}
