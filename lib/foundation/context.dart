import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';

import 'app_page_route.dart';

extension Navigation on BuildContext {
  void pop<T>([T? result]) {
    if (mounted) {
      Navigator.of(this).pop(result);
    }
  }

  bool canPop() {
    return Navigator.of(this).canPop();
  }

  Future<T?> to<T>(Widget Function() builder, {bool fade = false}) {
    return Navigator.of(this).push<T>(
      AppPageRoute(
        builder: (context) => builder(),
        motionDuration: fade ? AppMotion.standard(this) : AppMotion.page(this),
        transitionBuilder: fade ? FadePageTransitionBuilder() : null,
      ),
    );
  }

  Future<void> toReplacement<T>(Widget Function() builder) {
    return Navigator.of(this).pushReplacement(
      AppPageRoute(
        builder: (context) => builder(),
        motionDuration: AppMotion.page(this),
      ),
    );
  }

  double get width => MediaQuery.sizeOf(this).width;

  double get height => MediaQuery.sizeOf(this).height;

  EdgeInsets get padding => MediaQuery.paddingOf(this);

  EdgeInsets get viewInsets => MediaQuery.viewInsetsOf(this);

  ColorScheme get colorScheme => Theme.of(this).colorScheme;

  Brightness get brightness => Theme.of(this).brightness;

  bool get isDarkMode => brightness == Brightness.dark;

  void showMessage({required String message}) {
    showToast(message: message, context: this);
  }

  Color useBackgroundColor(MaterialColor color) {
    return color[brightness == Brightness.light ? 100 : 800]!;
  }

  Color useTextColor(MaterialColor color) {
    return color[brightness == Brightness.light ? 800 : 100]!;
  }
}

/// Explicit text hierarchy for rows and cards that are laid out by hand.
///
/// Material's `onSurfaceVariant` role cannot be used for supporting text here:
/// the `FlexTones.vividBackground` preset pushes that tone *above* `onSurface`
/// in dark mode (onSurface #E2E2E7, onSurfaceVariant #EBF1FD), so a subtitle
/// would render brighter than its own title. Every level is therefore derived
/// from `onSurface`, which keeps the order strict in both brightnesses.
extension TextPalette on ColorScheme {
  Color get textSecondary => onSurface.withValues(alpha: 0.72);

  Color get textTertiary => onSurface.withValues(alpha: 0.58);
}

extension TextHierarchy on TextStyle {
  TextStyle secondary(BuildContext context) =>
      copyWith(color: context.colorScheme.textSecondary);

  TextStyle tertiary(BuildContext context) =>
      copyWith(color: context.colorScheme.textTertiary);
}
