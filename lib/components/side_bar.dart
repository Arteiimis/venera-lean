part of 'components.dart';

class SideBarRoute<T> extends PopupRoute<T> {
  SideBarRoute(
    this.widget, {
    this.showBarrier = true,
    this.useSurfaceTintColor = false,
    this.dismissible = true,
    required this.width,
    this.addBottomPadding = true,
    this.addTopPadding = true,
    this.motionDuration,
  });

  final Widget widget;

  final bool showBarrier;

  final bool useSurfaceTintColor;

  final bool dismissible;

  final double width;

  final bool addTopPadding;

  final bool addBottomPadding;

  final Duration? motionDuration;

  bool _barrierSawPointerDown = false;

  CurvedAnimation? _curveAnimation;

  CurvedAnimation _curved(Animation<double> parent) {
    return _curveAnimation ??= CurvedAnimation(
      parent: parent,
      curve: AppMotion.pageCurve,
      reverseCurve: AppMotion.reverseCurve,
    );
  }

  @override
  void dispose() {
    _curveAnimation?.dispose();
    super.dispose();
  }

  @override
  Color? get barrierColor => showBarrier ? Colors.black54 : Colors.transparent;

  @override
  bool get barrierDismissible => dismissible;

  @override
  String? get barrierLabel => "exit";

  @override
  TickerFuture didPush() {
    _barrierSawPointerDown = false;
    return super.didPush();
  }

  @override
  Widget buildModalBarrier() {
    if (!showBarrier) {
      return const SizedBox.shrink();
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (event.position == Offset.zero) {
          return;
        }
        _barrierSawPointerDown = true;
      },
      child: AnimatedBuilder(
        animation: _curved(animation!),
        builder: (context, _) {
          final color = barrierColor!;
          return ModalBarrier(
            dismissible: dismissible,
            onDismiss: dismissible
                ? () {
                    if (!_barrierSawPointerDown) {
                      return;
                    }
                    navigator?.maybePop();
                  }
                : null,
            color: color.withValues(alpha: color.a * _curved(animation!).value),
            semanticsLabel: barrierLabel,
          );
        },
      ),
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    bool showSideBar = MediaQuery.of(context).size.width > width;

    Widget body = widget;

    if (addTopPadding) {
      body = Padding(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: body,
        ),
      );
    }

    final sideBarWidth = math.min(width, MediaQuery.of(context).size.width);

    body = Container(
      decoration: BoxDecoration(
        borderRadius: showSideBar
            ? const BorderRadius.horizontal(left: Radius.circular(16))
            : null,
        color: Theme.of(context).colorScheme.surfaceTint,
        boxShadow: context.brightness == ui.Brightness.dark
            ? [
                BoxShadow(
                  color: Colors.white.withAlpha(50),
                  blurRadius: 10,
                  offset: Offset(0, 2),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      constraints: BoxConstraints(maxWidth: sideBarWidth),
      height: MediaQuery.of(context).size.height,
      child: GestureDetector(
        child: Material(
          child: ClipRect(
            clipBehavior: Clip.antiAlias,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                0,
                0,
                MediaQuery.of(context).padding.right,
                addBottomPadding
                    ? MediaQuery.of(context).padding.bottom +
                          MediaQuery.of(context).viewInsets.bottom
                    : 0,
              ),
              color: useSurfaceTintColor
                  ? Theme.of(context).colorScheme.surfaceTint.withAlpha(20)
                  : null,
              child: body,
            ),
          ),
        ),
      ),
    );

    if (App.isIOS) {
      body = IOSBackGestureDetector(
        enabledCallback: () => true,
        gestureWidth: 20.0,
        onStartPopGesture: () =>
            IOSBackGestureController(controller!, navigator!),
        child: body,
      );
    }

    return Align(alignment: Alignment.centerRight, child: body);
  }

  @override
  Duration get transitionDuration =>
      motionDuration ?? AppMotion.route(AppMotion.pageDuration);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    var offset = Tween<Offset>(
      begin: const Offset(1, 0),
      end: const Offset(0, 0),
    );
    return SlideTransition(
      position: offset.animate(_curved(animation)),
      child: child,
    );
  }
}

Future<void> showSideBar(
  BuildContext context,
  Widget widget, {
  bool showBarrier = true,
  bool useSurfaceTintColor = false,
  bool dismissible = true,
  double width = AppLayout.sideBarDefaultWidth,
  bool addTopPadding = false,
}) {
  return Navigator.of(context).push(
    SideBarRoute(
      widget,
      showBarrier: showBarrier,
      useSurfaceTintColor: useSurfaceTintColor,
      dismissible: dismissible,
      width: width,
      addTopPadding: addTopPadding,
      addBottomPadding: true,
      motionDuration: AppMotion.page(context),
    ),
  );
}
