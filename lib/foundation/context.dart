import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';

import 'app_page_route.dart';

extension Navigation on BuildContext {
  void pop<T>([T? result]) {
    if(mounted) {
      Navigator.of(this).pop(result);
    }
  }

  bool canPop() {
    return Navigator.of(this).canPop();
  }

  Future<T?> to<T>(Widget Function() builder,) {
    return Navigator.of(this).push<T>(AppPageRoute(
        builder: (context) => builder()));
  }

  Future<void> toReplacement<T>(Widget Function() builder) {
    return Navigator.of(this).pushReplacement(AppPageRoute(
        builder: (context) => builder()));
  }

  double get width => MediaQuery.of(this).size.width;

  double get height => MediaQuery.of(this).size.height;

  EdgeInsets get padding => MediaQuery.of(this).padding;

  EdgeInsets get viewInsets => MediaQuery.of(this).viewInsets;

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
  /// Supporting text: author, time, source, counts, summaries.
  Color get textSecondary => onSurface.withValues(alpha: 0.7);

  /// Third-level text: page numbers, keys and machine values. Still legible,
  /// but the first thing the eye should skip.
  Color get textTertiary => onSurface.withValues(alpha: 0.5);
}

extension TextHierarchy on TextStyle {
  /// Step the style down to the supporting level.
  TextStyle secondary(BuildContext context) =>
      copyWith(color: context.colorScheme.textSecondary);

  /// Step the style down to the quietest legible level.
  TextStyle tertiary(BuildContext context) =>
      copyWith(color: context.colorScheme.textTertiary);
}
