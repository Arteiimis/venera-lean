import 'package:material_ui/material_ui.dart';

import 'package:venera/foundation/covered_scrim.dart';

abstract final class AppMotion {
  static const Duration microDuration = Duration(milliseconds: 150);
  static const Duration standardDuration = Duration(milliseconds: 200);
  static const Duration pageDuration = Duration(milliseconds: 300);

  static const Duration tooltipWait = Duration(milliseconds: 500);

  static const Curve microCurve = Curves.easeOutCubic;
  static const Curve standardCurve = Curves.easeOutCubic;
  static const Curve pageCurve = Curves.fastOutSlowIn;
  static const Curve reverseCurve = Curves.easeInCubic;

  static bool get reduceMotion => WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  static AnimationStyle standardStyleFor(BuildContext context) {
    final duration = standard(context);
    return AnimationStyle(
      duration: duration,
      reverseDuration: duration,
      curve: standardCurve,
      reverseCurve: reverseCurve,
    );
  }

  static Duration resolve(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }

  static Duration micro(BuildContext context) {
    return resolve(context, microDuration);
  }

  static Duration standard(BuildContext context) {
    return resolve(context, standardDuration);
  }

  static Duration page(BuildContext context) {
    return resolve(context, pageDuration);
  }

  static Duration route(Duration duration) {
    return reduceMotion ? Duration.zero : duration;
  }

  static Animation<double> directional(
    Animation<double> parent, {
    Curve curve = pageCurve,
    Curve reverseCurve = AppMotion.reverseCurve,
  }) {
    return _DirectionalCurvedAnimation(parent, curve, reverseCurve);
  }
}

class _DirectionalCurvedAnimation extends Animation<double>
    with AnimationWithParentMixin<double> {
  _DirectionalCurvedAnimation(this.parent, this.curve, this.reverseCurve);

  @override
  final Animation<double> parent;

  final Curve curve;

  final Curve reverseCurve;

  @override
  double get value {
    final t = parent.value;
    return parent.status == AnimationStatus.reverse
        ? reverseCurve.transform(t)
        : curve.transform(t);
  }
}

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
  bool fullscreenDialog = false,
  bool? requestFocus,
  AnimationStyle? animationStyle,
}) {
  return showDialog<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor ?? AppScrim.colorFor(context),
    barrierLabel: barrierLabel,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    traversalEdgeBehavior: traversalEdgeBehavior,
    fullscreenDialog: fullscreenDialog,
    requestFocus: requestFocus,
    animationStyle: animationStyle ?? AppMotion.standardStyleFor(context),
  );
}
